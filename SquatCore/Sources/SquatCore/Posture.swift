import Foundation

public struct PostureConfig: Sendable, Equatable {
    /// Head tipped forward more than this, from your sitting-tall reference, is a slouch.
    public var slouchAngle: Double = 15
    /// How long a slouch lasts before the chime. Glancing down at your phone shouldn't count.
    public var alertAfter: TimeInterval = 60
    /// Back under the line (minus a little slack) for this long and the slouch is over.
    public var recoverAfter: TimeInterval = 2
    public var slack: Double = 4

    public init(slouchAngle: Double = 15, alertAfter: TimeInterval = 60) {
        self.slouchAngle = slouchAngle
        self.alertAfter = alertAfter
    }
}

public enum PostureEvent: Equatable, Sendable {
    case calibrated
    case slouchStarted
    /// Still slouching after `alertAfter`; repeats every `alertAfter` until you sit up.
    case alert
    /// Sat back up after an alert.
    case recovered
}

/// Watches how far your head tips forward, from the AirPods, against the
/// angle you calibrated while sitting up straight.
public struct PostureMonitor: Sendable {
    public var config: PostureConfig
    public private(set) var reference: Double?
    public private(set) var tilt: Double = 0
    public private(set) var isSlouching = false
    /// Seconds into the current slouch, or 0.
    public private(set) var slouchDuration: TimeInterval = 0
    public private(set) var uprightTime: TimeInterval = 0
    public private(set) var slouchTime: TimeInterval = 0
    public private(set) var alertCount = 0
    /// Tilt about once a second since calibrating, for a chart.
    public private(set) var timeline: [(time: TimeInterval, tilt: Double)] = []

    private var calibration: [(time: TimeInterval, pitch: Double)] = []
    private let calibrationWindow: TimeInterval = 2
    private var filter = LowPassFilter(timeConstant: 0.5)
    private var startTime: TimeInterval?
    private var lastTime: TimeInterval?
    private var slouchStart: TimeInterval?
    private var lastAlert: TimeInterval?
    private var uprightSince: TimeInterval?

    /// - Parameter reference: a sit-tall head pitch saved from an earlier
    ///   session. With one, watching starts straight away instead of calibrating.
    public init(config: PostureConfig = PostureConfig(), reference: Double? = nil) {
        self.config = config
        self.reference = reference
    }

    /// The middle of your forward tilt this session, a fair picture of how you
    /// usually sat. Nil until there's at least `PostureBaseline.minimumSession` of it.
    public var typicalTilt: Double? {
        guard totalTime >= PostureBaseline.minimumSession, !timeline.isEmpty else { return nil }
        let sorted = timeline.map(\.tilt).sorted()
        return sorted[sorted.count / 2]
    }

    public var totalTime: TimeInterval { uprightTime + slouchTime }
    public var uprightShare: Double? { totalTime > 0 ? uprightTime / totalTime : nil }

    /// - Parameters:
    ///   - pitch: head nod angle in degrees, larger is looking further down.
    ///   - time: seconds.
    public mutating func ingest(pitch: Double, at time: TimeInterval) -> [PostureEvent] {
        if let reference, startTime == nil {
            // Using a saved reference: the first reading starts the session.
            startTime = time
            lastTime = time
            tilt = filter.update(pitch - reference, at: time)
            return [.calibrated]
        }
        guard let reference else {
            calibration.append((time, pitch))
            calibration.removeAll { time - $0.time > calibrationWindow }
            guard let first = calibration.first, time - first.time >= calibrationWindow * 0.9 else { return [] }
            let pitches = calibration.map(\.pitch)
            guard let lo = pitches.min(), let hi = pitches.max(), hi - lo <= 6 else { return [] }
            self.reference = pitches.reduce(0, +) / Double(pitches.count)
            startTime = time
            lastTime = time
            return [.calibrated]
        }

        let tilt = filter.update(pitch - reference, at: time)
        self.tilt = tilt
        // A gap means the AirPods dropped out; don't count time we didn't see.
        let dt = lastTime.map { time - $0 } ?? 0
        let counted = dt > 0 && dt < 2 ? dt : 0
        lastTime = time
        if let start = startTime, timeline.last.map({ time - start - $0.time >= 1 }) ?? true {
            timeline.append((time - start, tilt))
        }

        var events: [PostureEvent] = []
        if !isSlouching {
            uprightTime += counted
            if tilt > config.slouchAngle {
                isSlouching = true
                slouchStart = time
                uprightSince = nil
                lastAlert = nil
                events.append(.slouchStarted)
            }
        } else {
            slouchTime += counted
            if tilt < config.slouchAngle - config.slack {
                if uprightSince == nil { uprightSince = time }
                if let since = uprightSince, time - since >= config.recoverAfter {
                    isSlouching = false
                    slouchStart = nil
                    uprightSince = nil
                    if lastAlert != nil { events.append(.recovered) }
                    lastAlert = nil
                }
            } else {
                uprightSince = nil
            }
            if isSlouching, let start = slouchStart,
               time - start >= config.alertAfter,
               lastAlert.map({ time - $0 >= config.alertAfter }) ?? true {
                lastAlert = time
                alertCount += 1
                events.append(.alert)
            }
        }
        slouchDuration = slouchStart.map { time - $0 } ?? 0
        return events
    }
}

/// A pretend person at a desk who drifts into a slouch now and then.
public struct DemoPosture: Sendable {
    /// (start, end, tilt) stretches of slouching, in seconds.
    public var slouches: [(start: TimeInterval, end: TimeInterval, tilt: Double)] = [
        (8, 22, 24), (30, 33, 20), (40, 56, 28),
    ]
    public var duration: TimeInterval = 64

    public init() {}

    public func pitch(at t: TimeInterval) -> Double {
        let base = 3 + 1.5 * sin(t * 0.9)
        for s in slouches where t >= s.start - 1.5 && t <= s.end + 1.5 {
            let ramp = min(1, max(0, min(t - (s.start - 1.5), s.end + 1.5 - t) / 1.5))
            return base + s.tilt * ramp
        }
        return base
    }
}
