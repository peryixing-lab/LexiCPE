//
//  ControlView.swift
//  LexiCPE
//
//  System-settings style device controls: grouped switches, maintenance actions
//  and a guarded destructive section.
//

import SwiftUI

struct ControlView: View {
    @EnvironmentObject var store: CPEStore
    @EnvironmentObject var live: LiveTelemetry

    @State private var mobileData = true
    @State private var airplane = false
    @State private var roamOn = false
    @State private var wlanOn = false
    @State private var working = false
    @State private var toast: String?
    @State private var confirm: ConfirmRequest?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                networkGroup
                maintenanceGroup
                dangerGroup

                Text("在线时长 \(Fmt.duration(live.traffic.connectTime)) · 网络制式 \(store.device.networkType)")
                    .font(.app(size: 10.5))
                    .foregroundStyle(Color.textTertiary)
                    .padding(.leading, 2)
            }
            .frame(maxWidth: Layout.maxControlWidth)
            .padding(Layout.widePagePadding)
            .frame(maxWidth: .infinity)
        }
        .background(Color.canvas)
        .task { await loadState() }
        .macToast($toast)
        .macConfirm($confirm)
    }

    // MARK: Groups

    private var networkGroup: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionLabel(title: "网络与无线开关")
            MacCard {
                VStack(spacing: 0) {
                    toggleRow("移动数据",
                              "开启或关闭 5G/4G 蜂窝数据拨号",
                              isOn: $mobileData) { value in
                        await setMobileData(value)
                    }
                    MacDivider(inset: 14)
                    toggleRow("飞行模式",
                              "关闭设备射频与全部无线信号",
                              isOn: $airplane) { value in
                        await setAirplane(value)
                    }
                    MacDivider(inset: 14)
                    toggleRow("数据漫游",
                              "允许在漫游状态下自动建立数据连接",
                              isOn: $roamOn) { value in
                        await setRoaming(value)
                    }
                    MacDivider(inset: 14)
                    toggleRow("WLAN 无线局域网",
                              "控制路由器 Wi-Fi 6 双频热点广播",
                              isOn: $wlanOn) { value in
                        await setWLAN(value)
                    }
                }
            }
        }
    }

    private var maintenanceGroup: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionLabel(title: "系统维护")
            MacCard {
                VStack(spacing: 0) {
                    MacRow(title: "重启移动网络",
                           subtitle: "重新拨号获取新 IP，不断开局域网与 Wi-Fi") {
                        actionTrailing { await reconnect() }
                    }
                    MacDivider(inset: 14)
                    MacRow(title: "重启 CPE 设备",
                           subtitle: "软重启路由器，约 1–2 分钟恢复服务") {
                        actionTrailing {
                            confirm = ConfirmRequest(
                                title: "确认重启设备？",
                                message: "设备将断开全部有线与无线连接，约 1–2 分钟后恢复。",
                                confirmTitle: "立即重启") {
                                    Task { await reboot() }
                                }
                        }
                    }
                }
            }
        }
    }

    private var dangerGroup: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionLabel(title: "危险操作", tint: .statusDanger)
            MacCard {
                MacRow(title: "恢复出厂设置",
                       subtitle: "清除全部配置与 Wi-Fi 设置，操作不可撤销") {
                    MacButton(title: "恢复出厂", kind: .destructive, enabled: !working) {
                        confirm = ConfirmRequest(
                            title: "确定要恢复出厂设置吗？",
                            message: "此操作将清除路由器的所有频段锁定、Wi-Fi 配置及管理密码，设备将自动重启且无法撤销。",
                            confirmTitle: "确认恢复") {
                                Task { await restore() }
                            }
                    }
                }
            }
        }
    }

    // MARK: Rows

    private func toggleRow(_ title: String,
                           _ subtitle: String,
                           isOn: Binding<Bool>,
                           action: @escaping (Bool) async -> Void) -> some View {
        MacRow(title: title, subtitle: subtitle) {
            HStack(spacing: 8) {
                if working { ProgressView().controlSize(.mini) }
                Toggle("", isOn: Binding(
                    get: { isOn.wrappedValue },
                    set: { value in
                        isOn.wrappedValue = value
                        Task { await action(value) }
                    }
                ))
                .labelsHidden()
                .toggleStyle(MacSwitchStyle())
                .disabled(working)
            }
        }
    }

    private func actionTrailing(_ action: @escaping () async -> Void) -> some View {
        HStack(spacing: 8) {
            if working { ProgressView().controlSize(.mini) }
            MacButton(title: "重启", kind: .secondary, enabled: !working) {
                Task { await action() }
            }
        }
    }

    // MARK: State

    private func loadState() async {
        #if DEBUG
        if store.demoMode { return }
        #endif
        if let m = try? await store.bridge.call("/api/dialup/mobile-dataswitch") {
            let value = m.str("dataswitch")
            mobileData = value == "1"
            airplane = value == "3"
        }
        if let c = try? await store.bridge.call("/api/dialup/connection"),
           let roam = c.str("RoamAutoConnectEnable") {
            roamOn = roam == "1"
        }
        if let w = try? await store.bridge.call("/api/wlan/status-switch-settings") {
            wlanOn = w.str("WifiStatus") == "1"
        }
    }

    private func failureMessage(_ response: CPEXML?) -> String {
        if let response, let error = GatewayError.from(response) { return error.summary }
        if let error = store.bridge.lastGatewayError { return error.summary }
        return store.bridge.lastActionFailure ?? "操作未成功"
    }

    private func perform(_ path: String, body: String, success: String) async -> Bool {
        #if DEBUG
        if store.demoMode {
            toast = "演示模式：\(success)"
            return true
        }
        #endif
        working = true
        defer { working = false }
        let response = await store.bridge.action(path, body: body)
        if let response, !response.isError {
            toast = success
            return true
        }
        toast = failureMessage(response)
        await loadState()
        return false
    }

    private func setMobileData(_ on: Bool) async {
        if await perform("/api/dialup/mobile-dataswitch",
                         body: "<request><dataswitch>\(on ? 1 : 0)</dataswitch></request>",
                         success: on ? "移动数据已开启" : "移动数据已关闭") {
            if on { airplane = false }
        }
    }

    private func setAirplane(_ on: Bool) async {
        if await perform("/api/dialup/mobile-dataswitch",
                         body: "<request><dataswitch>\(on ? 3 : 1)</dataswitch></request>",
                         success: on ? "飞行模式已开启" : "飞行模式已关闭") {
            mobileData = !on
        }
    }

    private func setRoaming(_ on: Bool) async {
        _ = await perform("/api/dialup/connection",
                          body: "<request><RoamAutoConnectEnable>\(on ? 1 : 0)</RoamAutoConnectEnable></request>",
                          success: on ? "已开启数据漫游" : "已关闭数据漫游")
    }

    private func setWLAN(_ on: Bool) async {
        _ = await perform("/api/wlan/status-switch-settings",
                          body: "<request><WifiStatus>\(on ? 1 : 0)</WifiStatus></request>",
                          success: on ? "Wi-Fi 已开启" : "Wi-Fi 已关闭")
    }

    private func reboot() async {
        #if DEBUG
        if store.demoMode {
            toast = "演示模式：已模拟发送重启指令"
            return
        }
        #endif
        working = true
        defer { working = false }
        let response = await store.bridge.action("/api/device/control",
                                                 body: "<request><Control>1</Control></request>")
        guard let response else {
            toast = failureMessage(nil)
            return
        }
        if response.isError {
            toast = failureMessage(response)
        } else {
            toast = "重启指令已发送，设备将在约 1 分钟后恢复"
        }
    }

    private func reconnect() async {
        #if DEBUG
        if store.demoMode {
            toast = "演示模式：已模拟重新拨号"
            return
        }
        #endif
        working = true
        defer { working = false }
        let down = await store.bridge.action("/api/dialup/mobile-dataswitch",
                                             body: "<request><dataswitch>0</dataswitch></request>")
        guard let down, !down.isError else {
            toast = failureMessage(down)
            await loadState()
            return
        }
        try? await Task.sleep(nanoseconds: 2_000_000_000)
        let up = await store.bridge.action("/api/dialup/mobile-dataswitch",
                                           body: "<request><dataswitch>1</dataswitch></request>")
        if let up, !up.isError {
            mobileData = true
            airplane = false
            toast = "移动网络已重新拨号"
        } else {
            toast = failureMessage(up)
            await loadState()
        }
    }

    private func restore() async {
        #if DEBUG
        if store.demoMode {
            toast = "演示模式：已模拟恢复出厂设置"
            return
        }
        #endif
        working = true
        defer { working = false }
        let response = await store.bridge.action("/api/device/control",
                                                 body: "<request><Control>2</Control></request>")
        guard let response else {
            toast = failureMessage(nil)
            return
        }
        toast = response.isError
            ? failureMessage(response)
            : "恢复出厂指令已发送"
    }
}
