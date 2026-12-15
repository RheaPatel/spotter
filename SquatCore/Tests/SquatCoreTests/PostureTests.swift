import XCTest
@testable import SquatCore

final class PostureTests: XCTestCase {
    /// Feeds `pitch(t)` at 10 Hz from `from` to `to`.
    private func feed(_ m: inout PostureMonitor, from: Double, to: Double, _ pitch: (Double) -> Double) -> [PostureEvent] {
        var events: [PostureEvent] = []
        for t in stride(from: from, to: to, by: 0.1) { events += m.ingest(pitch: pitch(t), at: t) }
        return events
    }

    private func calibrated(slouch: Double = 15, after: Double = 10) -> PostureMonitor {
        var m = PostureMonitor(config: PostureConfig(slouchAngle: slouch, alertAfter: after))
        XCTAssertEqual(feed(&m, from: 0, to: 2.5) { _ in 5 }, [.calibrated])
        return m
    }

    func testCalibratesOnlyWhenStill() {
        var m = PostureMonitor()
        XCTAssertEqual(feed(&m, from: 0, to: 3) { t in t * 10 }, [], "nodding the whole time")
        XCTAssertNil(m.reference)
        XCTAssertEqual(feed(&m, from: 3, to: 6) { _ in -4 }, [.calibrated])
        XCTAssertEqual(m.reference ?? 0, -4, accuracy: 1e-9)
    }

    func testGlanceDownIsNotAnAlert() {
        var m = calibrated()
        let events = feed(&m, from: 2.5, to: 30) { t in t > 5 && t < 9 ? 35 : 5 }
        XCTAssertEqual(events, [.slouchStarted])
        XCTAssertFalse(m.isSlouching)
        XCTAssertEqual(m.alertCount, 0)
    }

    func testLongSlouchAlertsRepeatsAndRecovers() {
        var m = calibrated(after: 10)
        // Slouched from 5 s to 30 s: alerts at ~15 s and ~25 s.
        let events = feed(&m, from: 2.5, to: 40) { t in t > 5 && t < 30 ? 30 : 5 }
        XCTAssertEqual(events, [.slouchStarted, .alert, .alert, .recovered])
        XCTAssertEqual(m.alertCount, 2)
        XCTAssertEqual(m.slouchTime, 27, accuracy: 1.5)
        XCTAssertEqual(m.uprightTime, 10.5, accuracy: 1.5)
        XCTAssertEqual(m.uprightShare ?? 0, 10.5 / 37.5, accuracy: 0.05)
    }

    func testHoveringNearTheLineStaysOneSlouch() {
        var m = calibrated(after: 100)
        let events = feed(&m, from: 2.5, to: 30) { t in
            // 13–23° forward: keeps crossing the 15° line but never gets under 11° (line minus slack).
            t > 5 ? 5 + 18 + 5 * sin(t * 1.5) : 5
        }
        XCTAssertEqual(events, [.slouchStarted])
        XCTAssertTrue(m.isSlouching)
    }

    func testDropoutDoesNotCountTime() {
        var m = calibrated()
        _ = feed(&m, from: 2.5, to: 5) { _ in 5 }
        let before = m.totalTime
        _ = m.ingest(pitch: 5, at: 60) // AirPods were out for 55 s
        XCTAssertEqual(m.totalTime, before, accuracy: 1e-9)
    }

    func testDemoAlertsWithShortDelay() {
        var m = PostureMonitor(config: PostureConfig(slouchAngle: 15, alertAfter: 6))
        let demo = DemoPosture()
        var events: [PostureEvent] = []
        for t in stride(from: 0, to: demo.duration, by: 0.05) { events += m.ingest(pitch: demo.pitch(at: t), at: t) }
        XCTAssertEqual(events.first, .calibrated)
        XCTAssertEqual(events.filter { $0 == .slouchStarted }.count, 3)
        XCTAssertGreaterThanOrEqual(m.alertCount, 3, "two long slouches, the short one is a glance")
        XCTAssertEqual(events.filter { $0 == .recovered }.count, 2)
        XCTAssertFalse(m.timeline.isEmpty)
    }
}
