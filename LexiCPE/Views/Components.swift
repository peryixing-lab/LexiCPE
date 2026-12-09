//
//  Components.swift
//  LexiCPE
//
//  Shared macOS-native building blocks: cards, buttons, switches, segmented
//  controls, chips, table chrome, empty/error states, confirm sheets and toasts.
//

import SwiftUI
import AppKit

// MARK: - Surfaces

struct MacCard<Content: View>: View {
    var padding: CGFloat = 0
    var radius: CGFloat = Layout.cardRadius
    @ViewBuilder var content: Content
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        content
            .padding(padding)
            .background {
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .fill(Color.surface)
                    .shadow(color: .black.opacity(scheme == .dark ? 0.25 : 0.035), radius: 2, x: 0, y: 1)
            }
            .overlay {
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .strokeBorder(Color.borderSubtle, lineWidth: 1)
            }
    }
}

struct MacSubblock<Content: View>: View {
    var padding: CGFloat = 10
    @ViewBuilder var content: Content

    var body: some View {
        content
            .padding(padding)
            .background(RoundedRectangle(cornerRadius: Layout.subblockRadius, style: .continuous)
                .fill(Color.subtle))
    }
}

struct MacDivider: View {
    var inset: CGFloat = 0
    var body: some View {
        Rectangle()
            .fill(Color.divider)
            .frame(height: 1)
            .padding(.leading, inset)
    }
}

// MARK: - Buttons

enum MacButtonKind {
    case primary, secondary, destructive, dangerSolid
}

struct MacButton: View {
    let title: String
    var icon: String? = nil
    var kind: MacButtonKind = .secondary
    var enabled: Bool = true
    var fullWidth: Bool = false
    let action: () -> Void

    @State private var hovered = false

    private var foreground: Color {
        switch kind {
        case .primary, .dangerSolid: return .white
        case .secondary: return .textPrimary
        case .destructive: return .statusDanger
        }
    }

    private var background: Color {
        switch kind {
        case .primary: return hovered ? .accentHover : .accent
        case .secondary: return hovered ? .hover : .surface
        case .destructive: return hovered ? .statusDangerSoft.opacity(1.4) : .statusDangerSoft
        case .dangerSolid: return hovered ? .statusDanger.opacity(0.88) : .statusDanger
        }
    }

    private var border: Color {
        switch kind {
        case .secondary: return .borderStrong
        case .destructive: return .statusDanger.opacity(0.28)
        default: return .clear
        }
    }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                if let icon { Image(systemName: icon).font(.app(size: 11, weight: .semibold)) }
                Text(title).font(.app(size: 12.5, weight: kind == .primary || kind == .dangerSolid ? .semibold : .medium))
            }
            .foregroundStyle(foreground)
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .frame(maxWidth: fullWidth ? .infinity : nil)
            .background {
                RoundedRectangle(cornerRadius: Layout.controlRadius, style: .continuous)
                    .fill(background)
            }
            .overlay {
                RoundedRectangle(cornerRadius: Layout.controlRadius, style: .continuous)
                    .strokeBorder(border, lineWidth: 1)
            }
        }
        .buttonStyle(MacPressStyle())
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.45)
        .onHover { inside in withAnimation(Motion.hover) { hovered = inside } }
    }
}

struct MacIconButton: View {
    let systemImage: String
    var help: String = ""
    var tint: Color = Color.textSecondary
    var spinning: Bool = false
    var size: CGFloat = 28
    var bordered: Bool = true
    let action: () -> Void

    @State private var hovered = false

    var body: some View {
        Button(action: action) {
            Group {
                if spinning {
                    SpinningSymbol(systemImage: systemImage, isSpinning: true,
                                   font: .app(size: 12, weight: .semibold), tint: tint)
                } else {
                    Image(systemName: systemImage)
                        .font(.app(size: 12, weight: .semibold))
                        .foregroundStyle(hovered ? Color.textPrimary : tint)
                }
            }
            .frame(width: size, height: size)
            .background {
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(hovered ? Color.hover : (bordered ? Color.surface : Color.clear))
            }
            .overlay {
                if bordered {
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .strokeBorder(Color.borderSubtle, lineWidth: 1)
                }
            }
        }
        .buttonStyle(MacPressStyle(scale: 0.94))
        .onHover { inside in withAnimation(Motion.hover) { hovered = inside } }
        .help(help)
    }
}

struct MacPressStyle: ButtonStyle {
    var scale: CGFloat = 0.98
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? scale : 1)
            .opacity(configuration.isPressed ? 0.92 : 1)
            .animation(Motion.press, value: configuration.isPressed)
    }
}

// MARK: - Switch

struct MacSwitchStyle: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        Button {
            withAnimation(.spring(response: 0.28, dampingFraction: 0.86)) {
                configuration.isOn.toggle()
            }
        } label: {
            Capsule()
                .fill(configuration.isOn ? Color.accent : Color.switchOff)
                .frame(width: 36, height: 20)
                .overlay(alignment: configuration.isOn ? .trailing : .leading) {
                    Circle()
                        .fill(.white)
                        .frame(width: 16, height: 16)
                        .padding(.horizontal, 2)
                        .shadow(color: .black.opacity(0.18), radius: 1, y: 0.5)
                }
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Segmented control

struct MacSegmented<Value: Hashable>: View {
    struct Item: Identifiable {
        let value: Value
        let title: String
        var id: Value { value }
    }

    let items: [Item]
    @Binding var selection: Value
    @Namespace private var namespace

    init(_ items: [(Value, String)], selection: Binding<Value>) {
        self.items = items.map { Item(value: $0.0, title: $0.1) }
        self._selection = selection
    }

    var body: some View {
        HStack(spacing: 2) {
            ForEach(items) { item in
                Button {
                    withAnimation(Motion.pill) { selection = item.value }
                } label: {
                    Text(item.title)
                        .font(.app(size: 12, weight: selection == item.value ? .semibold : .medium))
                        .foregroundStyle(selection == item.value ? Color.textPrimary : Color.textSecondary)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background {
                            if selection == item.value {
                                RoundedRectangle(cornerRadius: 5, style: .continuous)
                                    .fill(Color.segmentThumb)
                                    .shadow(color: .black.opacity(0.10), radius: 1, y: 0.5)
                                    .matchedGeometryEffect(id: "macSegment", in: namespace)
                            }
                        }
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(2)
        .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Color.segmentTrack))
    }
}

// MARK: - Search & chips

struct MacSearchField: View {
    var placeholder: String
    @Binding var text: String
    var width: CGFloat? = nil

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass")
                .font(.app(size: 11, weight: .medium))
                .foregroundStyle(Color.textTertiary)
            TextField("", text: $text,
                      prompt: Text(placeholder).foregroundColor(Color.textTertiary))
                .textFieldStyle(.plain)
                .font(.app(size: 12))
                .foregroundStyle(Color.textPrimary)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .frame(width: width)
        .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Color.subtle))
        .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous)
            .strokeBorder(Color.borderSubtle, lineWidth: 1))
    }
}

struct MacChip: View {
    let title: String
    var subtitle: String? = nil
    let active: Bool
    let action: () -> Void

    @State private var hovered = false

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                    .font(.app(size: 12.5, weight: .semibold))
                    .foregroundStyle(active ? Color.accent : Color.textPrimary)
                if let subtitle {
                    Text(subtitle)
                        .font(.app(size: 10))
                        .foregroundStyle(Color.textTertiary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 12)
            .padding(.vertical, 6.5)
            .background {
                RoundedRectangle(cornerRadius: Layout.subblockRadius, style: .continuous)
                    .fill(active ? Color.accentSoft : (hovered ? Color.hover : Color.subtle))
            }
            .overlay {
                RoundedRectangle(cornerRadius: Layout.subblockRadius, style: .continuous)
                    .strokeBorder(active ? Color.accent : Color.borderSubtle, lineWidth: 1)
            }
        }
        .buttonStyle(.plain)
        .onHover { inside in withAnimation(Motion.hover) { hovered = inside } }
    }
}

// MARK: - Small labels

struct StatusPill: View {
    let text: String
    var tint: Color = .textSecondary
    var soft: Color? = nil
    var mono: Bool = false
    var showDot: Bool = false
    var bordered: Bool = false

    var body: some View {
        HStack(spacing: 5) {
            if showDot {
                Circle().fill(tint).frame(width: 6, height: 6)
            }
            Text(text)
                .font(mono ? .app(size: 11.5, weight: .medium, design: .monospaced)
                            : .app(size: 11.5, weight: .medium))
                .foregroundStyle(tint)
                .lineLimit(1)
                .monospacedDigit()
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 4)
        .background(Capsule().fill(soft ?? tint.opacity(0.10)))
        .overlay {
            if bordered {
                Capsule().strokeBorder(Color.borderSubtle, lineWidth: 1)
            }
        }
    }
}

struct MetricBar: View {
    var percent: Double
    var tint: Color
    var height: CGFloat = 3

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.switchOff.opacity(0.55))
                Capsule().fill(tint)
                    .frame(width: geo.size.width * CGFloat(max(0, min(100, percent)) / 100))
            }
        }
        .frame(height: height)
    }
}

struct SectionLabel: View {
    let title: String
    var tint: Color = .textSecondary
    var body: some View {
        Text(title)
            .font(.app(size: 12, weight: .semibold))
            .foregroundStyle(tint)
            .padding(.leading, 2)
    }
}

struct MacRow<Trailing: View>: View {
    let title: String
    var subtitle: String? = nil
    var icon: String? = nil
    @ViewBuilder var trailing: Trailing

    var body: some View {
        HStack(spacing: 12) {
            if let icon {
                Image(systemName: icon)
                    .font(.app(size: 13, weight: .medium))
                    .foregroundStyle(Color.textSecondary)
                    .frame(width: 20)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.app(size: 13, weight: .medium))
                    .foregroundStyle(Color.textPrimary)
                if let subtitle {
                    Text(subtitle)
                        .font(.app(size: 11.5))
                        .foregroundStyle(Color.textTertiary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 12)
            trailing
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
    }
}

// MARK: - State views

struct StateAction {
    let title: String
    var kind: MacButtonKind = .secondary
    var icon: String? = nil
    let action: () -> Void
}

struct StateView: View {
    enum Kind { case loading, empty, error }

    var kind: Kind
    var icon: String? = nil
    var title: String
    var message: String? = nil
    var primary: StateAction? = nil
    var secondary: StateAction? = nil

    private var defaultIcon: String {
        switch kind {
        case .loading: return "arrow.triangle.2.circlepath"
        case .empty: return "tray"
        case .error: return "exclamationmark.triangle"
        }
    }

    private var tint: Color {
        switch kind {
        case .loading: return .textTertiary
        case .empty: return .textTertiary
        case .error: return .statusDanger
        }
    }

    var body: some View {
        VStack(spacing: 10) {
            if kind == .loading {
                ProgressView().controlSize(.small)
            } else {
                Image(systemName: icon ?? defaultIcon)
                    .font(.app(size: 28, weight: .light))
                    .foregroundStyle(tint.opacity(0.7))
            }
            Text(title)
                .font(.app(size: 13, weight: .medium))
                .foregroundStyle(Color.textSecondary)
                .multilineTextAlignment(.center)
            if let message {
                Text(message)
                    .font(.app(size: 11.5))
                    .foregroundStyle(Color.textTertiary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 360)
            }
            if primary != nil || secondary != nil {
                HStack(spacing: 8) {
                    if let secondary {
                        MacButton(title: secondary.title, icon: secondary.icon,
                                  kind: secondary.kind, action: secondary.action)
                    }
                    if let primary {
                        MacButton(title: primary.title, icon: primary.icon,
                                  kind: primary.kind, action: primary.action)
                    }
                }
                .padding(.top, 2)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(24)
    }
}

// MARK: - Confirm dialog

struct ConfirmRequest: Identifiable {
    let id = UUID()
    var title: String
    var message: String
    var confirmTitle: String = "确认"
    var destructive: Bool = true
    var action: () -> Void
}

struct ConfirmDialog: View {
    let request: ConfirmRequest
    let onCancel: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            ZStack {
                Circle().fill(request.destructive ? Color.statusDangerSoft : Color.accentSoft)
                    .frame(width: 44, height: 44)
                Image(systemName: request.destructive ? "exclamationmark.triangle.fill" : "questionmark")
                    .font(.app(size: 19, weight: .semibold))
                    .foregroundStyle(request.destructive ? Color.statusDanger : Color.accent)
            }
            .padding(.top, 20)

            Text(request.title)
                .font(.app(size: 14.5, weight: .semibold))
                .foregroundStyle(Color.textPrimary)
                .padding(.top, 10)

            Text(request.message)
                .font(.app(size: 12))
                .foregroundStyle(Color.textSecondary)
                .multilineTextAlignment(.center)
                .lineSpacing(2)
                .padding(.horizontal, 20)
                .padding(.top, 6)

            HStack(spacing: 10) {
                MacButton(title: "取消", kind: .secondary, fullWidth: true) { onCancel() }
                    .keyboardShortcut(.cancelAction)
                MacButton(title: request.confirmTitle,
                          kind: request.destructive ? .dangerSolid : .primary,
                          fullWidth: true) {
                    onCancel()
                    request.action()
                }
                .keyboardShortcut(.defaultAction)
            }
            .padding(16)
        }
        .frame(width: 340)
        .background {
            ZStack {
                VisualEffectView(material: .hudWindow, blending: .withinWindow)
                Color.modalBg
            }
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .overlay {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(Color.borderStrong, lineWidth: 1)
        }
        .shadow(color: .black.opacity(0.24), radius: 24, y: 10)
    }
}

extension View {
    func macConfirm(_ request: Binding<ConfirmRequest?>) -> some View {
        overlay {
            if let current = request.wrappedValue {
                ZStack {
                    Color.black.opacity(0.28).ignoresSafeArea()
                        .onTapGesture { request.wrappedValue = nil }
                    ConfirmDialog(request: current) { request.wrappedValue = nil }
                }
                .transition(.opacity)
                .onExitCommand { request.wrappedValue = nil }
            }
        }
        .animation(.easeOut(duration: 0.16), value: request.wrappedValue?.id)
    }
}

// MARK: - Toast

private struct ToastModifier: ViewModifier {
    @Binding var message: String?

    func body(content: Content) -> some View {
        content
            .overlay(alignment: .bottom) {
                if let message {
                    Text(message)
                        .font(.app(size: 12, weight: .medium))
                        .foregroundStyle(Color.canvas)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .background(Capsule().fill(Color.textPrimary))
                        .shadow(color: .black.opacity(0.16), radius: 8, y: 3)
                        .padding(.bottom, 22)
                        .transition(.opacity.combined(with: .move(edge: .bottom)))
                }
            }
            .task(id: message) {
                guard message != nil else { return }
                try? await Task.sleep(nanoseconds: 2_000_000_000)
                guard !Task.isCancelled else { return }
                withAnimation(.easeOut(duration: 0.18)) { message = nil }
            }
    }
}

extension View {
    func macToast(_ message: Binding<String?>) -> some View {
        modifier(ToastModifier(message: message))
    }
}
