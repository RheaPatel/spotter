import Foundation

/// A side-on stick figure, facing right (+x), with y pointing up and the ankle
/// at the origin. Built from one measured number, the thigh angle, plus a
/// simple model of how shins and torso move in a squat.
public struct SquatPose: Equatable, Sendable {
    public var ankle: Point2
    public var toe: Point2
    public var knee: Point2
    public var hip: Point2
    public var shoulder: Point2
    public var hand: Point2
    public var headCenter: Point2
    public var headRadius: Double

    public struct Proportions: Sendable {
        public var shin = 0.45
        public var thigh = 0.45
        public var torso = 0.55
        public var neck = 0.07
        public var head = 0.1
        public var foot = 0.2
        public var arm = 0.5
        public init() {}
    }

    /// - Parameters:
    ///   - thighAngle: degrees from vertical; 90 is parallel.
    ///   - headTilt: degrees the head is tipped down from the torso line.
    public static func make(thighAngle: Double, headTilt: Double = 0, proportions p: Proportions = Proportions()) -> SquatPose {
        let rad = { (deg: Double) in deg * .pi / 180 }
        let theta = max(0, min(140, thighAngle))

        let ankle = Point2(0, 0)
        let toe = Point2(p.foot, 0)

        // Knees travel forward over the toes as you sink.
        let shinLean = rad(min(theta * 0.42, 40))
        let knee = Point2(sin(shinLean) * p.shin, cos(shinLean) * p.shin)

        // Thigh runs back and up from the knee to the hip.
        let t = rad(theta)
        let hip = Point2(knee.x - sin(t) * p.thigh, knee.y + cos(t) * p.thigh)

        // Lean the torso just enough to keep the shoulders over the middle of the foot.
        let balanceX = p.foot * 0.4
        let lean = asin(max(0, min(0.85, (balanceX - hip.x) / p.torso)))
        let torsoDir = Point2(sin(lean), cos(lean))
        let shoulder = Point2(hip.x + torsoDir.x * p.torso, hip.y + torsoDir.y * p.torso)

        // Arms held out front for balance, as in a bodyweight squat.
        let armAngle = rad(80 + min(theta, 90) * 0.1)
        let hand = Point2(shoulder.x + sin(armAngle) * p.arm, shoulder.y - cos(armAngle) * p.arm)

        let headLean = lean + rad(max(-30, min(60, headTilt)))
        let neckLength = p.neck + p.head
        let headCenter = Point2(shoulder.x + sin(headLean) * neckLength, shoulder.y + cos(headLean) * neckLength)

        return SquatPose(ankle: ankle, toe: toe, knee: knee, hip: hip, shoulder: shoulder,
                         hand: hand, headCenter: headCenter, headRadius: p.head)
    }
}
