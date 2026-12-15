import CoreMotion
import Observation
import SquatCore

struct HeadSample {
    /// Degrees; larger is looking further down.
    var lookingDown: Double
    /// Head acceleration along gravity, m/s².
    var verticalAccel: Double
    var time: TimeInterval
}

/// One AirPods motion stream shared by the squat and posture screens.
@MainActor
@Observable
final class AirPodsMotion {
    static let shared = AirPodsMotion()

    private(set) var live = false
    var available: Bool { manager.isDeviceMotionAvailable }

    @ObservationIgnored private let manager = CMHeadphoneMotionManager()
    @ObservationIgnored private var listeners: [String: (HeadSample) -> Void] = [:]
    @ObservationIgnored private var lastSample: TimeInterval = 0

    /// Starts listening. The first call asks for Motion access.
    func start() {
        guard manager.isDeviceMotionAvailable, !manager.isDeviceMotionActive else { return }
        manager.startDeviceMotionUpdates(to: .main) { [weak self] motion, _ in
            guard let motion else { return }
            let gravity = Vec3(motion.gravity.x, motion.gravity.y, motion.gravity.z)
            let user = Vec3(motion.userAcceleration.x, motion.userAcceleration.y, motion.userAcceleration.z)
            let sample = HeadSample(
                // Pitch is nose-up positive; flip it so looking down is positive.
                lookingDown: -motion.attitude.pitch * 180 / .pi,
                verticalAccel: user.dot(gravity.normalized) * 9.81,
                time: motion.timestamp
            )
            MainActor.assumeIsolated { self?.deliver(sample) }
        }
        Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                guard let self else { return }
                let live = ProcessInfo.processInfo.systemUptime - self.lastSample < 1.5
                if live != self.live { self.live = live }
            }
        }
    }

    func listen(_ key: String, _ handler: @escaping (HeadSample) -> Void) {
        listeners[key] = handler
    }

    private func deliver(_ sample: HeadSample) {
        lastSample = sample.time
        if !live { live = true }
        for handler in listeners.values { handler(sample) }
    }
}
