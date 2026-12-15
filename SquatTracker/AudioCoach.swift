import AVFoundation

/// Speaks rep counts and plays a chime at depth, through whatever is playing
/// audio (your AirPods). Ducks your music instead of stopping it.
@MainActor
final class AudioCoach: NSObject, AVSpeechSynthesizerDelegate {
    var voiceOn = true

    private let synth = AVSpeechSynthesizer()
    private let engine = AVAudioEngine()
    private let player = AVAudioPlayerNode()
    private lazy var chimeBuffer = Self.makeChime(notes: [1318.5, 1975.5], gain: 0.32, decay: 11)
    private lazy var softChimeBuffer = Self.makeChime(notes: [659.3, 987.8], gain: 0.22, decay: 4)
    private var deactivateWhenDone = false

    override init() {
        super.init()
        synth.delegate = self
        engine.attach(player)
        engine.connect(player, to: engine.mainMixerNode, format: chimeBuffer.format)
    }

    /// - Parameter ducking: lower your music while active. Off for posture,
    ///   which stays on for a long time and should leave your music alone.
    func activate(ducking: Bool) {
        deactivateWhenDone = false
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .voicePrompt,
                                 options: ducking ? [.duckOthers, .interruptSpokenAudioAndMixWithOthers] : [.mixWithOthers])
        try? session.setActive(true)
        if !engine.isRunning { try? engine.start() }
    }

    func deactivate() {
        engine.stop()
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    func say(_ text: String, interrupt: Bool = false, thenDeactivate: Bool = false) {
        guard voiceOn else {
            if thenDeactivate { deactivate() }
            return
        }
        if interrupt, synth.isSpeaking { synth.stopSpeaking(at: .immediate) }
        deactivateWhenDone = thenDeactivate
        let utterance = AVSpeechUtterance(string: text)
        utterance.rate = 0.53
        utterance.volume = 1
        synth.speak(utterance)
    }

    /// Bright ding (squat depth) or a soft, low one (posture nudge).
    func chime(soft: Bool = false) {
        if !engine.isRunning { try? engine.start() }
        player.scheduleBuffer(soft ? softChimeBuffer : chimeBuffer, at: nil, options: .interrupts)
        if !player.isPlaying { player.play() }
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        MainActor.assumeIsolated {
            if deactivateWhenDone && !synth.isSpeaking {
                deactivateWhenDone = false
                deactivate()
            }
        }
    }

    /// A short two-note ding.
    private static func makeChime(notes: [Double], gain: Double, decay: Double) -> AVAudioPCMBuffer {
        let rate = 44_100.0
        let format = AVAudioFormat(standardFormatWithSampleRate: rate, channels: 1)!
        let length = AVAudioFrameCount(rate * (decay < 8 ? 1.2 : 0.35))
        let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: length)!
        buffer.frameLength = length
        let samples = buffer.floatChannelData![0]
        for i in 0..<Int(length) {
            let t = Double(i) / rate
            let soft = decay < 8
            let gap = soft ? 0.22 : 0.07
            let second = t > gap
            let freq = second ? notes[1] : notes[0]
            let local = second ? t - gap : t
            let attack = min(1, local / (soft ? 0.02 : 0.004))
            let envelope = attack * exp(-local * (second ? decay : (soft ? 8 : 30)))
            let tone = sin(2 * .pi * freq * t) + 0.3 * sin(4 * .pi * freq * t)
            samples[i] = Float(gain * envelope * tone)
        }
        return buffer
    }
}
