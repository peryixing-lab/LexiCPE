//
//  LoginView.swift
//  LexiCPE
//
//  Neutral split-panel gateway sign-in screen.
//

import SwiftUI

struct LoginView: View {
    @EnvironmentObject var store: CPEStore
    @EnvironmentObject var updater: UpdateManager
    @EnvironmentObject var nav: AppNavigation
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @AppStorage("cpe.host") private var storedHost = CPEBridge.defaultHost
    @AppStorage("cpe.user") private var storedUser = CPEBridge.defaultUser
    @AppStorage("cpe.remember") private var remember = true
    @AppStorage("cpe.autoLogin") private var autoLogin = true
    @AppStorage("cpe.refresh") private var refreshInterval: Double = 1.0

    @State private var host = CPEBridge.defaultHost
    @State private var user = CPEBridge.defaultUser
    @State private var password = ""
    @State private var showPassword = false
    @State private var busy = false
    @State private var errorText: String?
    @State private var triedAuto = false
    @State private var appeared = false

    private var bridge: CPEBridge { store.bridge }

    var body: some View {
        ZStack {
            Color.canvas.ignoresSafeArea()
            VStack {
                WindowDragArea().frame(height: 44)
                Spacer()
            }
            .ignoresSafeArea(.container, edges: .top)

            VStack {
                Spacer(minLength: 30)

                HStack(spacing: 0) {
                    brandPanel
                        .frame(width: 300)
                    Rectangle().fill(Color.borderSubtle).frame(width: 1)
                    formPanel
                        .frame(width: 432)
                }
                .background {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(Color.surface)
                        .shadow(color: .black.opacity(0.10), radius: 26, y: 10)
                }
                .overlay {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .strokeBorder(Color.borderSubtle, lineWidth: 1)
                }
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                .opacity(appeared ? 1 : 0)
                .offset(y: appeared ? 0 : 10)
                .scaleEffect(appeared ? 1 : 0.99)

                Spacer(minLength: 30)
            }
            .padding(30)
        }
        .onAppear {
            withAnimation(.app(Motion.entrance, reduce: reduceMotion)) { appeared = true }
            host = storedHost.isEmpty ? CPEBridge.defaultHost : storedHost
            user = storedUser.isEmpty ? CPEBridge.defaultUser : storedUser
            if remember { password = bridge.storedPassword }
            Task {
                await updater.check(silent: true)
                await bridge.prepare()
                await autoLoginIfEnabled()
            }
        }
    }

    // MARK: Brand panel

    private var brandPanel: some View {
        VStack(alignment: .leading, spacing: 16) {
            ZStack {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(Color.accent)
                BrandMark(tint: .white, accent: .white.opacity(0.92))
                    .frame(width: 32, height: 32)
            }
            .frame(width: 54, height: 54)

            VStack(alignment: .leading, spacing: 4) {
                Text("LexiCPE")
                    .font(.app(size: 22, weight: .semibold))
                    .foregroundStyle(Color.textPrimary)
                Text("macOS 原生 5G 网关桌面控制台")
                    .font(.app(size: 12))
                    .foregroundStyle(Color.textSecondary)
            }

            VStack(alignment: .leading, spacing: 11) {
                featureRow("bolt.horizontal.circle.fill", "纯原生 SCRAM-SHA256 直连")
                featureRow("chart.xyaxis.line", "实时速率、信号与菜单栏网速")
                featureRow("antenna.radiowaves.left.and.right", "邻区锁频、短信与参数检索")
            }
            .padding(.top, 4)

            Spacer(minLength: 12)

            versionButton
        }
        .padding(24)
        .frame(maxHeight: .infinity, alignment: .top)
        .background(Color.accentSoft.opacity(0.55))
    }

    private func featureRow(_ icon: String, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: icon)
                .font(.app(size: 12, weight: .semibold))
                .foregroundStyle(Color.accent)
                .frame(width: 17)
                .padding(.top, 1)
            Text(text)
                .font(.app(size: 11.5))
                .foregroundStyle(Color.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var versionButton: some View {
        Button {
            nav.showingUpdateSheet = true
            Task { await updater.check() }
        } label: {
            HStack(spacing: 5) {
                Text("v\(CPEBridge.appVersion) (\(CPEBridge.appBuild))")
                    .font(.app(size: 10.5, weight: .medium, design: .monospaced))
                if updater.hasUpdate {
                    Circle().fill(Color.statusGood).frame(width: 5, height: 5)
                } else if updater.checking {
                    ProgressView().controlSize(.mini)
                }
                Spacer(minLength: 0)
                Image(systemName: "arrow.triangle.2.circlepath")
                    .font(.app(size: 9.5, weight: .semibold))
            }
            .foregroundStyle(Color.textSecondary)
            .padding(.horizontal, 9)
            .padding(.vertical, 5)
            .background(Capsule().fill(Color.surface.opacity(0.7)))
        }
        .buttonStyle(.plain)
    }

    // MARK: Form

    private var formPanel: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 3) {
                Text("连接设备网关")
                    .font(.app(size: 17, weight: .semibold))
                    .foregroundStyle(Color.textPrimary)
                Text("请输入局域网内华为 5G CPE 的管理地址与管理员密码")
                    .font(.app(size: 11.5))
                    .foregroundStyle(Color.textSecondary)
            }

            VStack(spacing: 11) {
                LoginField(label: "网关地址", icon: "network",
                           placeholder: CPEBridge.defaultHost, text: $host)
                LoginField(label: "用户名", icon: "person",
                           placeholder: CPEBridge.defaultUser, text: $user)
                LoginField(label: "管理密码", icon: "lock",
                           placeholder: "请输入管理密码", text: $password,
                           secure: true, reveal: $showPassword)
            }

            if let errorText {
                HStack(spacing: 7) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.app(size: 11))
                    Text(errorText)
                        .font(.app(size: 11.5, weight: .medium))
                    Spacer(minLength: 0)
                }
                .foregroundStyle(Color.statusDanger)
                .padding(9)
                .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.statusDangerSoft))
                .transition(.opacity)
            }

            HStack(spacing: 16) {
                labeledToggle("记住密码", isOn: $remember)
                labeledToggle("启动时自动登录", isOn: $autoLogin)
                Spacer(minLength: 0)
            }

            Button {
                Task { await submit() }
            } label: {
                HStack(spacing: 7) {
                    if busy { ProgressView().controlSize(.small).tint(.white) }
                    Text(busy ? "正在连接网关…" : "登录控制台")
                        .font(.app(size: 13.5, weight: .semibold))
                }
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 9)
                .background {
                    RoundedRectangle(cornerRadius: Layout.controlRadius, style: .continuous)
                        .fill(password.isEmpty ? Color.accent.opacity(0.45) : Color.accent)
                }
            }
            .buttonStyle(MacPressStyle())
            .keyboardShortcut(.defaultAction)
            .disabled(busy || password.isEmpty)

            HStack(spacing: 10) {
                Text("默认地址 192.168.8.1 · 账号 admin")
                    .font(.app(size: 10.5))
                    .foregroundStyle(Color.textTertiary)
                Spacer()
                #if DEBUG
                Button("界面预览（演示数据）") { store.enterDemoMode() }
                    .buttonStyle(.plain)
                    .font(.app(size: 10.5, weight: .medium))
                    .foregroundStyle(Color.accent)
                #endif
            }
        }
        .padding(24)
        .frame(maxHeight: .infinity, alignment: .center)
        .animation(.easeOut(duration: 0.16), value: errorText)
    }

    private func labeledToggle(_ title: String, isOn: Binding<Bool>) -> some View {
        HStack(spacing: 6) {
            Text(title)
                .font(.app(size: 12))
                .foregroundStyle(Color.textSecondary)
            Toggle("", isOn: isOn)
                .labelsHidden()
                .toggleStyle(MacSwitchStyle())
        }
    }

    // MARK: Actions

    private func submit() async {
        guard !busy else { return }
        busy = true
        errorText = nil
        let ok = await bridge.signIn(host: host, user: user, password: password,
                                     remember: remember, autoLogin: autoLogin)
        busy = false
        if ok {
            store.isLoggedIn = true
            await store.refreshAll()
            store.start(interval: max(0.5, refreshInterval))
        } else {
            errorText = bridge.lastError ?? "登录失败，请检查网关地址与密码"
            store.isLoggedIn = false
        }
    }

    private func autoLoginIfEnabled() async {
        guard !triedAuto else { return }
        triedAuto = true
        guard autoLogin, remember, !password.isEmpty else { return }
        busy = true
        let ok = await bridge.signIn(host: host, user: user, password: password,
                                     remember: remember, autoLogin: autoLogin)
        busy = false
        if ok {
            store.isLoggedIn = true
            await store.refreshAll()
            store.start(interval: max(0.5, refreshInterval))
        } else if let error = bridge.lastError {
            errorText = error
        }
    }
}

// MARK: - Field

private struct LoginField: View {
    let label: String
    let icon: String
    let placeholder: String
    @Binding var text: String
    var secure: Bool = false
    var reveal: Binding<Bool>? = nil

    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label)
                .font(.app(size: 11, weight: .medium))
                .foregroundStyle(Color.textSecondary)

            HStack(spacing: 8) {
                Image(systemName: icon)
                    .font(.app(size: 12, weight: .medium))
                    .foregroundStyle(focused ? Color.accent : Color.textTertiary)
                    .frame(width: 15)

                Group {
                    if secure && !(reveal?.wrappedValue ?? false) {
                        SecureField("", text: $text,
                                    prompt: Text(placeholder).foregroundColor(Color.textTertiary))
                    } else {
                        TextField("", text: $text,
                                  prompt: Text(placeholder).foregroundColor(Color.textTertiary))
                    }
                }
                .textFieldStyle(.plain)
                .font(.app(size: 13))
                .foregroundStyle(Color.textPrimary)
                .focused($focused)

                if let reveal {
                    Button { reveal.wrappedValue.toggle() } label: {
                        Image(systemName: reveal.wrappedValue ? "eye.slash" : "eye")
                            .font(.app(size: 11.5))
                            .foregroundStyle(Color.textTertiary)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.subtle))
            .overlay {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(focused ? Color.accent.opacity(0.7) : Color.borderSubtle,
                                  lineWidth: focused ? 1.4 : 1)
            }
        }
    }
}
