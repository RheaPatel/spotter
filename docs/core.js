// Spotter's squat logic for the web version. A straight port of SquatCore
// (the Swift package the iPhone app uses), with no browser APIs, so Node can test it.

// MARK: Geometry

export const vec = {
  len: (a) => Math.hypot(a.x, a.y, a.z),
  norm(a) {
    const l = vec.len(a);
    return l > 0 ? { x: a.x / l, y: a.y / l, z: a.z / l } : { x: 0, y: 0, z: 0 };
  },
  /** Angle between two vectors in degrees (0 to 180). */
  degrees(a, b) {
    const la = vec.len(a), lb = vec.len(b);
    if (la === 0 || lb === 0) return 0;
    const c = Math.max(-1, Math.min(1, (a.x * b.x + a.y * b.y + a.z * b.z) / (la * lb)));
    return (Math.acos(c) * 180) / Math.PI;
  },
};

/** First-order low-pass filter with a time constant, fine with uneven sample spacing. */
export class LowPass {
  constructor(timeConstant) {
    this.tau = timeConstant;
    this.value = null;
    this.last = null;
  }
  update(x, t) {
    if (this.value === null) {
      this.value = x;
      this.last = t;
      return x;
    }
    const dt = Math.max(0, t - this.last);
    const alpha = this.tau > 0 ? 1 - Math.exp(-dt / this.tau) : 1;
    this.value += (x - this.value) * alpha;
    this.last = t;
    return this.value;
  }
}

/** Low-pass on each axis: turns "acceleration including gravity" into a steady gravity estimate. */
export class GravityFilter {
  constructor(timeConstant = 0.1) {
    this.f = [new LowPass(timeConstant), new LowPass(timeConstant), new LowPass(timeConstant)];
  }
  update(a, t) {
    return { x: this.f[0].update(a.x, t), y: this.f[1].update(a.y, t), z: this.f[2].update(a.z, t) };
  }
}

// MARK: Calibration

/**
 * Collects gravity readings while you stand still and, once a full steady
 * window has been seen, returns the "standing tall" direction.
 */
export class StandingCalibrator {
  constructor(windowDuration = 1.5, maxWobble = 6) {
    this.window = windowDuration;
    this.maxWobble = maxWobble;
    this.samples = [];
  }
  add(gravity, t) {
    this.samples.push({ t, g: vec.norm(gravity) });
    while (this.samples.length && t - this.samples[0].t > this.window) this.samples.shift();
  }
  get reference() {
    const s = this.samples;
    if (s.length < 2 || s[s.length - 1].t - s[0].t < this.window * 0.9) return null;
    const mean = s.reduce((m, { g }) => ({ x: m.x + g.x, y: m.y + g.y, z: m.z + g.z }), { x: 0, y: 0, z: 0 });
    if (vec.len(mean) === 0) return null;
    const wobble = Math.max(...s.map(({ g }) => vec.degrees(g, mean)));
    return wobble <= this.maxWobble ? vec.norm(mean) : null;
  }
}

// MARK: Reps

export const REP_CONFIG = {
  standingAngle: 25, // below this you are standing
  descentAngle: 35, // above this a descent has begun
  minimumRepAngle: 50, // a rep must reach this to count at all
  minimumRepDuration: 0.6, // anything quicker, top to top, is a wobble
};

/**
 * Turns a stream of thigh angles into reps. Separate thresholds for leaving
 * and returning to standing, so jitter can't count a rep twice.
 */
export class RepDetector {
  constructor(targetAngle = 90) {
    this.target = targetAngle;
    this.count = 0;
    this.moving = null;
    this.lastStanding = null;
  }
  get isMidRep() {
    return this.moving !== null;
  }
  /** Returns events: {type: 'descending' | 'reachedTarget' | 'completed' | 'tooShallow', rep?, depth?} */
  update(angle, t) {
    const c = REP_CONFIG;
    const m = this.moving;
    if (!m) {
      if (angle < c.standingAngle) this.lastStanding = t;
      if (angle <= c.descentAngle) return [];
      const reached = angle >= this.target;
      this.moving = { start: this.lastStanding ?? t, deepest: angle, deepestTime: t, reached, atDepth: 0, last: t };
      return reached ? [{ type: 'descending' }, { type: 'reachedTarget' }] : [{ type: 'descending' }];
    }
    const events = [];
    if (angle >= this.target) m.atDepth += Math.max(0, t - m.last);
    m.last = t;
    if (angle > m.deepest) {
      m.deepest = angle;
      m.deepestTime = t;
    }
    if (!m.reached && angle >= this.target) {
      m.reached = true;
      events.push({ type: 'reachedTarget' });
    }
    if (angle < c.standingAngle) {
      this.moving = null;
      this.lastStanding = t;
      if (m.deepest >= c.minimumRepAngle && t - m.start >= c.minimumRepDuration) {
        this.count += 1;
        events.push({ type: 'completed', rep: makeRep(this.count, m.start, m.deepestTime, t, m.deepest, m.deepest >= this.target, m.atDepth) });
      } else {
        events.push({ type: 'tooShallow', depth: m.deepest });
      }
    }
    return events;
  }
}

export function makeRep(number, startTime, bottomTime, endTime, depth, hitTarget, timeAtDepth = 0) {
  return {
    number, startTime, bottomTime, endTime, depth, hitTarget, timeAtDepth,
    descent: bottomTime - startTime,
    ascent: endTime - bottomTime,
    timeUnderTension: endTime - startTime,
  };
}

/**
 * One set: calibrate standing, turn gravity into thigh angle, find reps,
 * and keep frames for the replay.
 */
export class SetProcessor {
  constructor(targetAngle = 90) {
    this.target = targetAngle;
    this.calibrator = new StandingCalibrator();
    this.standing = null;
    this.filter = new LowPass(0.08);
    this.detector = new RepDetector(targetAngle);
    this.reps = [];
    this.frames = [];
    this.angle = 0;
    this.startTime = null;
  }
  get isMidRep() {
    return this.detector.isMidRep;
  }
  /** Feed a gravity vector (any units) at time t (seconds). Returns events, including {type: 'calibrated'}. */
  ingest(gravity, t) {
    if (!this.standing) {
      this.calibrator.add(gravity, t);
      const ref = this.calibrator.reference;
      if (!ref) return [];
      this.standing = ref;
      this.startTime = t;
      return [{ type: 'calibrated' }];
    }
    const angle = this.filter.update(vec.degrees(this.standing, gravity), t);
    this.angle = angle;
    const elapsed = t - this.startTime;
    const lastFrame = this.frames[this.frames.length - 1];
    if (!lastFrame || elapsed - lastFrame.t >= 1 / 30) this.frames.push({ t: elapsed, angle });
    const events = this.detector.update(angle, t);
    for (const e of events) if (e.type === 'completed') this.reps.push(e.rep);
    return events;
  }
  get summary() {
    return summarize(this.reps, this.target);
  }
}

// MARK: Summary

const mean = (xs) => (xs.length ? xs.reduce((a, b) => a + b, 0) / xs.length : null);

export function summarize(reps, targetAngle) {
  const count = reps.length;
  const averageDepth = mean(reps.map((r) => r.depth));
  let depthSpread = null;
  if (count >= 2) {
    depthSpread = Math.sqrt(reps.reduce((s, r) => s + (r.depth - averageDepth) ** 2, 0) / count);
  }
  const timeUnderTension = reps.reduce((s, r) => s + r.timeUnderTension, 0);
  return {
    reps, targetAngle, count,
    hitCount: reps.filter((r) => r.hitTarget).length,
    averageDepth,
    deepest: reps.reduce((best, r) => (!best || r.depth > best.depth ? r : best), null),
    averageDescent: mean(reps.map((r) => r.descent)),
    averageAscent: mean(reps.map((r) => r.ascent)),
    timeUnderTension,
    averageTimeUnderTension: count ? timeUnderTension / count : null,
    timeAtDepth: reps.reduce((s, r) => s + r.timeAtDepth, 0),
    depthSpread,
  };
}

/** What the coach says when you finish. */
export function spoken(summary, baseline = null) {
  const { count, hitCount, averageDepth } = summary;
  if (!count) return 'No reps that time.';
  const parts = [`${count} ${count === 1 ? 'rep' : 'reps'}.`];
  if (hitCount === count) parts.push(count === 1 ? 'It hit depth.' : 'Every one hit depth.');
  else parts.push(`${hitCount} hit depth.`);
  parts.push(`Average ${Math.round(averageDepth)} degrees.`);
  if (baseline) {
    const d = Math.round(averageDepth - baseline.depth);
    parts.push(Math.abs(d) < 2 ? 'Right on your baseline.' : `${Math.abs(d)} degrees ${d > 0 ? 'deeper' : 'shallower'} than your baseline.`);
  }
  return parts.join(' ');
}

// MARK: Baseline

export const REPS_TO_CAPTURE = 3;

/** Your best squat, from your deepest few reps, so one stumble doesn't drag it down. */
export function makeBaseline(reps, recordedAt = Date.now()) {
  const best = [...reps].sort((a, b) => b.depth - a.depth).slice(0, REPS_TO_CAPTURE);
  if (!best.length) return null;
  return {
    depth: mean(best.map((r) => r.depth)),
    descent: mean(best.map((r) => r.descent)),
    ascent: mean(best.map((r) => r.ascent)),
    timeUnderTension: mean(best.map((r) => r.timeUnderTension)),
    repCount: best.length,
    recordedAt,
  };
}

/** A goal you can hit: baseline depth rounded down to the nearest 5°, between 70° and 115°. */
export function suggestedGoal(baseline) {
  return Math.min(115, Math.max(70, Math.floor(baseline.depth / 5) * 5));
}

/** Plain-language differences from your baseline: [{label, text, better: true | false | null}]. */
export function compareToBaseline(summary, baseline) {
  const lines = [];
  if (summary.averageDepth !== null) {
    const d = summary.averageDepth - baseline.depth;
    lines.push(Math.abs(d) < 2
      ? { label: 'Depth', text: 'About the same', better: null }
      : { label: 'Depth', text: `${Math.round(Math.abs(d))}° ${d > 0 ? 'deeper' : 'shallower'}`, better: d > 0 });
  }
  const tempo = (label, value, base, more, less) => {
    if (value === null) return;
    const d = value - base;
    lines.push({ label, text: Math.abs(d) < 0.2 ? 'About the same' : `${Math.abs(d).toFixed(1)}s ${d > 0 ? more : less}`, better: null });
  };
  tempo('Under tension per rep', summary.averageTimeUnderTension, baseline.timeUnderTension, 'longer', 'shorter');
  tempo('Down', summary.averageDescent, baseline.descent, 'slower', 'faster');
  tempo('Up', summary.averageAscent, baseline.ascent, 'slower', 'faster');
  return lines;
}

// MARK: Demo

/** A pretend person squatting, producing the readings a phone in a front pocket would. */
export class DemoSquats {
  constructor(depths = [96, 92, 101, 74, 95, 88, 99, 93]) {
    this.depths = depths;
    this.leadIn = 2;
    this.descent = 1.3;
    this.hold = 0.25;
    this.ascent = 0.9;
    this.rest = 1;
  }
  get repDuration() {
    return this.descent + this.hold + this.ascent + this.rest;
  }
  get duration() {
    return this.leadIn + this.repDuration * this.depths.length;
  }
  thighAngle(t) {
    if (t <= this.leadIn || !this.depths.length) return 0;
    const local = t - this.leadIn;
    const i = Math.floor(local / this.repDuration);
    if (i >= this.depths.length) return 0;
    const depth = this.depths[i];
    const u = local - i * this.repDuration;
    const ease = (x) => (1 - Math.cos(Math.PI * Math.max(0, Math.min(1, x)))) / 2;
    if (u < this.descent) return depth * ease(u / this.descent);
    if (u < this.descent + this.hold) return depth;
    if (u < this.descent + this.hold + this.ascent) return depth * (1 - ease((u - this.descent - this.hold) / this.ascent));
    return 0;
  }
  gravity(t) {
    const a = (this.thighAngle(t) * Math.PI) / 180;
    return { x: 0, y: -Math.cos(a), z: -Math.sin(a) };
  }
}

// MARK: Stick figure

/**
 * Side-on stick figure facing right, y up, ankle at the origin, built from the
 * thigh angle and a simple model of how shins and torso move in a squat.
 */
export function squatPose(thighAngle) {
  const rad = (d) => (d * Math.PI) / 180;
  const p = { shin: 0.45, thigh: 0.45, torso: 0.55, neck: 0.07, head: 0.1, foot: 0.2, arm: 0.5 };
  const theta = Math.max(0, Math.min(140, thighAngle));
  const ankle = { x: 0, y: 0 };
  const toe = { x: p.foot, y: 0 };
  const shinLean = rad(Math.min(theta * 0.42, 40));
  const knee = { x: Math.sin(shinLean) * p.shin, y: Math.cos(shinLean) * p.shin };
  const t = rad(theta);
  const hip = { x: knee.x - Math.sin(t) * p.thigh, y: knee.y + Math.cos(t) * p.thigh };
  const lean = Math.asin(Math.max(0, Math.min(0.85, (p.foot * 0.4 - hip.x) / p.torso)));
  const shoulder = { x: hip.x + Math.sin(lean) * p.torso, y: hip.y + Math.cos(lean) * p.torso };
  const armAngle = rad(80 + Math.min(theta, 90) * 0.1);
  const hand = { x: shoulder.x + Math.sin(armAngle) * p.arm, y: shoulder.y - Math.cos(armAngle) * p.arm };
  const neck = p.neck + p.head;
  const head = { x: shoulder.x + Math.sin(lean) * neck, y: shoulder.y + Math.cos(lean) * neck };
  return { ankle, toe, knee, hip, shoulder, hand, head, headRadius: p.head };
}
