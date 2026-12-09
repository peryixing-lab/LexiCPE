//
//  LexiCPEApp.swift
//  LexiCPE
//
//  Native macOS entry point: vibrant sidebar workspace, unified toolbar, menu bar
//  live monitor, keyboard shortcuts and light/dark appearance.
//

import SwiftUI
import AppKit

// MARK: - Navigation

enum NavSection: Int, CaseIterable, Identifiable {
    case dashboard = 0
    case sms = 1
    case control = 2
    case lockBand = 3
    case params = 4
    case settings = 5

    var id: Int { rawValue }

    var title: String {
        switch self {
        case .dashboard: return "概览仪表盘"
        case .sms:       return "短信中心"
        case .control:   return "设备控制"
        case .lockBand:  return "锁频锁小区"
        case .params:    return "设备参数"
        case .settings:  return "偏好设置"
        }
    }

    var icon: String {
        switch self {
        case .dashboard: return "waveform.path.ecg"
        case .sms:       return "message.fill"
        case .control:   return "slider.horizontal.3"
        case .lockBand:  return "antenna.radiowaves.left.and.right"
        case .params:    return "list.bullet.rectangle"
        case .settings:  return "gearshape.fill"
        }
    }

    var keyEquivalent: KeyEquivalent {
        KeyEquivalent(Character("\(rawValue + 1)"))
    }

    var shortcutLabel: String { "⌘\(rawValue + 1)" }
}

@MainActor
final class AppNavigation: ObservableObject {
    @Published var selection: NavSection = .dashboard
    @Published var paramsTab: Int = 0
    @Published var composeSMSToken: Int = 0
    @Published var refreshTick: Int = 0
    @Published var showingUpdateSheet = false

    func openHosts() {
        paramsTab = 4
        selection = .params
    }

    func triggerNewSMS() {
        selection = .sms
        composeSMSToken += 1
    }

    func triggerRefresh() {
        refreshTick += 1
    }
}

// MARK: - App

@main
struct LexiCPEApp: App {
    @StateObject private var store = CPEStore()
    @StateObject private var updater = UpdateManager()
    @StateObject private var nav = AppNavigation()
    @AppStorage(AppearanceMode.storageKey) private var appearance = AppearanceMode.system.rawValue

    private var mode: AppearanceMode { AppearanceMode(rawValue: appearance) ?? .system }

    var body: some Scene {
        WindowGroup("LexiCPE", id: "main") {
            RootView()
                .environmentObject(store)
                .environmentObject(store.live)
                .environmentObject(updater)
                .environmentObject(nav)
                .frame(minWidth: 1000, idealWidth: 1180, minHeight: 660, idealHeight: 760)
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1180, height: 760)
        .commands {
            CommandGroup(after: .appInfo) {
                Button("检查更新…") {
                    nav.showingUpdateSheet = true
                    Task { await updater.check() }
                }
            }
            CommandGroup(replacing: .appSettings) {
                Button("偏好设置…") {
                    if store.isLoggedIn { nav.selection = .settings }
                }
                .keyboardShortcut(",", modifiers: .command)
            }
            CommandMenu("控制台") {
                ForEach(NavSection.allCases) { section in
                    Button(section.title) {
                        if store.isLoggedIn { nav.selection = section }
                    }
                    .keyboardShortcut(section.keyEquivalent, modifiers: .command)
                    .disabled(!store.isLoggedIn)
                }
                Divider()
                Button("刷新数据") {
                    nav.triggerRefresh()
                    Task { await store.refreshAll() }
                }
                .keyboardShortcut("r", modifiers: .command)
                .disabled(!store.isLoggedIn)

                Button("新建短信") {
                    nav.triggerNewSMS()
                }
                .keyboardShortcut("n", modifiers: .command)
                .disabled(!store.isLoggedIn)
            }
        }

        MenuBarExtra {
            MenuBarPanel()
                .environmentObject(store)
                .environmentObject(store.live)
                .environmentObject(nav)
                .preferredColorScheme(mode.colorScheme)
        } label: {
            MenuBarLabel(store: store, live: store.live)
        }
        .menuBarExtraStyle(.window)
    }
}

// MARK: - Root

struct RootView: View {
    @EnvironmentObject var store: CPEStore
    @EnvironmentObject var updater: UpdateManager
    @EnvironmentObject var nav: AppNavigation
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage(AppearanceMode.storageKey) private var appearance = AppearanceMode.system.rawValue

    private var mode: AppearanceMode { AppearanceMode(rawValue: appearance) ?? .system }

    var body: some View {
        ZStack {
            Color.canvas.ignoresSafeArea()
            TypeScaleProbe()

            if store.isLoggedIn {
                AppShell()
                    .ignoresSafeArea(.container, edges: .top)
                    .transition(.opacity.combined(with: .scale(scale: 0.995)))
            } else {
                LoginView()
                    .ignoresSafeArea(.container, edges: .top)
                    .transition(.opacity.combined(with: .scale(scale: 0.99)))
            }
        }
        .overlay(alignment: .top) { BannerStack().padding(.top, 8) }
        .animation(.app(Motion.page, reduce: reduceMotion), value: store.isLoggedIn)
        .onAppear {
            #if DEBUG
            if ProcessInfo.processInfo.environment["CPE_DEMO"] == "1" { store.enterDemoMode() }
            if let raw = ProcessInfo.processInfo.environment["CPE_APPEARANCE"] { appearance = raw }
            if let raw = ProcessInfo.processInfo.environment["CPE_PAGE"],
               let index = Int(raw), let section = NavSection(rawValue: index) {
                nav.selection = section
            }
            if let raw = ProcessInfo.processInfo.environment["CPE_WINDOW_WIDTH"],
               let width = Double(raw) {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
                    guard let window = NSApp.windows.first(where: { $0.isVisible && $0.contentView != nil }) else { return }
                    var frame = window.frame
                    frame.size.width = width
                    window.setFrame(frame, display: true)
                }
            }
            #endif
        }
        .preferredColorScheme(mode.colorScheme)
        .sheet(isPresented: $nav.showingUpdateSheet) {
            UpdateSheet()
                .environmentObject(updater)
        }
    }
}

// MARK: - Menu bar

private struct MenuBarLabel: View {
    @ObservedObject var store: CPEStore
    @ObservedObject var live: LiveTelemetry

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: live.connected ? "wifi.router.fill" : "wifi.router")
            if store.isLoggedIn && live.connected {
                Text("↓\(Fmt.rateValue(live.traffic.dlRate))\(Fmt.rateUnit(live.traffic.dlRate))")
                    .monospacedDigit()
                    .numericTransition()
            }
        }
    }
}

private struct MenuBarPanel: View {
    @EnvironmentObject var store: CPEStore
    @EnvironmentObject var live: LiveTelemetry
    @EnvironmentObject var nav: AppNavigation
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(store.device.model == "-" ? "LexiCPE" : store.device.model)
                        .font(.app(size: 13.5, weight: .semibold))
                        .foregroundStyle(Color.textPrimary)
                    Text(store.isLoggedIn
                         ? "\(live.connected ? "在线" : "连接中") · \(store.bridge.host)"
                         : "尚未登录网关")
                        .font(.app(size: 11))
                        .foregroundStyle(Color.textSecondary)
                }
                Spacer()
                if store.isLoggedIn {
                    SignalBars(bars: live.signal.bars, height: 16,
                               tint: live.signal.bars >= 4 ? Color.statusGood : Color.statusWarn)
                }
            }

            if store.isLoggedIn {
                MacDivider()

                HStack(spacing: 10) {
                    miniStat("下载", Fmt.rate(live.traffic.dlRate), .chartDown)
                    miniStat("上传", Fmt.rate(live.traffic.ulRate), .chartUp)
                }

                HStack(spacing: 10) {
                    miniMetric("RSRP", live.signal.nrrsrp)
                    miniMetric("SINR", live.signal.nrsinr)
                    miniMetric("PCI", live.signal.pci)
                }

                HStack {
                    Text("本月流量")
                        .font(.app(size: 11))
                        .foregroundStyle(Color.textSecondary)
                    Spacer()
                    Text(Fmt.bytes(live.traffic.monthDown + live.traffic.monthUp))
                        .font(.app(size: 11.5, weight: .semibold, design: .monospaced))
                        .foregroundStyle(Color.textPrimary)
                }
            }

            MacDivider()

            HStack(spacing: 8) {
                MacButton(title: "打开主窗口", kind: .primary,
                          fullWidth: true) {
                    openWindow(id: "main")
                    NSApp.activate(ignoringOtherApps: true)
                }

                if store.isLoggedIn {
                    MacIconButton(systemImage: "arrow.clockwise", help: "刷新") {
                        Task { await store.refreshAll() }
                    }
                }

                MacIconButton(systemImage: "power", help: "退出") {
                    NSApp.terminate(nil)
                }
            }
        }
        .padding(14)
        .frame(width: 296)
        .background(Color.surface)
    }

    private func miniStat(_ label: String, _ value: String, _ tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label)
                .font(.app(size: 10.5, weight: .semibold))
                .foregroundStyle(tint)
            Text(value)
                .font(.app(size: 14, weight: .semibold, design: .monospaced))
                .foregroundStyle(Color.textPrimary)
                .monospacedDigit()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(8)
        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(tint.opacity(0.10)))
    }

    private func miniMetric(_ title: String, _ value: String) -> some View {
        VStack(spacing: 2) {
            Text(title).font(.app(size: 9.5)).foregroundStyle(Color.textTertiary)
            Text(value)
                .font(.app(size: 11.5, weight: .semibold, design: .monospaced))
                .foregroundStyle(Color.textPrimary)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 6)
        .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Color.subtle))
    }
}
