import Foundation

/// Estimates how far the head travelled during one rep from the AirPods'
/// vertical acceleration.
///
/// Double-integrating an accelerometer drifts fast, so this leans on what we
/// know about a squat: the head is still at the top before and after the rep.
/// Velocity and position are both forced back to zero at the end by removing a
/// linear trend, which cancels a constant sensor bias.
public enum HeadDrop {
    /// - Parameter samples: time (s) and vertical acceleration (m/s²), covering one rep.
    /// - Returns: the largest distance from the start height, in metres.
    public static func estimate(samples: [(time: TimeInterval, accel: Double)]) -> Double? {
        guard samples.count >= 3,
              let t0 = samples.first?.time, let tEnd = samples.last?.time,
              tEnd - t0 > 0.2 else { return nil }
        let span = tEnd - t0

        var velocity = [0.0]
        for i in 1..<samples.count {
            let dt = samples[i].time - samples[i - 1].time
            velocity.append(velocity[i - 1] + 0.5 * (samples[i].accel + samples[i - 1].accel) * dt)
        }
        let vEnd = velocity.last ?? 0
        for i in velocity.indices {
            velocity[i] -= vEnd * (samples[i].time - t0) / span
        }

        var position = [0.0]
        for i in 1..<samples.count {
            let dt = samples[i].time - samples[i - 1].time
            position.append(position[i - 1] + 0.5 * (velocity[i] + velocity[i - 1]) * dt)
        }
        let pEnd = position.last ?? 0
        for i in position.indices {
            position[i] -= pEnd * (samples[i].time - t0) / span
        }

        // Core Motion's acceleration sign convention is easy to get backwards,
        // so report the size of the excursion either way.
        return position.map(abs).max()
    }
}
