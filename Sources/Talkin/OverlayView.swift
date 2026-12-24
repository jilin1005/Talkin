import SwiftUI

private struct PanelDragArea: NSViewRepresentable {
    final class DragView: NSView {
        private var anchor = NSPoint.zero

        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
        override var mouseDownCanMoveWindow: Bool { false }

        override func resetCursorRects() {
            addCursorRect(bounds, cursor: .openHand)
        }

        override func mouseDown(with event: NSEvent) {
            anchor = event.locationInWindow
        }

        override func mouseDragged(with event: NSEvent) {
            guard let window else { return }
            let pointer = window.convertPoint(toScreen: event.locationInWindow)
            window.setFrameOrigin(NSPoint(x: pointer.x - anchor.x, y: pointer.y - anchor.y))
        }
    }

    func makeNSView(context: Context) -> DragView { DragView() }
    func updateNSView(_ view: DragView, context: Context) {}
}

private struct OverlayLanguageMenu: View {
    let model: OverlayModel

    var body: some View {
        Menu {
            Picker(L("对方说", "They speak"), selection: Binding(get: { model.remoteID }, set: { model.onLanguages?($0, model.myID) })) {
                ForEach(Lang.all) { Text($0.name).tag($0.id) }
            }
            Picker(L("我说", "I speak"), selection: Binding(get: { model.myID }, set: { model.onLanguages?(model.remoteID, $0) })) {
                ForEach(Lang.all) { Text($0.name).tag($0.id) }
            }
            Divider()
            Button(L("交换语言", "Swap languages")) { model.onLanguages?(model.myID, model.remoteID) }
        } label: {
            Text(model.switching ? L("切换中", "Switching") : "\(model.remoteShort) → \(model.myShort)")
                .font(.system(size: 12, weight: .semibold))
        }
        .menuStyle(.borderlessButton).fixedSize().disabled(model.starting || model.switching)
        .padding(.horizontal, 8).frame(height: 25).background(model.theme.surface, in: Capsule())
        .help(L("切换双方语言", "Change languages"))
    }
}

struct OverlayView: View {
    @Bindable var model: OverlayModel
    @State private var editingAppearance = false
    private var theme: OverlayTheme { model.theme }
    private var panel: RoundedRectangle { RoundedRectangle(cornerRadius: model.cornerRadius, style: .continuous) }
    private var inner: RoundedRectangle { RoundedRectangle(cornerRadius: model.cornerRadius * 0.55, style: .continuous) }

    var body: some View {
        VStack(spacing: 0) {
            header
            if model.captureFailure == .permission {
                permissionNotice
            } else {
                if !model.languageError.isEmpty { notice(model.languageError, color: theme.warning) }
                if model.compact {
                    if model.active && model.delivery.failed { audioRoute }
                    compactCaption.overlay { PanelDragArea() }
                } else {
                    theme.rule.frame(height: 1)
                    if model.active { audioRoute }
                    if !model.banner.isEmpty { notice(model.banner, color: theme.danger) }
                    transcript
                    inputBar
                }
            }
        }
        .padding(.horizontal, 16).padding(.bottom, model.compact ? 8 : 14)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(theme.background.opacity(model.opacity), in: panel)
        .clipShape(panel)
        .overlay(panel.strokeBorder(theme.rule, lineWidth: 1).allowsHitTesting(false))
        .foregroundStyle(theme.text)
        .tint(theme.accent)
        .environment(\.colorScheme, theme.scheme)
        .ignoresSafeArea()
    }

    private var header: some View {
        HStack(spacing: 8) {
            Circle().fill(statusColor).frame(width: 7, height: 7)
            Text(status).font(.system(size: 12, weight: .medium)).lineLimit(1).foregroundStyle(theme.secondary)
                .frame(minWidth: 62, alignment: .leading)
                .help(model.active ? model.source : status).layoutPriority(1)
            OverlayLanguageMenu(model: model)
            Capsule().fill(theme.text.opacity(0.22)).frame(width: 28, height: 4)
                .frame(minWidth: 32, maxWidth: .infinity, maxHeight: .infinity)
                .overlay { PanelDragArea() }
                .help(L("拖动字幕窗", "Drag to move captions"))
            if model.speaking { Image(systemName: "speaker.wave.2.fill").foregroundStyle(theme.accent) }
            Button { model.translateMe.toggle() } label: {
                let microphone = Label(L("翻译我的话", "Translate me"), systemImage: model.translateMe ? "mic.fill" : "mic.slash")
                ViewThatFits(in: .horizontal) {
                    microphone.fixedSize()
                    microphone.labelStyle(.iconOnly)
                }
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(model.translateMe ? theme.accent : theme.secondary)
                .padding(.horizontal, 9).frame(height: 25)
                .background(model.translateMe ? theme.accent.opacity(0.13) : theme.surface, in: Capsule())
            }
            .buttonStyle(.plain)
            .help(L("翻译麦克风声音。原声直通由声音设置单独控制。", "Translate your microphone. Original audio is controlled separately."))
            .accessibilityValue(model.translateMe ? L("开", "On") : L("关", "Off"))
            icon("paintpalette", L("字幕外观", "Appearance")) { editingAppearance.toggle() }
                .popover(isPresented: $editingAppearance) {
                    OverlayAppearance(model: model).frame(width: 300).padding(18)
                }
            icon("eraser", L("清空字幕，保留记录", "Clear captions, keep transcript")) {
                model.clearCaptions()
            }
            icon(model.compact ? "rectangle.expand.vertical" : "rectangle.compress.vertical",
                 model.compact ? L("展开", "Expand") : L("紧凑字幕", "Compact captions")) { model.compact.toggle() }
            icon("minus", L("隐藏字幕窗，同传继续", "Hide without stopping")) { model.onHide?() }
            if !model.starting {
                Button {
                    if model.active { model.onStop?() } else { model.onStart?() }
                } label: {
                    Label(model.active ? L("结束", "End") : L("开始", "Start"), systemImage: model.active ? "stop.fill" : "play.fill")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(model.active ? theme.danger : theme.background)
                        .padding(.horizontal, 10).frame(height: 25)
                        .background(model.active ? theme.danger.opacity(0.13) : theme.accent, in: Capsule())
                }
                .buttonStyle(.plain).fixedSize()
            }
        }
        .frame(height: model.compact ? 38 : 46)
    }

    private var status: String {
        switch model.captureFailure {
        case .permission: return L("等待授权", "Access needed")
        case .temporary: return L("重连中", "Reconnecting")
        case .unavailable: return L("采集失败", "Capture failed")
        case .userStopped: return L("录制已停止", "Capture stopped")
        case nil: break
        }
        if model.starting { return L("正在启动", "Starting") }
        if !model.active { return L("待机", "Ready") }
        return model.remoteActive ? L("对方说话中", "Speaking") : L("同传中", "Listening")
    }

    private var statusColor: Color {
        if model.captureFailure != nil || model.starting { return theme.warning }
        return model.active ? theme.success : theme.secondary
    }

    private var permissionNotice: some View {
        VStack(spacing: 8) {
            Text(L("屏幕与系统录音权限未生效。若已开启，请重新打开 Talkin。", "Check Screen & System Audio Recording. If enabled, reopen Talkin."))
                .font(.system(size: model.compact ? 12 : 14, weight: .medium)).multilineTextAlignment(.center)
            HStack {
                Button(L("打开授权设置", "Check permissions")) { ScreenAccess.request() }
                Button(L("重新打开 Talkin", "Reopen Talkin")) { model.onRelaunch?() }
            }.controlSize(.small).buttonStyle(.bordered)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var routeMessage: String {
        if model.delivery.failed { return model.delivery.message(device: model.outputDevice) }
        guard let output = model.outputDevice else { return L("仅字幕 · 点此设置虚拟麦克风", "Captions only · Set up virtual mic") }
        if model.listeners.isEmpty { return L("请将通话软件的麦克风设为 \(output)", "Set your call microphone to \(output)") }
        let apps = model.listeners.joined(separator: ", ")
        return model.delivery == .idle ? "\(output) → \(apps)" : model.delivery.message(device: output) + " · " + apps
    }

    private var audioRoute: some View {
        let warning = model.delivery.failed || model.outputDevice == nil || model.listeners.isEmpty
        return Button { model.onAudioSettings?() } label: {
            HStack(spacing: 8) {
                if !model.compact {
                    Label(model.source, systemImage: "waveform").foregroundStyle(theme.secondary)
                    Spacer(minLength: 0)
                }
                Label(routeMessage, systemImage: warning ? "exclamationmark.triangle" : "speaker.wave.2")
                    .foregroundStyle(warning ? theme.warning : theme.accent).layoutPriority(1)
                Image(systemName: "chevron.right").foregroundStyle(theme.secondary)
            }
            .font(.system(size: 11)).lineLimit(1).frame(height: model.compact ? 18 : 27).contentShape(Rectangle())
        }
        .buttonStyle(.plain).help(routeMessage + L(" · 打开语言与声音", " · Open Audio"))
    }

    private func notice(_ message: String, color: Color) -> some View {
        Text(message).font(.caption).foregroundStyle(color).lineLimit(model.compact ? 1 : 2)
            .frame(maxWidth: .infinity, alignment: .leading).help(message).padding(.vertical, 2)
    }

    private var placeholder: String {
        if model.captureFailure == .unavailable { return L("请检查所选应用是否已打开，或解锁屏幕后重新开始。", "Check the selected app and unlock the screen before restarting.") }
        if model.captureFailure == .userStopped { return L("已停止录制，点击开始可恢复同传。", "Capture stopped. Press Start to resume.") }
        if model.starting { return L("正在准备语言模型…", "Preparing language models…") }
        return model.active ? L("等待对方说话…", "Waiting for speech…") : L("点击「开始」显示双语字幕", "Press Start for bilingual captions")
    }

    @ViewBuilder private var transcript: some View {
        if model.lines.isEmpty && model.remoteLive.isEmpty && model.meLive.isEmpty {
            VStack(spacing: 10) {
                Image(systemName: "captions.bubble").font(.system(size: 24, weight: .light))
                Text(placeholder).font(.system(size: 14, weight: .medium))
            }
            .foregroundStyle(theme.secondary).frame(maxWidth: .infinity, maxHeight: .infinity)
            .overlay { PanelDragArea() }
        } else {
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 14) {
                        ForEach(model.lines) { line in
                            caption(line.translated, original: line.original, mine: line.mine)
                        }
                        if !model.remoteLive.isEmpty {
                            caption(model.remoteLivePreview.isEmpty ? model.remoteLive : model.remoteLivePreview,
                                    original: model.remoteLivePreview.isEmpty ? "" : model.remoteLive, mine: false, live: true)
                        }
                        if !model.meLive.isEmpty { caption(model.meLive, original: "", mine: true, live: true) }
                    }
                    .padding(.vertical, 10)
                    Color.clear.frame(height: 1).id("end")
                }
                .scrollIndicators(.never).defaultScrollAnchor(.bottom)
                .onChange(of: model.lines.last?.id) { proxy.scrollTo("end", anchor: .bottom) }
                .onChange(of: model.remoteLive) { proxy.scrollTo("end", anchor: .bottom) }
                .onChange(of: model.meLive) { proxy.scrollTo("end", anchor: .bottom) }
            }
        }
    }

    private func caption(_ translation: String, original: String, mine: Bool, live: Bool = false) -> some View {
        VStack(alignment: mine ? .trailing : .leading, spacing: 4) {
            Text(translation + (live ? " …" : ""))
                .font(.system(size: model.fontSize * (mine ? 0.9 : 1), weight: .medium))
                .foregroundStyle(mine ? theme.accent : theme.text).lineSpacing(3)
            if model.showOriginal && !original.isEmpty && original != translation {
                Text(original).font(.system(size: max(12, model.fontSize * 0.65))).foregroundStyle(theme.secondary)
            }
        }
        .multilineTextAlignment(mine ? .trailing : .leading)
        .padding(.horizontal, 12).padding(.vertical, mine ? 9 : 3)
        .background(mine ? theme.accent.opacity(0.10) : Color.clear, in: inner)
        .overlay(alignment: .leading) {
            if !mine { Capsule().fill(theme.accent).frame(width: 3).padding(.vertical, 4) }
        }
        .padding(mine ? .leading : .trailing, 34)
        .frame(maxWidth: .infinity, alignment: mine ? .trailing : .leading)
        .opacity(live ? 0.76 : 1).textSelection(.enabled)
    }

    private var compactCaption: some View {
        let last = model.lines.last { !$0.mine }
        let live = !model.remoteLive.isEmpty
        let preview = model.remoteLivePreview
        let title = live ? (preview.isEmpty ? model.remoteLive : preview) + " …" : last?.translated ?? placeholder
        let original = live ? (preview.isEmpty ? "" : model.remoteLive) : last?.original ?? ""
        return VStack(spacing: 3) {
            Text(title).font(.system(size: model.fontSize + 2, weight: .semibold)).lineLimit(2).minimumScaleFactor(0.58)
            if model.showOriginal && !original.isEmpty && original != title {
                Text(original).font(.system(size: max(12, min(17, model.fontSize * 0.65)))).lineLimit(1).foregroundStyle(theme.secondary)
            }
        }
        .multilineTextAlignment(.center).frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var inputBar: some View {
        HStack(spacing: 10) {
            Image(systemName: "keyboard").foregroundStyle(theme.secondary)
            TextField("", text: $model.draft, prompt: Text(L("输入文字，回车译成\(model.remoteName)", "Type and press Return to translate to \(model.remoteName)")).foregroundStyle(theme.secondary))
                .textFieldStyle(.plain).font(.system(size: 14)).onSubmit(send)
            Button(action: send) {
                Image(systemName: "arrow.up.circle.fill").font(.system(size: 22))
                    .foregroundStyle(model.draft.isEmpty ? theme.secondary : theme.accent)
            }
            .buttonStyle(.plain).disabled(model.draft.isEmpty || !model.active)
            .accessibilityLabel(L("翻译并播报", "Translate and speak"))
        }
        .padding(.horizontal, 12).frame(height: 40)
        .background(theme.surface, in: inner).overlay(inner.strokeBorder(theme.rule).allowsHitTesting(false))
        .padding(.top, 6)
    }

    private func send() {
        let message = model.draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard model.active, !message.isEmpty else { return }
        if model.outputDevice != nil && !model.listeners.isEmpty { model.draft = "" }
        model.onType?(message)
    }

    private func icon(_ name: String, _ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: name).font(.system(size: 13, weight: .medium)).foregroundStyle(theme.secondary)
                .frame(width: 24, height: 26).contentShape(Rectangle())
        }
        .buttonStyle(.plain).help(title).accessibilityLabel(title)
    }
}
