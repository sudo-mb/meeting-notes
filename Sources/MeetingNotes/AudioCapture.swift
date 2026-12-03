import AVFoundation
import CoreMedia
import ScreenCaptureKit

/// Converts any PCM buffer to 16 kHz mono float and appends it to a wav file.
final class PCMFileWriter {
    private var file: AVAudioFile?
    private let outFormat = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 16_000, channels: 1, interleaved: false)!
    private var converter: AVAudioConverter?
    private let lock = NSLock()

    init(url: URL) throws {
        file = try AVAudioFile(forWriting: url, settings: outFormat.settings,
                               commonFormat: .pcmFormatFloat32, interleaved: false)
    }

    func write(_ input: AVAudioPCMBuffer) {
        lock.lock(); defer { lock.unlock() }
        guard let file else { return }
        var buf = input
        // Voice processing can deliver several channels; keep the first (the cleaned mic signal).
        if input.format.channelCount > 1, let ch = input.floatChannelData,
           let monoFmt = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: input.format.sampleRate,
                                       channels: 1, interleaved: false),
           let mono = AVAudioPCMBuffer(pcmFormat: monoFmt, frameCapacity: input.frameLength),
           let dst = mono.floatChannelData {
            memcpy(dst[0], ch[0], Int(input.frameLength) * MemoryLayout<Float>.size)
            mono.frameLength = input.frameLength
            buf = mono
        }
        if converter == nil || converter!.inputFormat != buf.format {
            converter = AVAudioConverter(from: buf.format, to: outFormat)
        }
        guard let converter else { return }
        let cap = AVAudioFrameCount(Double(buf.frameLength) * outFormat.sampleRate / buf.format.sampleRate) + 64
        guard let out = AVAudioPCMBuffer(pcmFormat: outFormat, frameCapacity: cap) else { return }
        var fed = false
        var err: NSError?
        converter.convert(to: out, error: &err) { _, status in
            if fed { status.pointee = .noDataNow; return nil }
            fed = true
            status.pointee = .haveData
            return buf
        }
        if err == nil, out.frameLength > 0 { try? file.write(from: out) }
    }

    func close() {
        lock.lock(); defer { lock.unlock() }
        file = nil
    }
}

extension CMSampleBuffer {
    func toPCMBuffer() -> AVAudioPCMBuffer? {
        guard let fd = formatDescription,
              let asbdPtr = CMAudioFormatDescriptionGetStreamBasicDescription(fd) else { return nil }
        var asbd = asbdPtr.pointee
        guard let fmt = AVAudioFormat(streamDescription: &asbd) else { return nil }
        let frames = AVAudioFrameCount(CMSampleBufferGetNumSamples(self))
        guard frames > 0, let buf = AVAudioPCMBuffer(pcmFormat: fmt, frameCapacity: frames) else { return nil }
        buf.frameLength = frames
        let st = CMSampleBufferCopyPCMDataIntoAudioBufferList(
            self, at: 0, frameCount: Int32(frames), into: buf.mutableAudioBufferList)
        return st == noErr ? buf : nil
    }
}

/// One recording: system audio (everyone else) -> others.wav, microphone (you) -> you.wav.
final class CaptureSession: NSObject, SCStreamOutput, SCStreamDelegate {
    private let othersWriter: PCMFileWriter
    private let youWriter: PCMFileWriter
    private var stream: SCStream?
    private let engine = AVAudioEngine()
    private let sampleQueue = DispatchQueue(label: "mb.capture.samples")

    init(folder: URL) throws {
        othersWriter = try PCMFileWriter(url: folder.appendingPathComponent("others.wav"))
        youWriter = try PCMFileWriter(url: folder.appendingPathComponent("you.wav"))
    }

    func start() async throws {
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: false)
        guard let display = content.displays.first else {
            throw AppError.message("No display found for audio capture")
        }
        let cfg = SCStreamConfiguration()
        cfg.capturesAudio = true
        cfg.excludesCurrentProcessAudio = true
        cfg.sampleRate = 48_000
        cfg.channelCount = 1
        cfg.width = 2
        cfg.height = 2
        cfg.minimumFrameInterval = CMTime(value: 1, timescale: 1)

        let s = SCStream(filter: SCContentFilter(display: display, excludingWindows: []),
                         configuration: cfg, delegate: self)
        try s.addStreamOutput(self, type: .audio, sampleHandlerQueue: sampleQueue)
        try await s.startCapture()
        stream = s

        let input = engine.inputNode
        // Echo cancellation: without it the mic re-records the other side from your speakers.
        try? input.setVoiceProcessingEnabled(true)
        input.voiceProcessingOtherAudioDuckingConfiguration =
            AVAudioVoiceProcessingOtherAudioDuckingConfiguration(enableAdvancedDucking: false, duckingLevel: .min)
        input.installTap(onBus: 0, bufferSize: 4096, format: nil) { [youWriter] buf, _ in
            youWriter.write(buf)
        }
        try engine.start()
    }

    func stop() async {
        engine.inputNode.removeTap(onBus: 0)
        engine.stop()
        try? await stream?.stopCapture()
        stream = nil
        othersWriter.close()
        youWriter.close()
    }

    func stream(_ stream: SCStream, didOutputSampleBuffer sampleBuffer: CMSampleBuffer, of type: SCStreamOutputType) {
        guard type == .audio, sampleBuffer.isValid, let pcm = sampleBuffer.toPCMBuffer() else { return }
        othersWriter.write(pcm)
    }

    func stream(_ stream: SCStream, didStopWithError error: Error) {
        NSLog("MeetingNotes: capture stream stopped: \(error.localizedDescription)")
    }
}
