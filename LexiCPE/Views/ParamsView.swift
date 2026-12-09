//
//  ParamsView.swift
//  LexiCPE
//
//  Parameter inspector and LAN device table: five segmented tabs, instant
//  search, click-to-copy rows and editable host aliases.
//

import SwiftUI
import AppKit

struct ParamsView: View {
    @EnvironmentObject var store: CPEStore
    @EnvironmentObject var live: LiveTelemetry
    @EnvironmentObject var nav: AppNavigation

    @State private var query = ""
    @State private var toast: String?
    @State private var aliases: [String: String] = HostNameResolver.aliases()
    @State private var aliasTarget: CPEHost?

    private let tabs = ["全部概览", "设备信息", "网络流量", "射频指标", "在线终端"]

    private var deviceRows: [(String, String)] {
        [
            ("设备型号", store.device.model),
            ("序列号", store.device.serial),
            ("IMEI", store.device.imei),
            ("IMSI", store.device.imsi),
            ("本机号码", store.device.msisdn),
            ("硬件版本", store.device.hardware),
            ("软件版本", store.device.software),
            ("WebUI 版本", store.device.webUI),
            ("LAN MAC", store.device.mac),
            ("开机时长", Fmt.duration(store.device.uptime))
        ]
    }

    private var networkRows: [(String, String)] {
        [
            ("网络类型", store.device.networkType),
            ("运营商", store.device.operatorName),
            ("PLMN", store.device.plmn),
            ("WAN IPv4", store.device.wanIP),
            ("WAN IPv6", store.device.wanIPv6)
        ]
    }

    private var trafficRows: [(String, String)] {
        [
            ("本月下载", Fmt.bytes(live.traffic.monthDown)),
            ("本月上传", Fmt.bytes(live.traffic.monthUp)),
            ("今日用量", Fmt.bytes(live.traffic.todayUsed)),
            ("累计下载", Fmt.bytes(live.traffic.totalDown)),
            ("累计上传", Fmt.bytes(live.traffic.totalUp))
        ]
    }

    private var radioRows: [(String, String)] {
        [
            ("频段", live.signal.band),
            ("PCI", live.signal.pci),
            ("CELL ID", store.device.cellID),
            ("RSRP", live.signal.nrrsrp),
            ("RSRQ", live.signal.nrrsrq),
            ("SINR", live.signal.nrsinr),
            ("RSSI", live.signal.nrrssi),
            ("5G MCS 上行", store.device.mcsUL),
            ("5G MCS 下行", store.device.mcsDL),
            ("RANK", store.device.rank),
            ("CQI", store.device.cqi)
        ]
    }

    private var isSearching: Bool {
        !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private func filterRows(_ rows: [(String, String)]) -> [(String, String)] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return rows }
        return rows.filter {
            $0.0.localizedCaseInsensitiveContains(q) || $0.1.localizedCaseInsensitiveContains(q)
        }
    }

    private func displayName(_ host: CPEHost) -> String {
        let key = HostNameResolver.key(mac: host.mac, ip: host.ip)
        if let alias = aliases[key], !alias.isEmpty { return alias }
        return HostNameResolver.sanitize(raw: host.name, mac: host.mac)
    }

    private var filteredHosts: [CPEHost] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let sorted = store.hosts.sorted {
            if $0.active != $1.active { return $0.active && !$1.active }
            return displayName($0).localizedStandardCompare(displayName($1)) == .orderedAscending
        }
        guard !q.isEmpty else { return sorted }
        return sorted.filter {
            displayName($0).localizedCaseInsensitiveContains(q)
                || $0.ip.localizedCaseInsensitiveContains(q)
                || $0.mac.localizedCaseInsensitiveContains(q)
                || $0.iface.localizedCaseInsensitiveContains(q)
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            toolbar
            MacDivider()
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    tabContent
                }
                .frame(maxWidth: Layout.maxParamsWidth)
                .padding(Layout.widePagePadding)
                .frame(maxWidth: .infinity)
            }
        }
        .background(Color.canvas)
        .macToast($toast)
        .task {
            aliases = HostNameResolver.aliases()
            if store.device.imei == "-" { await store.refreshAll() }
        }
        .sheet(item: $aliasTarget) { host in
            AliasEditorSheet(host: host,
                             initial: displayName(host)) { value in
                saveAlias(value, for: host)
            }
        }
    }

    private var toolbar: some View {
        HStack(spacing: 10) {
            MacSearchField(placeholder: "筛选参数、IP 或 MAC", text: $query, width: 220)
            Spacer()
            MacButton(title: "复制摘要", icon: "doc.on.clipboard", kind: .secondary) {
                copyCurrentReport()
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 10)
        .background(Color.surface)
    }

    @ViewBuilder
    private var tabContent: some View {
        MacSegmented(tabs.enumerated().map { ($0.offset, $0.element) },
                     selection: Binding(
                        get: { nav.paramsTab },
                        set: { nav.paramsTab = $0 }))

        switch nav.paramsTab {
        case 0: overviewContent
        case 1: paramCard("硬件与固件信息", rows: filterRows(deviceRows))
        case 2:
            HStack(alignment: .top, spacing: 14) {
                paramCard("网络接入", rows: filterRows(networkRows))
                paramCard("流量统计", rows: filterRows(trafficRows))
            }
        case 3: paramCard("射频指标", rows: filterRows(radioRows))
        default: hostsTableCard
        }
    }

    @ViewBuilder
    private var overviewContent: some View {
        let dev = filterRows(deviceRows)
        let net = filterRows(networkRows)
        let trf = filterRows(trafficRows)
        let rad = filterRows(radioRows)

        if isSearching && dev.isEmpty && net.isEmpty && trf.isEmpty && rad.isEmpty && filteredHosts.isEmpty {
            MacCard {
                StateView(kind: .empty, icon: "magnifyingglass",
                          title: "未找到匹配「\(query)」的参数或终端")
                    .frame(height: 180)
            }
        } else {
            HStack(alignment: .top, spacing: 14) {
                VStack(spacing: 14) {
                    if !isSearching || !dev.isEmpty { paramCard("设备信息", rows: dev) }
                    if !isSearching || !net.isEmpty { paramCard("网络接入", rows: net) }
                }
                .frame(maxWidth: .infinity)

                VStack(spacing: 14) {
                    if !isSearching || !rad.isEmpty { paramCard("射频指标", rows: rad) }
                    if !isSearching || !trf.isEmpty { paramCard("流量统计", rows: trf) }
                }
                .frame(maxWidth: .infinity)
            }

            if !filteredHosts.isEmpty { hostsTableCard }
        }
    }

    private func paramCard(_ title: String, rows: [(String, String)]) -> some View {
        MacCard {
            VStack(spacing: 0) {
                HStack {
                    Text(title)
                        .font(.app(size: 12.5, weight: .semibold))
                        .foregroundStyle(Color.textPrimary)
                    Spacer()
                    Text("\(rows.count) 项")
                        .font(.app(size: 10.5, design: .monospaced))
                        .foregroundStyle(Color.textTertiary)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)

                MacDivider()

                if rows.isEmpty {
                    Text("无匹配参数")
                        .font(.app(size: 12))
                        .foregroundStyle(Color.textTertiary)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 18)
                } else {
                    VStack(spacing: 0) {
                        ForEach(Array(rows.enumerated()), id: \.offset) { index, row in
                            ParamCopyRow(key: row.0, value: row.1) {
                                copyValue(row.1, label: row.0)
                            }
                            if index < rows.count - 1 { MacDivider(inset: 14) }
                        }
                    }
                }
            }
        }
    }

    // MARK: Hosts

    private var hostsTableCard: some View {
        MacCard {
            VStack(spacing: 0) {
                HStack {
                    Text("局域网接入终端")
                        .font(.app(size: 12.5, weight: .semibold))
                        .foregroundStyle(Color.textPrimary)
                    Text("在线 \(store.hosts.filter(\.active).count) / 共 \(store.hosts.count) 台")
                        .font(.app(size: 10.5))
                        .foregroundStyle(Color.textTertiary)
                    Spacer()
                    Text("右键可设置备注名")
                        .font(.app(size: 10.5))
                        .foregroundStyle(Color.textTertiary)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)

                MacDivider()

                hostHeader

                if filteredHosts.isEmpty {
                    Text(query.isEmpty ? "暂无终端记录" : "无匹配终端")
                        .font(.app(size: 12))
                        .foregroundStyle(Color.textTertiary)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 24)
                } else {
                    VStack(spacing: 0) {
                        ForEach(Array(filteredHosts.enumerated()), id: \.element.id) { index, host in
                            hostRow(host)
                            if index < filteredHosts.count - 1 { MacDivider(inset: 10) }
                        }
                    }
                }
            }
        }
    }

    private var hostHeader: some View {
        HStack(spacing: 10) {
            Text("设备名称").frame(maxWidth: .infinity, alignment: .leading)
            Text("IP 地址").frame(width: 120, alignment: .leading)
            Text("MAC 地址").frame(width: 140, alignment: .leading)
            Text("方式").frame(width: 56, alignment: .leading)
            Text("状态").frame(width: 48, alignment: .trailing)
        }
        .font(.app(size: 10.5, weight: .semibold))
        .foregroundStyle(Color.textSecondary)
        .padding(.horizontal, 14)
        .padding(.vertical, 7)
        .background(Color.subtle)
    }

    private func hostRow(_ host: CPEHost) -> some View {
        let name = displayName(host)
        return Button {
            copyValue("\(name)  \(host.ip)  \(host.mac)", label: name)
        } label: {
            HStack(spacing: 10) {
                HStack(spacing: 7) {
                    Image(systemName: host.iface == "有线" ? "cable.connector" : "wifi")
                        .font(.app(size: 11, weight: .semibold))
                        .foregroundStyle(host.active ? Color.accent : Color.textTertiary)
                        .frame(width: 22, height: 22)
                        .background(Circle().fill((host.active ? Color.accent : Color.textTertiary).opacity(0.10)))
                    Text(name)
                        .font(.app(size: 12, weight: .medium))
                        .foregroundStyle(Color.textPrimary.opacity(host.active ? 1 : 0.55))
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                Text(host.ip)
                    .font(.app(size: 11.5, design: .monospaced))
                    .foregroundStyle(Color.textPrimary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                    .frame(width: 120, alignment: .leading)

                Text(host.mac)
                    .font(.app(size: 11, design: .monospaced))
                    .foregroundStyle(Color.textSecondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                    .frame(width: 140, alignment: .leading)

                Text(host.iface)
                    .font(.app(size: 11))
                    .foregroundStyle(Color.textSecondary)
                    .frame(width: 56, alignment: .leading)

                Text(host.active ? "在线" : "离线")
                    .font(.app(size: 10.5, weight: .semibold))
                    .foregroundStyle(host.active ? Color.statusGood : Color.textTertiary)
                    .frame(width: 48, alignment: .trailing)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button("设置备注名…") { aliasTarget = host }
            if aliases[HostNameResolver.key(mac: host.mac, ip: host.ip)] != nil {
                Button("清除备注") { saveAlias("", for: host) }
            }
            Divider()
            Button("复制 IP 与 MAC") {
                copyValue("\(host.ip)  \(host.mac)", label: host.ip)
            }
        }
    }

    // MARK: Actions

    private func saveAlias(_ value: String, for host: CPEHost) {
        let key = HostNameResolver.key(mac: host.mac, ip: host.ip)
        if HostNameResolver.setAlias(value, for: key) {
            aliases = HostNameResolver.aliases()
            toast = value.trimmingCharacters(in: .whitespaces).isEmpty ? "备注已清除" : "备注已保存"
        } else {
            toast = "备注保存失败"
        }
    }

    private func copyValue(_ value: String, label: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(value, forType: .string)
        toast = "已复制 \(label)"
    }

    private func copyCurrentReport() {
        let rows = deviceRows + networkRows + trafficRows + radioRows
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(
            rows.map { "\($0.0): \($0.1)" }.joined(separator: "\n"),
            forType: .string)
        toast = "已复制全部参数"
    }
}

// MARK: - Rows

private struct ParamCopyRow: View {
    let key: String
    let value: String
    let onCopy: () -> Void

    @State private var hovered = false

    var body: some View {
        Button(action: onCopy) {
            HStack(spacing: 10) {
                Text(key)
                    .font(.app(size: 12))
                    .foregroundStyle(Color.textSecondary)
                Spacer(minLength: 10)
                Image(systemName: "doc.on.doc")
                    .font(.app(size: 10))
                    .foregroundStyle(Color.accent)
                    .opacity(hovered ? 1 : 0)
                Text(value.isEmpty ? "-" : value)
                    .font(.app(size: 12, weight: .medium, design: .monospaced))
                    .foregroundStyle(Color.textPrimary)
                    .multilineTextAlignment(.trailing)
                    .lineLimit(2)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 7)
            .background(hovered ? Color.hover : Color.clear)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { inside in withAnimation(Motion.hover) { hovered = inside } }
    }
}

// MARK: - Alias editor

private struct AliasEditorSheet: View {
    let host: CPEHost
    let onSave: (String) -> Void

    @State private var text: String
    @Environment(\.dismiss) private var dismiss

    init(host: CPEHost, initial: String, onSave: @escaping (String) -> Void) {
        self.host = host
        self.onSave = onSave
        _text = State(initialValue: initial)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 3) {
                Text("设备备注名")
                    .font(.app(size: 15, weight: .semibold))
                    .foregroundStyle(Color.textPrimary)
                Text("\(host.ip) · \(host.mac)")
                    .font(.app(size: 10.5, design: .monospaced))
                    .foregroundStyle(Color.textTertiary)
            }

            TextField("", text: $text,
                      prompt: Text("例如：客厅 MacBook").foregroundColor(Color.textTertiary))
                .textFieldStyle(.plain)
                .font(.app(size: 13))
                .foregroundStyle(Color.textPrimary)
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
                .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.subtle))
                .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(Color.borderSubtle, lineWidth: 1))

            Text("留空可清除备注。备注只保存在本机，不影响网关。")
                .font(.app(size: 10.5))
                .foregroundStyle(Color.textTertiary)

            HStack {
                Spacer()
                MacButton(title: "取消", kind: .secondary) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                MacButton(title: "保存", kind: .primary) {
                    onSave(text)
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 380)
        .background(Color.canvas)
    }
}
