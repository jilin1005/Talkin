import AppKit
import AVFoundation
import Foundation
import NaturalLanguage

enum Delivery: String, Codable {
    case idle, noOutput, noListener, resend, translatingFailed, rendering, synthesisFailed, playing, playbackFailed, played

    var failed: Bool {
        switch self {
        case .noOutput, .noListener, .resend, .translatingFailed, .synthesisFailed, .playbackFailed: return true
        default: return false
        }
    }

    func message(device: String?) -> String {
        let target = device ?? L("虚拟麦克风", "virtual microphone")
        switch self {
        case .idle: return ""
        case .noOutput: return L("未播报：请在声音设置中选择虚拟麦克风", "Not played: choose a virtual mic in Audio")
        case .noListener: return L("未播报：请把通话软件的麦克风设为 \(target)，再重发", "Not played: select \(target) as your call mic and resend")
        case .resend: return L("已接入，之前的译文未播报，请重新发送", "Connected. Previous translation not played; please resend")
        case .translatingFailed: return L("翻译失败，请检查双方语言和模型", "Translation failed. Check languages and models")
        case .rendering: return L("正在合成语音…", "Generating speech…")
        case .synthesisFailed: return L("语音合成失败，请切换音色后重试", "Speech failed. Try another voice")
        case .playing: return L("正在向 \(target) 播报", "Playing to \(target)")
        case .playbackFailed: return L("播放失败，请检查 \(target) 后重新开始同传", "Playback failed. Check \(target) and restart")
        case .played: return L("已播放到 \(target)", "Played to \(target)")
        }
    }
}

struct RunConfig {
    var remoteLocale = "en-GB"
    var myLocale = "zh-CN"
    var remoteApp: String?           // only capture this app's audio (e.g. "WeChat")
    var micName: String?
    var outputName: String?          // virtual mic device; default: our driver, else any loopback device
    var noOutput = false
    var voiceName: String?
    var rate = 1.0
    var passthrough = false
    var echoGuard = "auto"           // ignore my mic while the other side talks: auto (unless headphones) | on | off
    var speakOnlyWhenListened = true // don't speak into the virtual mic unless a meeting app is reading it
    var overlay = true
    var translateMe = true
    var fontSize = 20.0
    var remoteFile: String?          // test: feed this file as "their" audio instead of system audio
    var micFile: String?             // test: feed this file as "my" audio instead of the microphone
    var micFileDelay = 2.0

    /// Defaults come from the user's settings; CLI flags override them for this run.
    init(_ a: Args, settings st: Prefs = .shared) {
        remoteLocale = a.string("remote-lang") ?? st.remoteLang
        myLocale = a.string("my-lang") ?? st.myLang
        remoteApp = a.string("app") ?? st.remoteApp
        micName = a.string("mic") ?? st.micName
        outputName = a.string("output") ?? st.outputName
        noOutput = a.bool("no-output")
        voiceName = a.string("voice") ?? st.voiceID(for: remoteLocale)
        rate = a.double("rate", st.rate)
        passthrough = a.bool("no-passthrough") ? false : st.passthrough
        echoGuard = a.bool("no-gate") ? "off" : (a.string("echo-guard") ?? st.echoGuard)
        speakOnlyWhenListened = a.bool("always-speak") ? false : st.speakOnlyWhenListened
        overlay = !a.bool("no-overlay")
        translateMe = a.bool("subtitles-only") ? false : st.translateMe
        fontSize = a.double("font-size", st.fontSize)
        remoteFile = a.string("remote-file")
        micFile = a.string("mic-file")
        micFileDelay = a.double("mic-file-delay", micFileDelay)
    }
}

private final class LanguagePair {
    let remote: Lang
    let mine: Lang
    let remoteASR: StreamTranscriber
    let myASR: StreamTranscriber
    let toMine: Translator
    let toMineFast: Translator
    let toRemote: Translator
    var voice: Voice

    init(remote: String, mine: String, voiceName: String?, rate: Double) {
        self.remote = Lang.of(remote)
        self.mine = Lang.of(mine)
        remoteASR = StreamTranscriber(locale: Locale(identifier: remote))
        myASR = StreamTranscriber(locale: Locale(identifier: mine))
        let source = translationLang(remote), target = translationLang(mine)
        toMine = Translator(from: source, to: target)
        toMineFast = Translator(from: source, to: target, highFidelity: false)
        toRemote = Translator(from: target, to: source)
        voice = Voice(language: remote, name: voiceName, rate: rate)
    }

    func discard() {
        Task { await remoteASR.cancel() }
        Task { await myASR.cancel() }
    }
}

final class Engine {
    let cfg: RunConfig
    let model: OverlayModel
    let log = SessionLog()
    private var pair: LanguagePair
    private var current: LanguagePair { gateLock.withLock { pair } }
    private var stopping = false
    private var closed = false
    private var speechTask: Task<Void, Never>?
    private let sys = SystemAudioCapture()
    private let mic = MicCapture()
    private var output: CallOutput?
    private var speakQueue: AsyncStream<String>.Continuation?

    private let gateLock = NSLock()
    private var translateMic: Bool
    private var lastRemoteLoud = Date.distantPast
    private var lastMicLoud = Date.distantPast
    private var remotePending = false   // volatile text not yet finalized
    private var mePending = false
    private let pauseToCommit = 0.9     // seconds of silence that end a sentence
    private let pauseAfterStop = 0.4    // …or this much if the recognizer already put a full stop
    private var remoteLiveText = ""
    private var meLiveText = ""

    private func shouldCommit(_ pending: Bool, _ text: String, _ silence: TimeInterval) -> Bool {
        guard pending else { return false }
        if silence > pauseToCommit { return true }
        guard let last = text.trimmingCharacters(in: .whitespaces).last else { return false }
        return silence > pauseAfterStop && "。？！.?!".contains(last)
    }
    private var previewBusy = false
    private var lastPreview = Date.distantPast
    private var status: Status
    private let statusLock = NSLock()
    private func update(_ f: (inout Status) -> Void) { statusLock.lock(); f(&status); statusLock.unlock() }
    private var timers: [Timer] = []
    private var gateOn = true               // echo guard currently active
    private var ticks = 0

    init(_ cfg: RunConfig, model: OverlayModel) {
        self.cfg = cfg
        self.model = model
        translateMic = cfg.translateMe
        pair = LanguagePair(remote: cfg.remoteLocale, mine: cfg.myLocale, voiceName: cfg.voiceName, rate: cfg.rate)
        status = Status(pid: getpid(), session: log.id, started: Date(), updated: Date(),
                        remoteSource: "-", micDevice: "-", outputDevice: nil, translateMe: cfg.translateMe,
                        remoteLines: 0, meLines: 0, lastRemote: nil, lastMe: nil, errors: [],
                        remoteLanguage: pair.remote.id, myLanguage: pair.mine.id)
        model.resetForSession(remote: pair.remote, mine: pair.mine, translateMe: cfg.translateMe)
    }

    @MainActor private func connect(_ languages: LanguagePair) {
        languages.remoteASR.onVolatile = { [weak self, weak languages] text in
            Task { @MainActor in
                guard let self, self.pair === languages, !self.stopping else { return }
                self.remoteVolatile(text)
            }
        }
        languages.remoteASR.onFinal = { [weak self, weak languages] text in
            Task { @MainActor in
                guard let self, self.pair === languages, !self.closed else { return }
                self.remoteFinal(text)
            }
        }
        languages.myASR.onVolatile = { [weak self, weak languages] text in
            Task { @MainActor in
                guard let self, self.pair === languages, !self.stopping else { return }
                self.mePending = !text.isEmpty
                self.meLiveText = text
                self.model.meLive = text
            }
        }
        languages.myASR.onFinal = { [weak self, weak languages] text in
            Task { @MainActor in
                guard let self, self.pair === languages, !self.closed else { return }
                self.myFinal(text)
            }
        }
    }

    @MainActor func changeLanguages(remote: String, mine: String) async -> Bool {
        guard !stopping, model.active, !model.switching else { return false }
        model.switching = true
        model.languageError = ""
        defer {
            if !stopping {
                model.switching = false
                writeStatus()
            }
        }
        let source = translationLang(remote), target = translationLang(mine)
        guard await Translator.isInstalled(from: source, to: target),
              await Translator.isInstalled(from: target, to: source) else {
            if !stopping { model.languageError = L("缺少翻译模型，请在使用引导中下载。已保留原语言。", "Download models in Setup Guide. Kept the current languages.") }
            return false
        }
        guard !stopping else { return false }
        let next = LanguagePair(remote: remote, mine: mine, voiceName: Prefs.shared.voiceID(for: remote), rate: Prefs.shared.rate)
        connect(next)
        do {
            try await next.remoteASR.start()
            try await next.myASR.start()
        } catch {
            next.discard()
            if !stopping { model.languageError = L("切换失败，已保留原语言：", "Kept current languages: ") + error.localizedDescription }
            return false
        }
        guard !stopping else { next.discard(); return false }
        let previous = pair
        stopSpeech()
        gateLock.withLock {
            pair = next
            lastRemoteLoud = .distantPast
            lastMicLoud = .distantPast
        }
        remotePending = false
        mePending = false
        remoteLiveText = ""
        meLiveText = ""
        previewBusy = false
        lastPreview = .distantPast
        model.setLanguages(remote: next.remote, mine: next.mine)
        startSpeech()
        previous.discard()
        return true
    }

    @MainActor func changeVoice(identifier: String?, rate: Double) {
        pair.voice = Voice(language: pair.remote.id, name: identifier, rate: rate)
    }

    @MainActor private func stopSpeech() {
        speakQueue?.finish()
        speechTask?.cancel()
        output?.interrupt()
        model.speaking = false
        model.delivery = .idle
    }

    @MainActor private func canPlay() -> Bool {
        model.updateListeners(currentListeners())
        return model.canPlay(requireListener: cfg.speakOnlyWhenListened)
    }

    @MainActor private func startSpeech() {
        let (stream, continuation) = AsyncStream.makeStream(of: String.self)
        speakQueue = continuation
        speechTask = Task { [weak self] in
            for await text in stream {
                guard !Task.isCancelled, let self else { break }
                guard self.canPlay(), let output = self.output else { continue }
                self.model.delivery = .rendering
                let buffers = await self.pair.voice.render(text)
                guard !Task.isCancelled else { break }
                guard !buffers.isEmpty else { self.model.delivery = .synthesisFailed; continue }
                guard self.canPlay() else { continue }
                self.model.delivery = .playing
                self.model.speaking = true
                let played = await output.play(buffers)
                guard !Task.isCancelled else { break }
                self.model.speaking = false
                self.model.delivery = played ? .played : .playbackFailed
            }
        }
    }

    @MainActor func start() async {
        let remoteL = pair.remote, myL = pair.mine
        model.onTranslateChanged = { [weak self] enabled in
            guard let self else { return }
            self.gateLock.withLock { self.translateMic = enabled }
            if !enabled && !self.stopping {
                self.stopSpeech()
                self.startSpeech()
            }
        }
        update { $0.write() }

        // Translation models must be installed (`talkin setup`).
        let myLang = translationLang(cfg.myLocale)
        let remoteLang = translationLang(cfg.remoteLocale)
        let fwd = await Translator.isInstalled(from: remoteLang, to: myLang)
        let back = await Translator.isInstalled(from: myLang, to: remoteLang)
        guard !stopping else { return }
        if !fwd || !back {
            model.languageError = L("\(remoteL.plain)⇄\(myL.plain) 翻译模型未安装：请在菜单栏 → 使用引导 里下载", "\(remoteL.plain)⇄\(myL.plain) translation models aren't installed: download them from the menu bar → Setup Guide")
        }

        // Output (virtual mic). Without it we run subtitles-only and show the English for me to read aloud.
        let outDev = cfg.outputName.flatMap { Devices.find($0, output: true) } ?? (cfg.outputName == nil ? Devices.blackHole() : nil)
        if !cfg.noOutput, cfg.outputName != nil, outDev?.callOutput != true {
            fail(L("译文输出不可用，请改选 BlackHole 2ch 后重新开始同传。", "Invalid output. Select BlackHole 2ch and restart interpreting."))
        }
        if !cfg.noOutput, let outDev, outDev.callOutput {
            do {
                output = try CallOutput(device: outDev)
                update { $0.outputDevice = outDev.name }
                await MainActor.run { model.outputDevice = outDev.name }
            } catch { fail(L("无法打开输出设备 \(outDev.name)：", "Can't open output device \(outDev.name): ") + error.localizedDescription) }
        }

        startSpeech()
        connect(pair)
        do { try await pair.remoteASR.start() } catch { fail(L("\(remoteL.plain)识别启动失败：", "\(remoteL.plain) recognition failed to start: ") + error.localizedDescription) }
        guard !stopping else { pair.discard(); return }
        do { try await pair.myASR.start() } catch { fail(L("\(myL.plain)识别启动失败：", "\(myL.plain) recognition failed to start: ") + error.localizedDescription) }
        guard !stopping else { pair.discard(); return }

        // Their audio.
        sys.onBuffer = { [weak self] b in
            guard let self else { return }
            if rms(b) > 0.008 { self.gateLock.lock(); self.lastRemoteLoud = Date(); self.gateLock.unlock() }
            self.current.remoteASR.feed(b)
        }
        sys.onConnection = { [weak self] failure in
            guard let self, !self.stopping else { return }
            self.model.captureFailure = failure
            if let failure {
                if failure != .temporary { self.model.onStop?() }
            } else {
                let source = self.sys.description_
                self.update { $0.remoteSource = source }
                self.model.source = source == "all system audio" ? L("全部系统声音", "All system audio") : source.replacingOccurrences(of: "audio of ", with: "")
            }
        }
        if let f = cfg.remoteFile {
            update { $0.remoteSource = "file " + (f as NSString).lastPathComponent }
            playFile(f, after: 2) { [weak self] b in self?.sys.onBuffer?(b) }
        } else {
            await sys.start(appName: cfg.remoteApp)
            if let failure = model.captureFailure, failure != .temporary { return }
        }

        guard !stopping else { await sys.stop(); return }
        // My audio.
        let micDev = Devices.microphone(named: cfg.micName)
        mic.onBuffer = { [weak self] b in
            guard let self else { return }
            if self.cfg.passthrough { self.output?.passMic(b) }
            let muted = self.gateLock.withLock {
                !self.translateMic || (self.gateOn && Date().timeIntervalSince(self.lastRemoteLoud) < 0.5)
            }
            if muted || (self.output?.speaking ?? false) {
                if let s = FileSource.silence(like: b) { self.current.myASR.feed(s) }
            } else {
                if rms(b) > 0.01 { self.gateLock.withLock { self.lastMicLoud = Date() } }
                self.current.myASR.feed(b)
            }
        }
        if let f = cfg.micFile {
            update { $0.micDevice = "file " + (f as NSString).lastPathComponent }
            playFile(f, after: cfg.micFileDelay) { [weak self] b in self?.mic.onBuffer?(b) }
        } else if let micDev {
            do {
                try mic.start(device: micDev)
                update { $0.micDevice = micDev.name }
            } catch {
                fail(L("无法打开麦克风，请检查设备和权限：", "Check the microphone and permissions: ") + error.localizedDescription)
            }
        } else {
            fail(L("麦克风不可用，请重新选择真实麦克风。仍可打字发送。", "Choose a connected physical microphone. You can still type."))
        }

        refreshEnvironment()
        await MainActor.run {
            model.source = status.remoteSource == "all system audio" ? L("全部系统声音", "all system audio") : status.remoteSource.replacingOccurrences(of: "audio of ", with: "")
            model.mic = status.micDevice
            model.active = true
            let t1 = Timer.scheduledTimer(timeInterval: 0.3, target: self, selector: #selector(tick), userInfo: nil, repeats: true)
            let t2 = Timer.scheduledTimer(timeInterval: 1.0, target: self, selector: #selector(writeStatus), userInfo: nil, repeats: true)
            timers = [t1, t2]
        }
        Log.info("running: remote=\(status.remoteSource) mic=\(status.micDevice) out=\(status.outputDevice ?? "none") session=\(log.id)")
    }

    /// Every step is time-boxed: a system framework that never returns must not keep a
    /// meeting tool alive (and the transcript unsaved) after the user hits stop.
    @MainActor func shutdown() async {
        stopping = true
        model.onTranslateChanged = nil
        stopSpeech()
        model.switching = false
        timers.forEach { $0.invalidate() }
        let sys = self.sys, mic = self.mic, remoteASR = pair.remoteASR, myASR = pair.myASR
        await step("system audio", 2) { await sys.stop() }
        if cfg.micFile == nil { mic.stop() }
        await step("remote ASR", 2) { await remoteASR.finish() }
        await step("my ASR", 2) { await myASR.finish() }
        try? await Task.sleep(for: .milliseconds(500))   // let the last translations land
        closed = true
        output?.stop()
        saveTranscript()
    }

    func simulateCaptureInterruption() async { await sys.simulateInterruption() }

    /// Idempotent; also called by the exit watchdog.
    func saveTranscript() {
        saveLock.lock(); defer { saveLock.unlock() }
        guard !saved else { return }
        saved = true
        let md = Paths.sessions.appendingPathComponent("\(log.id).md")
        try? SessionLog.markdown(log.url).write(to: md, atomically: true, encoding: .utf8)
        try? FileManager.default.removeItem(at: Paths.status)
        Log.info("stopped; transcript at \(md.path)")
    }
    private let saveLock = NSLock()
    private var saved = false

    private func step(_ name: String, _ seconds: Double, _ body: @escaping @Sendable () async -> Void) async {
        let t0 = Date()
        // Not a task group: withTaskGroup waits for *every* child before returning, so a body
        // stuck in a framework call (it happens: SpeechAnalyzer finish on a silent stream) would
        // make the timeout meaningless. Race two unstructured tasks and take whichever lands first.
        let finished: Bool = await withCheckedContinuation { cont in
            let gate = OnceGate()
            Task { await body(); if gate.claim() { cont.resume(returning: true) } }
            Task { try? await Task.sleep(for: .seconds(seconds)); if gate.claim() { cont.resume(returning: false) } }
        }
        let ms = Int(Date().timeIntervalSince(t0) * 1000)
        Log.info(finished ? "shutdown: \(name) ok (\(ms) ms)" : "shutdown: \(name) timed out after \(ms) ms, skipping")
    }

    /// Streams a file in real time, then keeps sending silence (like a quiet line) so the recognizer finalizes.
    private func playFile(_ path: String, after delay: Double, _ sink: @escaping (AVAudioPCMBuffer) -> Void) {
        Thread.detachNewThread { [weak self] in
            Thread.sleep(forTimeInterval: delay)
            var last: AVAudioPCMBuffer?
            do {
                try FileSource.stream(URL(fileURLWithPath: path), realtime: true) { b in sink(b); last = b }
            } catch { Log.info("file input failed: \(error)") }
            guard let l = last, let s = FileSource.silence(like: l) else { return }
            while self != nil { sink(s); Thread.sleep(forTimeInterval: Double(s.frameLength) / s.format.sampleRate) }
        }
    }

    // MARK: events

    @MainActor private func remoteVolatile(_ t: String) {
        remotePending = !t.isEmpty
        remoteLiveText = t
        model.remoteLive = t
        if t.isEmpty { model.remoteLivePreview = "" }
        guard t.count >= 12, !previewBusy, Date().timeIntervalSince(lastPreview) > 0.7 else { return }
        previewBusy = true
        lastPreview = Date()
        Task { [languages = pair] in
            let zh = try? await languages.toMineFast.translate(t)
            guard pair === languages, !stopping else { return }
            if let zh, model.remoteLive.hasPrefix(t) { model.remoteLivePreview = zh }
            previewBusy = false
        }
    }

    @MainActor private func remoteFinal(_ raw: String) {
        // The recognizer sometimes starts a sentence with the previous one's full stop (". Great.").
        var en = normalizeEnglish(raw).trimmingCharacters(in: .whitespaces)
        while let c = en.first, ".,;:，。、；：".contains(c) { en.removeFirst(); en = en.trimmingCharacters(in: .whitespaces) }
        guard !en.isEmpty else { return }
        Task { [languages = pair] in
            let zh = (try? await languages.toMine.translate(en)) ?? L("（翻译失败）", "(translation failed)")
            guard pair === languages, !closed else { return }
            log.append(Entry(ts: Date(), dir: "remote", src: en, dst: zh))
            update { $0.remoteLines += 1; $0.lastRemote = zh }
            model.add(Line(mine: false, original: en, translated: zh))
        }
    }

    @MainActor private func myFinal(_ zh: String) {
        model.meLive = ""
        guard model.translateMe, !zh.isEmpty else { return }
        Task { [languages = pair] in
            let result = try? await languages.toRemote.translate(zh)
            guard pair === languages, !closed, model.translateMe else { return }
            guard let en = result, !en.isEmpty else { model.delivery = .translatingFailed; return }
            log.append(Entry(ts: Date(), dir: "me", src: zh, dst: en))
            update { $0.meLines += 1; $0.lastMe = en }
            model.add(Line(mine: true, original: zh, translated: en))
            speakQueue?.yield(en)
        }
    }

    /// Typed in the overlay, or posted via `talkin say` / MCP. Text already in the other
    /// side's language is spoken as is; anything else is translated first.
    @MainActor func typed(_ text: String, translate: Bool = true) {
        Task { [languages = pair] in
            var translated = text
            let detected = NLLanguageRecognizer.dominantLanguage(for: text)?.rawValue ?? ""
            let alreadyRemote = translationLang(detected) == translationLang(languages.remote.id)
            if translate && !alreadyRemote {
                guard let t = try? await languages.toRemote.translate(text), !t.isEmpty else {
                    if pair === languages && !stopping { model.delivery = .translatingFailed }
                    return
                }
                translated = t
            }
            guard pair === languages, !stopping else { return }
            let en = translated
            log.append(Entry(ts: Date(), dir: "typed", src: text, dst: en))
            update { $0.meLines += 1; $0.lastMe = en }
            model.add(Line(mine: true, original: text, translated: en))
            speakQueue?.yield(en)
        }
    }

    @objc @MainActor private func tick() {
        for r in Inbox.drain() { typed(r.text, translate: r.translate) }
        gateLock.lock()
        let now = Date()
        let active = now.timeIntervalSince(lastRemoteLoud) < 0.5
        let commitRemote = shouldCommit(remotePending, remoteLiveText, now.timeIntervalSince(lastRemoteLoud))
        let commitMe = shouldCommit(mePending, meLiveText, now.timeIntervalSince(lastMicLoud))
        if commitRemote { remotePending = false }
        if commitMe { mePending = false }
        gateLock.unlock()
        if commitRemote { Task { [recognizer = pair.remoteASR] in await recognizer.forceFinalize() } }
        if commitMe { Task { [recognizer = pair.myASR] in await recognizer.forceFinalize() } }
        if model.remoteActive != active { model.remoteActive = active }
        ticks += 1
        if ticks % 3 == 0 { refreshEnvironment() }
    }

    /// Who is reading the virtual mic, and whether headphones decide the echo guard.
    @MainActor private func refreshEnvironment() {
        let listeners = currentListeners()
        let gate: Bool
        switch cfg.echoGuard {
        case "on": gate = true
        case "off": gate = false
        default: gate = !Devices.headphonesActive()
        }
        gateLock.lock(); gateOn = gate; gateLock.unlock()
        model.updateListeners(listeners)
        if model.echoGuard != gate { model.echoGuard = gate }
    }

    private func currentListeners() -> [String] {
        guard let output else { return [] }
        return Devices.listeners(of: output.device)
    }

    @objc @MainActor private func writeStatus() {
        let on = model.translateMe
        update {
            $0.updated = Date()
            $0.translateMe = on
            $0.remoteLanguage = pair.remote.id
            $0.myLanguage = pair.mine.id
            $0.languageError = model.languageError.isEmpty ? nil : model.languageError
            $0.listeners = model.listeners
            $0.delivery = model.delivery
            $0.write()
        }
    }

    private func fail(_ msg: String) {
        Log.info("WARN: " + msg)
        update { $0.errors.append(msg) }
        Task { @MainActor in self.model.banner = self.model.banner.isEmpty ? msg : self.model.banner + "\n" + msg }
    }
}

/// First caller wins; used to resume a continuation exactly once from racing tasks.
final class OnceGate: @unchecked Sendable {
    private let lock = NSLock()
    private var done = false
    func claim() -> Bool {
        lock.lock(); defer { lock.unlock() }
        if done { return false }
        done = true
        return true
    }
}
