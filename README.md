# Spotter

A just-for-fun fitness coach that uses the sensors you already carry: your phone and your AirPods.

[![Try it on your phone](https://img.shields.io/badge/Try_it-on_your_phone-b8ff52?style=for-the-badge&labelColor=0d0f14)](https://rheapatel.github.io/spotter/)

Open that link on your phone, tap **Set your baseline**, allow motion access, and slip the phone into your front pocket. Nothing to install. On a computer it plays a demo.

The web version does squats from your phone's motion sensor. The iPhone app below adds AirPods head tracking and the posture coach, because websites can't read AirPods motion.

## Squats

Put your phone in your front pocket and your AirPods in.

- **Baseline.** The first time, you do 3 of your best squats. Spotter saves your depth, tempo, time under tension and head drop, sets your depth goal from them, and shows how every later set compares ("6° shallower", "0.4s longer per rep"). Redo or clear it in settings.
- **Depth.** The phone tilts with your thigh, so it knows your thigh's angle from vertical. 90° is thigh parallel to the floor.
- **A chime at depth.** When you hit your goal you hear a ding in your AirPods and feel a buzz in your pocket.
- **Rep counting.** A voice counts each rep and says "Deeper" when one falls short.
- **Time under tension.** How long each rep took from starting down to standing back up, and how long you held at or below your depth goal.
- **Head tracking.** The AirPods' motion sensors estimate how far your head drops and how much you look down.
- **Stick figure.** A side-on figure of you, live while you squat and as a replay afterwards, plus a depth chart per rep.

## Posture

Sit up straight with your AirPods in and tap start. Spotter remembers that head angle, so next time it starts watching straight away. If you stay hunched forward past your limit (15° by default) for more than a minute, you hear a soft chime. Glancing down at your phone doesn't count. It keeps track of how much of the time you sat upright, and after a couple of sessions it learns how far forward you usually sit and tells you when today is different.

Nothing leaves the phone. No accounts, no network.

## How it works

| Sensor | Reading | What Spotter gets |
| --- | --- | --- |
| iPhone in a front pocket | gravity vector | thigh angle, compared against a "standing tall" reference, so it doesn't matter which way up the phone sits in the pocket |
| AirPods | attitude and user acceleration (`CMHeadphoneMotionManager`) | head tilt for posture and squats, and head drop by double-integrating vertical acceleration with a zero-velocity correction at the top of each rep |

Reps come from a small state machine on the thigh angle with separate "left standing" (35°) and "back to standing" (25°) thresholds, so jitter can't double-count. In a squat set the screen turns off in your pocket (proximity sensor), and the set ends by itself after 10 seconds standing still. Posture uses the same kind of hysteresis so hovering near the line doesn't flicker between upright and slouching.

The stick figure is built from that one thigh angle with a simple model of how shins and torso move in a squat, so treat it as a fun picture, not biomechanics.

## Run it

1. Open `SquatTracker.xcodeproj` in Xcode 26.
2. Pick your iPhone as the run destination (sensors don't exist in the simulator) and press Run. Signing uses your personal team; change it under *Signing & Capabilities* if needed.
3. Squats: put your AirPods in, tap **Start set**, slip the phone into a front pocket and stand still until you hear "Go".
4. Posture: open the Posture tab, sit up straight, tap **Start watching**, and lock your phone.

No iPhone handy? Each tab has a **Demo mode** in its settings that plays a pretend session in the simulator.

## Layout

- `docs/` is the web version, served by GitHub Pages: plain HTML, CSS and JavaScript, no build step. `docs/core.js` is the squat logic ported from `SquatCore`.

- `SquatCore/` is a Swift package with all the logic (calibration, rep detection, time under tension, baselines, head-drop estimate, posture monitor, pose) and its tests. No UIKit, no sensors.
- `SquatTracker/` is the SwiftUI app: sensors, voice coach, chimes, stick figures, summaries.

```bash
cd SquatCore && swift test
node --test WebTests/*.test.mjs
```

## Not yet tried on a real device

This was built and tested in the simulator with synthetic data. On a phone, check:

- the head tilt direction (AirPods pitch sign). If the figure looks up when you look down, flip it in `AirPodsMotion.start`
- how stable the thigh angle is in a loose vs. tight pocket
- whether posture keeps listening with the phone locked (it keeps an audio session running for this)
- the head-drop numbers, which are the roughest estimate here
- whether a saved sit-tall angle still fits the next day, since AirPods can sit a little differently in your ears each time. If not, tap **Sit tall again** in posture settings
