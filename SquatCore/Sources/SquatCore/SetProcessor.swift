import Foundation

public enum SetEvent: Equatable, Sendable {
    case calibrated
    case descending
    case reachedTarget
    case completed(Rep)
    case tooShallow(depth: Double)
}

/// The whole squat pipeline for one set: calibrate standing, turn phone gravity
/// into thigh angle, find reps, and fold in what the AirPods saw.
///
/// The app feeds it raw sensor readings; everything here is deterministic so it
/// can be tested with `DemoSquats`.
public struct SetProcessor: Sendable {
    public private(set) var calibration: ThighAngle?
    public private(set) var reps: [Rep] = []
    public private(set) var frames: [Frame] = []
    public private(set) var currentAngle: Double = 0
    public private(set) var currentHeadTilt: Double = 0
    public private(set) var hasHeadData = false
    public var isMidRep: Bool { detector.isMidRep }
    public var targetAngle: Double {
        get { detector.config.targetAngle }
        set { detector.config.targetAngle = newValue }
    }

    private var calibrator = StandingCalibrator()
    private var filter = LowPassFilter(timeConstant: 0.08)
    private var detector: RepDetector
    private var startTime: TimeInterval?
    private var headPitchReference: Double?
    private var latestHeadPitch: Double?
    private var headSamples: [(time: TimeInterval, accel: Double, tilt: Double)] = []
    private var pendingHeadReps: [Int] = []
    private let headPadding: TimeInterval = 0.5
    private let frameInterval: TimeInterval = 1.0 / 30

    public init(targetAngle: Double = 90) {
        detector = RepDetector(config: RepConfig(targetAngle: targetAngle))
    }

    public var summary: SetSummary { SetSummary(reps: reps, targetAngle: targetAngle) }

    /// - Parameters:
    ///   - gravity: the phone's gravity vector (any units).
    ///   - time: seconds, on the same clock as the AirPods readings.
    public mutating func ingestPhone(gravity: Vec3, at time: TimeInterval) -> [SetEvent] {
        guard let calibration else {
            calibrator.add(gravity: gravity, at: time)
            guard let reference = calibrator.reference else { return [] }
            self.calibration = reference
            startTime = time
            headPitchReference = latestHeadPitch
            return [.calibrated]
        }

        let angle = filter.update(calibration.degrees(gravity: gravity), at: time)
        currentAngle = angle
        let elapsed = time - (startTime ?? time)
        if frames.last.map({ elapsed - $0.time >= frameInterval }) ?? true {
            frames.append(Frame(time: elapsed, thighAngle: angle, headTilt: currentHeadTilt))
        }

        let events: [SetEvent] = detector.update(angle: angle, at: time).map { event in
            switch event {
            case .descending: return .descending
            case .reachedTarget: return .reachedTarget
            case let .tooShallow(depth): return .tooShallow(depth: depth)
            case let .completed(rep):
                reps.append(rep)
                pendingHeadReps.append(reps.count - 1)
                return .completed(rep)
            }
        }
        attachHeadData(now: time)
        return events
    }

    /// Call when the set ends so the last rep gets its AirPods numbers.
    public mutating func finish() {
        attachHeadData(now: .infinity)
    }

    /// The head is only reliably still a moment before and after a rep, so the
    /// AirPods numbers are worked out a little after the rep is counted.
    private mutating func attachHeadData(now: TimeInterval) {
        while let index = pendingHeadReps.first, now >= reps[index].endTime + headPadding {
            pendingHeadReps.removeFirst()
            let rep = reps[index]
            let window = headSamples.filter {
                $0.time >= rep.startTime - headPadding && $0.time <= rep.endTime + headPadding
            }
            if window.count >= 3 {
                reps[index].headDrop = HeadDrop.estimate(samples: window.map { ($0.time, $0.accel) })
                reps[index].headTilt = window.map(\.tilt).max()
            }
            let keepFrom = pendingHeadReps.first.map { reps[$0].startTime } ?? rep.endTime
            headSamples.removeAll { $0.time < keepFrom - headPadding - 1 }
        }
    }

    /// - Parameters:
    ///   - pitchDegrees: head nod angle; larger means looking further down.
    ///   - verticalAccel: head acceleration along gravity, m/s².
    public mutating func ingestHead(pitchDegrees: Double, verticalAccel: Double, at time: TimeInterval) {
        latestHeadPitch = pitchDegrees
        guard calibration != nil else { return }
        if headPitchReference == nil { headPitchReference = pitchDegrees }
        let tilt = pitchDegrees - (headPitchReference ?? pitchDegrees)
        currentHeadTilt = tilt
        hasHeadData = true
        headSamples.append((time, verticalAccel, tilt))
        if headSamples.count > 3000 { headSamples.removeFirst(headSamples.count - 3000) }
        attachHeadData(now: time)
    }
}
