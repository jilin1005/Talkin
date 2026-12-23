import AppKit
import Carbon.HIToolbox
import Observation

enum QuickAction: String, CaseIterable, Identifiable {
    case session, panel, translate, compact, clear, swap, firstPair, secondPair
    var id: String { rawValue }
    var details: (title: String, symbol: String, key: Int) {
        switch self {
        case .session: return (L("开始 / 结束同传", "Start / stop interpreting"), "play.fill", kVK_ANSI_S)
        case .panel: return (L("显示 / 隐藏字幕窗", "Show / hide captions"), "captions.bubble", kVK_ANSI_L)
        case .translate: return (L("翻译我的话", "Translate me"), "mic", kVK_ANSI_M)
        case .compact: return (L("紧凑模式", "Compact mode"), "rectangle.compress.vertical", kVK_ANSI_C)
        case .clear: return (L("清空字幕", "Clear captions"), "eraser", kVK_ANSI_K)
        case .swap: return (L("交换双方语言", "Swap languages"), "arrow.left.arrow.right", kVK_ANSI_R)
        case .firstPair: return (L("预设 1", "Preset 1"), "1.circle", kVK_ANSI_1)
        case .secondPair: return (L("预设 2", "Preset 2"), "2.circle", kVK_ANSI_2)
        }
    }
}

struct KeyCombo: Codable, Equatable {
    let code: Int
    let modifiers: UInt
    var flags: NSEvent.ModifierFlags { .init(rawValue: modifiers) }
    static let allowed: NSEvent.ModifierFlags = [.control, .option, .shift, .command]
    static let keys = ["a", "s", "d", "f", "h", "g", "z", "x", "c", "v", "", "b", "q", "w", "e", "r", "y", "t",
                       "1", "2", "3", "4", "6", "5", "=", "9", "7", "-", "8", "0", "]", "o", "u", "[", "i", "p", "",
                       "l", "j", "'", "k", ";", "\\", ",", "/", "n", "m", ".", "", " ", "\u{60}"]
    var key: String { Self.keys.indices.contains(code) ? Self.keys[code] : "" }
    var valid: Bool { !key.isEmpty && flags.intersection(Self.allowed).rawValue.nonzeroBitCount >= 2 }
    var display: String {
        let prefix = (flags.contains(.control) ? "⌃" : "") + (flags.contains(.option) ? "⌥" : "")
            + (flags.contains(.shift) ? "⇧" : "") + (flags.contains(.command) ? "⌘" : "")
        return prefix + (key == " " ? L("空格", "Space") : key.uppercased())
    }
    var carbonFlags: UInt32 {
        var mask = 0
        if flags.contains(.control) { mask |= controlKey }
        if flags.contains(.option) { mask |= optionKey }
        if flags.contains(.shift) { mask |= shiftKey }
        if flags.contains(.command) { mask |= cmdKey }
        return UInt32(mask)
    }
}

struct LanguagePreset: Codable {
    var remote: String
    var mine: String
    var title: String { "\(Lang.of(remote).name) → \(Lang.of(mine).name)" }
}

struct ShortcutPreferences: Codable {
    var enabled = false
    var keys = Dictionary(uniqueKeysWithValues: QuickAction.allCases.map {
        ($0.rawValue, KeyCombo(code: $0.details.key, modifiers: NSEvent.ModifierFlags([.control, .option]).rawValue))
    })
    var first = LanguagePreset(remote: "en-US", mine: "zh-CN")
    var second = LanguagePreset(remote: "ja-JP", mine: "zh-CN")
}

@MainActor @Observable final class Shortcuts {
    static let shared = Shortcuts()
    private nonisolated static let signature: UInt32 = 0x544C4B4E
    private(set) var preferences = Prefs.shared.shortcuts
    private(set) var conflicts: Set<QuickAction> = []
    private(set) var recording: QuickAction?
    private(set) var message = ""
    @ObservationIgnored private var handler: EventHandlerRef?
    @ObservationIgnored private var registrations: [QuickAction: EventHotKeyRef] = [:]
    @ObservationIgnored private var held: Set<QuickAction> = []
    @ObservationIgnored private var monitor: Any?
    @ObservationIgnored var perform: ((QuickAction) -> Void)?

    func activate() {
        if handler == nil {
            let types = [kEventHotKeyPressed, kEventHotKeyReleased].map {
                EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32($0))
            }
            InstallEventHandler(GetApplicationEventTarget(), { _, event, _ in
                var hotKey = EventHotKeyID()
                let result = GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                                               nil, MemoryLayout<EventHotKeyID>.size, nil, &hotKey)
                guard result == noErr, hotKey.signature == Shortcuts.signature else { return OSStatus(eventNotHandledErr) }
                let index = Int(hotKey.id)
                let released = GetEventKind(event) == kEventHotKeyReleased
                MainActor.assumeIsolated {
                    let shortcuts = Shortcuts.shared
                    guard QuickAction.allCases.indices.contains(index) else { return }
                    let action = QuickAction.allCases[index]
                    if released { shortcuts.held.remove(action); return }
                    if shortcuts.registrations[action] != nil && shortcuts.held.insert(action).inserted {
                        shortcuts.perform?(action)
                    }
                }
                return noErr
            }, types.count, types, nil, &handler)
        }
        refresh()
    }

    private func refresh() {
        for reference in registrations.values { UnregisterEventHotKey(reference) }
        registrations.removeAll()
        held.removeAll()
        conflicts.removeAll()
        guard preferences.enabled, recording == nil else { return }
        for (index, action) in QuickAction.allCases.enumerated() {
            guard let combo = preferences.keys[action.rawValue], combo.valid else { continue }
            let identifier = EventHotKeyID(signature: Self.signature, id: UInt32(index))
            var reference: EventHotKeyRef?
            guard handler != nil, RegisterEventHotKey(UInt32(combo.code), combo.carbonFlags, identifier, GetApplicationEventTarget(),
                                                      OptionBits(kEventHotKeyExclusive), &reference) == noErr else {
                conflicts.insert(action)
                continue
            }
            registrations[action] = reference
        }
    }

    func activeKey(_ action: QuickAction) -> KeyCombo? {
        registrations[action] == nil ? nil : preferences.keys[action.rawValue]
    }

    func setEnabled(_ enabled: Bool) {
        preferences.enabled = enabled
        save()
    }

    func setPreset(_ preset: LanguagePreset, for action: QuickAction) {
        if action == .firstPair { preferences.first = preset } else { preferences.second = preset }
        Prefs.shared.shortcuts = preferences
    }

    func resetKeys() {
        preferences.keys = ShortcutPreferences().keys
        save()
    }

    func clear(_ action: QuickAction) {
        preferences.keys[action.rawValue] = nil
        save()
    }

    func record(_ action: QuickAction) {
        if action == recording { cancel(); return }
        recording = action
        message = ""
        refresh()
        guard monitor == nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, self.recording != nil else { return event }
            if !event.isARepeat { self.accept(event) }
            return nil
        }
    }

    func accept(_ event: NSEvent) {
        guard let action = recording else { return }
        if event.keyCode == kVK_Escape { cancel(); return }
        if event.keyCode == kVK_Delete { clear(action); return }
        let combo = KeyCombo(code: Int(event.keyCode), modifiers: event.modifierFlags.intersection(KeyCombo.allowed).rawValue)
        guard combo.valid else {
            message = L("请按至少两个修饰键，再加字母、数字、标点或空格。", "Use two modifiers plus a letter, digit, punctuation or Space.")
            return
        }
        if let other = QuickAction.allCases.first(where: { $0 != action && preferences.keys[$0.rawValue] == combo }) {
            message = L("该组合已用于「\(other.details.title)」，请换一个。", "Already used for \(other.details.title). Choose another shortcut.")
            return
        }
        preferences.keys[action.rawValue] = combo
        save()
    }

    private func save() {
        Prefs.shared.shortcuts = preferences
        cancel()
    }

    func cancel() {
        if let monitor { NSEvent.removeMonitor(monitor); self.monitor = nil }
        recording = nil
        message = ""
        refresh()
    }
}
