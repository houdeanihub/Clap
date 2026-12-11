import AVFoundation

/// Pulls interleaved int16 samples from the core's ring buffer and plays them.
final class AudioOutput {
    private let engine = AVAudioEngine()
    private var source: AVAudioSourceNode?
    private var scratch = [Int16](repeating: 0, count: 8192 * 2)

    func start(sampleRate: Double) {
        stop()
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .default, options: [])
        try? AVAudioSession.sharedInstance().setActive(true)

        guard let format = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 2) else { return }
        let node = AVAudioSourceNode(format: format) { [weak self] _, _, frameCount, audioBufferList in
            guard let self else { return noErr }
            let frames = min(Int(frameCount), 8192)
            self.scratch.withUnsafeMutableBufferPointer { buf in
                _ = clap_audio_read(buf.baseAddress, Int32(frames))
            }
            let abl = UnsafeMutableAudioBufferListPointer(audioBufferList)
            guard abl.count >= 2,
                  let left = abl[0].mData?.assumingMemoryBound(to: Float.self),
                  let right = abl[1].mData?.assumingMemoryBound(to: Float.self) else { return noErr }
            for i in 0..<frames {
                left[i] = Float(self.scratch[i * 2]) / 32768
                right[i] = Float(self.scratch[i * 2 + 1]) / 32768
            }
            return noErr
        }
        engine.attach(node)
        engine.connect(node, to: engine.mainMixerNode, format: format)
        source = node
        do { try engine.start() } catch { print("Audio konnte nicht starten: \(error)") }
    }

    func stop() {
        engine.stop()
        if let source { engine.detach(source) }
        source = nil
    }
}
