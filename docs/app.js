import {
  SetProcessor, GravityFilter, DemoSquats, squatPose, spoken, makeBaseline, suggestedGoal,
  compareToBaseline, REPS_TO_CAPTURE,
} from './core.js';

const $ = (id) => document.getElementById(id);

// MARK: Settings, kept on this phone

const store = {
  get(key, fallback) {
    try {
      const v = localStorage.getItem(`spotter.${key}`);
      return v === null ? fallback : JSON.parse(v);
    } catch {
      return fallback;
    }
  },
  set(key, value) {
    try {
      if (value === null) localStorage.removeItem(`spotter.${key}`);
      else localStorage.setItem(`spotter.${key}`, JSON.stringify(value));
    } catch { /* private browsing: settings just won't stick */ }
  },
};

const hasTouch = matchMedia('(pointer: coarse)').matches;

const state = {
  goal: store.get('goal', 90),
  voice: store.get('voice', true),
  // On a computer there's no motion sensor to squat with, so start in demo.
  demo: store.get('demo', !hasTouch),
  phase: 'idle', // idle | countdown | calibrating | squatting
  countdown: 0,
  capturingBaseline: false,
  processor: null,
  angle: 0,
  notice: null,
};

const baselineKey = () => (state.demo ? 'baselineDemo' : 'baseline');
let baseline = store.get(baselineKey(), null);

const isRunning = () => state.phase !== 'idle';
const needsBaseline = () => !isRunning() && !baseline;

// MARK: Voice and chimes

let audio = null;

function unlockAudio() {
  // Browsers only allow sound after a tap, so this runs inside the start tap.
  try {
    audio ??= new (window.AudioContext || window.webkitAudioContext)();
    audio.resume();
  } catch { audio = null; }
  if ('speechSynthesis' in window) {
    const u = new SpeechSynthesisUtterance('');
    speechSynthesis.speak(u);
  }
}

function say(text, interrupt = false) {
  if (!state.voice || !('speechSynthesis' in window)) return;
  if (interrupt) speechSynthesis.cancel();
  const u = new SpeechSynthesisUtterance(text);
  u.rate = 1.05;
  speechSynthesis.speak(u);
}

function chime() {
  if (!audio) return;
  const now = audio.currentTime;
  for (const [freq, gain] of [[1046.5, 0.22], [1568, 0.12]]) {
    const osc = audio.createOscillator();
    const g = audio.createGain();
    osc.frequency.value = freq;
    g.gain.setValueAtTime(0, now);
    g.gain.linearRampToValueAtTime(gain, now + 0.01);
    g.gain.exponentialRampToValueAtTime(0.0001, now + 0.6);
    osc.connect(g).connect(audio.destination);
    osc.start(now);
    osc.stop(now + 0.65);
  }
  navigator.vibrate?.(80);
}

// MARK: Screen staying on

let wakeLock = null;
async function keepAwake(on) {
  try {
    if (on && 'wakeLock' in navigator) wakeLock = await navigator.wakeLock.request('screen');
    if (!on && wakeLock) {
      await wakeLock.release();
      wakeLock = null;
    }
  } catch { /* not supported or refused; the set still works while the screen is on */ }
}
document.addEventListener('visibilitychange', () => {
  if (document.visibilityState === 'visible' && isRunning()) keepAwake(true);
});

// MARK: Sensors

const gravityFilter = { current: new GravityFilter(0.1) };
let motionSeen = false;

function onMotion(event) {
  const a = event.accelerationIncludingGravity;
  if (!a || a.x === null) return;
  motionSeen = true;
  const t = performance.now() / 1000;
  const g = gravityFilter.current.update({ x: a.x, y: a.y, z: a.z }, t);
  ingest(g, t);
}

async function startMotion() {
  // iPhone asks permission, and only from inside a tap.
  if (typeof DeviceMotionEvent !== 'undefined' && typeof DeviceMotionEvent.requestPermission === 'function') {
    const answer = await DeviceMotionEvent.requestPermission().catch(() => 'denied');
    if (answer !== 'granted') {
      return "Spotter needs motion access to measure your squats. If you tapped Don't Allow, close Safari fully, open this page again, and tap Allow. Or turn on Demo mode in settings.";
    }
  }
  if (typeof DeviceMotionEvent === 'undefined') return noSensor();
  gravityFilter.current = new GravityFilter(0.1);
  motionSeen = false;
  window.addEventListener('devicemotion', onMotion);
  return null;
}

function stopMotion() {
  window.removeEventListener('devicemotion', onMotion);
}

const noSensor = () => "This device doesn't have a motion sensor Spotter can read. Open this page on your phone, or turn on Demo mode in settings.";

// MARK: Demo

let demo = null;
let demoTimer = null;
let demoStart = 0;

function startDemo() {
  const depths = state.capturingBaseline ? [98, 95, 100] : [96, 92, 101, 74, 95, 88, 99, 93];
  demo = new DemoSquats(depths.map((d) => d + (Math.random() * 8 - 4)));
  demoStart = performance.now() / 1000;
  demoTimer = setInterval(() => {
    const now = performance.now() / 1000;
    const t = now - demoStart;
    if (t > demo.duration + 1) return stop();
    const g = demo.gravity(t);
    const wobble = () => Math.random() * 0.008 - 0.004;
    ingest({ x: g.x + wobble(), y: g.y + wobble(), z: g.z + wobble() }, now);
  }, 20);
}

// MARK: A set

let runToken = 0;
let calibrationNudge = 0;
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));

async function start(asBaseline = false) {
  if (isRunning()) return;
  unlockAudio();
  state.notice = null;
  state.capturingBaseline = asBaseline;

  if (!state.demo) {
    const problem = await startMotion();
    if (problem) {
      state.notice = problem;
      state.capturingBaseline = false;
      return render();
    }
  }

  const token = ++runToken;
  state.processor = new SetProcessor(state.goal);
  state.angle = 0;
  keepAwake(true);
  say(state.demo ? 'Demo mode.' : 'Phone in your front pocket, then stand tall.');
  if (asBaseline) say(`Do ${REPS_TO_CAPTURE} of your best squats.`);

  const count = state.demo ? 3 : 6;
  for (let n = count; n >= 1; n--) {
    state.phase = 'countdown';
    state.countdown = n;
    render();
    if (n <= 3) say(String(n));
    await sleep(1000);
    if (token !== runToken) return;
  }
  if (!state.demo && !motionSeen) {
    cleanUp();
    state.notice = noSensor();
    return render();
  }
  state.phase = 'calibrating';
  calibrationNudge = performance.now();
  say('Hold still.');
  render();
  if (state.demo) startDemo();
}

function ingest(gravity, t) {
  if (state.phase !== 'calibrating' && state.phase !== 'squatting') return;
  const p = state.processor;
  const before = p.reps.length;
  for (const e of p.ingest(gravity, t)) {
    if (e.type === 'calibrated') {
      state.phase = 'squatting';
      say(state.capturingBaseline ? 'Your best three. Go.' : 'Go.', true);
    } else if (e.type === 'reachedTarget') {
      chime();
      flash();
    } else if (e.type === 'completed') {
      const r = e.rep;
      say(r.hitTarget || state.capturingBaseline ? String(r.number) : `${r.number}. Deeper.`, true);
    } else if (e.type === 'tooShallow') {
      say('Lower.', true);
    }
  }
  state.angle = p.angle;

  if (state.phase === 'calibrating' && performance.now() - calibrationNudge > 5000) {
    calibrationNudge = performance.now();
    say('Stand still to start.');
  }
  if (state.phase === 'squatting' && !p.isMidRep) {
    const last = p.reps[p.reps.length - 1];
    if (state.capturingBaseline && p.reps.length >= REPS_TO_CAPTURE) return stop();
    if (!state.demo && last && t - last.endTime > 10) return stop();
  }
  if (p.reps.length !== before) renderReps();
  renderLive();
}

function cleanUp() {
  runToken++;
  stopMotion();
  clearInterval(demoTimer);
  demoTimer = null;
  keepAwake(false);
}

function stop() {
  const wasSquatting = state.phase === 'squatting';
  const wasBaseline = state.capturingBaseline;
  cleanUp();
  state.phase = 'idle';
  state.capturingBaseline = false;
  if (!wasSquatting) {
    window.speechSynthesis?.cancel();
    return render();
  }
  const p = state.processor;
  const summary = p.summary;
  let savedBaseline = null;
  if (wasBaseline) {
    savedBaseline = makeBaseline(p.reps);
    if (savedBaseline) {
      setBaseline(savedBaseline);
      setGoal(suggestedGoal(savedBaseline));
      say(`Baseline saved. Average ${Math.round(savedBaseline.depth)} degrees. Your goal is now ${suggestedGoal(savedBaseline)}.`, true);
    }
  }
  if (!savedBaseline) say(spoken(summary, baseline), true);
  render();
  showSummary(summary, p.frames, savedBaseline);
}

function setBaseline(b) {
  baseline = b;
  store.set(baselineKey(), b);
}

function setGoal(goal) {
  state.goal = goal;
  store.set('goal', goal);
}

// MARK: Drawing the figure

const colors = { hit: '#b8ff52', miss: '#ff9e40', figure: '#fff', faint: 'rgba(255,255,255,0.35)', bg: '#0d0f14' };

function drawFigure(canvas, thighAngle, goal) {
  const dpr = window.devicePixelRatio || 1;
  const w = canvas.clientWidth, h = canvas.clientHeight;
  if (!w || !h) return;
  if (canvas.width !== Math.round(w * dpr) || canvas.height !== Math.round(h * dpr)) {
    canvas.width = Math.round(w * dpr);
    canvas.height = Math.round(h * dpr);
  }
  const ctx = canvas.getContext('2d');
  ctx.setTransform(dpr, 0, 0, dpr, 0, 0);
  ctx.clearRect(0, 0, w, h);

  const world = { x: -0.75, y: -0.08, w: 1.6, h: 1.85 };
  const scale = Math.min(w / world.w, h / world.h);
  const ox = (w - world.w * scale) / 2;
  const P = (q) => [ox + (q.x - world.x) * scale, h - (q.y - world.y) * scale];
  const pose = squatPose(thighAngle);
  const ghost = squatPose(goal);
  const hit = thighAngle >= goal;
  const progress = Math.min(1, thighAngle / goal);
  const thighColor = hit ? colors.hit : `rgba(255,255,255,${0.55 + 0.45 * progress})`;
  const path = (points) => {
    ctx.beginPath();
    points.forEach((q, i) => (i ? ctx.lineTo(...P(q)) : ctx.moveTo(...P(q))));
  };
  ctx.lineCap = 'round';
  ctx.lineJoin = 'round';

  // Floor.
  ctx.strokeStyle = colors.faint;
  ctx.lineWidth = 2;
  path([{ x: world.x + 0.1, y: 0 }, { x: world.x + world.w - 0.1, y: 0 }]);
  ctx.stroke();

  // Ghost of you at your goal, and the knee-height line.
  ctx.setLineDash([2, 7]);
  ctx.lineWidth = 3;
  ctx.strokeStyle = 'rgba(255,255,255,0.16)';
  path([ghost.toe, ghost.ankle, ghost.knee, ghost.hip, ghost.shoulder, ghost.hand]);
  ctx.stroke();
  ctx.beginPath();
  ctx.arc(...P(ghost.head), ghost.headRadius * scale, 0, Math.PI * 2);
  ctx.stroke();
  ctx.setLineDash([6, 6]);
  ctx.lineWidth = 1.5;
  ctx.strokeStyle = hit ? 'rgba(184,255,82,0.7)' : colors.faint;
  path([{ x: pose.knee.x - 0.65, y: pose.knee.y }, { x: pose.knee.x + 0.12, y: pose.knee.y }]);
  ctx.stroke();
  ctx.setLineDash([]);
  ctx.fillStyle = hit ? colors.hit : colors.faint;
  ctx.font = '700 10px ui-rounded, -apple-system, system-ui, sans-serif';
  ctx.textBaseline = 'top';
  const [lx, ly] = P({ x: pose.knee.x - 0.65, y: pose.knee.y - 0.03 });
  ctx.fillText('PARALLEL', lx, ly);

  // Arc at the knee for the thigh angle.
  ctx.strokeStyle = thighColor;
  ctx.globalAlpha = 0.8;
  ctx.lineWidth = 3;
  ctx.beginPath();
  ctx.arc(...P(pose.knee), 0.16 * scale, -Math.PI / 2, -Math.PI / 2 - (thighAngle * Math.PI) / 180, true);
  ctx.stroke();
  ctx.globalAlpha = 1;

  // Body.
  ctx.lineWidth = Math.max(6, scale * 0.045);
  ctx.strokeStyle = colors.figure;
  path([pose.toe, pose.ankle, pose.knee]);
  ctx.stroke();
  path([pose.hip, pose.shoulder, pose.hand]);
  ctx.stroke();
  ctx.strokeStyle = thighColor;
  path([pose.knee, pose.hip]);
  ctx.stroke();
  ctx.fillStyle = colors.figure;
  ctx.beginPath();
  ctx.arc(...P(pose.head), pose.headRadius * scale, 0, Math.PI * 2);
  ctx.fill();

  // Phone in the front pocket.
  const pocket = { x: pose.knee.x + (pose.hip.x - pose.knee.x) * 0.6, y: pose.knee.y + (pose.hip.y - pose.knee.y) * 0.6 };
  ctx.save();
  ctx.translate(...P(pocket));
  ctx.rotate((-thighAngle * Math.PI) / 180);
  ctx.fillStyle = thighColor;
  ctx.strokeStyle = colors.bg;
  ctx.lineWidth = 2;
  ctx.beginPath();
  ctx.roundRect(-0.025 * scale, -0.06 * scale, 0.05 * scale, 0.12 * scale, 0.012 * scale);
  ctx.fill();
  ctx.stroke();
  ctx.restore();

  ctx.fillStyle = thighColor;
  ctx.beginPath();
  ctx.arc(...P(pose.hip), 7, 0, Math.PI * 2);
  ctx.fill();
}

// MARK: Rendering

let flashTimer = null;
function flash() {
  const card = $('figureCard');
  card.classList.add('flash');
  clearTimeout(flashTimer);
  flashTimer = setTimeout(() => card.classList.remove('flash'), 150);
}

let drawQueued = false;
function renderLive() {
  if (drawQueued) return;
  drawQueued = true;
  requestAnimationFrame(() => {
    drawQueued = false;
    drawFigure($('figure'), state.angle, state.goal);
    const angle = $('angle');
    angle.textContent = `${Math.round(state.angle)}°`;
    angle.classList.toggle('hit', state.angle >= state.goal);
  });
}

function renderReps() {
  const reps = state.processor?.reps ?? [];
  $('reps').textContent = reps.length;
  $('repsLabel').textContent = reps.length === 1 ? 'rep' : 'reps';
  $('repStrip').replaceChildren(...reps.map((r) => {
    const s = document.createElement('span');
    s.style.height = `${Math.max(10, (30 * r.depth) / 110)}px`;
    if (!r.hitTarget) s.className = 'miss';
    return s;
  }));
  if (state.capturingBaseline) renderHint();
}

function renderHint() {
  const hint = $('hint');
  hint.classList.remove('strong');
  let text;
  if (state.notice) {
    text = state.notice;
  } else if (state.phase === 'countdown') {
    text = state.demo ? `Starting… ${state.countdown}` : `Pocket it… ${state.countdown}`;
    hint.classList.add('strong');
  } else if (state.phase === 'calibrating') {
    text = 'Stand tall and hold still';
    hint.classList.add('strong');
  } else if (state.phase === 'squatting' && state.capturingBaseline) {
    text = `Baseline: ${REPS_TO_CAPTURE} of your best squats. ${state.processor.reps.length} done.`;
    hint.classList.add('strong');
  } else if (state.phase === 'squatting') {
    text = state.demo ? 'Squatting…' : 'Squat! When you’re done, stand still for 10 seconds, or hold the button.';
  } else if (!baseline) {
    text = `Start with ${REPS_TO_CAPTURE} of your best squats. Spotter sets your goal from them and compares every set to them.`;
  } else if (state.demo) {
    text = hasTouch ? 'Demo mode plays a pretend set so you can see how it works.' : 'This is the demo. Open this page on your phone to squat for real.';
  } else {
    text = 'Tap start, put your phone in your front pocket, and stand tall. Your headphones will count you in.';
  }
  hint.textContent = text;
}

function render() {
  const running = isRunning();
  const chip = $('modeChip');
  chip.textContent = state.demo ? 'Demo' : 'Phone in pocket';
  chip.classList.toggle('on', true);
  $('goalLabel').textContent = baseline
    ? `Goal ${state.goal}° · Best ${Math.round(baseline.depth)}°`
    : `Goal ${state.goal}°`;
  $('settingsButton').disabled = running;

  const primary = $('primary');
  primary.classList.toggle('running', running);
  primary.querySelector('.label').textContent = running
    ? (state.demo ? 'Stop' : 'Hold to stop')
    : needsBaseline() ? 'Set your baseline' : 'Start set';
  const secondary = $('secondary');
  secondary.hidden = !needsBaseline();
  secondary.textContent = 'Skip and start a set';

  renderHint();
  renderReps();
  renderLive();
}

// MARK: Buttons

const primary = $('primary');
let holdTimer = null;

primary.addEventListener('click', () => {
  if (isRunning()) {
    // In your pocket, a stray touch mustn't end the set; that takes a hold.
    if (state.demo) stop();
    return;
  }
  needsBaseline() ? start(true) : start(false);
});
primary.addEventListener('pointerdown', () => {
  if (!isRunning() || state.demo) return;
  primary.classList.add('holding');
  holdTimer = setTimeout(() => {
    primary.classList.remove('holding');
    stop();
  }, 900);
});
for (const type of ['pointerup', 'pointerleave', 'pointercancel']) {
  primary.addEventListener(type, () => {
    clearTimeout(holdTimer);
    primary.classList.remove('holding');
  });
}
primary.addEventListener('contextmenu', (e) => e.preventDefault());
$('secondary').addEventListener('click', () => start(false));

for (const dialog of document.querySelectorAll('dialog')) {
  dialog.querySelector('[data-close]').addEventListener('click', () => dialog.close());
  dialog.addEventListener('click', (e) => { if (e.target === dialog) dialog.close(); });
}

// MARK: Settings sheet

function renderSettings() {
  $('goalSlider').value = state.goal;
  $('goalValue').textContent = `${state.goal}°`;
  $('voiceToggle').checked = state.voice;
  $('demoToggle').checked = state.demo;

  const group = $('baselineGroup');
  const button = (label, onClick, danger = false) => {
    const b = document.createElement('button');
    b.className = `row${danger ? ' danger' : ''}`;
    b.textContent = label;
    b.addEventListener('click', onClick);
    return b;
  };
  const begin = () => {
    $('settings').close();
    start(true);
  };
  if (baseline) {
    const grid = document.createElement('div');
    grid.className = 'row';
    grid.append(baselineGrid(baseline));
    group.replaceChildren(
      grid,
      button('Redo baseline', begin),
      button('Clear baseline', () => {
        if (confirm('Clear your baseline?')) {
          setBaseline(null);
          renderSettings();
          render();
        }
      }, true),
    );
    const when = new Date(baseline.recordedAt).toLocaleDateString(undefined, { month: 'short', day: 'numeric', year: 'numeric' });
    $('baselineNote').textContent = `Saved ${when}${state.demo ? ' in demo mode' : ''}. Every set is compared to it.`;
  } else {
    group.replaceChildren(button('Set your baseline', begin));
    $('baselineNote').textContent = `Do ${REPS_TO_CAPTURE} of your best squats once. Spotter sets your depth goal from them and compares every set to them.`;
  }
}

$('settingsButton').addEventListener('click', () => {
  renderSettings();
  $('settings').showModal();
});
$('goalSlider').addEventListener('input', (e) => {
  setGoal(Number(e.target.value));
  $('goalValue').textContent = `${state.goal}°`;
  render();
});
$('voiceToggle').addEventListener('change', (e) => {
  state.voice = e.target.checked;
  store.set('voice', state.voice);
});
$('demoToggle').addEventListener('change', (e) => {
  state.demo = e.target.checked;
  store.set('demo', state.demo);
  baseline = store.get(baselineKey(), null);
  state.notice = null;
  renderSettings();
  render();
});

// MARK: Summary sheet

const fmt = (s) => `${s.toFixed(1)}s`;
const el = (tag, className, text) => {
  const e = document.createElement(tag);
  if (className) e.className = className;
  if (text !== undefined) e.textContent = text;
  return e;
};

function baselineGrid(b) {
  const grid = el('div', 'grid');
  grid.style.width = '100%';
  for (const [k, v] of [['Depth', `${Math.round(b.depth)}°`], ['Under tension', `${fmt(b.timeUnderTension)} per rep`], ['Down', fmt(b.descent)], ['Up', fmt(b.ascent)]]) {
    const cell = el('div');
    cell.append(el('div', 'k', k), el('div', 'v', v));
    grid.append(cell);
  }
  return grid;
}

function panel(title, ...children) {
  const p = el('section', 'panel');
  p.append(el('h4', null, title), ...children);
  return p;
}

function showSummary(summary, frames, freshBaseline) {
  $('summaryTitle').textContent = freshBaseline ? 'Baseline saved' : 'Set done';
  const body = $('summaryBody');
  const parts = [];

  const stats = el('div', 'stats');
  const stat = (value, label, hit = false) => {
    const s = el('div', 'stat');
    s.append(el('div', `value${hit ? ' hit' : ''}`, value), el('div', 'label', label));
    return s;
  };
  stats.append(stat(String(summary.count), summary.count === 1 ? 'rep' : 'reps'));
  stats.append(stat(`${summary.hitCount}/${summary.count}`, 'hit depth', summary.count > 0 && summary.hitCount === summary.count));
  if (summary.averageDepth !== null) stats.append(stat(`${Math.round(summary.averageDepth)}°`, 'avg depth'));
  parts.push(stats);

  if (freshBaseline) {
    const note = el('p', 'note', `From your ${freshBaseline.repCount === 1 ? 'best rep' : `best ${freshBaseline.repCount} reps`}. Your depth goal is now ${suggestedGoal(freshBaseline)}°, and every set from here is compared to this.`);
    parts.push(panel('Your baseline', note, baselineGrid(freshBaseline)));
  } else if (baseline && summary.count) {
    const list = el('div', 'compare');
    for (const line of compareToBaseline(summary, baseline)) {
      list.append(el('div', 'k', line.label), el('div', `v${line.better === true ? ' good' : line.better === false ? ' bad' : ''}`, line.text));
    }
    parts.push(panel('Vs your baseline', list));
  }

  if (frames.length > 1) parts.push(replay(frames, summary.targetAngle));

  if (summary.count) {
    const wrap = el('div', 'bars-wrap');
    const bars = el('div', 'bars');
    const top = Math.max(120, (summary.deepest?.depth ?? 0) + 10);
    for (const r of summary.reps) {
      const bar = el('div', `bar${r.hitTarget ? '' : ' miss'}`);
      bar.style.height = `${(r.depth / top) * 100}%`;
      bar.append(el('span', null, String(r.number)));
      bars.append(bar);
    }
    const goalLine = el('div', 'goal-line');
    goalLine.style.bottom = `${(summary.targetAngle / top) * 100}%`;
    goalLine.append(el('em', null, `goal ${summary.targetAngle}°`));
    bars.append(goalLine);
    wrap.append(bars);
    parts.push(panel('Depth per rep', wrap));

    const grid = el('div', 'grid');
    const cells = [
      ['Down (avg)', fmt(summary.averageDescent)], ['Up (avg)', fmt(summary.averageAscent)],
      ['Time under tension', fmt(summary.timeUnderTension)], ['Time at depth', fmt(summary.timeAtDepth)],
      ['Deepest', `${Math.round(summary.deepest.depth)}° (rep ${summary.deepest.number})`],
    ];
    if (summary.depthSpread !== null) cells.push(['Consistency', `±${Math.round(summary.depthSpread)}°`]);
    for (const [k, v] of cells) {
      const cell = el('div');
      cell.append(el('div', 'k', k), el('div', 'v', v));
      grid.append(cell);
    }
    parts.push(panel('Tempo and form', grid));

    const list = el('div', 'rep-list');
    for (const r of summary.reps) {
      const item = el('div');
      const line = el('div', 'line');
      line.append(el('span', `dot${r.hitTarget ? '' : ' miss'}`), el('span', null, `Rep ${r.number}`), el('span', 'depth', `${Math.round(r.depth)}°`));
      const detail = [`${fmt(r.timeUnderTension)} under tension`];
      if (r.timeAtDepth > 0) detail.push(`${fmt(r.timeAtDepth)} at depth`);
      detail.push(`↓${fmt(r.descent)} ↑${fmt(r.ascent)}`);
      item.append(line, el('div', 'detail', detail.join(' · ')));
      list.append(item);
    }
    parts.push(panel('Reps', list));
  }

  body.replaceChildren(...parts);
  body.scrollTop = 0;
  $('summary').showModal();
}

/** Plays the set back as the stick figure. */
function replay(frames, goal) {
  const duration = frames[frames.length - 1].t;
  const canvas = el('canvas');
  const play = el('button', null, '❚❚');
  play.setAttribute('aria-label', 'Pause');
  const slider = el('input');
  Object.assign(slider, { type: 'range', min: 0, max: duration, step: 0.01, value: 0 });
  const time = el('span', 'time', '0s');
  const row = el('div', 'controls-row');
  row.append(play, slider, time);
  const p = panel('Replay', canvas, row);
  p.classList.add('replay');

  let playhead = 0, playing = true, last = null;
  const angleAt = (t) => {
    let lo = 0, hi = frames.length - 1;
    if (t <= frames[0].t) return frames[0].angle;
    if (t >= frames[hi].t) return frames[hi].angle;
    while (hi - lo > 1) {
      const mid = (lo + hi) >> 1;
      if (frames[mid].t <= t) lo = mid; else hi = mid;
    }
    const a = frames[lo], b = frames[hi];
    return a.angle + ((b.angle - a.angle) * (t - a.t)) / (b.t - a.t || 1);
  };
  const draw = () => {
    drawFigure(canvas, angleAt(playhead), goal);
    slider.value = playhead;
    time.textContent = `${Math.round(playhead)}s`;
  };
  const setPlaying = (on) => {
    playing = on;
    last = null;
    play.textContent = on ? '❚❚' : '▶';
    play.setAttribute('aria-label', on ? 'Pause' : 'Play');
  };
  const tick = (now) => {
    if (!p.isConnected || !$('summary').open) return;
    if (playing) {
      if (last !== null) playhead = Math.min(duration, playhead + (now - last) / 1000);
      last = now;
      if (playhead >= duration) setPlaying(false);
    }
    draw();
    requestAnimationFrame(tick);
  };
  play.addEventListener('click', () => {
    if (playhead >= duration) playhead = 0;
    setPlaying(!playing);
  });
  slider.addEventListener('input', () => {
    playhead = Number(slider.value);
    setPlaying(false);
  });
  requestAnimationFrame(tick);
  return p;
}

$('summary').addEventListener('close', () => {
  state.angle = 0;
  render();
});

window.addEventListener('resize', renderLive);
render();
