import AppKit
import AVFoundation
import ServiceManagement
import SwiftUI

@MainActor final class SettingsModel: ObservableObject {
    private let p = Prefs.shared
    @Published var remoteApp: String { didSet { p.remoteApp = remoteApp.isEmpty ? nil : remoteApp } }
    @Published var micName: String { didSet { p.micName = micName.isEmpty ? nil : micName } }
    @Published var outputName: String { didSet { p.outputName = outputName.isEmpty ? nil : outputName } }
    @Published var voiceID = ""
    @Published var rate: Double { didSet { p.rate = rate } }
    @Published var passthrough: Bool { didSet { p.passthrough = passthrough } }
    @Published var echoGuard: String { didSet { p.echoGuard = echoGuard } }
    @Published var speakOnlyWhenListened: Bool { didSet { p.speakOnlyWhenListened = speakOnlyWhenListened } }
    @Published var launchAtLogin: Bool { didSet { setLaunchAtLogin(launchAtLogin) } }
    @Published var uiLanguage: String { didSet { p.uiLanguage = uiLanguage } }
    @Published var loginError = ""
    private let synth = AVSpeechSynthesizer()

    init() {
        remoteApp = p.remoteApp ?? ""
        micName = p.micName ?? ""; outputName = p.outputName ?? ""
        rate = p.rate; passthrough = p.passthrough; echoGuard = p.echoGuard
        speakOnlyWhenListened = p.speakOnlyWhenListened
        launchAtLogin = SMAppService.mainApp.status == .enabled
        uiLanguage = p.uiLanguage
    }

    var isBundled: Bool { Bundle.main.bundleURL.pathExtension == "app" }
    /// The language this process is actually showing (fixed at launch).
    let launchedUILanguage = Prefs.shared.uiLanguage
    @Published var voices: [AVSpeechSynthesisVoice] = []

    func refreshVoices(_ language: String) {
        voices = Voice.choices(for: language)
        voiceID = voices.first { $0.identifier == p.voiceID(for: language) }?.identifier ?? ""
    }

    func applyVoice(_ language: String) {
        let selection = voiceID.isEmpty ? nil : voiceID
        p.setVoiceID(selection, for: language)
        AppController.shared?.engine?.changeVoice(identifier: selection, rate: rate)
    }

    func preview(_ remoteLang: String) {
        let u = AVSpeechUtterance(string: OnboardingModel.samples[translationLang(remoteLang)] ?? "Hello")
        u.voice = Voice(language: remoteLang, name: voiceID, rate: rate).voice
        u.rate = AVSpeechUtteranceDefaultSpeechRate * Float(rate)
        synth.stopSpeaking(at: .immediate)
        synth.speak(u)
    }

    private func setLaunchAtLogin(_ on: Bool) {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            loginError = ""
        } catch { loginError = error.localizedDescription }
    }
}

enum SettingsTab: Hashable { case general, audio, subtitles, shortcuts, records, advanced }

struct SettingsView: View {
    @Bindable var overlay: OverlayModel
    @StateObject private var s = SettingsModel()

    var body: some View {
        VStack(spacing: 12) {
            Picker(L("设置", "Settings"), selection: $overlay.settingsTab) {
                Text(L("通用", "General")).tag(SettingsTab.general)
                Text(L("语言与声音", "Audio")).tag(SettingsTab.audio)
                Text(L("字幕", "Subtitles")).tag(SettingsTab.subtitles)
                Text(L("快捷键", "Shortcuts")).tag(SettingsTab.shortcuts)
                Text(L("会议记录", "Transcripts")).tag(SettingsTab.records)
                Text(L("高级", "Advanced")).tag(SettingsTab.advanced)
            }.labelsHidden().pickerStyle(.segmented).padding(.horizontal, 18)
            Group {
                switch overlay.settingsTab {
                case .general: general
                case .audio: audio
                case .subtitles: subtitles
                case .shortcuts: ShortcutSettings()
                case .records: records
                case .advanced: advanced
                }
            }.frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .padding(20)
        .frame(width: 720, height: 540)
    }

    private var general: some View {
        Form {
            HStack(spacing: 14) {
                BrandMark(size: 56)
                VStack(alignment: .leading, spacing: 2) {
                    Text(L("Talkin", "Talkin")).font(.system(size: 16, weight: .semibold))
                    Text(L("版本 \(version) · 识别、翻译、发音都在本机完成", "Version \(version) · recognition, translation and speech all on this Mac")).font(.system(size: 12)).foregroundStyle(.secondary)
                }
            }
            .padding(.bottom, 8)
            if s.isBundled {
                Toggle(L("登录时启动（只在菜单栏，不自动开始同传）", "Open at login (menu bar only; doesn't start interpreting)"), isOn: $s.launchAtLogin)
                if !s.loginError.isEmpty { Text(s.loginError).font(.caption).foregroundStyle(.orange) }
            }
            Toggle(L("只在会议软件使用虚拟麦克风时播报译文", "Only speak translations while a meeting app is using the virtual microphone"), isOn: $s.speakOnlyWhenListened)
            Text(L("避免没进会议时，把身边的说话声也翻译并播出去。", "So that talk around you isn't translated and spoken before you've joined a meeting.")).font(.caption).foregroundStyle(.secondary)
            Picker(L("界面语言", "Interface language"), selection: $s.uiLanguage) {
                Text(L("跟随系统", "Same as macOS")).tag("auto")
                Text("中文").tag("zh")
                Text("English").tag("en")
            }
            if s.uiLanguage != s.launchedUILanguage {
                HStack {
                    Text(L("重新打开Talkin后生效", "Takes effect when Talkin reopens")).font(.caption).foregroundStyle(.secondary)
                    Spacer()
                    if s.isBundled { Button(L("立即重新打开", "Reopen Now")) { AppController.shared?.relaunch() } }
                }
            }
            Button(L("重新打开使用引导…", "Open Setup Guide…")) { AppController.shared?.showOnboardingWindow() }
        }
        .formStyle(.grouped)
    }

    private var audio: some View {
        Form {
            Section(L("语言", "Languages")) {
                Picker(L("我说", "I speak"), selection: Binding(get: { overlay.myID }, set: { overlay.onLanguages?(overlay.remoteID, $0) })) { ForEach(Lang.all) { Text($0.name).tag($0.id) } }
                Picker(L("对方说", "They speak"), selection: Binding(get: { overlay.remoteID }, set: { overlay.onLanguages?($0, overlay.myID) })) { ForEach(Lang.all) { Text($0.name).tag($0.id) } }
                if overlay.switching { Text(L("正在切换语言…", "Switching languages…")) }
                if !overlay.languageError.isEmpty { Text(overlay.languageError).foregroundStyle(.orange) }
            }
            .disabled(overlay.switching || overlay.starting)
            voiceSection
            Section(L("音频设备与原声（下次开始时生效）", "Devices and original audio (next session)")) {
                Picker(L("只听这个软件", "Listen to"), selection: $s.remoteApp) {
                    Text(L("全部系统声音", "All system audio")).tag("")
                    ForEach(runningApps(), id: \.self) { Text($0).tag($0) }
                }
                Picker(L("我的麦克风", "My microphone"), selection: $s.micName) {
                    Text(L("自动（系统默认，跳过虚拟麦克风）", "Automatic (system default, skipping virtual devices)")).tag("")
                    ForEach(Devices.inputs(), id: \.uid) { Text($0.name).tag($0.name) }
                }
                Picker(L("译文送到", "Send translation to"), selection: $s.outputName) {
                    Text(L("自动（虚拟麦克风）", "Automatic (virtual microphone)")).tag("")
                    ForEach(Devices.outputs(), id: \.uid) { Text($0.name).tag($0.name) }
                }
                Toggle(L("同时送出我的原声（播报译文时自动压低）", "Also send my own voice (ducked while the translation plays)"), isOn: $s.passthrough)
                Picker(L("回声保护", "Echo guard"), selection: $s.echoGuard) {
                    Text(L("自动（外放时开，戴耳机时关）", "Automatic (on with speakers, off with headphones)")).tag("auto")
                    Text(L("一直开", "Always on")).tag("on")
                    Text(L("一直关", "Always off")).tag("off")
                }
            }
        }
        .formStyle(.grouped)
    }

    private var voiceSection: some View {
        Section(L("译文语音", "Translation voice")) {
            Picker(L("语音", "Voice"), selection: Binding(get: { s.voiceID }, set: { s.voiceID = $0; s.applyVoice(overlay.remoteID) })) {
                Text(L("自动", "Automatic") + " · " + (s.voices.first?.name ?? overlay.remoteName)).tag("")
                ForEach(s.voices, id: \.identifier) { voice in
                    let quality = voice.quality == .premium ? "Premium" : voice.quality == .enhanced ? "Enhanced" : L("标准", "Standard")
                    Text("\(voice.name) · \(voice.language) · \(quality)").tag(voice.identifier)
                }
            }
            HStack {
                Text(L("语速", "Rate"))
                Slider(value: $s.rate, in: 0.7...1.3, step: 0.05) { editing in
                    if !editing { s.applyVoice(overlay.remoteID) }
                }
                Text(String(format: "%.2f×", s.rate)).monospacedDigit().frame(width: 50)
                Button(L("试听", "Preview")) { s.preview(overlay.remoteID) }
            }
            Text(L("更多音色：系统设置 → 辅助功能 → 朗读与语音。下载增强或优质语音后切回此处。", "Download Enhanced or Premium voices in System Settings → Accessibility → Read & Speak, then return here."))
                .font(.caption).foregroundStyle(.secondary)
        }
        .disabled(overlay.switching)
        .onChange(of: overlay.remoteID, initial: true) { s.refreshVoices(overlay.remoteID) }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in s.refreshVoices(overlay.remoteID) }
    }

    private var subtitles: some View {
        Form {
            OverlayAppearance(model: overlay).padding(.vertical, 4)
            Toggle(L("紧凑模式（只显示对方最新一句）", "Compact mode (latest incoming caption)"), isOn: $overlay.compact)
            Toggle(L("翻译我的话", "Translate me"), isOn: $overlay.translateMe)
            Button(L("显示字幕窗", "Show Subtitles")) { AppController.shared?.showPanel() }
        }
        .formStyle(.grouped)
    }

    private var records: some View {
        let list = SessionLog.list().reversed().filter { !SessionLog.read($0).isEmpty }.prefix(30)
        return VStack(alignment: .leading, spacing: 10) {
            Text(L("每次同传自动保存双语对照文字记录，不保存录音。", "Every session is saved as a bilingual text transcript. No audio is recorded.")).font(.system(size: 12)).foregroundStyle(.secondary)
            List(Array(list), id: \.self) { url in
                HStack {
                    Text(prettyDate(url)).monospacedDigit()
                    Text(L("\(SessionLog.read(url).count) 句", "\(SessionLog.read(url).count) lines")).foregroundStyle(.secondary)
                    Spacer()
                    Button(L("打开", "Open")) { open(url) }
                }
            }
            HStack {
                Text(Paths.sessions.path).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                Spacer()
                Button(L("打开记录文件夹", "Open Folder")) { NSWorkspace.shared.open(Paths.sessions) }
            }
        }
    }

    private var advanced: some View {
        let exe = (Bundle.main.executableURL ?? URL(fileURLWithPath: CommandLine.arguments[0])).resolvingSymlinksInPath().path
        let link = "ln -sf \"\(exe)\" \"$(brew --prefix 2>/dev/null || echo /usr/local)/bin/talkin\""
        let mcp = """
        {
          "mcpServers": {
            "talkin": { "command": "\(exe)", "args": ["mcp"] }
          }
        }
        """
        return Form {
            Section(L("命令行 talkin", "Command line: talkin")) {
                Text(L("在终端运行下面这行，就能使用 talkin start / stop / status / say / transcript 等命令。", "Run this line in Terminal to get talkin start / stop / status / say / transcript and friends.")).font(.caption).foregroundStyle(.secondary)
                copyRow(link)
            }
            Section(L("MCP（让 AI 助手读取会议记录、控制同传）", "MCP (let AI assistants read transcripts and control interpreting)")) {
                Text(L("默认只读；要让 AI 启停同传或替你发言，在 args 里加 \"--allow-write\"。", "Read-only by default; add \"--allow-write\" to args to let the AI start/stop interpreting or speak for you.")).font(.caption).foregroundStyle(.secondary)
                copyRow(mcp)
            }
        }
        .formStyle(.grouped)
    }

    private func copyRow(_ text: String) -> some View {
        HStack(alignment: .top) {
            Text(text).font(.system(size: 11, design: .monospaced)).textSelection(.enabled)
            Spacer()
            Button(L("复制", "Copy")) {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(text, forType: .string)
            }
        }
    }

    private func open(_ url: URL) {
        let md = url.deletingPathExtension().appendingPathExtension("md")
        try? SessionLog.markdown(url).write(to: md, atomically: true, encoding: .utf8)
        NSWorkspace.shared.open(md)
    }

    private func prettyDate(_ url: URL) -> String {
        let id = url.deletingPathExtension().lastPathComponent
        let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd_HHmmss"
        let out = DateFormatter(); out.dateFormat = L("yyyy年M月d日 HH:mm", "MMM d, yyyy HH:mm")
        return f.date(from: id).map(out.string(from:)) ?? id
    }

    private func runningApps() -> [String] {
        let names = NSWorkspace.shared.runningApplications
            .filter { $0.activationPolicy == .regular && $0.bundleIdentifier != Bundle.main.bundleIdentifier }
            .compactMap(\.localizedName)
        var all = Set(names)
        if !s.remoteApp.isEmpty { all.insert(s.remoteApp) }
        return all.sorted()
    }
}
