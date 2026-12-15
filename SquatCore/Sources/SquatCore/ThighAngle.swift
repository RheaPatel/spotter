import Foundation

/// Measures how far the thigh has rotated away from standing, using the gravity
/// vector from a phone sitting in a front trouser pocket.
///
/// Standing tall, the thigh is vertical: 0°. At a parallel squat it is
/// horizontal: 90°. Because it compares gravity against a standing reference,
/// it does not care which way up the phone sits in the pocket.
public struct ThighAngle: Sendable {
    public let standingGravity: Vec3

    public init(standingGravity: Vec3) {
        self.standingGravity = standingGravity.normalized
    }

    public func degrees(gravity: Vec3) -> Double {
        standingGravity.degrees(to: gravity)
    }
}

/// Collects a window of gravity readings while the user stands still and
/// produces the standing reference once the window is steady.
public struct StandingCalibrator: Sendable {
    public let windowDuration: TimeInterval
    /// Largest angle any sample may stray from the window's mean and still count as still.
    public let maxWobbleDegrees: Double

    private var samples: [(time: TimeInterval, gravity: Vec3)] = []

    public init(windowDuration: TimeInterval = 1.5, maxWobbleDegrees: Double = 6) {
        self.windowDuration = windowDuration
        self.maxWobbleDegrees = maxWobbleDegrees
    }

    public mutating func add(gravity: Vec3, at time: TimeInterval) {
        samples.append((time, gravity))
        samples.removeAll { time - $0.time > windowDuration }
    }

    public mutating func reset() { samples.removeAll() }

    /// The standing reference, or nil until a full, steady window has been seen.
    public var reference: ThighAngle? {
        guard let first = samples.first, let last = samples.last,
              last.time - first.time >= windowDuration * 0.9 else { return nil }
        let mean = samples.reduce(Vec3.zero) { $0 + $1.gravity.normalized } * (1 / Double(samples.count))
        guard mean.length > 0 else { return nil }
        let wobble = samples.map { $0.gravity.degrees(to: mean) }.max() ?? 0
        guard wobble <= maxWobbleDegrees else { return nil }
        return ThighAngle(standingGravity: mean)
    }
}
