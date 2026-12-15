import XCTest
@testable import SquatCore

final class GeometryTests: XCTestCase {
    func testAngleBetweenVectors() {
        XCTAssertEqual(Vec3(0, -1, 0).degrees(to: Vec3(0, -1, 0)), 0, accuracy: 1e-9)
        XCTAssertEqual(Vec3(0, -1, 0).degrees(to: Vec3(0, 0, -1)), 90, accuracy: 1e-9)
        XCTAssertEqual(Vec3(0, -2, 0).degrees(to: Vec3(0, 0.5, 0)), 180, accuracy: 1e-9)
    }

    func testThighAngleIgnoresPocketOrientation() {
        // Phone upside down and on its side in the pocket: same thigh angle.
        for standing in [Vec3(0, -1, 0), Vec3(0, 1, 0), Vec3(1, 0, 0)] {
            let thigh = ThighAngle(standingGravity: standing)
            XCTAssertEqual(thigh.degrees(gravity: standing), 0, accuracy: 1e-9)
        }
        let thigh = ThighAngle(standingGravity: Vec3(0, -1, 0))
        XCTAssertEqual(thigh.degrees(gravity: Vec3(0, -0.5, -0.866)), 60, accuracy: 0.1)
    }

    func testLowPassSmoothsSteps() {
        var f = LowPassFilter(timeConstant: 0.1)
        XCTAssertEqual(f.update(0, at: 0), 0)
        let after = f.update(10, at: 0.1)
        XCTAssertEqual(after, 10 * (1 - exp(-1)), accuracy: 1e-9)
    }
}

final class CalibrationTests: XCTestCase {
    func testNeedsAFullSteadyWindow() {
        var c = StandingCalibrator(windowDuration: 1.0)
        for i in 0..<25 { c.add(gravity: Vec3(0, -1, 0), at: Double(i) * 0.02) }
        XCTAssertNil(c.reference, "only half a second so far")
        for i in 25..<60 { c.add(gravity: Vec3(0, -1, 0), at: Double(i) * 0.02) }
        XCTAssertNotNil(c.reference)
    }

    func testRejectsMovement() {
        var c = StandingCalibrator(windowDuration: 1.0)
        for i in 0..<60 {
            let a = Double(i % 10) * 3 * .pi / 180 // swinging 0–27°
            c.add(gravity: Vec3(0, -cos(a), -sin(a)), at: Double(i) * 0.02)
        }
        XCTAssertNil(c.reference)
    }
}

final class RepDetectorTests: XCTestCase {
    private func run(_ angles: [Double], dt: Double = 0.02, target: Double = 90) -> [RepEvent] {
        var d = RepDetector(config: RepConfig(targetAngle: target))
        var events: [RepEvent] = []
        for (i, a) in angles.enumerated() { events += d.update(angle: a, at: Double(i) * dt) }
        return events
    }

    private func ramp(_ from: Double, _ to: Double, steps: Int) -> [Double] {
        (0..<steps).map { from + (to - from) * Double($0) / Double(steps - 1) }
    }

    func testCountsOneDeepRep() {
        let angles = Array(repeating: 0.0, count: 20) + ramp(0, 100, steps: 60) + ramp(100, 0, steps: 50) + Array(repeating: 0.0, count: 20)
        let events = run(angles)
        XCTAssertEqual(events.first, .descending)
        XCTAssertTrue(events.contains(.reachedTarget))
        guard case let .completed(rep)? = events.last else { return XCTFail("no rep: \(events)") }
        XCTAssertEqual(rep.number, 1)
        XCTAssertEqual(rep.depth, 100, accuracy: 0.01)
        XCTAssertTrue(rep.hitTarget)
        // Timed from leaving the standing zone (25°) to the bottom, and back.
        XCTAssertEqual(rep.descentDuration, 0.9, accuracy: 0.05)
        XCTAssertEqual(rep.ascentDuration, 0.76, accuracy: 0.05)
        XCTAssertEqual(rep.timeUnderTension, 1.66, accuracy: 0.05)
        // Above 90° from 1.08 s to 1.2 s on the way down and back to 1.25 s on the way up.
        XCTAssertEqual(rep.timeAtDepth, 0.2, accuracy: 0.05)
    }

    func testShallowDipIsNotARep() {
        let angles = Array(repeating: 0.0, count: 10) + ramp(0, 42, steps: 40) + ramp(42, 0, steps: 40) + [0, 0]
        let events = run(angles)
        XCTAssertEqual(events, [.descending, .tooShallow(depth: 42)])
    }

    func testRepShortOfTargetCountsButMisses() {
        let angles = [0, 0] + ramp(0, 70, steps: 50) + ramp(70, 0, steps: 50) + [0]
        guard case let .completed(rep)? = run(angles).last else { return XCTFail() }
        XCTAssertFalse(rep.hitTarget)
        XCTAssertEqual(rep.timeAtDepth, 0)
    }

    func testPauseAtTheBottomCountsAsTimeAtDepth() {
        let angles = [0, 0] + ramp(0, 100, steps: 50) + Array(repeating: 100, count: 100) + ramp(100, 0, steps: 50) + [0]
        guard case let .completed(rep)? = run(angles).last else { return XCTFail() }
        XCTAssertEqual(rep.timeAtDepth, 2.0 + 0.2, accuracy: 0.06, "2 s paused plus the last stretch down and first stretch up")
        XCTAssertEqual(SetSummary(reps: [rep], targetAngle: 90).timeAtDepth, rep.timeAtDepth)
    }

    func testJitterAtTheBottomAndTopCountsOnce() {
        var angles = Array(repeating: 0.0, count: 10) + ramp(0, 95, steps: 50)
        for i in 0..<30 { angles.append(95 + (i % 2 == 0 ? 4 : -4)) }
        angles += ramp(95, 28, steps: 40)
        for i in 0..<30 { angles.append(i % 2 == 0 ? 33 : 27) } // hovering between thresholds
        angles += ramp(28, 0, steps: 10) + Array(repeating: 0, count: 10)
        let completed = run(angles).filter { if case .completed = $0 { return true } else { return false } }
        XCTAssertEqual(completed.count, 1)
    }

    func testQuickWobbleIsIgnored() {
        let angles = [0.0] + ramp(0, 60, steps: 10) + ramp(60, 0, steps: 10) + [0]
        let events = run(angles)
        XCTAssertFalse(events.contains { if case .completed = $0 { return true } else { return false } })
    }
}

final class HeadDropTests: XCTestCase {
    /// Head goes down 0.4 m and back up in a smooth 2.5 s rep.
    private func squatHead(bias: Double = 0) -> [(time: TimeInterval, accel: Double)] {
        let T = 2.5, depth = 0.4
        return stride(from: 0.0, through: T, by: 0.01).map { t in
            // h(t) = -depth * (1 - cos(2πt/T)) / 2  →  h'' = -depth * (2π/T)² cos(2πt/T) / 2
            let w = 2 * Double.pi / T
            return (t, -depth * w * w * cos(w * t) / 2 + bias)
        }
    }

    func testRecoversHeadDrop() {
        let drop = HeadDrop.estimate(samples: squatHead())
        XCTAssertEqual(drop ?? 0, 0.4, accuracy: 0.02)
    }

    func testCancelsConstantSensorBias() {
        let drop = HeadDrop.estimate(samples: squatHead(bias: 0.3))
        XCTAssertEqual(drop ?? 0, 0.4, accuracy: 0.03)
    }

    func testTooFewSamples() {
        XCTAssertNil(HeadDrop.estimate(samples: [(0, 0), (0.1, 1)]))
    }
}

final class PoseTests: XCTestCase {
    func testStandingIsStackedAndParallelPutsHipAtKneeHeight() {
        let standing = SquatPose.make(thighAngle: 0)
        XCTAssertEqual(standing.hip.x, standing.knee.x, accuracy: 1e-9)
        XCTAssertGreaterThan(standing.hip.y, standing.knee.y)

        let parallel = SquatPose.make(thighAngle: 90)
        XCTAssertEqual(parallel.hip.y, parallel.knee.y, accuracy: 1e-9)
        XCTAssertLessThan(parallel.hip.x, parallel.knee.x)
        XCTAssertLessThan(parallel.headCenter.y, standing.headCenter.y)
    }

    func testFrameInterpolation() {
        let frames = [Frame(time: 0, thighAngle: 0, headTilt: 0), Frame(time: 1, thighAngle: 90, headTilt: 10)]
        XCTAssertEqual(Frame.interpolate(frames, at: 0.5)?.thighAngle, 45)
        XCTAssertEqual(Frame.interpolate(frames, at: 5)?.thighAngle, 90)
        XCTAssertNil(Frame.interpolate([], at: 0))
    }
}

final class SetProcessorTests: XCTestCase {
    private func play(_ demo: DemoSquats, airpods: Bool = true, target: Double = 90) -> (SetProcessor, [SetEvent]) {
        var p = SetProcessor(targetAngle: target)
        var events: [SetEvent] = []
        for t in stride(from: 0.0, through: demo.duration + 1, by: 0.02) {
            if airpods {
                p.ingestHead(pitchDegrees: demo.headTilt(at: t), verticalAccel: demo.headVerticalAccel(at: t), at: t)
            }
            events += p.ingestPhone(gravity: demo.phoneGravity(at: t), at: t)
        }
        return (p, events)
    }

    func testFullSetFromDemo() {
        let demo = DemoSquats(depths: [96, 92, 101, 74, 95])
        let (p, events) = play(demo)
        XCTAssertEqual(events.first, .calibrated)
        XCTAssertEqual(p.reps.count, 5)
        for (rep, expected) in zip(p.reps, demo.depths) {
            XCTAssertEqual(rep.depth, expected, accuracy: 3)
        }
        XCTAssertEqual(p.reps.map(\.hitTarget), [true, true, true, false, true])
        XCTAssertEqual(events.filter { $0 == .reachedTarget }.count, 4)
        XCTAssertFalse(p.frames.isEmpty)

        let expectedDrop = demo.headHeight(at: 0) - SquatPose.make(thighAngle: 96).headCenter.y
        let drop = p.reps[0].headDrop ?? 0
        XCTAssertEqual(drop, expectedDrop, accuracy: 0.06)
        XCTAssertEqual(p.reps[0].headTilt ?? 0, 96 * 0.15, accuracy: 1.5)

        XCTAssertEqual(p.summary.spoken, "5 reps. 4 hit depth. Average 92 degrees.")
    }

    func testWorksWithoutAirPods() {
        let (p, _) = play(DemoSquats(depths: [95, 95]), airpods: false)
        XCTAssertEqual(p.reps.count, 2)
        XCTAssertNil(p.reps[0].headDrop)
        XCTAssertFalse(p.hasHeadData)
    }

    func testSummaryWording() {
        XCTAssertEqual(SetSummary(reps: [], targetAngle: 90).spoken, "No reps that time.")
        let rep = Rep(number: 1, startTime: 0, bottomTime: 1, endTime: 2, depth: 93.4, hitTarget: true, timeAtDepth: 0.3)
        XCTAssertEqual(SetSummary(reps: [rep], targetAngle: 90).spoken, "1 rep. It hit depth. Average 93 degrees.")
    }
}
