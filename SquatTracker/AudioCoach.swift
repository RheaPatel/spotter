import AVFoundation

/// Speaks rep counts and plays a chime at depth, through whatever is playing
/// audio (your AirPods). Ducks your music instead of stopping it.
@MainActor
final class AudioCoach: NSObject, AVSpeechSynthesizerDelegate {
    var voiceOn = true

    private let synth = AVSpeechSynthesizer()
    private let engine = AVAudioEngine()
    private let player = AVAudioPlayerNode()
    private lazy var chimeBuffer = Self.makeChime()
    private var deactivateWhenDone = false

    override init() {
        super.init()
        synth.delegate = self
        engine.attach(player)
        engine.connect(player, to: engine.mainMixerNode, format: chimeBuffer.format)
    }

    func activate() {
        deactivateWhenDone = false
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .voicePrompt, options: [.duckOthers, .interruptSpokenAudioAndMixWithOthers])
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

    func chime() {
        if !engine.isRunning { try? engine.start() }
        player.scheduleBuffer(chimeBuffer, at: nil, options: .interrupts)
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

    /// A short, bright two-note ding.
    private static func makeChime() -> AVAudioPCMBuffer {
        let rate = 44_100.0
        let format = AVAudioFormat(standardFormatWithSampleRate: rate, channels: 1)!
        let length = AVAudioFrameCount(rate * 0.35)
        let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: length)!
        buffer.frameLength = length
        let samples = buffer.floatChannelData![0]
        for i in 0..<Int(length) {
            let t = Double(i) / rate
            let second = t > 0.07
            let freq = second ? 1975.5 : 1318.5
            let local = second ? t - 0.07 : t
            let attack = min(1, local / 0.004)
            let envelope = attack * exp(-local * (second ? 11 : 30))
            let tone = sin(2 * .pi * freq * t) + 0.3 * sin(4 * .pi * freq * t)
            samples[i] = Float(0.32 * envelope * tone)
        }
        return buffer
    }
}
