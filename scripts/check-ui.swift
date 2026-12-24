import AppKit
import AVFoundation
import Carbon.HIToolbox
import Combine
import ScreenCaptureKit
import SwiftUI

let version = "preview"

@main struct OverlayChecks {
    @MainActor static func main() async throws {
        precondition(ProcessInfo.processInfo.environment["TALKIN_HOME"] != nil)
        let expected: [Int: CaptureFailure] = [-3801: .permission, -3803: .permission, -3817: .userStopped,
                                                -3805: .temporary, -3814: .temporary, -3821: .unavailable]
        for (code, failure) in expected {
            let actual = CaptureFailure.classify(NSError(domain: SCStreamErrorDomain, code: code))
            precondition(actual == failure)
            if actual != .temporary { precondition(actual.retryDelay(after: 0) == nil) }
        }
        precondition((0...4).compactMap { CaptureFailure.temporary.retryDelay(after: $0) } == [.seconds(1), .seconds(2), .seconds(4)])
        print("PASS: denied or stopped capture never retries; temporary failures back off and stop")

        var checks = 0
        var events: [CaptureFailure?] = []
        let capture = SystemAudioCapture(hasAccess: { checks += 1; return false })
        capture.onConnection = { events.append($0) }
        await capture.start(appName: nil)
        try await Task.sleep(for: .milliseconds(1150))
        precondition(checks == 1 && events == [.permission])
        await capture.stop()
        print("PASS: blocked preflight reports permission once without starting capture")

        _ = NSApplication.shared
        try checkAudio()
        for sample in CommandLine.arguments.dropFirst() {
            var converter: AVAudioConverter?
            var peak: Float = 0
            try FileSource.stream(URL(fileURLWithPath: sample), realtime: false) { buffer in
                guard let converted = CallOutput.convert(buffer, cache: &converter) else { return }
                precondition(converted.format.sampleRate == 48000 && converted.format.channelCount == 1)
                peak = max(peak, rms(converted))
            }
            precondition(peak > 0.00001)
            print("PASS: 48 kHz mono conversion, peak RMS \(peak)")
        }
        try checkMenuIcon()
        let model = OverlayModel()
        model.resetAppearance()
        model.compact = false
        model.setLanguages(remote: Lang.of("en-US"), mine: Lang.of("zh-CN"))
        model.active = true
        model.source = "Google Chrome"
        model.outputDevice = "BlackHole 2ch"
        model.listeners = ["Chrome"]
        model.add(Line(mine: false, original: "What kind of music do you like?", translated: "你喜欢听什么样的音乐？"))
        model.add(Line(mine: true, original: "最近我在听爵士乐。", translated: "I've been listening to jazz lately."))
        model.add(Line(mine: false, original: "Do you play any instruments?", translated: "你会演奏什么乐器吗？"))
        for theme in OverlayTheme.allCases {
            model.theme = theme
            try render(OverlayView(model: model), name: theme.rawValue, width: 740, height: 358)
        }
        model.theme = .paper
        model.cornerRadius = 0
        model.showOriginal = false
        model.opacity = 0.83
        let restored = OverlayModel()
        precondition(restored.theme == .paper && restored.cornerRadius == 0 && !restored.showOriginal && restored.opacity == 0.83)
        try render(OverlayView(model: model), name: "square", width: 520, height: 240)
        model.resetAppearance()
        model.compact = true
        model.cornerRadius = 32
        try render(OverlayView(model: model), name: "compact", width: 520, height: 116)
        model.captureFailure = .permission
        model.active = false
        try render(OverlayView(model: model), name: "permission", width: 520, height: 116)
        try render(OverlayAppearance(model: model).padding(18).background(Color(nsColor: .windowBackgroundColor)), name: "controls", width: 336, height: 290)
        print("PASS: five themes, compact and permission layouts, appearance settings round trip")
        checkDragging()
        try checkShortcuts()
    }

    @MainActor static func checkAudio() throws {
        let temporary = AudioDevice(id: 1, name: "CADefaultDeviceAggregate-85952-14", uid: "temporary", inputs: 1, outputs: 2)
        let loop = AudioDevice(id: 2, name: "BlackHole 2ch", uid: "bh", inputs: 2, outputs: 2)
        let real = AudioDevice(id: 3, name: "Built-in Mic", uid: "BuiltInMicrophoneDevice", inputs: 1, outputs: 0)
        let headset = AudioDevice(id: 4, name: "Headset", uid: "bt", inputs: 1, outputs: 2)
        let devices = [temporary, loop, headset, real]
        precondition(devices.filter(\.callOutput).map(\.id) == [loop.id])
        precondition(Devices.microphone(named: temporary.name, devices: devices, defaultID: loop.id)?.id == real.id)
        precondition(Devices.microphone(named: nil, devices: devices, defaultID: headset.id)?.id == headset.id)
        for name in [loop.name, "Disconnected"] {
            precondition(Devices.microphone(named: name, devices: devices, defaultID: real.id) == nil)
        }
        for language in ["zh-CN", "en-US"] {
            let choices = Voice.choices(for: language)
            let normal = choices.filter { !Voice.classic($0) }
            precondition(!normal.isEmpty && choices.first == normal.first)
            precondition(!choices.contains { $0.voiceTraits.contains(.isNoveltyVoice) })
            precondition(Set(choices.map { "\($0.name)/\($0.language)/\($0.quality.rawValue)" }).count == choices.count)
            if language == "zh-CN" { precondition(choices.allSatisfy { ["zh-CN", "zh-TW"].contains($0.language) }) }
            print("PASS: \(language) \(normal.count) non-classic + \(choices.count - normal.count) classic voices, default \(choices.first!.name)")
        }
        let model = OverlayModel()
        model.active = true
        model.compact = false
        model.setLanguages(remote: Lang.of("en-US"), mine: Lang.of("zh-CN"))
        model.settingsTab = .audio
        model.source = "Google Chrome"
        precondition(!model.canPlay(requireListener: false) && model.delivery == .noOutput)
        model.outputDevice = loop.name
        precondition(!model.canPlay(requireListener: true) && model.delivery == .noListener)
        try render(OverlayView(model: model), name: "disconnected", width: 520, height: 240)
        try render(SettingsView(overlay: model).background(Color(nsColor: .windowBackgroundColor)), name: "audio", width: 720, height: 540)
        model.updateListeners(["Chrome"])
        precondition(model.delivery == .resend && !model.speaking && model.canPlay(requireListener: true))
        model.delivery = .rendering
        model.updateListeners([])
        precondition(!model.canPlay(requireListener: true) && model.delivery == .noListener)
        precondition(model.canPlay(requireListener: false))
        print("PASS: device filtering, stale microphone, listener gate, reconnect and disconnect during synthesis")
    }

    @MainActor static func checkMenuIcon() throws {
        var animation = MenuBarIcon.Animation()
        func tick(_ active: Bool, _ speech: Bool = false, reduced: Bool = false) -> NSImage {
            animation.next(active: active, speech: speech, reduceMotion: reduced)
        }
        let original = tick(false)
        let reading = tick(true)
        precondition(original !== reading && reading === MenuBarIcon.reading)
        let frames = (0..<16).map { tick(true, $0 == 0) }
        precondition(frames.first !== reading && frames.last === reading)
        precondition(tick(true, true, reduced: true) === reading && tick(false) === original)
        let sequence = [original, reading] + frames
        for (index, frame) in sequence.enumerated() {
            precondition(frame.isTemplate && frame.size == original.size)
            let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 144, pixelsHigh: 132, bitsPerSample: 8,
                                          samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                                          bytesPerRow: 0, bitsPerPixel: 0)!
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
            NSColor(white: 0.96, alpha: 1).setFill()
            NSRect(x: 0, y: 0, width: 144, height: 132).fill()
            frame.draw(in: NSRect(x: 12, y: 12, width: 120, height: 108))
            NSGraphicsContext.restoreGraphicsState()
            try bitmap.representation(using: .png, properties: [:])!.write(to: Paths.root.appendingPathComponent("icon-\(index).png"))
        }
        print("PASS: idle, reading, page turn, reduced motion and stop")
    }

    @MainActor static func checkShortcuts() throws {
        Prefs.shared.shortcuts = ShortcutPreferences()
        let shortcuts = Shortcuts.shared
        shortcuts.activate()
        let controller = AppController()
        let model = controller.model
        model.settingsTab = .shortcuts
        try render(SettingsView(overlay: model).background(Color(nsColor: .windowBackgroundColor)), name: "shortcuts", width: 720, height: 540)
        precondition(!shortcuts.preferences.enabled && shortcuts.activeKey(.session) == nil)
        func press(_ code: Int, _ flags: NSEvent.ModifierFlags = []) {
            let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0,
                                         windowNumber: 0, context: nil, characters: "", charactersIgnoringModifiers: "",
                                         isARepeat: false, keyCode: UInt16(code))!
            NSApp.sendEvent(event)
        }
        shortcuts.record(.panel)
        press(kVK_ANSI_S, [.command])
        precondition(!shortcuts.message.isEmpty && shortcuts.recording == .panel)
        press(kVK_ANSI_S, [.control, .option])
        precondition(shortcuts.message.contains(QuickAction.session.details.title))
        press(kVK_Escape)
        precondition(shortcuts.recording == nil)
        shortcuts.record(.panel)
        press(kVK_ANSI_J, [.control, .option, .shift])
        precondition(Prefs.shared.shortcuts.keys["panel"]?.display == "⌃⌥⇧J")
        shortcuts.record(.panel)
        press(kVK_Delete)
        precondition(Prefs.shared.shortcuts.keys["panel"] == nil)
        shortcuts.resetKeys()
        let key = shortcuts.preferences.keys["swap"]!
        var reserved: EventHotKeyRef?
        let result = RegisterEventHotKey(UInt32(key.code), key.carbonFlags, EventHotKeyID(signature: 1, id: 2),
                                         GetApplicationEventTarget(), OptionBits(kEventHotKeyExclusive), &reserved)
        shortcuts.setEnabled(true)
        precondition(shortcuts.conflicts.contains(.swap) && shortcuts.activeKey(.swap) == nil)
        if result == noErr { UnregisterEventHotKey(reserved) }
        shortcuts.setEnabled(true)
        let action = QuickAction.allCases.first { shortcuts.activeKey($0) != nil }!
        var received: QuickAction?
        shortcuts.perform = { received = $0 }
        func send(_ kind: Int) {
            var event: EventRef?
            var identity = EventHotKeyID(signature: 0x544C4B4E, id: UInt32(QuickAction.allCases.firstIndex(of: action)!))
            precondition(CreateEvent(nil, OSType(kEventClassKeyboard), UInt32(kind), GetCurrentEventTime(), 0, &event) == noErr)
            defer { ReleaseEvent(event) }
            precondition(SetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                                           MemoryLayout<EventHotKeyID>.size, &identity) == noErr)
            SendEventToEventTarget(event, GetApplicationEventTarget())
        }
        send(kEventHotKeyPressed)
        precondition(received == action)
        received = nil
        send(kEventHotKeyPressed)
        precondition(received == nil, "Held key triggered twice")
        send(kEventHotKeyReleased)
        send(kEventHotKeyPressed)
        precondition(received == action)
        received = nil
        shortcuts.setEnabled(false)
        send(kEventHotKeyPressed)
        precondition(received == nil && QuickAction.allCases.allSatisfy { shortcuts.activeKey($0) == nil })
        shortcuts.perform = nil
        for (choice, remote, mine) in [(QuickAction.firstPair, "en-US", "zh-CN"), (.secondPair, "ja-JP", "zh-CN"), (.swap, "zh-CN", "ja-JP")] {
            controller.performQuickAction(choice)
            precondition(model.remoteID == remote && model.myID == mine, "Unexpected language preset: \(choice)")
        }
        model.draft = "sample"
        model.add(Line(mine: false, original: "Hello", translated: "你好"))
        controller.performQuickAction(.clear)
        precondition(model.lines.isEmpty && model.draft.isEmpty)
        print("PASS: shortcut recording, conflicts, persistence, registration, dispatch, disable, presets and clear")
        controller.launch(start: nil, quitWhenSessionEnds: false, showOnboarding: false)
        defer { AppInstance.release() }
        let menu = NSMenu()
        controller.menuNeedsUpdate(menu)
        let visible = L("显示字幕窗", "Show captions")
        let hidden = L("隐藏字幕窗", "Hide captions")
        precondition(menu.indexOfItem(withTitle: visible) >= 0)
        menu.performActionForItem(at: menu.indexOfItem(withTitle: visible))
        controller.menuNeedsUpdate(menu)
        precondition(menu.indexOfItem(withTitle: hidden) >= 0)
        controller.performQuickAction(.panel)
        controller.menuNeedsUpdate(menu)
        precondition(menu.indexOfItem(withTitle: visible) >= 0)
        let tools = menu.item(withTitle: L("字幕工具", "Caption tools"))!.submenu!
        tools.performActionForItem(at: tools.indexOfItem(withTitle: L("字幕外观…", "Appearance…")))
        precondition(model.settingsTab == .subtitles)
        menu.performActionForItem(at: menu.indexOfItem(withTitle: L("快捷键…", "Shortcuts…")))
        precondition(model.settingsTab == .shortcuts)
        print("PASS: menu show/hide, subtitle appearance and shortcuts navigation")
    }

    @MainActor static func checkDragging() {
        let model = OverlayModel()
        model.compact = false
        model.active = true
        model.setLanguages(remote: Lang.of("en-US"), mine: Lang.of("zh-CN"))
        model.onLanguages = { [weak model] remote, mine in
            model?.setLanguages(remote: Lang.of(remote), mine: Lang.of(mine))
        }
        model.add(Line(mine: false, original: "Hello", translated: "你好"))
        let panel = OverlayPanel(model: model)
        panel.setFrame(NSRect(x: 100, y: 180, width: 740, height: 320), display: true)
        panel.orderFrontRegardless()
        defer { panel.orderOut(nil) }

        func event(_ type: NSEvent.EventType, at point: NSPoint) -> NSEvent {
            NSEvent.mouseEvent(with: type, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                               windowNumber: panel.windowNumber, context: nil, eventNumber: 1, clickCount: 1, pressure: 1)!
        }

        func drag(at start: NSPoint) {
            let before = panel.frame.origin
            panel.sendEvent(event(.leftMouseDown, at: start))
            panel.sendEvent(event(.leftMouseDragged, at: NSPoint(x: start.x + 36, y: start.y - 20)))
            panel.sendEvent(event(.leftMouseUp, at: start))
            precondition(panel.frame.origin == NSPoint(x: before.x + 36, y: before.y - 20), "Drag failed at \(start): \(before) → \(panel.frame.origin)")
        }

        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.15))
        checkLanguageMenu(panel: panel, model: model, event: event)
        precondition(model.remoteID == "ja-JP" && model.myID == "zh-CN")
        drag(at: NSPoint(x: 235, y: panel.frame.height - 23))
        print("PASS: expanded header drag")
        var stopped = false
        model.onStop = { stopped = true }
        let stop = NSPoint(x: panel.frame.width - 48, y: panel.frame.height - 23)
        NSApp.postEvent(event(.leftMouseUp, at: stop), atStart: true)
        panel.sendEvent(event(.leftMouseDown, at: stop))
        if let release = NSApp.nextEvent(matching: .leftMouseUp, until: .now, inMode: .default, dequeue: true) {
            panel.sendEvent(release)
        }
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.10))
        precondition(stopped, "Header button did not receive click")
        model.compact = true
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.4))
        precondition(panel.frame.height == 116)
        checkLanguageMenu(panel: panel, model: model, event: event)
        precondition(model.remoteID == "ja-JP" && model.myID == "en-US")
        drag(at: NSPoint(x: 235, y: panel.frame.height - 19))
        drag(at: NSPoint(x: 345, y: 40))
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.10))
        precondition(NSRectFromString(Prefs.shared.overlayFrame ?? "") == panel.frame)
        print("PASS: header drag, stop click, compact header and caption drag, saved position")
    }

    @MainActor static func checkLanguageMenu(panel: OverlayPanel, model: OverlayModel, event: (NSEvent.EventType, NSPoint) -> NSEvent) {
        var tracked: NSMenu?
        var items: [NSMenuItem] = []
        var ticks = 0
        let observer = NotificationCenter.default.publisher(for: NSMenu.didBeginTrackingNotification).sink { note in
            if tracked == nil { tracked = note.object as? NSMenu }
        }
        defer { observer.cancel() }
        let timer = Timer.publish(every: 0.04, on: .main, in: .common).autoconnect().sink { _ in
            guard let menu = tracked, ticks < 25 else { return }
            let current = menu.items.flatMap { [$0] + ($0.submenu?.items ?? []) }
            if items.isEmpty { items = current }
            precondition(current.elementsEqual(items, by: { $0 === $1 }), "Menu items replaced during streaming")
            ticks += 1
            model.remoteLive = "Listening \(ticks)"
            model.remoteLivePreview = "听写 \(ticks)"
            model.meLive = "你好 \(ticks)"
            model.remoteActive.toggle()
            model.speaking.toggle()
            if ticks == 25 { menu.cancelTracking() }
        }
        defer { timer.cancel() }
        let point = NSPoint(x: 134, y: panel.frame.height - (model.compact ? 19 : 23))
        NSApp.postEvent(event(.leftMouseUp, point), atStart: true)
        panel.sendEvent(event(.leftMouseDown, point))
        RunLoop.main.run(until: Date(timeIntervalSinceNow: ticks == 25 ? 0.1 : 1.5))
        let submenus = tracked?.items.compactMap(\.submenu) ?? []
        precondition(ticks == 25 && submenus.count == 2 && submenus.allSatisfy { $0.items.count == Lang.all.count })
        let submenu = submenus[model.compact ? 1 : 0]
        let language = Lang.of(model.compact ? "en-US" : "ja-JP")
        let index = submenu.indexOfItem(withTitle: language.name)
        precondition(index >= 0)
        submenu.performActionForItem(at: index)
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.1))
        print("PASS: language menu stable during streaming, selected \(language.id)")
    }

    @MainActor static func render<Content: View>(_ content: Content, name: String, width: CGFloat, height: CGFloat) throws {
        let host = NSHostingView(rootView: content.frame(width: width, height: height))
        host.frame = NSRect(x: 0, y: 0, width: width, height: height)
        let window = NSWindow(contentRect: host.frame, styleMask: .borderless, backing: .buffered, defer: false)
        window.isOpaque = false
        window.backgroundColor = .clear
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.10))
        let bitmap = host.bitmapImageRepForCachingDisplay(in: host.bounds)!
        host.cacheDisplay(in: host.bounds, to: bitmap)
        let data = bitmap.representation(using: .png, properties: [:])!
        precondition(data.count > 2500)
        try data.write(to: Paths.root.appendingPathComponent("\(name).png"))
    }
}
