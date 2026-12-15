import CoreMotion
import Observation
import SquatCore
import UIKit

/// Runs one set: reads the phone (thigh) and AirPods (head), drives the
/// pipeline in `SetProcessor`, and talks to you through the AirPods.
@MainActor
@Observable
final class SquatSession {
    enum Phase: Equatable {
        case idle
        case countdown(Int)
        case calibrating
        case squatting
        case finished
    }

    private(set) var phase: Phase = .idle
    private(set) var angle: Double = 0
    private(set) var headTilt: Double = 0
    private(set) var reps: [Rep] = []
    private(set) var frames: [Frame] = []
    private(set) var summary: SetSummary?
    /// Bumps every time you hit depth, so the screen can flash.
    private(set) var depthHits = 0
    private(set) var airPodsLive = false
    private(set) var notice: String?

    var targetAngle: Double = UserDefaults.standard.object(forKey: "targetAngle") as? Double ?? 90 {
        didSet { UserDefaults.standard.set(targetAngle, forKey: "targetAngle") }
    }
    var voiceOn: Bool = UserDefaults.standard.object(forKey: "voiceOn") as? Bool ?? true {
        didSet {
            UserDefaults.standard.set(voiceOn, forKey: "voiceOn")
            coach.voiceOn = voiceOn
        }
    }
    var demoMode: Bool = UserDefaults.standard.bool(forKey: "demoMode") {
        didSet { UserDefaults.standard.set(demoMode, forKey: "demoMode") }
    }

    var isRunning: Bool {
        switch phase {
        case .countdown, .calibrating, .squatting: true
        case .idle, .finished: false
        }
    }

    var phoneMotionAvailable: Bool { phoneMotion.isDeviceMotionAvailable }
    var airPodsMotionAvailable: Bool { headphoneMotion.isDeviceMotionAvailable }

    @ObservationIgnored private let phoneMotion = CMMotionManager()
    @ObservationIgnored private let headphoneMotion = CMHeadphoneMotionManager()
    @ObservationIgnored private let coach = AudioCoach()
    @ObservationIgnored private let haptics = UIImpactFeedbackGenerator(style: .heavy)
    @ObservationIgnored private var processor = SetProcessor()
    @ObservationIgnored private var runTask: Task<Void, Never>?
    @ObservationIgnored private var demoTimer: Timer?
    @ObservationIgnored private var demo = DemoSquats()
    @ObservationIgnored private var demoStart: TimeInterval = 0
    @ObservationIgnored private var lastHeadSample: TimeInterval = 0
    @ObservationIgnored private var calibrationStart: TimeInterval = 0
    @ObservationIgnored private var lastNudge: TimeInterval = 0

    /// Seconds standing still after your last rep before the set ends by itself.
    private let autoFinishAfter: TimeInterval = 10

    init() {
        coach.voiceOn = voiceOn
    }

    // MARK: AirPods

    /// Listens to the AirPods all the time the app is open, so the screen can
    /// show whether they are connected. The first call asks for Motion access.
    func startListeningToAirPods() {
        guard headphoneMotion.isDeviceMotionAvailable, !headphoneMotion.isDeviceMotionActive else { return }
        headphoneMotion.startDeviceMotionUpdates(to: .main) { [weak self] motion, _ in
            guard let motion else { return }
            let gravity = Vec3(motion.gravity.x, motion.gravity.y, motion.gravity.z)
            let user = Vec3(motion.userAcceleration.x, motion.userAcceleration.y, motion.userAcceleration.z)
            let vertical = user.dot(gravity.normalized) * 9.81
            // Pitch is nose-up positive; flip it so looking down is positive.
            let lookingDown = -motion.attitude.pitch * 180 / .pi
            let time = motion.timestamp
            MainActor.assumeIsolated {
                self?.ingestHead(lookingDown: lookingDown, verticalAccel: vertical, at: time)
            }
        }
        Task { [weak self] in
            while let self, !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                let live = ProcessInfo.processInfo.systemUptime - self.lastHeadSample < 1.5
                if live != self.airPodsLive { self.airPodsLive = live }
            }
        }
    }

    private func ingestHead(lookingDown: Double, verticalAccel: Double, at time: TimeInterval) {
        lastHeadSample = time
        if !airPodsLive { airPodsLive = true }
        guard !demoMode, phase == .calibrating || phase == .squatting else { return }
        processor.ingestHead(pitchDegrees: lookingDown, verticalAccel: verticalAccel, at: time)
        headTilt = processor.currentHeadTilt
    }

    // MARK: Set lifecycle

    func start() {
        guard !isRunning else { return }
        if !demoMode && !phoneMotion.isDeviceMotionAvailable {
            notice = "This phone's motion sensors aren't available here. Turn on Demo mode in settings to try it."
            return
        }
        notice = nil
        processor = SetProcessor(targetAngle: targetAngle)
        reps = []
        frames = []
        summary = nil
        angle = 0
        headTilt = 0

        UIApplication.shared.isIdleTimerDisabled = true
        coach.activate()
        haptics.prepare()

        runTask = Task { [weak self] in
            guard let self else { return }
            if !self.demoMode {
                // Screen goes dark and ignores touches while it's in your pocket.
                UIDevice.current.isProximityMonitoringEnabled = true
                self.coach.say("Phone in your front pocket, then stand tall.")
            } else {
                self.coach.say("Demo mode.")
            }
            let count = self.demoMode ? 3 : 6
            for n in stride(from: count, through: 1, by: -1) {
                self.phase = .countdown(n)
                if n <= 3 { self.coach.say("\(n)") }
                try? await Task.sleep(for: .seconds(1))
                if Task.isCancelled { return }
            }
            self.phase = .calibrating
            self.coach.say("Hold still.")
            self.calibrationStart = ProcessInfo.processInfo.systemUptime
            self.lastNudge = self.calibrationStart
            if self.demoMode {
                self.startDemo()
            } else {
                self.startPhone()
            }
        }
    }

    func stop() {
        runTask?.cancel()
        runTask = nil
        phoneMotion.stopDeviceMotionUpdates()
        demoTimer?.invalidate()
        demoTimer = nil
        UIDevice.current.isProximityMonitoringEnabled = false
        UIApplication.shared.isIdleTimerDisabled = false

        guard phase == .squatting else {
            phase = .idle
            coach.deactivate()
            return
        }
        processor.finish()
        reps = processor.reps
        frames = processor.frames
        let summary = processor.summary
        self.summary = summary
        phase = .finished
        coach.say(summary.spoken, interrupt: true, thenDeactivate: true)
    }

    func dismissSummary() {
        phase = .idle
    }

    // MARK: Sensors

    private func startPhone() {
        phoneMotion.deviceMotionUpdateInterval = 1.0 / 50
        phoneMotion.startDeviceMotionUpdates(to: .main) { [weak self] motion, _ in
            guard let motion else { return }
            let gravity = Vec3(motion.gravity.x, motion.gravity.y, motion.gravity.z)
            let time = motion.timestamp
            MainActor.assumeIsolated {
                self?.ingestPhone(gravity: gravity, at: time)
            }
        }
    }

    private func startDemo() {
        demo = DemoSquats(depths: [96, 92, 101, 74, 95, 88, 99, 93].map { $0 + Double.random(in: -4...4) })
        demoStart = ProcessInfo.processInfo.systemUptime
        demoTimer = Timer.scheduledTimer(withTimeInterval: 1.0 / 50, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.demoTick() }
        }
    }

    private func demoTick() {
        let now = ProcessInfo.processInfo.systemUptime
        let t = now - demoStart
        guard t < demo.duration + 1 else {
            stop()
            return
        }
        let wobble = { Double.random(in: -0.004...0.004) }
        let g = demo.phoneGravity(at: t)
        processor.ingestHead(pitchDegrees: demo.headTilt(at: t), verticalAccel: demo.headVerticalAccel(at: t), at: now)
        headTilt = processor.currentHeadTilt
        ingestPhone(gravity: Vec3(g.x + wobble(), g.y + wobble(), g.z + wobble()), at: now)
    }

    private func ingestPhone(gravity: Vec3, at time: TimeInterval) {
        guard phase == .calibrating || phase == .squatting else { return }
        let events = processor.ingestPhone(gravity: gravity, at: time)
        angle = processor.currentAngle
        if processor.reps != reps { reps = processor.reps }

        for event in events {
            switch event {
            case .calibrated:
                phase = .squatting
                coach.say("Go.", interrupt: true)
            case .descending:
                break
            case .reachedTarget:
                depthHits += 1
                coach.chime()
                haptics.impactOccurred()
            case let .completed(rep):
                coach.say(rep.hitTarget ? "\(rep.number)" : "\(rep.number). Deeper.", interrupt: true)
            case .tooShallow:
                coach.say("Lower.", interrupt: true)
            }
        }

        let now = ProcessInfo.processInfo.systemUptime
        if phase == .calibrating, now - lastNudge > 5 {
            lastNudge = now
            coach.say("Stand still to start.")
        }
        if phase == .squatting, !demoMode, let last = reps.last, !processor.isMidRep,
           time - last.endTime > autoFinishAfter {
            stop()
        }
    }
}
