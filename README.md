# Squat

A just-for-fun iPhone app that measures your squats with the sensors you already carry: your **phone in your front pocket** and your **AirPods**.

- **Depth** – the phone tilts with your thigh, so it knows the angle of your thigh from vertical. 90° is thigh parallel to the floor.
- **Chime at depth** – when you hit your goal you hear a ding in your AirPods and feel a buzz in your pocket.
- **Rep counting** – the coach counts each rep out loud and says "Deeper" when one falls short.
- **Head tracking** – AirPods motion sensors (`CMHeadphoneMotionManager`) estimate how far your head drops and how much you look down.
- **Stick figure** – a side-on figure of you, live while you squat and as a replay afterwards, plus a per-rep depth chart and tempo (seconds down / up).

Nothing leaves the phone. No accounts, no network.

## How it works

| Sensor | Reading | What we get |
| --- | --- | --- |
| iPhone (front pocket) | gravity vector | thigh angle, compared against a "standing tall" reference, so it doesn't matter which way up the phone sits in the pocket |
| AirPods | attitude + user acceleration | head tilt, and head drop by double-integrating vertical acceleration with a zero-velocity correction at the top of each rep |

Reps come from a small state machine on the thigh angle with separate "left standing" (35°) and "back to standing" (25°) thresholds, so jitter can't double-count. The screen turns off in your pocket (proximity sensor), and the set ends by itself after 10 seconds standing still.

The stick figure is built from that one thigh angle with a simple model of how shins and torso move in a squat, so treat it as a fun picture, not biomechanics.

## Run it

1. Open `SquatTracker.xcodeproj` in Xcode 26.
2. Pick your iPhone as the run destination (sensors don't exist in the simulator) and press Run. Signing uses your personal team; change it under *Signing & Capabilities* if needed.
3. Put your AirPods in, tap **Start set**, slip the phone into a front pocket and stand still until you hear "Go".

No iPhone handy? Turn on **Demo mode** in settings to watch a pretend set in the simulator.

## Layout

- `SquatCore/` – Swift package with all the logic (calibration, rep detection, head-drop estimate, pose, summary) and its tests. No UIKit, no sensors.
- `SquatTracker/` – the SwiftUI app: sensors, voice coach, stick figure, summary.

```bash
cd SquatCore && swift test
```

## Not yet verified on a real device

This was built and tested in the simulator with synthetic data. On a phone, check:

- the head tilt direction (AirPods pitch sign) – if the figure looks up when you look down, flip it in `SquatSession.startListeningToAirPods`
- how stable the thigh angle is in a loose vs. tight pocket
- the head-drop numbers, which are the roughest estimate here
