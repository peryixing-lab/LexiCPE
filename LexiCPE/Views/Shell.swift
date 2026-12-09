//
//  Shell.swift
//  LexiCPE
//
//  The window shell: vibrant sidebar, unified toolbar and the page container.
//

import SwiftUI
import AppKit

struct AppShell: View {
    @EnvironmentObject var store: CPEStore
    @EnvironmentObject var nav: AppNavigation

    var body: some View {
        HStack(spacing: 0) {
            SidebarView()
                .frame(width: Layout.sidebarWidth)
                .background {
                    ZStack {
                        VisualEffectView(material: .sidebar, blending: .behindWindow)
                        Color.sidebarTint
                    }
                    .ignoresSafeArea()
                }

            Rectangle().fill(Color.borderSubtle).frame(width: 1)

            VStack(spacing: 0) {
                AppToolbar()
                Rectangle().fill(Color.borderSubtle).frame(height: 1)
                page
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .background(Color.canvas)
        }
        .background(Color.canvas)
    }

    @ViewBuilder
    private var page: some View {
        switch nav.selection {
        case .dashboard: HomeView()
        case .sms:       SMSView()
        case .control:   ControlView()
        case .lockBand:  LockBandView()
        case .params:    ParamsView()
        case .settings:  SettingsView()
        }
    }
}

// MARK: - Sidebar

struct SidebarView: View {
    @EnvironmentObject var store: CPEStore
    @EnvironmentObject var live: LiveTelemetry
    @EnvironmentObject var updater: UpdateManager
    @EnvironmentObject var nav: AppNavigation

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            WindowDragArea()
                .frame(height: Layout.trafficLightStripHeight)
            deviceHeader
            MacDivider().padding(.horizontal, 12)
            navList
            Spacer(minLength: 6)
            footer
        }
        .padding(.bottom, 12)
    }

    private var modelName: String {
        store.device.model == "-" || store.device.model.isEmpty ? "H153-381" : store.device.model
    }

    private var networkType: String {
        store.device.networkType == "-" ? "未连接" : store.device.networkType
    }

    private var bandText: String {
        let summary = Fmt.band(live.signal.band)
        if summary != "-" { return summary }
        if let width = live.signal.serving?.bandwidth, !width.isEmpty, width != "-" {
            return width.replacingOccurrences(of: " ", with: "")
        }
        return "—"
    }

    private var deviceHeader: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 9) {
                ZStack {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(Color.accentSoft)
                    Image(systemName: "wifi.router.fill")
                        .font(.app(size: 15, weight: .semibold))
                        .foregroundStyle(Color.accent)
                }
                .frame(width: 32, height: 32)

                VStack(alignment: .leading, spacing: 1) {
                    HStack(spacing: 6) {
                        Text(modelName)
                            .font(.app(size: 13.5, weight: .semibold))
                            .foregroundStyle(Color.textPrimary)
                            .lineLimit(1)
                        PulsingDot(color: live.connected ? .statusGood : .statusWarn,
                                   size: 7,
                                   active: live.connected)
                    }
                    Text("\(store.bridge.host) · \(networkType)")
                        .font(.app(size: 11))
                        .foregroundStyle(Color.textSecondary)
                        .monospacedDigit()
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }
                Spacer(minLength: 0)
                SignalBars(bars: live.signal.bars, height: 14,
                           tint: live.signal.bars >= 4 ? Color.statusGood
                               : (live.signal.bars >= 2 ? Color.statusWarn : Color.statusDanger))
            }

            HStack(spacing: 6) {
                Text(store.device.operatorName == "-" ? "未连接" : store.device.operatorName)
                    .font(.app(size: 11))
                    .foregroundStyle(Color.textTertiary)
                    .lineLimit(1)
                Spacer(minLength: 4)
                Text(bandText)
                    .font(.app(size: 10.5, design: .monospaced))
                    .foregroundStyle(Color.textTertiary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
        }
        .padding(.horizontal, 14)
        .padding(.top, 2)
        .padding(.bottom, 12)
    }

    private var navList: some View {
        VStack(spacing: 1) {
            ForEach(NavSection.allCases) { section in
                SidebarNavRow(
                    section: section,
                    selected: nav.selection == section,
                    badge: section == .sms && store.smsUnread > 0 ? store.smsUnread : nil,
                    dot: section == .settings && updater.hasUpdate
                ) {
                    nav.selection = section
                }
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
    }

    private var footer: some View {
        VStack(spacing: 8) {
            MacDivider().padding(.horizontal, 12)
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 3) {
                    rateRow(arrow: "↓", title: "下载", value: live.traffic.dlRate, tint: .chartDown)
                    rateRow(arrow: "↑", title: "上传", value: live.traffic.ulRate, tint: .chartUp)
                }
                Spacer(minLength: 4)
                MacIconButton(systemImage: "rectangle.portrait.and.arrow.right",
                              help: "退出登录", tint: Color.textSecondary) {
                    store.signOut()
                }
            }
            .padding(.horizontal, 12)
        }
    }

    private func rateRow(arrow: String, title: String, value: Int, tint: Color) -> some View {
        HStack(spacing: 5) {
            Text(arrow).font(.app(size: 10, weight: .bold)).foregroundStyle(tint).frame(width: 10)
            Text(title).font(.app(size: 11)).foregroundStyle(Color.textSecondary)
            Spacer(minLength: 8)
            Text(Fmt.rate(value))
                .font(.app(size: 11, weight: .medium, design: .monospaced))
                .foregroundStyle(Color.textPrimary)
                .monospacedDigit()
                .numericTransition()
        }
    }
}

private struct SidebarNavRow: View {
    let section: NavSection
    let selected: Bool
    let badge: Int?
    let dot: Bool
    let action: () -> Void

    @State private var hovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 9) {
                Image(systemName: section.icon)
                    .font(.app(size: 13, weight: selected ? .semibold : .medium))
                    .foregroundStyle(selected ? Color.accent : Color.textSecondary)
                    .frame(width: 18)
                Text(section.title)
                    .font(.app(size: 13, weight: selected ? .semibold : .medium))
                    .foregroundStyle(Color.textPrimary)
                Spacer(minLength: 6)
                if let badge {
                    Text("\(badge)")
                        .font(.app(size: 10, weight: .semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1)
                        .background(Capsule().fill(Color.accent))
                } else if dot {
                    Circle().fill(Color.accent).frame(width: 6, height: 6)
                }
                Text(section.shortcutLabel)
                    .font(.app(size: 10.5, design: .monospaced))
                    .foregroundStyle(Color.textTertiary.opacity(0.65))
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background {
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(selected ? Color.navActive : (hovered ? Color.hover : Color.clear))
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { inside in withAnimation(Motion.hover) { hovered = inside } }
    }
}

// MARK: - Toolbar

struct AppToolbar: View {
    @EnvironmentObject var store: CPEStore
    @EnvironmentObject var live: LiveTelemetry
    @EnvironmentObject var nav: AppNavigation
    @Environment(\.colorScheme) private var scheme
    @AppStorage(AppearanceMode.storageKey) private var appearance = AppearanceMode.system.rawValue

    private var subtitle: String {
        let model = store.device.model == "-" || store.device.model.isEmpty ? "H153-381" : store.device.model
        let carrier = store.device.operatorName == "-" ? "未连接" : store.device.operatorName
        let time = store.lastUpdate.formatted(date: .omitted, time: .standard)
        return "\(model) · \(carrier) · 更新于 \(time)"
    }

    private var networkBandText: String {
        let net = store.device.networkType == "-" ? "5G NR" : store.device.networkType
        let summary = Fmt.band(live.signal.band)
        if summary == "-" { return net }
        let bandOnly = summary.components(separatedBy: " · ").first ?? summary
        return "\(net) · \(bandOnly)"
    }

    var body: some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 1) {
                Text(nav.selection.title)
                    .font(.app(size: 14.5, weight: .semibold))
                    .foregroundStyle(Color.textPrimary)
                Text(subtitle)
                    .font(.app(size: 11))
                    .foregroundStyle(Color.textSecondary)
                    .lineLimit(1)
                    .monospacedDigit()
            }
            Spacer(minLength: 8)

            StatusPill(text: live.connected ? "在线" : "连接中",
                       tint: live.connected ? .statusGood : .statusWarn,
                       soft: live.connected ? .statusGoodSoft : .statusWarnSoft,
                       showDot: true)
            StatusPill(text: networkBandText,
                       tint: .textSecondary,
                       soft: .subtle,
                       mono: true,
                       bordered: true)
            StatusPill(text: "PCI \(live.signal.pci)",
                       tint: .textSecondary,
                       soft: .subtle,
                       mono: true,
                       bordered: true)

            Rectangle().fill(Color.borderSubtle).frame(width: 1, height: 16).padding(.horizontal, 2)

            MacIconButton(systemImage: scheme == .dark ? "sun.max" : "moon",
                          help: "切换浅色 / 深色模式") {
                appearance = AppearanceMode.toggled(from: scheme).rawValue
            }
            MacIconButton(systemImage: "arrow.clockwise",
                          help: "刷新网关数据 (⌘R)",
                          spinning: store.busy) {
                nav.triggerRefresh()
                Task { await store.refreshAll() }
            }
        }
        .padding(.horizontal, 22)
        .frame(height: Layout.toolbarHeight)
        .background {
            ZStack {
                VisualEffectView(material: .headerView, blending: .withinWindow)
                Color.toolbarTint
                WindowDragArea()
            }
        }
    }
}
