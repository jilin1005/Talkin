import AppKit
import Observation
import SwiftUI

struct Line: Identifiable {
    let id = UUID()
    let mine: Bool
    let original: String
    let translated: String
}

/// Everything the overlay and the menu bar show. Lives as long as the app; each session resets it.
@Observable final class OverlayModel {
    var settingsTab: SettingsTab = .general
    var lines: [Line] = []
    var draft = ""

    func clearCaptions() {
        lines.removeAll()
        draft = ""
    }
    var remoteLive = ""
    var remoteLivePreview = ""
    var meLive = ""
    var speaking = false
    var remoteActive = false
    var banner = ""

    var active = false              // a session is running
    var starting = false
    var switching = false
    var languageError = ""
    var remoteID = Prefs.shared.remoteLang
    var myID = Prefs.shared.myLang
    var remoteName = L("英语", "English")
    var myName = L("中文", "Chinese")
    var remoteShort = L("英", "EN")
    var myShort = L("中", "ZH")
    var source = ""                 // what we listen to: "全部系统声音" / "企业微信"
    var mic = ""
    var outputDevice: String?       // virtual mic we speak into, nil = subtitles only
    var listeners: [String] = []    // meeting apps reading that virtual mic
    var captureFailure: CaptureFailure?
    var delivery: Delivery = .idle
    var onAudioSettings: (() -> Void)?
    var echoGuard = true

    func updateListeners(_ apps: [String]) {
        if listeners != apps { listeners = apps }
        if !apps.isEmpty, delivery == .noListener { delivery = .resend }
        if apps.isEmpty, delivery == .resend { delivery = .noListener }
    }

    func canPlay(requireListener: Bool) -> Bool {
        guard outputDevice != nil else { delivery = .noOutput; return false }
        if requireListener && listeners.isEmpty { delivery = .noListener; return false }
        return true
    }

    /// What the user toggles is remembered; what a session sets from CLI flags (--subtitles-only)
    /// is not — `persist` is off while a session applies its config.
    var translateMe = Prefs.shared.translateMe {
        didSet {
            if persist { Prefs.shared.translateMe = translateMe }
            onTranslateChanged?(translateMe)
        }
    }
    var onTranslateChanged: ((Bool) -> Void)?
    private var persist = true
    var fontSize = CGFloat(Prefs.shared.fontSize) { didSet { Prefs.shared.fontSize = Double(fontSize) } }
    var compact = Prefs.shared.compact { didSet { Prefs.shared.compact = compact; onCompactChanged?(compact) } }
    var opacity = Prefs.shared.opacity { didSet { Prefs.shared.opacity = opacity } }
    var theme = Prefs.shared.theme { didSet { Prefs.shared.theme = theme } }
    var cornerRadius = Prefs.shared.cornerRadius { didSet { Prefs.shared.cornerRadius = cornerRadius } }
    var showOriginal = Prefs.shared.showOriginal { didSet { Prefs.shared.showOriginal = showOriginal } }

    func resetAppearance() {
        theme = .ink
        cornerRadius = 20
        opacity = 0.94
        fontSize = 20
        showOriginal = true
    }

    var onType: ((String) -> Void)?
    var onLanguages: ((String, String) -> Void)?
    var onStart: (() -> Void)?
    var onRelaunch: (() -> Void)?
    var onStop: (() -> Void)?
    var onHide: (() -> Void)?
    var onCompactChanged: ((Bool) -> Void)?

    func add(_ l: Line) {
        lines.append(l)
        if lines.count > 300 { lines.removeFirst(lines.count - 300) }
    }

    func setLanguages(remote: Lang, mine: Lang) {
        remoteID = remote.id
        myID = mine.id
        remoteName = remote.plain
        myName = mine.plain
        remoteShort = remote.short
        myShort = mine.short
        remoteLive = ""
        remoteLivePreview = ""
        meLive = ""
        languageError = ""
        delivery = .idle
    }

    func resetForSession(remote: Lang, mine: Lang, translateMe: Bool) {
        let apply = {
            self.lines = []
            self.banner = ""; self.listeners = []; self.outputDevice = nil
            self.captureFailure = nil; self.speaking = false; self.remoteActive = false
            self.setLanguages(remote: remote, mine: mine)
            self.persist = false
            self.translateMe = translateMe
            self.persist = true
        }
        if Thread.isMainThread { apply() } else { DispatchQueue.main.sync(execute: apply) }
    }
}

/// Floating, non-activating subtitle panel. No traffic lights: closing it would look like
/// quitting while the session keeps running (that happened in a real meeting), so the only
/// ways out are "hide" (session continues) and "结束" (session ends).
final class OverlayPanel: NSPanel, NSWindowDelegate {
    override var canBecomeKey: Bool { true }
    private var expandedHeight: CGFloat = 320

    convenience init(model: OverlayModel) {
        let screen = NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let size = NSSize(width: min(900, screen.width - 40), height: 320)
        let rect = NSRect(x: screen.midX - size.width / 2, y: screen.minY + 30, width: size.width, height: size.height)
        self.init(contentRect: rect,
                  styleMask: [.nonactivatingPanel, .borderless, .resizable],
                  backing: .buffered, defer: false)
        title = "Talkin"
        isMovableByWindowBackground = false
        level = .floating
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        hidesOnDeactivate = false
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        delegate = self
        let host = NSHostingView(rootView: OverlayView(model: model))
        host.sizingOptions = []
        contentView = host
        minSize = NSSize(width: 520, height: model.compact ? 116 : 240)
        if let saved = Prefs.shared.overlayFrame {
            let r = NSRectFromString(saved)
            // Only restore a frame that is still on a connected screen.
            if r.width >= 520, NSScreen.screens.contains(where: { $0.visibleFrame.intersects(r) }) { setFrame(r, display: false) }
        }
        // The autosaved frame may be from compact mode; never start the full view squashed.
        if !model.compact && frame.height < 240 {
            var f = frame; f.size.height = 320; setFrame(f, display: false)
        }
        if model.compact { applyCompact(true, animate: false) }
        model.onCompactChanged = { [weak self] c in self?.applyCompact(c, animate: true) }
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool { orderOut(nil); return false }
    func windowDidMove(_ notification: Notification) { Prefs.shared.overlayFrame = NSStringFromRect(frame) }
    func windowDidResize(_ notification: Notification) { Prefs.shared.overlayFrame = NSStringFromRect(frame) }

    private func applyCompact(_ compact: Bool, animate: Bool) {
        var f = frame
        let newH: CGFloat
        if compact {
            if f.height >= 240 { expandedHeight = f.height }
            newH = 116
        } else { newH = expandedHeight }
        minSize = NSSize(width: 520, height: compact ? 116 : 240)
        f.origin.y += f.height - newH
        f.size.height = newH
        setFrame(f, display: true, animate: animate)
    }
}
