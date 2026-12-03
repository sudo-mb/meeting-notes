import Foundation
import WhisperKit

/// On-device speech to text. Claude only ever sees the text this produces.
actor Transcriber {
    static let shared = Transcriber()
    private var pipe: WhisperKit?

    private func load() async throws -> WhisperKit {
        if let pipe { return pipe }
        let config = WhisperKitConfig(model: Settings.whisperModel)
        let p = try await WhisperKit(config)
        pipe = p
        return p
    }

    /// Returns "[mm:ss] You: ..." / "[mm:ss] Others: ..." lines merged by time.
    func transcribe(you: URL, others: URL) async throws -> String {
        let pipe = try await load()
        var lines: [(start: Double, who: String, text: String)] = []

        for (url, who) in [(you, "You"), (others, "Others")] {
            guard FileManager.default.fileExists(atPath: url.path) else { continue }
            let options = DecodingOptions(chunkingStrategy: .vad)
            let results = try await pipe.transcribe(audioPath: url.path, decodeOptions: options)
            for r in results {
                for seg in r.segments {
                    let text = Self.clean(seg.text)
                    if !text.isEmpty { lines.append((Double(seg.start), who, text)) }
                }
            }
        }

        return lines.sorted { $0.start < $1.start }.map { l in
            let s = Int(l.start)
            return String(format: "[%02d:%02d] %@: %@", s / 60, s % 60, l.who, l.text)
        }.joined(separator: "\n")
    }

    private static func clean(_ s: String) -> String {
        s.replacingOccurrences(of: "<\\|[^|]*\\|>", with: "", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
