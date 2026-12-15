import Observation
import SquatCore
import UIKit

/// Watches your head angle through your AirPods while you sit, and plays a
/// soft chime when you've been hunched forward too long.
@MainActor
@Observable
final class PostureSession {
    enum Phase: Equatable {
        case idle
        case calibrating
        case watching
    }

    private(set) var phase: Phase = .idle
    private(set) var tilt: Double = 0
    private(set) var isSlouching = false
    private(set) var slouchDuration: TimeInterval = 0
    private(set) var uprightTime: TimeInterval = 0
    private(set) var slouchTime: TimeInterval = 0
    private(set) var alertCount = 0
    private(set) var timeline: [(time: TimeInterval, tilt: Double)] = []
    /// Bumps on every nudge so the screen can pulse.
    private(set) var nudges = 0

    var slouchAngle: Double = UserDefaults.standard.object(forKey: "postureAngle") as? Double ?? 15 {
        didSet { UserDefaults.standard.set(slouchAngle, forKey: "postureAngle") }
    }
    var alertAfter: TimeInterval = UserDefaults.standard.object(forKey: "postureAfter") as? Double ?? 60 {
        didSet { UserDefaults.standard.set(alertAfter, forKey: "postureAfter") }
    }
    var demoMode: Bool = UserDefaults.standard.bool(forKey: "postureDemo") {
        didSet { UserDefaults.standard.set(demoMode, forKey: "postureDemo") }
    }

    var airPodsLive: Bool { airPods.live }
    var isRunning: Bool { phase != .idle }
    var uprightShare: Double? {
        let total = uprightTime + slouchTime
        return total > 0 ? uprightTime / total : nil
    }

    @ObservationIgnored private let airPods = AirPodsMotion.shared
    @ObservationIgnored private let coach = AudioCoach()
    @ObservationIgnored private var monitor = PostureMonitor()
    @ObservationIgnored private var demoTimer: Timer?
    @ObservationIgnored private var demoStart: TimeInterval = 0
    @ObservationIgnored private let demo = DemoPosture()

    init() {
        airPods.listen("posture") { [weak self] sample in
            guard let self, !self.demoMode else { return }
            self.ingest(pitch: sample.lookingDown, at: sample.time)
        }
    }

    func start() {
        guard !isRunning else { return }
        // In demo mode the nudge comes after a few seconds so you can see it happen.
        monitor = PostureMonitor(config: PostureConfig(slouchAngle: slouchAngle, alertAfter: demoMode ? 6 : alertAfter))
        tilt = 0
        isSlouching = false
        slouchDuration = 0
        uprightTime = 0
        slouchTime = 0
        alertCount = 0
        timeline = []
        phase = .calibrating

        // Keep the audio engine running so the app can keep listening (and
        // chime) with the screen off. Leaves your music playing.
        coach.activate(ducking: false)
        coach.voiceOn = true
        coach.say("Sit up tall for a moment.")

        if demoMode {
            demoStart = ProcessInfo.processInfo.systemUptime
            demoTimer = Timer.scheduledTimer(withTimeInterval: 1.0 / 20, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated { self?.demoTick() }
            }
        }
    }

    func stop() {
        demoTimer?.invalidate()
        demoTimer = nil
        phase = .idle
        coach.deactivate()
    }

    private func demoTick() {
        let now = ProcessInfo.processInfo.systemUptime
        let t = now - demoStart
        guard t < demo.duration else {
            stop()
            return
        }
        ingest(pitch: demo.pitch(at: t), at: now)
    }

    private func ingest(pitch: Double, at time: TimeInterval) {
        guard isRunning else { return }
        for event in monitor.ingest(pitch: pitch, at: time) {
            switch event {
            case .calibrated:
                phase = .watching
                coach.say("Got it.")
            case .alert:
                nudges += 1
                coach.chime(soft: true)
            case .slouchStarted, .recovered:
                break
            }
        }
        tilt = monitor.tilt
        isSlouching = monitor.isSlouching
        slouchDuration = monitor.slouchDuration
        uprightTime = monitor.uprightTime
        slouchTime = monitor.slouchTime
        alertCount = monitor.alertCount
        if monitor.timeline.count != timeline.count { timeline = monitor.timeline }
    }
}
