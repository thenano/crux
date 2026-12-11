import AVFAudio
import Domain

/// Plays cues as generated tones over whatever music is playing (System adapter; no audio files).
@MainActor final class ToneCues: CuePlayer {
    private let engine = AVAudioEngine()
    private let player = AVAudioPlayerNode()
    private let format = AVAudioFormat(standardFormatWithSampleRate: 44_100, channels: 1)

    init() {
        try? AVAudioSession.sharedInstance().setCategory(.playback, options: .mixWithOthers)
        engine.attach(player)
        try? engine.connectNode(player, to: engine.mainMixerNode, format: format)
    }

    func play(_ cue: Cue) {
        guard let format, let buffer = tone(cue, format: format) else { return }
        if !engine.isRunning {
            try? AVAudioSession.sharedInstance().setActive(true)
            try? engine.start()
        }
        player.scheduleBuffer(buffer)
        try? player.playAudio()
    }

    /// A sine with a short fade in and out, so it doesn't click.
    private func tone(_ cue: Cue, format: AVAudioFormat) -> AVAudioPCMBuffer? {
        let (hertz, seconds) = cue.tone
        let frames = AVAudioFrameCount(seconds * format.sampleRate)
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames),
            let samples = buffer.floatChannelData?[0]
        else { return nil }
        buffer.frameLength = frames
        let fade = Double(frames) * 0.1
        for i in 0..<Int(frames) {
            let edge = min(1, Double(i) / fade, Double(Int(frames) - i) / fade)
            samples[i] = Float(0.6 * edge * sin(2 * .pi * hertz * Double(i) / format.sampleRate))
        }
        return buffer
    }
}
