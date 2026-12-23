import SwiftUI

struct ShortcutSettings: View {
    private let shortcuts = Shortcuts.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Toggle(L("全局快捷键", "Global shortcuts"), isOn: Binding(get: { shortcuts.preferences.enabled }, set: shortcuts.setEnabled))
                    .toggleStyle(.switch).font(.headline)
                Spacer()
                Button(L("恢复默认按键", "Reset shortcuts")) { shortcuts.resetKeys() }.controlSize(.small)
            }
            Text(hint).font(.callout).foregroundStyle(shortcuts.message.isEmpty ? Color.secondary : .orange)
                .frame(maxWidth: .infinity, minHeight: 22, alignment: .leading)
            VStack(spacing: 0) {
                ForEach([QuickAction.session, .panel, .translate, .compact, .clear, .swap]) { action in
                    if action != .session { Divider() }
                    row(action)
                }
            }
            .padding(.horizontal, 14).background(.background, in: RoundedRectangle(cornerRadius: 12))
            Text(L("语言预设 · 对方说 → 我说", "Language presets · They speak → I speak"))
                .font(.headline).padding(.top, 4)
            VStack(spacing: 0) {
                row(.firstPair, preset: shortcuts.preferences.first)
                Divider()
                row(.secondPair, preset: shortcuts.preferences.second)
            }
            .padding(.horizontal, 14).background(.background, in: RoundedRectangle(cornerRadius: 12))
            Text(L("修改后自动保存。关闭全局快捷键仍可通过菜单栏使用预设。", "Changes are saved automatically. Presets are also available from the menu bar."))
                .font(.caption).foregroundStyle(.secondary)
        }
        .padding(.horizontal, 18)
        .onDisappear { if shortcuts.recording != nil { shortcuts.cancel() } }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didResignKeyNotification)) { _ in
            if shortcuts.recording != nil { shortcuts.cancel() }
        }
    }

    private var hint: String {
        if !shortcuts.message.isEmpty { return shortcuts.message }
        if shortcuts.recording != nil {
            return L("按下组合键（至少两个修饰键 ⌃ ⌥ ⇧ ⌘）。Esc 取消，Delete 清除。", "Press two modifiers (⌃ ⌥ ⇧ ⌘) plus a key. Esc cancels, Delete clears.")
        }
        if !shortcuts.conflicts.isEmpty { return L("标橙的按键已被占用或不可用，请换一个。", "Shortcuts shown in orange are unavailable. Choose a different combination.") }
        return L("点击右侧按键即可修改。开启后，在浏览器和其他应用里也能控制 Talkin。", "Click a shortcut to change it. Enable to control Talkin from any app.")
    }

    private func row(_ action: QuickAction, preset: LanguagePreset? = nil) -> some View {
        let combo = shortcuts.preferences.keys[action.rawValue]
        let editing = shortcuts.recording == action
        return HStack(spacing: 9) {
            Image(systemName: action.details.symbol).foregroundStyle(.secondary).frame(width: 18)
            Text(action.details.title).lineLimit(1)
            if let preset {
                picker(action, preset, remote: true)
                Image(systemName: "arrow.right").foregroundStyle(.secondary).font(.caption)
                picker(action, preset, remote: false)
            }
            Spacer(minLength: 0)
            if shortcuts.conflicts.contains(action) { Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange) }
            Button { shortcuts.record(action) } label: {
                Text(editing ? L("请按键…", "Press keys…") : combo?.display ?? L("未设置", "Not set"))
                    .font(.system(size: 12, weight: .medium)).monospacedDigit()
                    .foregroundStyle(editing ? Color.accentColor : combo == nil ? .secondary : .primary)
                    .frame(minWidth: 88)
            }
            .accessibilityLabel(action.details.title + L("快捷键", " shortcut"))
            Button { shortcuts.clear(action) } label: { Image(systemName: "xmark.circle.fill") }
                .buttonStyle(.plain).foregroundStyle(.secondary).disabled(combo == nil)
                .help(L("清除快捷键", "Clear shortcut")).accessibilityLabel(L("清除快捷键", "Clear shortcut"))
        }.frame(height: 38)
    }

    private func picker(_ action: QuickAction, _ preset: LanguagePreset, remote: Bool) -> some View {
        let selected = Binding(get: { remote ? preset.remote : preset.mine }, set: { id in
            var next = preset
            if remote { next.remote = id } else { next.mine = id }
            if translationLang(next.remote) == translationLang(next.mine) {
                if remote { next.mine = preset.remote } else { next.remote = preset.mine }
            }
            shortcuts.setPreset(next, for: action)
        })
        return Picker(remote ? L("对方说", "They speak") : L("我说", "I speak"), selection: selected) {
            ForEach(Lang.all) { Text($0.name).tag($0.id) }
        }.labelsHidden().frame(width: 152).controlSize(.small)
    }
}
