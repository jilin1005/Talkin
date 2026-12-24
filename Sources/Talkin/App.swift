import AppKit
import ServiceManagement
import SwiftUI

/// The long-lived menu bar app. Sessions (Engine instances) start and stop inside it; the
/// subtitle panel and the model outlive them. `talkin run` uses the same controller with
/// `quitWhenSessionEnds` so CLI-started sessions still exit when they end.
@MainActor final class AppController: NSObject, NSMenuDelegate, NSWindowDelegate {
    static var shared: AppController!

    let model = OverlayModel()
    private let shortcuts = Shortcuts.shared
    private(set) var engine: Engine?
    private var panel: OverlayPanel!
    private var statusItem: NSStatusItem!
    private var quitWhenSessionEnds = false
    private var timers: [Timer] = []
    private var signalSources: [DispatchSourceSignal] = []
    private var iconAnimation = MenuBarIcon.Animation()
    private var menuOpen = false
    private var onboardingWindow: NSWindow?
    private var settingsWindow: NSWindow?
    private var stopping = false

    func launch(start cfg: RunConfig?, quitWhenSessionEnds: Bool, showOnboarding: Bool) {
        Self.shared = self
        self.quitWhenSessionEnds = quitWhenSessionEnds
        AppInstance.claim()
        panel = OverlayPanel(model: model)
        syncLanguages()
        model.onLanguages = { [weak self] remote, mine in self?.pickLanguages(remote: remote, mine: mine) }
        model.onStart = { [weak self] in self?.startFromSettings() }
        model.onRelaunch = { [weak self] in self?.relaunch() }
        model.onType = { [weak self] t in self?.engine?.typed(t) }
        model.onStop = { [weak self] in self?.stopSession() }
        model.onHide = { [weak self] in self?.panel.orderOut(nil) }
        model.onAudioSettings = { [weak self] in
            self?.model.settingsTab = .audio
            self?.showSettingsWindow()
        }

        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        statusItem.button?.image = MenuBarIcon.idle
        statusItem.button?.toolTip = "Talkin"
        let menu = NSMenu()
        menu.delegate = self
        statusItem.menu = menu
        shortcuts.perform = { [weak self] action in self?.performQuickAction(action) }
        if !quitWhenSessionEnds { shortcuts.activate() }

        timers.append(Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.pollControl() }
        })
        timers.append(Timer.scheduledTimer(withTimeInterval: 0.12, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.animateIcon() }
        })
        installSignals()

        if let cfg { startSession(cfg) }
        if showOnboarding { showOnboardingWindow() }
    }

    // MARK: sessions

    func startSession(_ cfg: RunConfig) {
        guard engine == nil, !stopping else { return }
        if cfg.remoteFile == nil && !CGPreflightScreenCaptureAccess() {
            model.captureFailure = .permission
            Log.info("Screen capture permission unavailable; no capture started")
            if cfg.overlay { showPanel() }
            if quitWhenSessionEnds && !cfg.overlay { quit() }
            return
        }
        let e = Engine(cfg, model: model)
        engine = e
        model.starting = true
        if cfg.overlay { showPanel() }
        Task {
            await e.start()
            if engine === e { model.starting = false }
        }
    }

    func startFromSettings() { startSession(RunConfig(Args([]))) }

    /// Time-boxed: whatever the frameworks do, the transcript is saved and the app is usable
    /// again within 6 s.
    func stopSession(then: (() -> Void)? = nil) {
        guard let e = engine, !stopping else { then?(); return }
        stopping = true
        var finished = false
        let finish = { [weak self] in
            guard let self, !finished else { return }
            finished = true
            e.saveTranscript()
            self.engine = nil
            self.stopping = false
            self.model.active = false
            self.model.speaking = false
            self.model.remoteActive = false
            self.model.listeners = []
            self.model.starting = false
            self.model.banner = ""
            self.syncLanguages()
            if self.quitWhenSessionEnds { self.quit() }
            then?()
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 6) {
            if !finished { Log.info("shutdown watchdog fired") }
            MainActor.assumeIsolated { finish() }
        }
        Task {
            await e.shutdown()
            finish()
        }
    }

    func quit() {
        if engine != nil, !quitWhenSessionEnds {
            stopSession { [weak self] in self?.quit() }
            return
        }
        AppInstance.release()
        exit(0)
    }

    /// Settings → interface language → "Reopen Now": start a fresh copy of the bundle once this
    /// one has gone (the instance lock would otherwise hand the launch back to us).
    func relaunch() {
        let bundle = Bundle.main.bundleURL.path
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/sh")
        p.arguments = ["-c", "sleep 1.5; /usr/bin/open -n \"$0\"", bundle]
        try? p.run()
        quitWhenSessionEnds = true
        if engine == nil { quit() } else { stopSession() }
    }

    func showPanel() {
        panel.orderFrontRegardless()
    }

    // MARK: CLI / MCP control channel

    private func pollControl() {
        for r in Control.drain() {
            switch r.cmd {
            case "start": startSession(RunConfig(Args(r.args)))
            case "stop": stopSession()
            case "show": showPanel()
            case "onboarding": showOnboardingWindow()
            case "settings": showSettingsWindow()
            case "languages" where r.args.count == 2: pickLanguages(remote: r.args[0], mine: r.args[1])
            case "quit": quit()
            default: Log.info("unknown control command \(r.cmd)")
            }
        }
    }

    private func installSignals() {
        for sig in [SIGINT, SIGTERM] {
            signal(sig, SIG_IGN)
            let src = DispatchSource.makeSignalSource(signal: sig, queue: .main)
            src.setEventHandler { [weak self] in
                MainActor.assumeIsolated {
                    guard let self else { return }
                    // A signal means "go away now": end the session, then exit either way.
                    self.quitWhenSessionEnds = true
                    if self.engine == nil { self.quit() } else { self.stopSession() }
                }
            }
            src.resume()
            signalSources.append(src)
        }
        let usr1 = DispatchSource.makeSignalSource(signal: SIGUSR1, queue: .main)
        signal(SIGUSR1, SIG_IGN)
        usr1.setEventHandler { [weak self] in Task { await self?.engine?.simulateCaptureInterruption() } }
        usr1.resume()
        signalSources.append(usr1)
    }

    // MARK: menu bar icon

    private func animateIcon() {
        let icon = iconAnimation.next(active: engine != nil && !stopping,
                                      speech: model.remoteActive || model.speaking || !model.meLive.isEmpty,
                                      reduceMotion: NSWorkspace.shared.accessibilityDisplayShouldReduceMotion)
        if statusItem.button?.image !== icon { statusItem.button?.image = icon }
        let warn = model.captureFailure != nil || !model.banner.isEmpty
        statusItem.button?.title = warn ? " !" : ""
    }

    // MARK: menu

    nonisolated func menuNeedsUpdate(_ menu: NSMenu) {
        MainActor.assumeIsolated { if !menuOpen { rebuild(menu) } }
    }

    nonisolated func menuWillOpen(_ menu: NSMenu) {
        MainActor.assumeIsolated { menuOpen = true }
    }

    nonisolated func menuDidClose(_ menu: NSMenu) {
        MainActor.assumeIsolated { menuOpen = false }
    }

    private func rebuild(_ menu: NSMenu) {
        menu.removeAllItems()
        menu.autoenablesItems = false
        let busy = model.starting || stopping || model.switching
        let running = engine != nil
        let status: String
        if stopping { status = L("保存中", "Saving") }
        else if model.starting { status = L("启动中", "Starting") }
        else if model.switching { status = L("切换中", "Switching") }
        else if model.captureFailure == .permission { status = L("等待授权", "Access needed") }
        else { status = running ? L("同传中", "Live") : L("待机", "Ready") }
        menu.addItem(.sectionHeader(title: "\(status)  ·  \(model.remoteName) → \(model.myName)"))
        let session = quickItem(.session, running ? L("结束同传并保存", "Stop and save") : L("开始同传", "Start interpreting"),
                                symbol: running ? "stop.fill" : "play.fill")
        session.isEnabled = !stopping
        menu.addItem(session)
        menu.addItem(quickItem(.panel, panel.isVisible ? L("隐藏字幕窗", "Hide captions") : L("显示字幕窗", "Show captions")))
        let translate = quickItem(.translate, symbol: model.translateMe ? "mic.fill" : "mic.slash")
        translate.state = model.translateMe ? .on : .off
        translate.toolTip = L("只控制麦克风翻译，不会静音原声。", "Controls translation only. Does not mute original audio.")
        menu.addItem(translate)
        if running {
            let route = model.outputDevice.map { device in
                model.listeners.isEmpty ? L("未接入：", "Not connected: ") + device
                    : L("译文输出：", "Output: ") + model.listeners.joined(separator: ", ")
            } ?? L("仅字幕 · 无虚拟麦克风", "Captions only · no virtual mic")
            menu.addItem(.sectionHeader(title: route))
        }
        menu.addItem(.separator())
        let remote = langMenu(L("对方说", "They speak"), current: model.remoteID, tag: 1)
        let mine = langMenu(L("我说", "I speak"), current: model.myID, tag: 2)
        let swap = quickItem(.swap)
        let presets = item(L("语言预设", "Language presets"), nil, symbol: "bookmark")
        let pairs = NSMenu()
        for (action, pair) in [(QuickAction.firstPair, shortcuts.preferences.first), (.secondPair, shortcuts.preferences.second)] {
            let option = quickItem(action, pair.title)
            if pair.remote == model.remoteID && pair.mine == model.myID { option.state = .on }
            pairs.addItem(option)
        }
        pairs.addItem(.separator())
        pairs.addItem(item(L("编辑预设与快捷键…", "Edit presets and shortcuts…"), #selector(menuShortcuts), symbol: "keyboard"))
        presets.submenu = pairs
        for choice in [remote, mine, swap, presets] {
            choice.isEnabled = !busy
            menu.addItem(choice)
        }
        menu.addItem(appMenu())
        menu.addItem(.separator())
        let captions = item(L("字幕工具", "Caption tools"), nil, symbol: "textformat.size")
        let tools = NSMenu()
        let compact = quickItem(.compact)
        compact.state = model.compact ? .on : .off
        tools.addItem(compact)
        let original = item(L("显示原文", "Show originals"), #selector(menuOriginal))
        original.state = model.showOriginal ? .on : .off
        tools.addItem(original)
        tools.addItem(quickItem(.clear))
        tools.addItem(.separator())
        tools.addItem(item(L("字幕外观…", "Appearance…"), #selector(menuAppearance), symbol: "paintpalette"))
        captions.submenu = tools
        menu.addItem(captions)
        menu.addItem(recordsMenu())
        menu.addItem(item(L("快捷键…", "Shortcuts…"), #selector(menuShortcuts), symbol: "keyboard"))
        menu.addItem(item(L("设置…", "Settings…"), #selector(menuSettings), ",", symbol: "gearshape"))
        menu.addItem(item(L("使用引导…", "Setup Guide…"), #selector(menuOnboarding), symbol: "questionmark.circle"))
        menu.addItem(.separator())
        menu.addItem(item(L("退出 Talkin", "Quit Talkin"), #selector(menuQuit), "q", symbol: "power"))
    }

    private func item(_ title: String, _ selector: Selector?, _ key: String = "", symbol: String? = nil) -> NSMenuItem {
        let entry = NSMenuItem(title: title, action: selector, keyEquivalent: key)
        entry.target = self
        if let symbol { entry.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil) }
        return entry
    }

    private func quickItem(_ action: QuickAction, _ title: String? = nil, symbol: String? = nil) -> NSMenuItem {
        let entry = item(title ?? action.details.title, #selector(menuQuick(_:)), symbol: symbol ?? action.details.symbol)
        entry.representedObject = action
        if let key = shortcuts.activeKey(action) {
            entry.keyEquivalent = key.key
            entry.keyEquivalentModifierMask = key.flags
        }
        return entry
    }

    @objc private func menuQuick(_ sender: NSMenuItem) {
        if let action = sender.representedObject as? QuickAction { performQuickAction(action) }
    }

    func performQuickAction(_ action: QuickAction) {
        switch action {
        case .session:
            guard !stopping else { return }
            if engine == nil { startFromSettings() } else { stopSession() }
        case .panel:
            if panel.isVisible { panel.orderOut(nil) } else { showPanel() }
        case .translate: model.translateMe.toggle()
        case .compact: model.compact.toggle()
        case .clear: model.clearCaptions()
        case .swap: pickLanguages(remote: model.myID, mine: model.remoteID)
        case .firstPair, .secondPair:
            let pair = action == .firstPair ? shortcuts.preferences.first : shortcuts.preferences.second
            pickLanguages(remote: pair.remote, mine: pair.mine)
        }
    }

    private func langMenu(_ title: String, current: String, tag: Int) -> NSMenuItem {
        let parent = item(title + L("：", ": ") + Lang.of(current).name, nil, symbol: tag == 1 ? "ear" : "person.wave.2")
        let sub = NSMenu()
        for l in Lang.all {
            let i = NSMenuItem(title: l.name, action: #selector(menuPickLang(_:)), keyEquivalent: "")
            i.target = self
            i.tag = tag
            i.representedObject = l.id
            i.state = l.id == current ? .on : .off
            sub.addItem(i)
        }
        parent.submenu = sub
        return parent
    }

    private func appMenu() -> NSMenuItem {
        let current = Prefs.shared.remoteApp
        let label = engine == nil ? L("只听：", "Listen to: ") : L("下次只听：", "Listen next time: ")
        let parent = item(label + (current ?? L("全部系统声音", "All system audio")), nil, symbol: "waveform")
        let sub = NSMenu()
        let all = NSMenuItem(title: L("全部系统声音", "All system audio"), action: #selector(menuPickApp(_:)), keyEquivalent: "")
        all.target = self; all.state = current == nil ? .on : .off
        sub.addItem(all)
        sub.addItem(.separator())
        let apps = NSWorkspace.shared.runningApplications
            .filter { $0.activationPolicy == .regular && $0.bundleIdentifier != Bundle.main.bundleIdentifier }
            .compactMap(\.localizedName).sorted()
        for name in Set(apps).sorted() {
            let i = NSMenuItem(title: name, action: #selector(menuPickApp(_:)), keyEquivalent: "")
            i.target = self; i.representedObject = name; i.state = current == name ? .on : .off
            sub.addItem(i)
        }
        parent.submenu = sub
        return parent
    }

    private func recordsMenu() -> NSMenuItem {
        let parent = item(L("会议记录", "Meeting Transcripts"), nil, symbol: "doc.text")
        let sub = NSMenu()
        let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd_HHmmss"
        let show = DateFormatter(); show.dateFormat = L("M月d日 HH:mm", "MMM d, HH:mm")
        for url in SessionLog.list().suffix(10).reversed() {
            let id = url.deletingPathExtension().lastPathComponent
            let n = SessionLog.read(url).count
            guard n > 0 else { continue }
            let title = (f.date(from: id).map(show.string(from:)) ?? id) + "  ·  " + L("\(n) 句", n == 1 ? "1 line" : "\(n) lines")
            let i = NSMenuItem(title: title, action: #selector(menuOpenRecord(_:)), keyEquivalent: "")
            i.target = self; i.representedObject = url
            sub.addItem(i)
        }
        if sub.items.isEmpty {
            let e = NSMenuItem(title: L("还没有记录", "No transcripts yet"), action: nil, keyEquivalent: ""); e.isEnabled = false
            sub.addItem(e)
        }
        sub.addItem(.separator())
        let open = NSMenuItem(title: L("打开记录文件夹", "Open Transcripts Folder"), action: #selector(menuOpenFolder), keyEquivalent: "")
        open.target = self
        sub.addItem(open)
        parent.submenu = sub
        return parent
    }

    @objc private func menuOriginal() { model.showOriginal.toggle() }
    @objc private func menuShortcuts() { model.settingsTab = .shortcuts; showSettingsWindow() }
    @objc private func menuAppearance() { model.settingsTab = .subtitles; showSettingsWindow() }
    @objc private func menuSettings() { model.settingsTab = .general; showSettingsWindow() }
    @objc private func menuOnboarding() { showOnboardingWindow() }
    @objc private func menuQuit() { quit() }
    @objc private func menuOpenFolder() { NSWorkspace.shared.open(Paths.sessions) }

    @objc private func menuPickLang(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? String else { return }
        pickLanguages(remote: sender.tag == 1 ? id : model.remoteID, mine: sender.tag == 2 ? id : model.myID)
    }

    private func syncLanguages() {
        model.setLanguages(remote: Lang.of(Prefs.shared.remoteLang), mine: Lang.of(Prefs.shared.myLang))
    }

    private func pickLanguages(remote: String, mine: String) {
        guard !model.starting, !model.switching, !stopping,
              Lang.all.contains(where: { $0.id == remote }), Lang.all.contains(where: { $0.id == mine }) else { return }
        let same = translationLang(remote) == translationLang(mine)
        let nextRemote = same && remote == model.remoteID ? model.myID : remote
        let nextMine = same && mine == model.myID ? model.remoteID : mine
        guard translationLang(nextRemote) != translationLang(nextMine),
              nextRemote != model.remoteID || nextMine != model.myID else { return }
        func remember() {
            if !quitWhenSessionEnds {
                Prefs.shared.remoteLang = nextRemote
                Prefs.shared.myLang = nextMine
            }
            Log.info("languages: \(nextRemote) ⇄ \(nextMine)")
        }
        guard let engine else {
            remember()
            model.setLanguages(remote: Lang.of(nextRemote), mine: Lang.of(nextMine))
            return
        }
        Task {
            if await engine.changeLanguages(remote: nextRemote, mine: nextMine) { remember() }
            else if !model.languageError.isEmpty { showPanel() }
        }
    }

    @objc private func menuPickApp(_ sender: NSMenuItem) {
        Prefs.shared.remoteApp = sender.representedObject as? String
    }

    @objc private func menuOpenRecord(_ sender: NSMenuItem) {
        guard let url = sender.representedObject as? URL else { return }
        let md = url.deletingPathExtension().appendingPathExtension("md")
        if !FileManager.default.fileExists(atPath: md.path) {
            try? SessionLog.markdown(url).write(to: md, atomically: true, encoding: .utf8)
        }
        NSWorkspace.shared.open(md)
    }

    // MARK: windows

    func showOnboardingWindow() {
        if onboardingWindow == nil {
            let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 760, height: 520),
                             styleMask: [.titled, .closable, .fullSizeContentView], backing: .buffered, defer: false)
            w.title = L("欢迎使用Talkin", "Welcome to Talkin")
            w.titlebarAppearsTransparent = true
            w.isReleasedWhenClosed = false
            w.contentView = NSHostingView(rootView: OnboardingView(m: OnboardingModel(), done: { [weak self, weak w] start in
                Prefs.shared.onboarded = true
                w?.close()
                if start { self?.startFromSettings() }
            }))
            w.center()
            w.delegate = self
            onboardingWindow = w
        }
        bringToFront(onboardingWindow!)
    }

    func showSettingsWindow() {
        if settingsWindow == nil {
            let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 720, height: 540),
                             styleMask: [.titled, .closable], backing: .buffered, defer: false)
            w.title = L("Talkin 设置", "Talkin Settings")
            w.isReleasedWhenClosed = false
            w.contentView = NSHostingView(rootView: SettingsView(overlay: model))
            w.center()
            w.delegate = self
            settingsWindow = w
        }
        bringToFront(settingsWindow!)
    }

    /// A menu bar (accessory) app is often refused activation on macOS 14+, so its windows open
    /// behind whatever app is in front — and the floating subtitle panel covers them too. While
    /// one of our real windows is open, behave like a normal app (Dock icon, activatable) and put
    /// the window on the panel's level, above it.
    private func bringToFront(_ w: NSWindow) {
        if NSApp.activationPolicy() != .regular { NSApp.setActivationPolicy(.regular) }
        w.level = .floating
        w.collectionBehavior.insert(.moveToActiveSpace)
        NSApp.activate()
        w.makeKeyAndOrderFront(nil)
        w.orderFrontRegardless()
        // Activation can land a beat later than the order-front; repeat once it has.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
            NSApp.activate()
            w.makeKeyAndOrderFront(nil)
        }
    }

    nonisolated func windowWillClose(_ notification: Notification) {
        MainActor.assumeIsolated {
            let closing = notification.object as? NSWindow
            if closing === onboardingWindow {
                onboardingWindow = nil
                if engine == nil { syncLanguages() }
            }
            let others = [onboardingWindow, settingsWindow].compactMap { $0 }.filter { $0 !== closing && $0.isVisible }
            if others.isEmpty { NSApp.setActivationPolicy(.accessory) }
        }
    }
}

/// `talkin app` / launching the bundle / `talkin run`: start the menu bar app.
@MainActor func runAppMode(start cfg: RunConfig?, quitWhenSessionEnds: Bool, showOnboarding: Bool) -> Never {
    if let pid = AppInstance.runningPID() {
        // Second launch (e.g. double-clicking the app again): hand over to the running one.
        try? Control.post(ControlRequest(cmd: showOnboarding ? "onboarding" : "show"))
        print(L("Talkin已在运行 (pid \(pid))", "Talkin is already running (pid \(pid))"))
        exit(0)
    }
    let app = NSApplication.shared
    app.setActivationPolicy(.accessory)
    // Test hook: render the windows in a given appearance without touching the user's system setting.
    switch ProcessInfo.processInfo.environment["TALKIN_APPEARANCE"] {
    case "dark": app.appearance = NSAppearance(named: .darkAqua)
    case "light": app.appearance = NSAppearance(named: .aqua)
    default: break
    }
    let controller = AppController()
    controller.launch(start: cfg, quitWhenSessionEnds: quitWhenSessionEnds, showOnboarding: showOnboarding)
    app.run()
    exit(0)
}
