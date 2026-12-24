import AVFoundation
import CoreAudio
import Foundation
import ScreenCaptureKit

// MARK: - What the other side says: system audio via ScreenCaptureKit

enum CaptureFailure: Equatable {
    case permission, userStopped, temporary, unavailable

    static func classify(_ error: Error) -> Self {
        let failure = error as NSError
        if failure.domain == "talkin", failure.code == 2 { return .temporary }
        guard failure.domain == SCStreamErrorDomain else { return .unavailable }
        switch SCStreamError.Code(rawValue: failure.code) {
        case .userDeclined, .missingEntitlements: return .permission
        case .userStopped: return .userStopped
        case .failedApplicationConnectionInvalid, .failedApplicationConnectionInterrupted, .noDisplayList, .internalError: return .temporary
        default: return .unavailable
        }
    }

    func retryDelay(after attempt: Int) -> Duration? {
        guard self == .temporary, (0..<3).contains(attempt) else { return nil }
        return .seconds(1 << attempt)
    }
}

final class SystemAudioCapture: NSObject, SCStreamOutput, SCStreamDelegate {
    var onBuffer: ((AVAudioPCMBuffer) -> Void)?
    @MainActor var onConnection: ((CaptureFailure?) -> Void)?
    @MainActor private var stream: SCStream?
    @MainActor private var recovery: Task<Void, Never>?
    private let queue = DispatchQueue(label: "talkin.sysaudio", qos: .userInteractive)
    private(set) var description_ = "system audio"
    @MainActor private var appName: String?
    @MainActor private var stopping = false
    private let hasAccess: () -> Bool

    init(hasAccess: @escaping () -> Bool = CGPreflightScreenCaptureAccess) {
        self.hasAccess = hasAccess
        super.init()
    }

    /// - Parameter appName: if set, only capture audio from apps whose name contains it (e.g. "WeChat").
    @MainActor func start(appName: String?) async {
        self.appName = appName
        await connect(attempt: 0)
    }

    @MainActor private func connect(attempt: Int) async {
        guard !stopping, !Task.isCancelled else { return }
        guard hasAccess() else {
            onConnection?(.permission)
            return
        }
        do {
            try await beginCapture()
            if !stopping { onConnection?(nil) }
        } catch {
            handle(error, attempt: attempt)
        }
    }

    @MainActor private func beginCapture() async throws {
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: false)
        guard !stopping else { return }
        guard let display = content.displays.first else {
            throw NSError(domain: "talkin", code: 2, userInfo: [NSLocalizedDescriptionKey: "no display for ScreenCaptureKit"])
        }
        let filter: SCContentFilter
        if let appName {
            let apps = content.applications.filter {
                $0.applicationName.localizedCaseInsensitiveContains(appName) || $0.bundleIdentifier.localizedCaseInsensitiveContains(appName)
            }
            guard !apps.isEmpty else {
                throw NSError(domain: "talkin", code: 3, userInfo: [NSLocalizedDescriptionKey: "no running app matches '\(appName)'"])
            }
            filter = SCContentFilter(display: display, including: apps, exceptingWindows: [])
            description_ = "audio of " + apps.map(\.applicationName).joined(separator: ", ")
        } else {
            filter = SCContentFilter(display: display, excludingApplications: [], exceptingWindows: [])
            description_ = "all system audio"
        }
        let cfg = SCStreamConfiguration()
        cfg.capturesAudio = true
        cfg.excludesCurrentProcessAudio = true
        cfg.sampleRate = 48000
        cfg.channelCount = 1
        cfg.width = 2
        cfg.height = 2
        cfg.minimumFrameInterval = CMTime(value: 1, timescale: 1)
        cfg.queueDepth = 3
        let s = SCStream(filter: filter, configuration: cfg, delegate: self)
        try s.addStreamOutput(self, type: .audio, sampleHandlerQueue: queue)
        try await s.startCapture()
        guard !stopping else { try? await s.stopCapture(); return }
        stream = s
    }

    @MainActor func stop() async {
        stopping = true
        recovery?.cancel()
        let current = stream
        stream = nil
        try? await current?.stopCapture()
    }

    func stream(_ stream: SCStream, didOutputSampleBuffer sb: CMSampleBuffer, of type: SCStreamOutputType) {
        guard type == .audio, sb.isValid, let pcm = sb.pcmBuffer() else { return }
        onBuffer?(pcm)
    }

    func stream(_ stream: SCStream, didStopWithError error: Error) {
        Task { @MainActor [weak self] in
            guard let self, self.stream === stream else { return }
            self.stream = nil
            self.handle(error, attempt: 0)
        }
    }

    @MainActor func simulateInterruption() async {
        guard let s = stream else { return }
        try? await s.stopCapture()
        stream(s, didStopWithError: NSError(domain: SCStreamErrorDomain, code: SCStreamError.Code.userStopped.rawValue))
    }

    @MainActor private func handle(_ error: Error, attempt: Int) {
        guard !stopping else { return }
        let reason = CaptureFailure.classify(error)
        Log.info("system audio: \(reason), code=\((error as NSError).code), attempt=\(attempt)")
        guard let delay = reason.retryDelay(after: attempt) else {
            onConnection?(reason == .temporary ? .unavailable : reason)
            return
        }
        onConnection?(.temporary)
        recovery = Task { @MainActor [weak self] in
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled else { return }
            await self?.connect(attempt: attempt + 1)
        }
    }
}

extension CMSampleBuffer {
    func pcmBuffer() -> AVAudioPCMBuffer? {
        guard let desc = formatDescription,
              var asbd = CMAudioFormatDescriptionGetStreamBasicDescription(desc)?.pointee,
              let fmt = AVAudioFormat(streamDescription: &asbd) else { return nil }
        let frames = AVAudioFrameCount(numSamples)
        guard frames > 0, let buf = AVAudioPCMBuffer(pcmFormat: fmt, frameCapacity: frames) else { return nil }
        buf.frameLength = frames
        let st = CMSampleBufferCopyPCMDataIntoAudioBufferList(self, at: 0, frameCount: Int32(frames), into: buf.mutableAudioBufferList)
        return st == noErr ? buf : nil
    }
}

// MARK: - What I say: microphone

final class MicCapture {
    let engine = AVAudioEngine()
    private var tapped = false
    var onBuffer: ((AVAudioPCMBuffer) -> Void)?

    func start(device: AudioDevice?) throws {
        let input = engine.inputNode
        if let device { try input.auAudioUnit.setDeviceID(device.id) }
        let fmt = input.outputFormat(forBus: 0)
        guard fmt.sampleRate > 0 else {
            throw NSError(domain: "talkin", code: 4, userInfo: [NSLocalizedDescriptionKey: "microphone unavailable (permission denied?)"])
        }
        input.installTap(onBus: 0, bufferSize: 2048, format: fmt) { [weak self] buf, _ in self?.onBuffer?(buf) }
        tapped = true
        engine.prepare()
        try engine.start()
    }

    func stop() {
        guard tapped else { return }
        engine.inputNode.removeTap(onBus: 0)
        tapped = false
        engine.stop()
    }
}

// MARK: - What the other side hears: virtual mic (BlackHole) fed with my voice + English TTS

final class CallOutput {
    let engine = AVAudioEngine()
    let tts = AVAudioPlayerNode()
    let mic = AVAudioPlayerNode()
    private static let format = AVAudioFormat(standardFormatWithSampleRate: 48000, channels: 1)!
    let device: AudioDevice
    var micVolume: Float = 1.0
    var duckVolume: Float = 0.15

    private var micConverter: AVAudioConverter?
    private var ttsConverters: [String: AVAudioConverter] = [:]
    private let lock = NSLock()
    private var micQueuedFrames: Int64 = 0
    private var playing = false
    private(set) var speaking: Bool {
        get { lock.withLock { playing } }
        set { lock.withLock { playing = newValue } }
    }

    init(device: AudioDevice) throws {
        self.device = device
        try engine.outputNode.auAudioUnit.setDeviceID(device.id)
        engine.attach(tts)
        engine.attach(mic)
        engine.connect(tts, to: engine.mainMixerNode, format: Self.format)
        engine.connect(mic, to: engine.mainMixerNode, format: Self.format)
        engine.prepare()
        try engine.start()
        tts.play()
        mic.play()
    }

    /// Pass my live voice through to the call. Drops audio if the queue grows (clock drift).
    func passMic(_ buffer: AVAudioPCMBuffer) {
        guard let out = Self.convert(buffer, cache: &micConverter) else { return }
        lock.lock()
        if micQueuedFrames > Int64(Self.format.sampleRate * 0.4) { lock.unlock(); return }
        micQueuedFrames += Int64(out.frameLength)
        lock.unlock()
        mic.scheduleBuffer(out) { [weak self] in
            guard let self else { return }
            self.lock.lock(); self.micQueuedFrames -= Int64(out.frameLength); self.lock.unlock()
        }
    }

    /// Plays TTS buffers into the call; returns when playback finishes.
    @MainActor func play(_ buffers: [AVAudioPCMBuffer]) async -> Bool {
        let converted = buffers.compactMap { b -> AVAudioPCMBuffer? in
            let key = b.format.description
            var c = ttsConverters[key]
            defer { ttsConverters[key] = c }
            return Self.convert(b, cache: &c)
        }
        guard converted.contains(where: { rms($0) > 0.00001 }), !Task.isCancelled, engine.isRunning, tts.isPlaying else { return false }
        speaking = true
        mic.volume = duckVolume
        await withCheckedContinuation { (completion: CheckedContinuation<Void, Never>) in
            for buffer in converted.dropLast() { tts.scheduleBuffer(buffer, completionHandler: nil) }
            tts.scheduleBuffer(converted[converted.count - 1], completionCallbackType: .dataPlayedBack) { _ in completion.resume() }
        }
        guard !Task.isCancelled else { return false }
        mic.volume = micVolume
        speaking = false
        return engine.isRunning && tts.isPlaying
    }

    @MainActor func interrupt() {
        guard speaking else { return }
        tts.stop()
        mic.volume = micVolume
        speaking = false
        if engine.isRunning { tts.play() }
    }

    func stop() { engine.stop() }

    static func convert(_ buffer: AVAudioPCMBuffer, cache: inout AVAudioConverter?) -> AVAudioPCMBuffer? {
        if buffer.format == format { return buffer }
        if cache == nil || cache?.inputFormat != buffer.format {
            cache = AVAudioConverter(from: buffer.format, to: format)
        }
        guard let conv = cache else { return nil }
        let cap = AVAudioFrameCount(Double(buffer.frameLength) * format.sampleRate / buffer.format.sampleRate + 64)
        guard let out = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: cap) else { return nil }
        var consumed = false
        var err: NSError?
        conv.convert(to: out, error: &err) { _, status in
            if consumed { status.pointee = .noDataNow; return nil }
            consumed = true; status.pointee = .haveData; return buffer
        }
        return err == nil && out.frameLength > 0 ? out : nil
    }
}

// MARK: - Audio file → buffers in (optionally) real time, for tests and replays

enum FileSource {
    static func stream(_ url: URL, realtime: Bool, chunk: AVAudioFrameCount = 4800, _ body: (AVAudioPCMBuffer) -> Void) throws {
        let file = try AVAudioFile(forReading: url)
        let fmt = file.processingFormat
        while file.framePosition < file.length {
            guard let buf = AVAudioPCMBuffer(pcmFormat: fmt, frameCapacity: chunk) else { break }
            try file.read(into: buf, frameCount: min(chunk, AVAudioFrameCount(file.length - file.framePosition)))
            if buf.frameLength == 0 { break }
            body(buf)
            if realtime { Thread.sleep(forTimeInterval: Double(buf.frameLength) / fmt.sampleRate) }
        }
    }

    /// A buffer of silence, used to keep the recognizer's timeline moving while gated.
    static func silence(like b: AVAudioPCMBuffer) -> AVAudioPCMBuffer? {
        guard let s = AVAudioPCMBuffer(pcmFormat: b.format, frameCapacity: b.frameLength) else { return nil }
        s.frameLength = b.frameLength
        let abl = UnsafeMutableAudioBufferListPointer(s.mutableAudioBufferList)
        for buf in abl { if let d = buf.mData { memset(d, 0, Int(buf.mDataByteSize)) } }
        return s
    }
}
