import Foundation

public struct RepConfig: Sendable, Equatable {
    /// Below this thigh angle you are standing.
    public var standingAngle: Double = 25
    /// Above this thigh angle a descent has begun.
    public var descentAngle: Double = 35
    /// A rep must reach this angle to count at all.
    public var minimumRepAngle: Double = 50
    /// The depth goal. 90° is thigh parallel to the floor.
    public var targetAngle: Double = 90
    /// Anything quicker than this, top to top, is a wobble, not a rep.
    public var minimumRepDuration: TimeInterval = 0.6

    public init(targetAngle: Double = 90) {
        self.targetAngle = targetAngle
    }
}

public struct Rep: Identifiable, Equatable, Sendable {
    public var id: Int { number }
    public let number: Int
    public let startTime: TimeInterval
    public let bottomTime: TimeInterval
    public let endTime: TimeInterval
    /// Deepest thigh angle reached, in degrees from vertical.
    public let depth: Double
    public let hitTarget: Bool
    /// Seconds spent at or below the depth goal.
    public let timeAtDepth: TimeInterval
    /// How far the head dropped, from the AirPods, if they were connected.
    public var headDrop: Double?
    /// Most the head tipped down during the rep, in degrees, from the AirPods.
    public var headTilt: Double?

    public var descentDuration: TimeInterval { bottomTime - startTime }
    public var ascentDuration: TimeInterval { endTime - bottomTime }
    /// From starting down until back up.
    public var timeUnderTension: TimeInterval { endTime - startTime }
}

public enum RepEvent: Equatable, Sendable {
    case descending
    case reachedTarget
    case completed(Rep)
    /// Went down past the descent angle but not deep enough to count.
    case tooShallow(depth: Double)
}

/// Turns a stream of thigh angles into reps.
///
/// Uses separate thresholds for leaving and returning to standing so that
/// jitter around one threshold cannot count a rep twice.
public struct RepDetector: Sendable {
    public var config: RepConfig
    public private(set) var repCount = 0

    private enum Phase: Sendable {
        case standing
        case moving(start: TimeInterval, deepest: Double, deepestTime: TimeInterval, reachedTarget: Bool, atDepth: TimeInterval, last: TimeInterval)
    }

    private var phase: Phase = .standing
    private var lastStandingTime: TimeInterval?

    public init(config: RepConfig = RepConfig()) {
        self.config = config
    }

    public var isMidRep: Bool {
        if case .moving = phase { return true }
        return false
    }

    public mutating func reset() {
        phase = .standing
        lastStandingTime = nil
        repCount = 0
    }

    public mutating func update(angle: Double, at time: TimeInterval) -> [RepEvent] {
        switch phase {
        case .standing:
            if angle < config.standingAngle {
                lastStandingTime = time
            }
            guard angle > config.descentAngle else { return [] }
            let start = lastStandingTime ?? time
            let reached = angle >= config.targetAngle
            phase = .moving(start: start, deepest: angle, deepestTime: time, reachedTarget: reached, atDepth: 0, last: time)
            return reached ? [.descending, .reachedTarget] : [.descending]

        case let .moving(start, deepest, deepestTime, reachedTarget, atDepth, last):
            var events: [RepEvent] = []
            var deepest = deepest, deepestTime = deepestTime, reachedTarget = reachedTarget, atDepth = atDepth
            if angle >= config.targetAngle { atDepth += max(0, time - last) }
            if angle > deepest {
                deepest = angle
                deepestTime = time
            }
            if !reachedTarget && angle >= config.targetAngle {
                reachedTarget = true
                events.append(.reachedTarget)
            }
            if angle < config.standingAngle {
                phase = .standing
                lastStandingTime = time
                if deepest >= config.minimumRepAngle && time - start >= config.minimumRepDuration {
                    repCount += 1
                    events.append(.completed(Rep(
                        number: repCount,
                        startTime: start,
                        bottomTime: deepestTime,
                        endTime: time,
                        depth: deepest,
                        hitTarget: deepest >= config.targetAngle,
                        timeAtDepth: atDepth
                    )))
                } else {
                    events.append(.tooShallow(depth: deepest))
                }
            } else {
                phase = .moving(start: start, deepest: deepest, deepestTime: deepestTime, reachedTarget: reachedTarget,
                                atDepth: atDepth, last: time)
            }
            return events
        }
    }
}
