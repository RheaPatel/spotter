import Foundation

public struct SetSummary: Equatable, Sendable {
    public let reps: [Rep]
    public let targetAngle: Double

    public init(reps: [Rep], targetAngle: Double) {
        self.reps = reps
        self.targetAngle = targetAngle
    }

    public var count: Int { reps.count }
    public var hitCount: Int { reps.filter(\.hitTarget).count }
    public var averageDepth: Double? { average(reps.map(\.depth)) }
    public var deepest: Rep? { reps.max { $0.depth < $1.depth } }
    public var averageDescent: TimeInterval? { average(reps.map(\.descentDuration)) }
    public var averageAscent: TimeInterval? { average(reps.map(\.ascentDuration)) }
    public var averageHeadDrop: Double? { average(reps.compactMap(\.headDrop)) }
    public var averageHeadTilt: Double? { average(reps.compactMap(\.headTilt)) }
    /// Total seconds under load across the set, from each rep's start down to back up.
    public var timeUnderTension: TimeInterval { reps.map(\.timeUnderTension).reduce(0, +) }
    /// Total seconds spent at or below the depth goal.
    public var timeAtDepth: TimeInterval { reps.map(\.timeAtDepth).reduce(0, +) }

    /// How much depth varied rep to rep (standard deviation, degrees). Lower is steadier.
    public var depthSpread: Double? {
        guard reps.count >= 2, let mean = averageDepth else { return nil }
        let variance = reps.map { ($0.depth - mean) * ($0.depth - mean) }.reduce(0, +) / Double(reps.count)
        return variance.squareRoot()
    }

    /// What the coach says in your ears when you finish.
    public var spoken: String {
        guard count > 0, let avg = averageDepth else { return "No reps that time." }
        var parts = ["\(count) \(count == 1 ? "rep" : "reps")."]
        if hitCount == count {
            parts.append(count == 1 ? "It hit depth." : "Every one hit depth.")
        } else {
            parts.append("\(hitCount) hit depth.")
        }
        parts.append("Average \(Int(avg.rounded())) degrees.")
        return parts.joined(separator: " ")
    }

    private func average(_ xs: [Double]) -> Double? {
        xs.isEmpty ? nil : xs.reduce(0, +) / Double(xs.count)
    }
}

/// A recorded moment of a set, for drawing and replaying.
public struct Frame: Equatable, Sendable {
    public let time: TimeInterval
    public let thighAngle: Double
    public let headTilt: Double

    public init(time: TimeInterval, thighAngle: Double, headTilt: Double) {
        self.time = time
        self.thighAngle = thighAngle
        self.headTilt = headTilt
    }

    /// The frame at `time`, interpolated between recorded frames sorted by time.
    public static func interpolate(_ frames: [Frame], at time: TimeInterval) -> Frame? {
        guard let first = frames.first, let last = frames.last else { return nil }
        if time <= first.time { return first }
        if time >= last.time { return last }
        var lo = 0, hi = frames.count - 1
        while hi - lo > 1 {
            let mid = (lo + hi) / 2
            if frames[mid].time <= time { lo = mid } else { hi = mid }
        }
        let a = frames[lo], b = frames[hi]
        let f = b.time > a.time ? (time - a.time) / (b.time - a.time) : 0
        return Frame(time: time,
                     thighAngle: a.thighAngle + (b.thighAngle - a.thighAngle) * f,
                     headTilt: a.headTilt + (b.headTilt - a.headTilt) * f)
    }
}
