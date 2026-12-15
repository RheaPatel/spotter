import Foundation

/// A 3D vector, used for gravity and acceleration readings from Core Motion.
public struct Vec3: Equatable, Sendable {
    public var x: Double
    public var y: Double
    public var z: Double

    public init(_ x: Double, _ y: Double, _ z: Double) {
        self.x = x
        self.y = y
        self.z = z
    }

    public static let zero = Vec3(0, 0, 0)

    public var length: Double { (x * x + y * y + z * z).squareRoot() }

    public var normalized: Vec3 {
        let l = length
        return l > 0 ? self * (1 / l) : .zero
    }

    public func dot(_ o: Vec3) -> Double { x * o.x + y * o.y + z * o.z }

    public static func + (a: Vec3, b: Vec3) -> Vec3 { Vec3(a.x + b.x, a.y + b.y, a.z + b.z) }
    public static func - (a: Vec3, b: Vec3) -> Vec3 { Vec3(a.x - b.x, a.y - b.y, a.z - b.z) }
    public static func * (a: Vec3, s: Double) -> Vec3 { Vec3(a.x * s, a.y * s, a.z * s) }

    /// Angle between two vectors in degrees (0...180).
    public func degrees(to other: Vec3) -> Double {
        let la = length, lb = other.length
        guard la > 0, lb > 0 else { return 0 }
        let c = max(-1, min(1, dot(other) / (la * lb)))
        return acos(c) * 180 / .pi
    }
}

public struct Point2: Equatable, Sendable {
    public var x: Double
    public var y: Double
    public init(_ x: Double, _ y: Double) {
        self.x = x
        self.y = y
    }
}

/// First-order low-pass filter with a time constant, robust to uneven sample spacing.
public struct LowPassFilter: Sendable {
    public let timeConstant: TimeInterval
    public private(set) var value: Double?
    private var lastTime: TimeInterval?

    public init(timeConstant: TimeInterval) {
        self.timeConstant = timeConstant
    }

    public mutating func update(_ x: Double, at time: TimeInterval) -> Double {
        guard let v = value, let t0 = lastTime else {
            value = x
            lastTime = time
            return x
        }
        let dt = max(0, time - t0)
        let alpha = timeConstant > 0 ? 1 - exp(-dt / timeConstant) : 1
        let next = v + (x - v) * alpha
        value = next
        lastTime = time
        return next
    }

    public mutating func reset() {
        value = nil
        lastTime = nil
    }
}
