import Foundation

/// Your squat at its best, captured once from a few reps, so later sets have
/// something personal to measure against.
public struct SquatBaseline: Codable, Equatable, Sendable {
    /// Average depth of the reps it was made from, in degrees.
    public var depth: Double
    public var descent: TimeInterval
    public var ascent: TimeInterval
    /// Per rep, from starting down until back up.
    public var timeUnderTension: TimeInterval
    /// Metres, if the AirPods were in.
    public var headDrop: Double?
    public var repCount: Int
    public var recordedAt: Date

    public init(depth: Double, descent: TimeInterval, ascent: TimeInterval, timeUnderTension: TimeInterval,
                headDrop: Double?, repCount: Int, recordedAt: Date) {
        self.depth = depth
        self.descent = descent
        self.ascent = ascent
        self.timeUnderTension = timeUnderTension
        self.headDrop = headDrop
        self.repCount = repCount
        self.recordedAt = recordedAt
    }

    /// How many reps the capture asks for.
    public static let repsToCapture = 3

    /// Built from your deepest `repsToCapture` reps, so one stumble doesn't drag it down.
    public init?(reps: [Rep], recordedAt: Date = Date()) {
        let best = Array(reps.sorted { $0.depth > $1.depth }.prefix(Self.repsToCapture))
        guard !best.isEmpty else { return nil }
        func mean(_ xs: [Double]) -> Double { xs.reduce(0, +) / Double(xs.count) }
        let drops = best.compactMap(\.headDrop)
        self.init(depth: mean(best.map(\.depth)),
                  descent: mean(best.map(\.descentDuration)),
                  ascent: mean(best.map(\.ascentDuration)),
                  timeUnderTension: mean(best.map(\.timeUnderTension)),
                  headDrop: drops.isEmpty ? nil : mean(drops),
                  repCount: best.count,
                  recordedAt: recordedAt)
    }

    /// A depth goal you can actually hit: your baseline depth, rounded down to
    /// the nearest 5°, within the range the settings slider allows.
    public var suggestedGoal: Double {
        min(115, max(70, (depth / 5).rounded(.down) * 5))
    }
}

/// One line of "how this set compared to your baseline".
public struct BaselineLine: Equatable, Sendable {
    public let label: String
    public let text: String
    /// True when the change is in the direction you'd want, false when it isn't,
    /// nil when it's neither (a different tempo isn't better or worse).
    public let better: Bool?
}

extension SetSummary {
    public var averageTimeUnderTension: TimeInterval? {
        count > 0 ? timeUnderTension / Double(count) : nil
    }

    /// Plain-language differences from your baseline. Small differences read as "about the same".
    public func compared(to baseline: SquatBaseline) -> [BaselineLine] {
        var lines: [BaselineLine] = []
        if let depth = averageDepth {
            let d = depth - baseline.depth
            lines.append(abs(d) < 2
                ? BaselineLine(label: "Depth", text: "About the same", better: nil)
                : BaselineLine(label: "Depth", text: "\(Int(abs(d).rounded()))° \(d > 0 ? "deeper" : "shallower")", better: d > 0))
        }
        func tempo(_ label: String, _ value: TimeInterval?, _ base: TimeInterval, more: String, less: String) {
            guard let value else { return }
            let d = value - base
            lines.append(abs(d) < 0.2
                ? BaselineLine(label: label, text: "About the same", better: nil)
                : BaselineLine(label: label, text: String(format: "%.1fs %@", abs(d), d > 0 ? more : less), better: nil))
        }
        tempo("Under tension per rep", averageTimeUnderTension, baseline.timeUnderTension, more: "longer", less: "shorter")
        tempo("Down", averageDescent, baseline.descent, more: "slower", less: "faster")
        tempo("Up", averageAscent, baseline.ascent, more: "slower", less: "faster")
        if let drop = averageHeadDrop, let base = baseline.headDrop {
            let cm = (drop - base) * 100
            lines.append(abs(cm) < 3
                ? BaselineLine(label: "Head drop", text: "About the same", better: nil)
                : BaselineLine(label: "Head drop", text: "\(Int(abs(cm).rounded())) cm \(cm > 0 ? "more" : "less")", better: cm > 0))
        }
        return lines
    }

    /// The finish line in your ears, with how depth compared to your baseline.
    public func spoken(comparedTo baseline: SquatBaseline?) -> String {
        guard let baseline, let depth = averageDepth else { return spoken }
        let d = Int((depth - baseline.depth).rounded())
        let tail: String
        if abs(d) < 2 {
            tail = "Right on your baseline."
        } else {
            tail = "\(abs(d)) degrees \(d > 0 ? "deeper" : "shallower") than your baseline."
        }
        return spoken + " " + tail
    }
}

/// What sitting normally looks like for you, learned across posture sessions.
public struct PostureBaseline: Codable, Equatable, Sendable {
    /// Head pitch, in degrees, when you sat up tall to set it.
    public var reference: Double
    public var recordedAt: Date
    /// Typical forward tilt from each recent session, newest last.
    public private(set) var sessionTilts: [Double] = []

    public static let sessionsKept = 10
    /// Sessions shorter than this are too short to say what's normal.
    public static let minimumSession: TimeInterval = 60

    public init(reference: Double, recordedAt: Date = Date()) {
        self.reference = reference
        self.recordedAt = recordedAt
    }

    /// Your usual forward tilt, once there are a couple of sessions to go on.
    public var usualTilt: Double? {
        sessionTilts.count >= 2 ? sessionTilts.reduce(0, +) / Double(sessionTilts.count) : nil
    }

    public mutating func record(sessionTilt: Double) {
        sessionTilts.append(sessionTilt)
        if sessionTilts.count > Self.sessionsKept { sessionTilts.removeFirst(sessionTilts.count - Self.sessionsKept) }
    }
}
