import XCTest
@testable import SquatCore

final class BaselineTests: XCTestCase {
    private func rep(_ n: Int, depth: Double, down: Double = 1, up: Double = 1, drop: Double? = nil) -> Rep {
        var r = Rep(number: n, startTime: 0, bottomTime: down, endTime: down + up, depth: depth,
                    hitTarget: depth >= 90, timeAtDepth: 0)
        r.headDrop = drop
        return r
    }

    func testBaselineUsesTheDeepestThreeReps() {
        let reps = [rep(1, depth: 96), rep(2, depth: 60), rep(3, depth: 100, down: 2), rep(4, depth: 98, up: 2)]
        let b = SquatBaseline(reps: reps)!
        XCTAssertEqual(b.repCount, 3)
        XCTAssertEqual(b.depth, 98, accuracy: 0.001)
        XCTAssertEqual(b.descent, 4.0 / 3, accuracy: 0.001)
        XCTAssertEqual(b.ascent, 4.0 / 3, accuracy: 0.001)
        XCTAssertEqual(b.timeUnderTension, 8.0 / 3, accuracy: 0.001)
        XCTAssertNil(b.headDrop)
    }

    func testNoRepsNoBaseline() {
        XCTAssertNil(SquatBaseline(reps: []))
    }

    func testSuggestedGoalRoundsDownAndStaysInRange() {
        XCTAssertEqual(SquatBaseline(reps: [rep(1, depth: 97.9)])!.suggestedGoal, 95)
        XCTAssertEqual(SquatBaseline(reps: [rep(1, depth: 55)])!.suggestedGoal, 70)
        XCTAssertEqual(SquatBaseline(reps: [rep(1, depth: 130)])!.suggestedGoal, 115)
    }

    func testBaselineSurvivesSaving() throws {
        let b = SquatBaseline(reps: [rep(1, depth: 95, drop: 0.4)], recordedAt: Date(timeIntervalSince1970: 1_000))!
        let decoded = try JSONDecoder().decode(SquatBaseline.self, from: JSONEncoder().encode(b))
        XCTAssertEqual(decoded, b)
    }

    func testComparisonWording() {
        let baseline = SquatBaseline(depth: 95, descent: 1.2, ascent: 0.9, timeUnderTension: 2.1,
                                     headDrop: 0.40, repCount: 3, recordedAt: Date())
        let shallow = SetSummary(reps: [rep(1, depth: 88, down: 0.7, up: 0.95, drop: 0.35)], targetAngle: 90)
        XCTAssertEqual(shallow.compared(to: baseline), [
            BaselineLine(label: "Depth", text: "7° shallower", better: false),
            BaselineLine(label: "Under tension per rep", text: "0.5s shorter", better: nil),
            BaselineLine(label: "Down", text: "0.5s faster", better: nil),
            BaselineLine(label: "Up", text: "About the same", better: nil),
            BaselineLine(label: "Head drop", text: "5 cm less", better: false),
        ])
        XCTAssertEqual(shallow.spoken(comparedTo: baseline),
                       "1 rep. 0 hit depth. Average 88 degrees. 7 degrees shallower than your baseline.")

        let same = SetSummary(reps: [rep(1, depth: 96, down: 1.2, up: 0.9)], targetAngle: 90)
        XCTAssertEqual(same.compared(to: baseline).first, BaselineLine(label: "Depth", text: "About the same", better: nil))
        XCTAssertEqual(same.compared(to: baseline).count, 4, "no head drop line without AirPods")
        XCTAssertTrue(same.spoken(comparedTo: baseline).hasSuffix("Right on your baseline."))
        XCTAssertEqual(same.spoken(comparedTo: nil), same.spoken)
    }

    func testBaselineFromADemoSet() {
        var p = SetProcessor()
        let demo = DemoSquats(depths: [100, 80, 96, 98])
        for t in stride(from: 0.0, through: demo.duration + 1, by: 0.02) {
            p.ingestHead(pitchDegrees: demo.headTilt(at: t), verticalAccel: demo.headVerticalAccel(at: t), at: t)
            _ = p.ingestPhone(gravity: demo.phoneGravity(at: t), at: t)
        }
        p.finish()
        let b = SquatBaseline(reps: p.reps)!
        XCTAssertEqual(b.depth, 98, accuracy: 2)
        XCTAssertNotNil(b.headDrop)
        XCTAssertEqual(b.suggestedGoal, 95)
    }

    // MARK: Posture

    func testSavedReferenceSkipsCalibration() {
        var m = PostureMonitor(config: PostureConfig(slouchAngle: 15, alertAfter: 10), reference: 5)
        XCTAssertEqual(m.ingest(pitch: 30, at: 0), [.calibrated], "starts at once, even mid-slouch")
        var events: [PostureEvent] = []
        for t in stride(from: 0.1, to: 15, by: 0.1) { events += m.ingest(pitch: 30, at: t) }
        XCTAssertEqual(events, [.slouchStarted, .alert])
        XCTAssertEqual(m.reference, 5)
    }

    func testTypicalTiltNeedsAMinute() {
        var m = PostureMonitor(reference: 0)
        for t in stride(from: 0.0, to: 30, by: 0.1) { _ = m.ingest(pitch: 6, at: t) }
        XCTAssertNil(m.typicalTilt)
        for t in stride(from: 30.0, to: 90, by: 0.1) { _ = m.ingest(pitch: t < 70 ? 6 : 25, at: t) }
        XCTAssertEqual(m.typicalTilt ?? 0, 6, accuracy: 0.5, "a slouch near the end doesn't move the middle")
    }

    func testUsualTiltAveragesRecentSessions() {
        var b = PostureBaseline(reference: 3)
        b.record(sessionTilt: 4)
        XCTAssertNil(b.usualTilt, "one session isn't a habit")
        b.record(sessionTilt: 8)
        XCTAssertEqual(b.usualTilt, 6)
        for _ in 0..<20 { b.record(sessionTilt: 10) }
        XCTAssertEqual(b.sessionTilts.count, PostureBaseline.sessionsKept)
        XCTAssertEqual(b.usualTilt, 10)
    }
}
