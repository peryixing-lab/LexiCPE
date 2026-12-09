//
//  SettingsView.swift
//  LexiCPE
//
//  Centered inset-grouped preferences: appearance, session, password, UA,
//  polling, notifications and about.
//

import SwiftUI
import ServiceManagement

struct SettingsView: View {
    static var appVersion: String {
        CPEBridge.appVersion + " (" + CPEBridge.appBuild + ")"
    }

    @EnvironmentObject var store: CPEStore
    @EnvironmentObject var updater: UpdateManager
    @EnvironmentObject var nav: AppNavigation

    @AppStorage(AppearanceMode.storageKey) private var appearance = AppearanceMode.system.rawValue
    @AppStorage("cpe.refresh") private var refreshInterval: Double = 1.0
    @AppStorage("cpe.notifySMS") private var notifySMS = true
    @AppStorage("cpe.notifyQuota") private var notifyQuota = true
    @AppStorage("cpe.monthlyQuota") private var quotaText = ""

    @ObservedObject private var notifier = Notifier.shared

    @State private var draftPassword = ""
    @State private var showPassword = false
    @State private var reconnecting = false
    @State private var toast: String?
    @State private var showingChangelog = false
    @State private var launchAtLogin = false
    @State private var loginItemMessage: String?
    @State private var desktopUA = true
    @State private var showDiagnostics = false

    private var mode: AppearanceMode { AppearanceMode(rawValue: appearance) ?? .system }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                appearanceGroup
                sessionGroup
                passwordGroup
                uaGroup
                notificationGroup
                aboutGroup
            }
            .frame(maxWidth: Layout.maxSettingsWidth)
            .padding(Layout.widePagePadding)
            .frame(maxWidth: .infinity)
        }
        .background(Color.canvas)
        .macToast($toast)
        .onAppear {
            draftPassword = store.bridge.storedPassword
            desktopUA = store.bridge.isDesktopUA
            refreshLaunchAtLogin()
            Task { await updater.check(silent: true) }
            Task { await notifier.refreshStatus() }
        }
        .sheet(isPresented: $showingChangelog) {
            ChangelogView()
        }
    }

    // MARK: Groups

    private func group<Content: View>(_ title: String,
                                      tint: Color = .textSecondary,
                                      @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionLabel(title: title, tint: tint)
            MacCard { content() }
        }
    }

    private var appearanceGroup: some View {
        group("外观与交互") {
            VStack(spacing: 0) {
                MacRow(title: "外观",
                       subtitle: "跟随系统，或固定为浅色 / 深色") {
                    MacSegmented(AppearanceMode.allCases.map { ($0.rawValue, $0.title) },
                                 selection: $appearance)
                }
                MacDivider(inset: 14)
                MacRow(title: "开机自动启动",
                       subtitle: loginItemMessage ?? "登录 macOS 时静默启动并在菜单栏常驻") {
                    Toggle("", isOn: Binding(
                        get: { launchAtLogin },
                        set: { value in
                            launchAtLogin = value
                            updateLaunchAtLogin(value)
                        }
                    ))
                    .labelsHidden()
                    .toggleStyle(MacSwitchStyle())
                }
                MacDivider(inset: 14)
                MacRow(title: "实时采样频率",
                       subtitle: "控制仪表盘网速与信号轮询间隔") {
                    MacSegmented([
                        (0.5, "0.5 秒"),
                        (1.0, "1 秒"),
                        (2.0, "2 秒"),
                        (3.0, "3 秒")
                    ], selection: $refreshInterval)
                    .onChange(of: refreshInterval) { value in
                        store.start(interval: value)
                    }
                }
            }
        }
    }

    private var sessionGroup: some View {
        group("网关会话") {
            VStack(spacing: 0) {
                MacRow(title: "会话状态",
                       subtitle: "账号 \(store.bridge.user) · http://\(store.bridge.host)") {
                    StatusPill(text: store.bridge.sessionReady ? "会话正常" : "未建立会话",
                               tint: store.bridge.sessionReady ? .statusGood : .statusWarn,
                               soft: store.bridge.sessionReady ? .statusGoodSoft : .statusWarnSoft)
                }
                MacDivider(inset: 14)
                MacRow(title: "重新连接",
                       subtitle: store.bridge.lastError ?? "重新建立 SCRAM-SHA256 会话") {
                    HStack(spacing: 8) {
                        if reconnecting { ProgressView().controlSize(.mini) }
                        MacButton(title: "重新连接", icon: "arrow.clockwise",
                                  kind: .secondary, enabled: !reconnecting) {
                            Task {
                                reconnecting = true
                                await store.bridge.boot(force: true)
                                reconnecting = false
                                toast = store.bridge.sessionReady ? "已重新登录" : (store.bridge.lastError ?? "重连失败")
                            }
                        }
                    }
                }
                MacDivider(inset: 14)
                MacRow(title: "退出登录",
                       subtitle: "清除当前会话，密码保留在本机") {
                    MacButton(title: "退出登录", kind: .destructive) {
                        store.signOut()
                        toast = "已退出登录"
                    }
                }
            }
        }
    }

    private var passwordGroup: some View {
        group("管理密码") {
            VStack(spacing: 0) {
                VStack(alignment: .leading, spacing: 8) {
                    Text("网关管理员密码")
                        .font(.app(size: 13, weight: .medium))
                        .foregroundStyle(Color.textPrimary)

                    HStack(spacing: 8) {
                        Group {
                            if showPassword {
                                TextField("", text: $draftPassword,
                                          prompt: Text("输入管理密码").foregroundColor(Color.textTertiary))
                            } else {
                                SecureField("", text: $draftPassword,
                                            prompt: Text("输入管理密码").foregroundColor(Color.textTertiary))
                            }
                        }
                        .textFieldStyle(.plain)
                        .font(.app(size: 13))
                        .foregroundStyle(Color.textPrimary)

                        Button { showPassword.toggle() } label: {
                            Image(systemName: showPassword ? "eye.slash" : "eye")
                                .font(.app(size: 12))
                                .foregroundStyle(Color.textTertiary)
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 8)
                    .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.subtle))
                    .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .strokeBorder(Color.borderSubtle, lineWidth: 1))

                    HStack {
                        Text("密码保存在本机 Application Support 目录（文件权限 0600），不会上传至任何远程服务器。")
                            .font(.app(size: 10.5))
                            .foregroundStyle(Color.textTertiary)
                        Spacer()
                        MacButton(title: "保存并重新登录", kind: .primary,
                                  enabled: !draftPassword.isEmpty) {
                            store.bridge.storedPassword = draftPassword
                            store.bridge.sessionSecret = draftPassword
                            Task {
                                await store.bridge.boot(force: true)
                                toast = store.bridge.sessionReady
                                    ? "密码已保存并重新登录成功"
                                    : (store.bridge.lastError ?? "登录失败")
                            }
                        }
                    }
                    .padding(.top, 2)
                }
                .padding(14)
            }
        }
    }

    private var uaGroup: some View {
        group("浏览器标识") {
            MacRow(title: "User-Agent",
                   subtitle: "电脑版返回最全参数（含邻区、MCS、RANK、CQI）") {
                MacSegmented([
                    (true, "电脑版"),
                    (false, "移动版")
                ], selection: Binding(
                    get: { desktopUA },
                    set: { value in
                        desktopUA = value
                        Task { await store.bridge.setUserAgent(desktop: value) }
                    }))
            }
        }
    }

    private var notificationGroup: some View {
        group("系统通知") {
            VStack(spacing: 0) {
                MacRow(title: "通知权限",
                       subtitle: "新短信与月套餐用量") {
                    HStack(spacing: 8) {
                        StatusPill(text: notifier.statusText,
                                   tint: notifier.authorized ? .statusGood : .statusWarn,
                                   soft: notifier.authorized ? .statusGoodSoft : .statusWarnSoft)
                        if !notifier.authorized {
                            MacButton(title: "开启通知", kind: .secondary) {
                                Task { await notifier.requestAuthorization() }
                            }
                        }
                    }
                }

                if notifier.denied {
                    MacDivider(inset: 14)
                    Text("系统通知已被拒绝，需要到「系统设置 › 通知」里允许 LexiCPE。")
                        .font(.app(size: 11))
                        .foregroundStyle(Color.statusWarn)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }

                MacDivider(inset: 14)
                MacRow(title: "收到新短信时通知",
                       subtitle: "每 30 秒检查一次网关，通知里显示号码与正文摘要") {
                    Toggle("", isOn: $notifySMS)
                        .labelsHidden()
                        .toggleStyle(MacSwitchStyle())
                }
                MacDivider(inset: 14)
                MacRow(title: "月套餐用量提醒",
                       subtitle: "达到 80% / 90% / 100% 各提醒一次，每月重置") {
                    Toggle("", isOn: $notifyQuota)
                        .labelsHidden()
                        .toggleStyle(MacSwitchStyle())
                }
                MacDivider(inset: 14)
                MacRow(title: "月套餐限额",
                       subtitle: "用量取自网关的本月统计，留空不提醒") {
                    HStack(spacing: 6) {
                        TextField("", text: $quotaText, prompt: Text("100").foregroundColor(Color.textTertiary))
                            .textFieldStyle(.plain)
                            .font(.app(size: 12.5, design: .monospaced))
                            .multilineTextAlignment(.trailing)
                            .frame(width: 70)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 5)
                            .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Color.subtle))
                            .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .strokeBorder(Color.borderSubtle, lineWidth: 1))
                        Text("GB")
                            .font(.app(size: 11))
                            .foregroundStyle(Color.textSecondary)
                    }
                }
                MacDivider(inset: 14)

                DisclosureGroup(isExpanded: $showDiagnostics) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("短信轮询：\(store.smsPoll.note)")
                        Text("本地 \(store.smsPoll.localInbox) 条 / 未读 \(store.smsPoll.localUnread) · SIM \(store.smsPoll.simInbox) 条 / 未读 \(store.smsPoll.simUnread)")
                        if let delivery = notifier.lastDelivery { Text("投递：\(delivery)") }
                        if let last = store.smsPoll.lastPoll {
                            Text("最近检查：\(last.formatted(date: .omitted, time: .standard))")
                        }
                    }
                    .font(.app(size: 10.5, design: .monospaced))
                    .foregroundStyle(Color.textTertiary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.vertical, 4)
                } label: {
                    Text("诊断信息")
                        .font(.app(size: 12, weight: .medium))
                        .foregroundStyle(Color.textSecondary)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
            }
        }
    }

    private var aboutGroup: some View {
        group("关于") {
            VStack(spacing: 0) {
                HStack(spacing: 12) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .fill(Color.accentSoft)
                        Image(systemName: "wifi.router.fill")
                            .font(.app(size: 20, weight: .semibold))
                            .foregroundStyle(Color.accent)
                    }
                    .frame(width: 42, height: 42)

                    VStack(alignment: .leading, spacing: 2) {
                        Text("LexiCPE")
                            .font(.app(size: 15, weight: .semibold))
                            .foregroundStyle(Color.textPrimary)
                        Text("macOS 原生桌面控制台")
                            .font(.app(size: 11))
                            .foregroundStyle(Color.textTertiary)
                    }
                    Spacer()
                    Button { showingChangelog = true } label: {
                        HStack(spacing: 4) {
                            Text("v\(Self.appVersion)")
                                .font(.app(size: 10.5, weight: .medium, design: .monospaced))
                            Image(systemName: "info.circle")
                                .font(.app(size: 10))
                        }
                        .foregroundStyle(Color.textSecondary)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(Capsule().fill(Color.subtle))
                    }
                    .buttonStyle(.plain)
                }
                .padding(14)

                MacDivider(inset: 14)
                metaRow("通信架构", "纯原生 URLSession + SCRAM-SHA256 直连")
                MacDivider(inset: 14)
                metaRow("支持平台", "macOS 13.0+（Apple Silicon & Intel 通用）")
                MacDivider(inset: 14)
                metaRow("最后更新", store.lastUpdate.formatted(date: .omitted, time: .standard))
                MacDivider(inset: 14)

                HStack {
                    MacButton(title: updater.hasUpdate
                              ? "发现新版本 v\(updater.latest?.version ?? "")"
                              : "检查软件更新",
                              icon: "arrow.triangle.2.circlepath",
                              kind: updater.hasUpdate ? .primary : .secondary) {
                        nav.showingUpdateSheet = true
                        Task { await updater.check() }
                    }
                    Spacer()
                }
                .padding(14)
            }
        }
    }

    private func metaRow(_ key: String, _ value: String) -> some View {
        HStack {
            Text(key).font(.app(size: 11.5)).foregroundStyle(Color.textSecondary)
            Spacer()
            Text(value).font(.app(size: 11.5, weight: .medium)).foregroundStyle(Color.textPrimary)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
    }

    // MARK: Login item

    private func refreshLaunchAtLogin() {
        launchAtLogin = SMAppService.mainApp.status == .enabled
        loginItemMessage = nil
    }

    private func updateLaunchAtLogin(_ enabled: Bool) {
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
            let actual = SMAppService.mainApp.status == .enabled
            launchAtLogin = actual
            if actual != enabled {
                loginItemMessage = "系统未接受登录项注册（ad-hoc 构建可能受限）"
            } else {
                loginItemMessage = nil
            }
        } catch {
            launchAtLogin = SMAppService.mainApp.status == .enabled
            loginItemMessage = "无法\(enabled ? "开启" : "关闭")开机自启：\(error.localizedDescription)"
        }
    }
}
