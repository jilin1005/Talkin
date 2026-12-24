import AVFoundation
import Foundation
import Speech
import Translation

// MARK: - Streaming speech-to-text (on-device SpeechAnalyzer)

struct FillerFilter {
    private var previous: (text: String, end: Double)?

    mutating func accepts(_ text: String, end: Double, final: Bool) -> Bool {
        let token = text.lowercased().filter(\.isLetter)
        guard ["あ", "ああ", "ア", "啊", "啊啊", "嗯", "ah", "uh", "um"].contains(token) else {
            if final { previous = nil }
            return true
        }
        let duplicate = previous.map { $0.text == token && end - $0.end < 3 } ?? false
        if final { previous = (token, end) }
        return !duplicate
    }
}

final class StreamTranscriber {
    let locale: Locale
    var onVolatile: ((String) -> Void)?
    var onFinal: ((String) -> Void)?

    private var analyzer: SpeechAnalyzer?
    private var continuation: AsyncStream<AnalyzerInput>.Continuation?
    private var analyzerFormat: AVAudioFormat?
    private var converter: AVAudioConverter?
    private let lock = NSLock()
    private var resultsTask: Task<Void, Never>?

    init(locale: Locale) { self.locale = locale }

    /// Rejects noise and silence hallucinations ("you", ", , ,") that don't match the locale's script.
    func fits(_ text: String) -> Bool {
        guard isMeaningful(text) else { return false }
        return matchesScript(text, lang: locale.identifier)
    }

    nonisolated(unsafe) private static var inUse = [String: Int]()
    private static let inUseLock = NSLock()
    private var heldLocale: String?

    private func releaseLocale() {
        Self.inUseLock.withLock {
            guard let heldLocale else { return }
            self.heldLocale = nil
            Self.inUse[heldLocale, default: 1] -= 1
            if Self.inUse[heldLocale] == 0 { Self.inUse.removeValue(forKey: heldLocale) }
        }
    }

    deinit { releaseLocale() }

    /// macOS lets one app hold at most `maximumReservedLocales` (5) speech locales. Switching
    /// language pairs over time fills that up ("Too many allocated locales"), so release the
    /// ones no live transcriber is using before taking a new one.
    static func makeRoom(for locale: Locale) async {
        let reserved = await AssetInventory.reservedLocales
        let id = locale.identifier(.bcp47)
        guard !reserved.contains(where: { $0.identifier(.bcp47) == id }),
              reserved.count >= AssetInventory.maximumReservedLocales else { return }
        let keep = inUseLock.withLock { Set(inUse.keys) }
        for r in reserved where !keep.contains(r.identifier(.bcp47)) {
            let ok = await AssetInventory.release(reservedLocale: r)
            Log.info("released speech locale \(r.identifier(.bcp47)) to make room for \(id): \(ok)")
            if await AssetInventory.reservedLocales.count < AssetInventory.maximumReservedLocales { break }
        }
    }

    static func ensureAssets(_ locale: Locale) async throws {
        await makeRoom(for: locale)
        let t = SpeechTranscriber(locale: locale, preset: .progressiveTranscription)
        if let req = try await AssetInventory.assetInstallationRequest(supporting: [t]) {
            Log.info("ensuring speech model for \(locale.identifier)…")
            try await req.downloadAndInstall()
        }
    }

    func start() async throws {
        guard let supported = await SpeechTranscriber.supportedLocale(equivalentTo: locale) else {
            throw NSError(domain: "talkin", code: 1, userInfo: [NSLocalizedDescriptionKey: "speech locale \(locale.identifier) not supported"])
        }
        let transcriber = SpeechTranscriber(locale: supported,
                                            transcriptionOptions: [],
                                            reportingOptions: [.volatileResults, .fastResults],
                                            attributeOptions: [])
        Self.inUseLock.withLock {
            let identifier = supported.identifier(.bcp47)
            heldLocale = identifier
            Self.inUse[identifier, default: 0] += 1
        }
        try await Self.ensureAssets(supported)
        let detector = SpeechDetector(detectionOptions: .init(sensitivityLevel: .medium), reportResults: false)
        let modules: [any SpeechModule] = [detector, transcriber]
        let analyzer = SpeechAnalyzer(modules: modules,
                                      options: .init(priority: .userInitiated, modelRetention: .whileInUse))
        analyzerFormat = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: modules)
        let (stream, cont) = AsyncStream.makeStream(of: AnalyzerInput.self, bufferingPolicy: .unbounded)
        continuation = cont
        self.analyzer = analyzer
        resultsTask = Task { [weak self] in
            var filter = FillerFilter()
            do {
                for try await r in transcriber.results {
                    let text = String(r.text.characters).trimmingCharacters(in: .whitespacesAndNewlines)
                    if ProcessInfo.processInfo.environment["TALKIN_DEBUG"] != nil {
                        Log.info("asr \(self?.locale.identifier ?? "") \(r.isFinal ? "FINAL" : "vol") [\(r.range.start.seconds)-\(r.range.end.seconds)] \(text)")
                    }
                    let accepted = self?.fits(text) == true && filter.accepts(text, end: r.range.end.seconds, final: r.isFinal)
                    if r.isFinal {
                        if accepted { self?.onFinal?(text) }
                        self?.onVolatile?("")
                    } else {
                        self?.onVolatile?(accepted ? text : "")
                    }
                }
            } catch {
                Log.info("transcriber \(self?.locale.identifier ?? "") results ended: \(error)")
            }
        }
        try await analyzer.start(inputSequence: stream)
        Log.info("transcriber \(supported.identifier) ready, format \(analyzerFormat?.description ?? "?")")
    }

    /// Thread-safe; called from audio threads.
    func feed(_ buffer: AVAudioPCMBuffer) {
        lock.lock(); defer { lock.unlock() }
        guard let cont = continuation, let fmt = analyzerFormat else { return }
        if buffer.format == fmt {
            cont.yield(AnalyzerInput(buffer: buffer)); return
        }
        if converter == nil || converter?.inputFormat != buffer.format {
            converter = AVAudioConverter(from: buffer.format, to: fmt)
            converter?.primeMethod = .none
        }
        guard let conv = converter else { return }
        let ratio = fmt.sampleRate / buffer.format.sampleRate
        let cap = AVAudioFrameCount(Double(buffer.frameLength) * ratio + 64)
        guard let out = AVAudioPCMBuffer(pcmFormat: fmt, frameCapacity: cap) else { return }
        var consumed = false
        var err: NSError?
        conv.convert(to: out, error: &err) { _, status in
            if consumed { status.pointee = .noDataNow; return nil }
            consumed = true; status.pointee = .haveData; return buffer
        }
        if err == nil, out.frameLength > 0 { cont.yield(AnalyzerInput(buffer: out)) }
    }

    /// Endpointing: commit whatever has been heard so far as a final result.
    func forceFinalize() async {
        let t0 = Date()
        do { try await analyzer?.finalize(through: nil) } catch { Log.info("finalize \(locale.identifier) failed: \(error)") }
        if ProcessInfo.processInfo.environment["TALKIN_DEBUG"] != nil {
            Log.info("finalize \(locale.identifier) took \(Int(Date().timeIntervalSince(t0) * 1000)) ms")
        }
    }

    private func takeContinuation() -> AsyncStream<AnalyzerInput>.Continuation? {
        lock.lock(); defer { lock.unlock() }
        let c = continuation; continuation = nil; return c
    }

    func finish() async {
        takeContinuation()?.finish()
        try? await analyzer?.finalizeAndFinishThroughEndOfInput()
        await resultsTask?.value
        releaseLocale()
    }

    func cancel() async {
        resultsTask?.cancel()
        takeContinuation()?.finish()
        await analyzer?.cancelAndFinishNow()
        releaseLocale()
    }
}

// MARK: - On-device translation

actor Translator {
    let source: Locale.Language
    let target: Locale.Language
    private let fidelity: Bool
    private var session: TranslationSession?

    init(from: String, to: String, highFidelity: Bool = true) {
        source = Locale.Language(identifier: from)
        target = Locale.Language(identifier: to)
        fidelity = highFidelity
    }

    /// The translation daemon sometimes answers "not installed" on its first query after
    /// waking up, then "installed" a moment later; only believe a negative after re-asking.
    static func isInstalled(from: String, to: String) async -> Bool {
        for attempt in 0..<3 {
            let s = await LanguageAvailability().status(from: Locale.Language(identifier: from), to: Locale.Language(identifier: to))
            if s == .installed { return true }
            if attempt < 2 { try? await Task.sleep(for: .milliseconds(400)) }
        }
        return false
    }

    /// Retries with a fresh session: the translation daemon occasionally drops a request
    /// (seen right after coreaudiod restarts / on cold start). Later attempts use the
    /// low-latency model so one bad request can't stall a live call.
    func translate(_ text: String) async throws -> String {
        var lastError: Error?
        for attempt in 0..<3 {
            if session == nil {
                if #available(macOS 26.4, *) {
                    session = TranslationSession(installedSource: source, target: target,
                                                 preferredStrategy: fidelity && attempt == 0 ? .highFidelity : .lowLatency)
                } else {
                    session = TranslationSession(installedSource: source, target: target)
                }
            }
            do {
                let out = try await session!.translate(text).targetText
                if attempt > 0 { session = nil }  // go back to the preferred strategy next time
                return out
            } catch {
                session = nil
                lastError = error
                Log.info("translate \(source.minimalIdentifier)→\(target.minimalIdentifier) attempt \(attempt + 1) failed: \(error)")
                try? await Task.sleep(for: .milliseconds(150 * (attempt + 1)))
            }
        }
        throw lastError!
    }
}

// MARK: - English text-to-speech rendered to PCM buffers

final class Voice {
    let synth = AVSpeechSynthesizer()
    let voice: AVSpeechSynthesisVoice?
    let rate: Float

    static func choices(for language: String) -> [AVSpeechSynthesisVoice] {
        let mandarin = ["zh-CN", "zh-TW"]
        let available = AVSpeechSynthesisVoice.speechVoices().filter {
            let matches = mandarin.contains(language) ? mandarin.contains($0.language) : translationLang($0.language) == translationLang(language)
            return matches && !$0.voiceTraits.contains(.isNoveltyVoice)
                && !$0.identifier.hasPrefix("com.apple.speech.synthesis.voice.")
                && AVSpeechSynthesisVoice(identifier: $0.identifier) != nil
        }
        func rank(_ item: AVSpeechSynthesisVoice) -> (Int, Int, Int, Int, String, String) {
            (classic(item) ? 2 : item.identifier.hasPrefix("com.apple.voice.") ? 0 : 1, item.language == language ? 0 : 1, -item.quality.rawValue,
             item.identifier.contains("super-compact") ? 1 : 0, item.name, item.identifier)
        }
        var seen = Set<String>()
        return available.sorted { rank($0) < rank($1) }.filter {
            seen.insert("\($0.language):\($0.name):\($0.quality.rawValue)").inserted
        }
    }

    static func classic(_ voice: AVSpeechSynthesisVoice) -> Bool {
        voice.identifier.hasPrefix("com.apple.eloquence.")
    }

    init(language: String, name: String?, rate: Double) {
        let all = Self.choices(for: language)
        voice = name.flatMap { selection in
            all.first { $0.identifier == selection } ?? all.first { $0.name.caseInsensitiveCompare(selection) == .orderedSame }
        } ?? all.first ?? AVSpeechSynthesisVoice(language: language)
        self.rate = Float(rate)
    }

    /// Renders `text` to PCM buffers. Completes with all buffers.
    func render(_ text: String) async -> [AVAudioPCMBuffer] {
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = voice
        utterance.rate = AVSpeechUtteranceDefaultSpeechRate * rate
        return await withCheckedContinuation { cont in
            var buffers: [AVAudioPCMBuffer] = []
            var done = false
            synth.write(utterance) { buf in
                guard !done else { return }
                guard let pcm = buf as? AVAudioPCMBuffer, pcm.frameLength > 0 else {
                    done = true; cont.resume(returning: buffers); return
                }
                buffers.append(pcm)
            }
        }
    }
}

func rms(_ buffer: AVAudioPCMBuffer) -> Float {
    guard let ch = buffer.floatChannelData, buffer.frameLength > 0 else { return 0 }
    let n = Int(buffer.frameLength)
    var sum: Float = 0
    for c in 0..<Int(buffer.format.channelCount) {
        let p = ch[c]
        for i in 0..<n { sum += p[i] * p[i] }
    }
    return (sum / Float(n * Int(buffer.format.channelCount))).squareRoot()
}
