import AppKit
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
