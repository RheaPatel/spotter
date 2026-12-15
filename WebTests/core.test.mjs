// Run with: node --test WebTests
import { test } from 'node:test';
import assert from 'node:assert/strict';
import {
  vec, StandingCalibrator, RepDetector, SetProcessor, GravityFilter, DemoSquats,
  summarize, spoken, makeRep, makeBaseline, suggestedGoal, compareToBaseline, squatPose,
} from '../docs/core.js';

const near = (a, b, tol, msg) => assert.ok(Math.abs(a - b) <= tol, `${msg ?? ''} expected ${b} ± ${tol}, got ${a}`);

test('angle between vectors', () => {
  near(vec.degrees({ x: 0, y: -1, z: 0 }, { x: 0, y: 0, z: -1 }), 90, 1e-9);
  near(vec.degrees({ x: 1, y: 0, z: 0 }, { x: 2, y: 0, z: 0 }), 0, 1e-9);
});

test('calibration needs a full steady window', () => {
  const c = new StandingCalibrator();
  for (let t = 0; t < 1; t += 0.02) c.add({ x: 0, y: -9.8, z: 0 }, t);
  assert.equal(c.reference, null);
  for (let t = 1; t < 1.6; t += 0.02) c.add({ x: 0, y: -9.8, z: 0 }, t);
  assert.ok(c.reference);

  const moving = new StandingCalibrator();
  for (let t = 0; t < 2; t += 0.02) moving.add({ x: Math.sin(t * 6), y: -1, z: 0 }, t);
  assert.equal(moving.reference, null);
});

function runAngles(angles, dt = 0.02, target = 90) {
  const d = new RepDetector(target);
  return angles.flatMap((a, i) => d.update(a, i * dt));
}
const ramp = (from, to, steps) => Array.from({ length: steps }, (_, i) => from + ((to - from) * i) / (steps - 1));

test('counts one deep rep with tempo and time at depth', () => {
  const angles = [...Array(10).fill(0), ...ramp(0, 100, 50), ...Array(10).fill(100), ...ramp(100, 0, 40), ...Array(10).fill(0)];
  const events = runAngles(angles);
  const done = events.filter((e) => e.type === 'completed');
  assert.equal(done.length, 1);
  const rep = done[0].rep;
  near(rep.depth, 100, 0.01);
  assert.equal(rep.hitTarget, true);
  assert.ok(rep.timeAtDepth > 0.2 && rep.timeAtDepth < 0.6, `time at depth ${rep.timeAtDepth}`);
  near(rep.timeUnderTension, rep.descent + rep.ascent, 1e-9);
  assert.equal(events.filter((e) => e.type === 'reachedTarget').length, 1);
});

test('shallow dip is not a rep, jitter counts once', () => {
  assert.deepEqual(runAngles([0, 20, 40, 45, 40, 20, 0].flatMap((a) => Array(10).fill(a))).map((e) => e.type), ['descending', 'tooShallow']);
  const jitter = [...ramp(0, 95, 40), 89, 95, 89, 95, ...ramp(95, 20, 40), 30, 24, 30, 24, 0, 0];
  assert.equal(runAngles(jitter).filter((e) => e.type === 'completed').length, 1);
});

function play(demo, target = 90, noisy = false) {
  const p = new SetProcessor(target);
  const gravity = new GravityFilter();
  const events = [];
  let seed = 1;
  const rand = () => ((seed = (seed * 16807) % 2147483647) / 2147483647 - 0.5);
  for (let t = 0; t <= demo.duration + 1; t += 1 / 60) {
    let g = demo.gravity(t);
    if (noisy) {
      // What the browser gives: gravity in m/s² plus jiggle from moving.
      g = gravity.update({ x: g.x * 9.81 + rand() * 1.5, y: g.y * 9.81 + rand() * 1.5, z: g.z * 9.81 + rand() * 1.5 }, t);
    }
    events.push(...p.ingest(g, t));
  }
  return { p, events };
}

test('full demo set', () => {
  const demo = new DemoSquats([96, 92, 101, 74, 95]);
  const { p, events } = play(demo);
  assert.equal(events[0].type, 'calibrated');
  assert.equal(p.reps.length, 5);
  p.reps.forEach((r, i) => near(r.depth, demo.depths[i], 3));
  assert.deepEqual(p.reps.map((r) => r.hitTarget), [true, true, true, false, true]);
  assert.equal(spoken(p.summary), '5 reps. 4 hit depth. Average 92 degrees.');
  assert.ok(p.frames.length > 100);
});

test('noisy browser readings still count every rep', () => {
  const demo = new DemoSquats([96, 92, 101, 74, 95]);
  const { p } = play(demo, 90, true);
  assert.equal(p.reps.length, 5);
  p.reps.forEach((r, i) => near(r.depth, demo.depths[i], 5, `rep ${i + 1}`));
});

test('baseline from the deepest three reps and its goal', () => {
  const reps = [makeRep(1, 0, 1, 2, 96), makeRep(2, 0, 1, 2, 60), makeRep(3, 0, 2, 3, 100), makeRep(4, 0, 1, 3, 98)];
  const b = makeBaseline(reps);
  assert.equal(b.repCount, 3);
  near(b.depth, 98, 1e-9);
  near(b.timeUnderTension, 8 / 3, 1e-9);
  assert.equal(suggestedGoal(b), 95);
  assert.equal(suggestedGoal({ depth: 55 }), 70);
  assert.equal(suggestedGoal({ depth: 130 }), 115);
  assert.equal(makeBaseline([]), null);
});

test('comparison and spoken wording', () => {
  const baseline = { depth: 95, descent: 1.2, ascent: 0.9, timeUnderTension: 2.1 };
  const shallow = summarize([makeRep(1, 0, 0.7, 1.65, 88, false)], 90);
  assert.deepEqual(compareToBaseline(shallow, baseline), [
    { label: 'Depth', text: '7° shallower', better: false },
    { label: 'Under tension per rep', text: '0.5s shorter', better: null },
    { label: 'Down', text: '0.5s faster', better: null },
    { label: 'Up', text: 'About the same', better: null },
  ]);
  assert.equal(spoken(shallow, baseline), '1 rep. 0 hit depth. Average 88 degrees. 7 degrees shallower than your baseline.');
  assert.equal(spoken(summarize([], 90)), 'No reps that time.');
});

test('pose: standing is stacked, parallel puts hip at knee height', () => {
  const stand = squatPose(0);
  near(stand.hip.x, 0, 1e-9);
  near(stand.hip.y, 0.9, 1e-9);
  const parallel = squatPose(90);
  near(parallel.hip.y, parallel.knee.y, 1e-9);
});
