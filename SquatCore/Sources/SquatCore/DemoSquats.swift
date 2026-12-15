import Foundation

/// A pretend person doing squats, producing the same sensor readings the phone
/// and AirPods would. Drives Demo mode (and the simulator) and the tests.
public struct DemoSquats: Sendable {
    public var depths: [Double]
    public var leadIn: TimeInterval = 2.0
    public var descent: TimeInterval = 1.3
    public var hold: TimeInterval = 0.25
    public var ascent: TimeInterval = 0.9
    public var rest: TimeInterval = 1.0

    public init(depths: [Double] = [96, 92, 101, 74, 95, 88, 99, 93]) {
        self.depths = depths
    }

    public var repDuration: TimeInterval { descent + hold + ascent + rest }
    public var duration: TimeInterval { leadIn + repDuration * Double(depths.count) }

    public func thighAngle(at t: TimeInterval) -> Double {
        guard t > leadIn, !depths.isEmpty else { return 0 }
        let local = t - leadIn
        let index = Int(local / repDuration)
        guard index < depths.count else { return 0 }
        let depth = depths[index]
        let u = local - Double(index) * repDuration
        let ease = { (x: Double) in (1 - cos(.pi * max(0, min(1, x)))) / 2 }
        if u < descent { return depth * ease(u / descent) }
        if u < descent + hold { return depth }
        if u < descent + hold + ascent { return depth * (1 - ease((u - descent - hold) / ascent)) }
        return 0
    }

    /// Gravity as seen by a phone in a front pocket: straight down the phone's
    /// long axis when standing, tipping with the thigh.
    public func phoneGravity(at t: TimeInterval) -> Vec3 {
        let a = thighAngle(at: t) * .pi / 180
        return Vec3(0, -cos(a), -sin(a))
    }

    public func headTilt(at t: TimeInterval) -> Double {
        thighAngle(at: t) * 0.15
    }

    public func headHeight(at t: TimeInterval) -> Double {
        SquatPose.make(thighAngle: thighAngle(at: t)).headCenter.y
    }

    /// Vertical head acceleration in m/s², by finite differences of head height.
    public func headVerticalAccel(at t: TimeInterval) -> Double {
        let h = 0.005
        return (headHeight(at: t + h) - 2 * headHeight(at: t) + headHeight(at: t - h)) / (h * h)
    }
}
