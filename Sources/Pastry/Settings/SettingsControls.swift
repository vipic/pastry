import SwiftUI
import AppKit
import Carbon

// MARK: - File-local layout (not shared design tokens)
private enum Local {
    enum Settings {
        static let borderStrongOpacity: Double = 0.50
        static let switchHeight: CGFloat = 20
        static let switchHitHeight: CGFloat = 26
        static let switchHitWidth: CGFloat = 46
        static let switchShadowIdleOpacity: Double = 0.16
        static let switchShadowIdleRadius: CGFloat = 2
        static let switchShadowPressedOpacity: Double = 0.12
        static let switchShadowPressedRadius: CGFloat = 1
        static let switchShadowY: CGFloat = 1
        static let switchThumbInset: CGFloat = 2
        static let switchThumbSize = switchHeight - 2 * switchThumbInset
        static let switchWidth: CGFloat = 34
    }
}

enum SettingsButtonKind {
    case primary
    case secondary
    case ghost
    case danger
}

private struct SettingsHoverFeedback: ViewModifier {
    let radius: CGFloat
    let tint: Color
    @Environment(\.isEnabled) private var isEnabled
    @State private var hovered = false

    func body(content: Content) -> some View {
        content
            .overlay {
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .fill(hovered && isEnabled ? tint : .clear)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
            .onHover { hovered = $0 }
    }
}

extension View {
    func settingsHoverFeedback(radius: CGFloat = UIConstants.Radius.button, tint: Color = PastryPalette.hairline) -> some View {
        modifier(SettingsHoverFeedback(radius: radius, tint: tint))
    }
}

struct SettingsPillButtonStyle: ButtonStyle {
    var kind: SettingsButtonKind = .secondary
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: UIConstants.TypeSize.callout, weight: .semibold))
            .foregroundStyle(foreground)
            .padding(.horizontal, 10)
            .frame(minHeight: UIConstants.Settings.compactControlHeight)
            .background(buttonBackground(isPressed: configuration.isPressed))
            .contentShape(Rectangle())
            .settingsHoverFeedback(tint: kind == .danger && colorScheme == .dark ? PastryPalette.dangerText.opacity(UIConstants.Settings.hairlineOpacity) : PastryPalette.hairline)
            .scaleEffect(reduceMotion ? 1 : (configuration.isPressed ? 0.98 : 1))
            .animation(reduceMotion ? nil : .easeOut(duration: UIConstants.Motion.instant), value: configuration.isPressed)
    }

    private var foreground: Color {
        switch kind {
        case .primary:
            return .white
        case .danger:
            return colorScheme == .dark ? PastryPalette.dangerText : .white
        case .secondary:
            return PastryPalette.ink
        case .ghost:
            return PastryPalette.muted
        }
    }

    @ViewBuilder
    private func buttonBackground(isPressed: Bool) -> some View {
        RoundedRectangle(cornerRadius: UIConstants.Radius.button, style: .continuous)
            .fill(fillColor.opacity(isPressed ? UIConstants.Settings.pressedOpacity : 1))
            .overlay(
                RoundedRectangle(cornerRadius: UIConstants.Radius.button, style: .continuous)
                    .stroke(borderColor, lineWidth: UIConstants.Stroke.hairline)
            )
    }

    private var fillColor: Color {
        switch kind {
        case .primary:
            return PastryPalette.primaryActionFill
        case .danger where colorScheme == .light:
            return PastryPalette.danger
        case .secondary, .danger:
            return PastryPalette.controlSurface.opacity(UIConstants.Settings.secondaryFillOpacity)
        case .ghost:
            return .clear
        }
    }

    private var borderColor: Color {
        switch kind {
        case .primary:
            return PastryPalette.warmBorder.opacity(Local.Settings.borderStrongOpacity)
        case .danger where colorScheme == .light:
            return PastryPalette.dangerBorder.opacity(Local.Settings.borderStrongOpacity)
        case .secondary, .danger:
            return PastryPalette.ink.opacity(UIConstants.Settings.borderOpacity)
        case .ghost:
            return .clear
        }
    }
}

private struct DropdownPresentation {
    let anchor: Anchor<CGRect>
    let height: CGFloat
    let dismiss: () -> Void
    let content: AnyView
}

private enum DropdownPreference: PreferenceKey {
    static var defaultValue: DropdownPresentation? { nil }
    static func reduce(value: inout DropdownPresentation?, nextValue: () -> DropdownPresentation?) {
        if let next = nextValue() { value = next }
    }
}

extension View {
    // 在设置窗口上层绘制，避开分组圆角与 ScrollView 的裁剪。
    func settingsDropdownLayer() -> some View {
        overlayPreferenceValue(DropdownPreference.self) { menu in
            if let menu {
                GeometryReader { proxy in
                    let rect = proxy[menu.anchor]
                    let gap = UIConstants.Radius.sm
                    let below = rect.maxY + gap
                    let top = below + menu.height <= proxy.size.height ? below : max(0, rect.minY - gap - menu.height)
                    ZStack(alignment: .topTrailing) {
                        Color.clear.contentShape(Rectangle()).onTapGesture { menu.dismiss() }
                            .accessibilityHidden(true)
                        menu.content
                            .frame(minWidth: rect.width)
                            .fixedSize()
                            .background(PastryPalette.settingsGroup, in: RoundedRectangle(cornerRadius: UIConstants.Radius.card))
                            .overlay(RoundedRectangle(cornerRadius: UIConstants.Radius.card)
                                .strokeBorder(PastryPalette.hairline, lineWidth: UIConstants.Stroke.hairline))
                            .shadow(color: .black.opacity(UIConstants.Shadow.Icon.softOpacity),
                                    radius: UIConstants.Shadow.Icon.softRadius, y: UIConstants.Shadow.Icon.softY)
                            .padding(.trailing, max(0, proxy.size.width - rect.maxX))
                            .padding(.top, top)
                    }
                    .onReceive(NotificationCenter.default.publisher(for: NSApplication.didResignActiveNotification)) { _ in menu.dismiss() }
                }
                .transition(.identity)
            }
        }
    }
}

struct SettingsDropdown<Value: Hashable>: View {
    @Binding var selection: Value
    let options: [Value]
    let title: (Value) -> String
    @State private var presented = false

    var body: some View {
        Button { presented.toggle() } label: {
            HStack(spacing: UIConstants.Radius.button) {
                Text(title(selection))
                    .font(.system(size: UIConstants.TypeSize.callout))
                    .lineLimit(1)
                Image(systemName: "chevron.up.chevron.down")
                    .font(.system(size: UIConstants.TypeSize.caption, weight: .semibold))
                    .foregroundStyle(PastryPalette.muted)
            }
            .fixedSize(horizontal: true, vertical: false)
            .padding(.leading, UIConstants.Radius.card)
            .padding(.trailing, UIConstants.Radius.control)
            .frame(height: UIConstants.Settings.compactControlHeight)
            .background(PastryPalette.hairline, in: RoundedRectangle(cornerRadius: UIConstants.Radius.control))
            .settingsHoverFeedback(radius: UIConstants.Radius.control)
        }
        .buttonStyle(.plain)
        .foregroundStyle(PastryPalette.ink)
        .accessibilityValue(title(selection))
        .anchorPreference(key: DropdownPreference.self, value: .bounds) { anchor in
            presented ? DropdownPresentation(anchor: anchor,
                height: CGFloat(options.count) * UIConstants.Control.iconButtonSize + 2 * UIConstants.Radius.control,
                dismiss: { presented = false },
                content: AnyView(SettingsDropdownOptions(selection: $selection, options: options, title: title,
                                                        dismiss: { presented = false }))) : nil
        }
    }
}

private struct SettingsDropdownOptions<Value: Hashable>: View {
    @Binding var selection: Value
    let options: [Value]
    let title: (Value) -> String
    let dismiss: () -> Void
    @State private var hovered: Value?
    @FocusState private var focused: Value?

    var body: some View {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(options, id: \.self) { option in
                    Button {
                        dismiss()
                        selection = option
                    } label: {
                        HStack {
                            Text(title(option))
                            Spacer(minLength: UIConstants.Radius.button)
                            Image(systemName: "checkmark")
                                .foregroundStyle(PastryPalette.muted)
                                .opacity(option == selection ? 1 : 0)
                                .accessibilityHidden(true)
                        }
                        .padding(.horizontal, UIConstants.Radius.button)
                        .frame(height: UIConstants.Control.iconButtonSize)
                        .background(hovered == option || (hovered == nil && focused == option) ? PastryPalette.hairline : .clear,
                                    in: RoundedRectangle(cornerRadius: UIConstants.Radius.control))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .focused($focused, equals: option)
                    .onHover { inside in
                        if inside { hovered = option } else if hovered == option { hovered = nil }
                    }
                    .accessibilityAddTraits(option == selection ? .isSelected : [])
                }
            }
            .padding(UIConstants.Radius.control)
            .fixedSize(horizontal: false, vertical: true)
            .foregroundStyle(PastryPalette.ink)
            .onAppear { hovered = nil; focused = selection }
            .onMoveCommand { direction in
                guard let index = options.firstIndex(of: focused ?? selection) else { return }
                switch direction {
                case .up: focused = options[max(0, index - 1)]
                case .down: focused = options[min(options.count - 1, index + 1)]
                default: return
                }
                hovered = nil
            }
            .onExitCommand { dismiss() }
    }
}

struct SettingsSwitchStyle: ToggleStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var switchAnimation: Animation? {
        reduceMotion ? nil : .spring(response: UIConstants.Motion.slow, dampingFraction: 0.74, blendDuration: 0.08)
    }

    func makeBody(configuration: Configuration) -> some View {
        Button {
            withAnimation(switchAnimation) {
                configuration.isOn.toggle()
            }
        } label: {
            EmptyView()
        }
        .buttonStyle(SettingsSwitchButtonStyle(isOn: configuration.isOn, animation: switchAnimation))
    }
}

struct SettingsSwitchButtonStyle: ButtonStyle {
    let isOn: Bool
    let animation: Animation?

    func makeBody(configuration: Configuration) -> some View {
        SettingsSwitchBody(
            isOn: isOn,
            isPressed: configuration.isPressed,
            animation: animation
        )
    }
}

struct SettingsSwitchBody: View {
    let isOn: Bool
    let isPressed: Bool
    let animation: Animation?
    @State private var hovered = false
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack(alignment: isOn ? .trailing : .leading) {
            Capsule(style: .continuous)
                .fill(trackFill)
                .overlay(Capsule().fill(hovered && isEnabled ? trackHoverFill : .clear))
                .overlay(
                    Capsule(style: .continuous)
                        .stroke(trackStroke, lineWidth: UIConstants.Stroke.hairline)
                )

            Circle()
                .fill(isOn ? PastryPalette.switchOnThumb : Color.white)
                .shadow(
                    color: .black.opacity(isPressed ? Local.Settings.switchShadowPressedOpacity : Local.Settings.switchShadowIdleOpacity),
                    radius: isPressed ? Local.Settings.switchShadowPressedRadius : Local.Settings.switchShadowIdleRadius,
                    x: 0,
                    y: Local.Settings.switchShadowY
                )
                .frame(width: Local.Settings.switchThumbSize, height: Local.Settings.switchThumbSize)
                .scaleEffect(reduceMotion ? 1 : (isPressed ? 0.92 : 1))
                .padding(Local.Settings.switchThumbInset)
        }
        .frame(width: Local.Settings.switchWidth, height: Local.Settings.switchHeight)
        .frame(width: Local.Settings.switchHitWidth, height: Local.Settings.switchHitHeight, alignment: .trailing)
        .contentShape(Capsule(style: .continuous))
        .onHover { hovered = $0 }
        .animation(animation, value: isOn)
        .animation(reduceMotion ? nil : .easeOut(duration: UIConstants.Motion.fast), value: isPressed)
    }

    private var trackFill: Color {
        isOn
            ? PastryPalette.switchOn
            : PastryPalette.switchOff
    }

    @Environment(\.colorScheme) private var colorScheme

    private var trackHoverFill: Color {
        guard colorScheme == .dark else { return PastryPalette.hairline }
        return isOn ? PastryPalette.ink : PastryPalette.supportingText
    }

    private var trackStroke: Color {
        isOn && colorScheme == .light
            ? PastryPalette.warmBorder.opacity(Local.Settings.borderStrongOpacity)
            : PastryPalette.ink.opacity(UIConstants.Settings.borderOpacity)
    }
}

struct ShortcutCaptureView: NSViewRepresentable {
    @Binding var isRecording: Bool
    var onPreview: (Int?, Int) -> Void
    var onCommit: (Int, Int) -> Void
    var onStartRecording: () -> Void
    var onCancelRecording: () -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }

    func makeNSView(context: Context) -> ShortcutCaptureField {
        let field = ShortcutCaptureField()
        field.coordinator = context.coordinator
        return field
    }

    func updateNSView(_ nsView: ShortcutCaptureField, context: Context) {
        context.coordinator.parent = self
        nsView.coordinator = context.coordinator
        if isRecording {
            nsView.beginRecordingIfNeeded()
        } else {
            nsView.endRecordingIfNeeded()
        }
    }

    final class Coordinator: NSObject {
        var parent: ShortcutCaptureView

        init(parent: ShortcutCaptureView) {
            self.parent = parent
            super.init()
        }

        func preview(keyCode: Int?, modifiers: Int) {
            parent.onPreview(keyCode, modifiers)
        }

        func startRecording() {
            parent.onStartRecording()
        }

        func cancelRecording() {
            parent.isRecording = false
            parent.onCancelRecording()
        }

        func commit(keyCode: Int, modifiers: Int) {
            parent.onCommit(keyCode, modifiers)
            parent.isRecording = false
        }
    }
}

final class ShortcutCaptureField: NSControl {
    weak var coordinator: ShortcutCaptureView.Coordinator?
    private var recording = false

    override var acceptsFirstResponder: Bool { true }

    func beginRecordingIfNeeded() {
        guard !recording else { return }
        recording = true
        coordinator?.startRecording()
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.window?.makeFirstResponder(self)
        }
    }

    func endRecordingIfNeeded() {
        guard recording else { return }
        recording = false
        if window?.firstResponder === self {
            window?.makeFirstResponder(nil)
        }
    }

    override func keyDown(with event: NSEvent) {
        guard recording else {
            super.keyDown(with: event)
            return
        }

        let code = Int(event.keyCode)
        if code == 53 {
            cancelRecording()
            return
        }

        let nseventMods = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        guard nseventMods.contains(.command) || nseventMods.contains(.option)
            || nseventMods.contains(.control) || nseventMods.contains(.shift)
        else {
            SoundFeedback.invalidAction()
            return
        }

        let carbonMods = Int(nseventModifiersToCarbon(nseventMods))
        coordinator?.preview(keyCode: code, modifiers: carbonMods)
        recording = false
        coordinator?.commit(keyCode: code, modifiers: carbonMods)
        window?.makeFirstResponder(nil)
    }

    override func flagsChanged(with event: NSEvent) {
        guard recording else {
            super.flagsChanged(with: event)
            return
        }

        let nseventMods = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        let carbonMods = Int(nseventModifiersToCarbon(nseventMods))
        coordinator?.preview(keyCode: nil, modifiers: carbonMods)
    }

    override func resignFirstResponder() -> Bool {
        if recording {
            cancelRecording()
        }
        return super.resignFirstResponder()
    }

    private func cancelRecording() {
        recording = false
        coordinator?.cancelRecording()
        window?.makeFirstResponder(nil)
    }
}

/// 让 AppKit 将导航标题和窗口按钮排在同一条工具栏，而不是猜测红绿灯的位置。
struct SettingsWindowChromeConfigurator<Header: View>: NSViewRepresentable {
    let minSize: NSSize
    let travel: CGFloat
    let expanded: Bool
    let reduceMotion: Bool
    @ViewBuilder let header: () -> Header

    func makeNSView(context: Context) -> ToolbarAnchor {
        ToolbarAnchor(header: header(), minSize: minSize, travel: travel, inset: expanded ? travel : 0)
    }

    func updateNSView(_ view: ToolbarAnchor, context: Context) {
        view.host.rootView = header()
        view.slide(to: expanded ? travel : 0, animated: !reduceMotion)
    }

    final class ToolbarAnchor: NSView, NSToolbarDelegate {
        let host: NSHostingView<Header>
        let minSize: NSSize
        let headerID = NSToolbarItem.Identifier("settings.navigation")

        let track = NSView()
        let leading: NSLayoutConstraint

        init(header: Header, minSize: NSSize, travel: CGFloat, inset: CGFloat) {
            self.host = NSHostingView(rootView: header)
            self.minSize = minSize
            leading = host.leadingAnchor.constraint(equalTo: track.leadingAnchor, constant: inset)
            super.init(frame: .zero)
            isHidden = true
            track.addSubview(host)
            host.translatesAutoresizingMaskIntoConstraints = false
            host.sizingOptions = [.intrinsicContentSize]
            NSLayoutConstraint.activate([
                leading,
                host.centerYAnchor.constraint(equalTo: track.centerYAnchor),
                track.heightAnchor.constraint(equalTo: host.heightAnchor),
                track.widthAnchor.constraint(equalTo: host.widthAnchor, constant: travel)
            ])
            track.setFrameSize(track.fittingSize)
        }

        func slide(to inset: CGFloat, animated: Bool) {
            guard leading.constant != inset else { return }
            track.layoutSubtreeIfNeeded()
            NSAnimationContext.runAnimationGroup { context in
                context.duration = animated ? UIConstants.Motion.medium : 0
                context.timingFunction = CAMediaTimingFunction(name: .easeOut)
                leading.animator().constant = inset
            }
        }

        required init?(coder: NSCoder) { nil }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            guard let window else { return }
            window.minSize = minSize
            window.toolbarStyle = .unified
            let toolbar = NSToolbar(identifier: "settings.toolbar")
            toolbar.displayMode = .iconOnly
            toolbar.delegate = self
            window.toolbar = toolbar
        }

        func toolbarDefaultItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] { [headerID] }
        func toolbarAllowedItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] { [headerID] }

        func toolbar(_ toolbar: NSToolbar, itemForItemIdentifier id: NSToolbarItem.Identifier,
                     willBeInsertedIntoToolbar flag: Bool) -> NSToolbarItem? {
            guard id == headerID else { return nil }
            let item = NSToolbarItem(itemIdentifier: id)
            item.isNavigational = true
            item.isBordered = false
            item.view = track
            return item
        }
    }
}
