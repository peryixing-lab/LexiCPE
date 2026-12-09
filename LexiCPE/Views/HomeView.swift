//
//  HomeView.swift
//  LexiCPE
//
//  Overview dashboard: four KPI cards, a 7:5 chart/radio row and the compact
//  connected-host list.
//

import SwiftUI

struct HomeView: View {
    @EnvironmentObject var store: CPEStore
    @EnvironmentObject var live: LiveTelemetry
    @EnvironmentObject var nav: AppNavigation
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @AppStorage("cpe.dashboardHosts") private var rawSelection = ""
    @State private var showingHostPicker = false
    @State private var onlineOnly = false
    @State private var paused = false
    @State private var frozenDown: [Int] = []
    @State private var frozenUp: [Int] = []
    @State private var appeared = false

    // MARK: Host selection

    private func hostID(_ host: CPEHost) -> String {
        (host.mac.isEmpty ? "ip:\(host.ip)" : host.mac).lowercased()
    }

    private var isConfigured: Bool {
        UserDefaults.standard.object(forKey: "cpe.dashboardHosts") != nil
    }

    private var selectedIDs: Set<String> {
        if isConfigured {
            return Set(rawSelection.split(separator: ",").map(String.init))
        }
        return Set(store.hosts.map(hostID))
    }

    private var selectedHosts: [CPEHost] {
        store.hosts.filter { selectedIDs.contains(hostID($0)) }
    }

    private var visibleHosts: [CPEHost] {
        let base = onlineOnly ? selectedHosts.filter(\.active) : selectedHosts
        return base.sorted { lhs, rhs in
            if lhs.active != rhs.active { return lhs.active && !rhs.active }
            return lhs.name.localizedStandardCompare(rhs.name) == .orderedAscending
        }
    }

    private var displayedHosts: [CPEHost] { Array(visibleHosts.prefix(5)) }

    private var hiddenCount: Int {
        max(0, store.hosts.count - selectedHosts.count)
    }

    private var onlineCount: Int { store.hosts.filter(\.active).count }

    // MARK: Display helpers

    private var displayDown: [Int] { paused ? frozenDown : live.dlHistory }
    private var displayUp: [Int] { paused ? frozenUp : live.ulHistory }

    private var peakRate: Int {
        max(displayDown.max() ?? 0, displayUp.max() ?? 0)
    }

    private func number(_ raw: String, drop suffix: String) -> Double? {
        Double(raw.replacingOccurrences(of: suffix, with: "").trimmingCharacters(in: .whitespaces))
    }

    private var rsrpValue: Double? { number(live.signal.nrrsrp, drop: "dBm") }
    private var sinrValue: Double? { number(live.signal.nrsinr, drop: "dB") }
    private var rsrqValue: Double? { number(live.signal.nrrsrq, drop: "dB") }
    private var rssiValue: Double? { number(live.signal.nrrssi, drop: "dBm") }

    private func badge(for tone: RadioQuality.Tone) -> (label: String, tint: Color, soft: Color) {
        switch tone {
        case .good: return ("优秀", .statusGood, .statusGoodSoft)
        case .warn: return ("良好", .statusWarn, .statusWarnSoft)
        case .bad:  return ("较弱", .statusDanger, .statusDangerSoft)
        case .none: return ("无数据", .textTertiary, .subtle)
        }
    }

    /// RSRP/SINR combined badge shown on the signal KPI.
    private var signalLevel: (label: String, tint: Color, soft: Color) {
        switch (rsrpValue, sinrValue) {
        case (nil, nil):
            return badge(for: .none)
        case let (rsrp?, sinr?):
            if rsrp >= -85 && sinr >= 15 { return badge(for: .good) }
            if rsrp >= -100 && sinr >= 5 { return badge(for: .warn) }
            return badge(for: .bad)
        case let (rsrp?, nil):
            return badge(for: RadioQuality.evaluate("RSRP", value: rsrp).tone)
        case let (nil, sinr?):
            return badge(for: RadioQuality.evaluate("SINR", value: sinr).tone)
        }
    }

    private func byteParts(_ value: Int) -> (String, String) {
        let parts = Fmt.bytes(value).split(separator: " ")
        if parts.count == 2 { return (String(parts[0]), String(parts[1])) }
        return (Fmt.bytes(value), "")
    }

    private var quotaGB: Double {
        Double(UserDefaults.standard.string(forKey: "cpe.monthlyQuota") ?? "") ?? 0
    }

    private var monthUsed: Int { live.traffic.monthDown + live.traffic.monthUp }

    private var quotaPercent: Double {
        guard quotaGB > 0 else { return 0 }
        return min(100, Double(monthUsed) / (quotaGB * 1_073_741_824) * 100)
    }

    private func trimmedMetric(_ raw: String, unit: String) -> String {
        let s = raw.replacingOccurrences(of: unit, with: "").trimmingCharacters(in: .whitespacesAndNewlines)
        return s.isEmpty ? "-" : s
    }

    // MARK: Body

    var body: some View {
        GeometryReader { geo in
            let wide = geo.size.width >= 800
            ScrollView {
                VStack(spacing: 14) {
                    kpiRow(wide: wide)
                    if wide {
                        chartAndRadioRow
                    } else {
                        chartCard
                        radioCard
                    }
                    hostsCard
                }
                .padding(Layout.pagePadding)
                .opacity(appeared ? 1 : 0)
                .offset(y: appeared ? 0 : 8)
            }
        }
        .background(Color.canvas)
        .sheet(isPresented: $showingHostPicker) {
            DashboardHostPicker(choices: hostChoices,
                                fallbackSelection: selectedIDs)
        }
        .onAppear {
            guard EntranceGate.claim("dashboard") else { appeared = true; return }
            withAnimation(.app(Motion.entrance, reduce: reduceMotion)) { appeared = true }
        }
    }

    // MARK: KPI row

    private func kpiRow(wide: Bool) -> some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 14),
                                 count: wide ? 4 : 2),
                  spacing: 14) {
            throughputKPI
            signalKPI
            trafficKPI
            hostsKPI
        }
    }

    private var throughputKPI: some View {
        let dl = Fmt.rateDetailed(live.traffic.dlRate)
        let ul = Fmt.rateDetailed(live.traffic.ulRate)
        return MacCard(padding: 14) {
            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    Text("实时吞吐")
                        .font(.app(size: 12, weight: .medium))
                        .foregroundStyle(Color.textSecondary)
                    Spacer()
                    Text("1s 采样")
                        .font(.app(size: 10.5, design: .monospaced))
                        .foregroundStyle(Color.textTertiary)
                }
                Spacer(minLength: 6)
                HStack(alignment: .firstTextBaseline) {
                    HStack(spacing: 4) {
                        Text("↓").font(.app(size: 11, weight: .bold)).foregroundStyle(Color.chartDown)
                        Text("下载").font(.app(size: 11.5)).foregroundStyle(Color.textSecondary)
                    }
                    Spacer()
                    Text(dl.value)
                        .font(.app(size: 19, weight: .semibold))
                        .foregroundStyle(Color.textPrimary)
                        .monospacedDigit()
                        .numericTransition()
                    Text(dl.unit)
                        .font(.app(size: 10.5))
                        .foregroundStyle(Color.textSecondary)
                }
                HStack(alignment: .firstTextBaseline) {
                    HStack(spacing: 4) {
                        Text("↑").font(.app(size: 11, weight: .bold)).foregroundStyle(Color.chartUp)
                        Text("上传").font(.app(size: 11.5)).foregroundStyle(Color.textSecondary)
                    }
                    Spacer()
                    Text(ul.value)
                        .font(.app(size: 14, weight: .semibold))
                        .foregroundStyle(Color.textPrimary)
                        .monospacedDigit()
                        .numericTransition()
                    Text(ul.unit)
                        .font(.app(size: 10.5))
                        .foregroundStyle(Color.textSecondary)
                }
                .padding(.top, 2)
            }
            .frame(height: Layout.kpiHeight - 28)
        }
    }

    private var signalKPI: some View {
        MacCard(padding: 14) {
            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    Text("5G 信号质量")
                        .font(.app(size: 12, weight: .medium))
                        .foregroundStyle(Color.textSecondary)
                    Spacer()
                    Text(signalLevel.label)
                        .font(.app(size: 10.5, weight: .medium))
                        .foregroundStyle(signalLevel.tint)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(Capsule().fill(signalLevel.soft))
                }
                Spacer(minLength: 6)
                HStack(alignment: .bottom) {
                    VStack(alignment: .leading, spacing: 1) {
                        HStack(alignment: .firstTextBaseline, spacing: 3) {
                            Text(trimmedMetric(live.signal.nrrsrp, unit: "dBm"))
                                .font(.app(size: 20, weight: .semibold, design: .monospaced))
                                .foregroundStyle(Color.textPrimary)
                                .monospacedDigit()
                            Text("dBm").font(.app(size: 10.5)).foregroundStyle(Color.textSecondary)
                        }
                        Text("RSRP 参考功率").font(.app(size: 10.5)).foregroundStyle(Color.textTertiary)
                    }
                    Spacer()
                    VStack(alignment: .trailing, spacing: 1) {
                        HStack(alignment: .firstTextBaseline, spacing: 3) {
                            Text(trimmedMetric(live.signal.nrsinr, unit: "dB"))
                                .font(.app(size: 16, weight: .semibold, design: .monospaced))
                                .foregroundStyle(RadioQuality.color(RadioQuality.evaluate("SINR", value: sinrValue).tone))
                                .monospacedDigit()
                            Text("dB").font(.app(size: 10.5)).foregroundStyle(Color.textSecondary)
                        }
                        Text("SINR 信噪比").font(.app(size: 10.5)).foregroundStyle(Color.textTertiary)
                    }
                }
            }
            .frame(height: Layout.kpiHeight - 28)
        }
    }

    private var trafficKPI: some View {
        MacCard(padding: 14) {
            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    Text("本月已用流量")
                        .font(.app(size: 12, weight: .medium))
                        .foregroundStyle(Color.textSecondary)
                    Spacer()
                    Text("今日 \(Fmt.bytes(live.traffic.todayUsed))")
                        .font(.app(size: 10.5))
                        .foregroundStyle(Color.textTertiary)
                        .monospacedDigit()
                }
                Spacer(minLength: 6)
                let parts = byteParts(monthUsed)
                HStack(alignment: .firstTextBaseline) {
                    Text(parts.0)
                        .font(.app(size: 20, weight: .semibold))
                        .foregroundStyle(Color.textPrimary)
                        .monospacedDigit()
                    Text(parts.1).font(.app(size: 11)).foregroundStyle(Color.textSecondary)
                    Spacer()
                    if quotaGB > 0 {
                        Text("套餐 \(quotaGB.formatted(.number.precision(.fractionLength(0...1)))) GB")
                            .font(.app(size: 10.5))
                            .foregroundStyle(Color.textTertiary)
                            .monospacedDigit()
                    } else {
                        Button("设置套餐") { nav.selection = .settings }
                            .buttonStyle(.plain)
                            .font(.app(size: 10.5, weight: .medium))
                            .foregroundStyle(Color.accent)
                    }
                }
                Spacer(minLength: 6)
                if quotaGB > 0 {
                    MetricBar(percent: quotaPercent,
                              tint: quotaPercent >= 90 ? .statusDanger : .accent,
                              height: 4)
                } else {
                    Text("未设置套餐限额")
                        .font(.app(size: 10.5))
                        .foregroundStyle(Color.textTertiary)
                }
            }
            .frame(height: Layout.kpiHeight - 28)
        }
    }

    private var hostsKPI: some View {
        MacCard(padding: 14) {
            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    Text("在线终端")
                        .font(.app(size: 12, weight: .medium))
                        .foregroundStyle(Color.textSecondary)
                    Spacer()
                    PulsingDot(color: onlineCount > 0 ? .statusGood : .textTertiary,
                               size: 7,
                               active: onlineCount > 0)
                }
                Spacer(minLength: 6)
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text("\(onlineCount)")
                        .font(.app(size: 20, weight: .semibold))
                        .foregroundStyle(Color.textPrimary)
                        .monospacedDigit()
                    Text("台在线").font(.app(size: 11.5)).foregroundStyle(Color.textSecondary)
                }
                Text(hiddenCount > 0 ? "共 \(store.hosts.count) 台 · 已隐藏 \(hiddenCount) 台" : "共 \(store.hosts.count) 台接入设备")
                    .font(.app(size: 10.5))
                    .foregroundStyle(Color.textTertiary)
                    .monospacedDigit()
                    .padding(.top, 2)
            }
            .frame(height: Layout.kpiHeight - 28)
        }
    }

    // MARK: Chart + radio

    private var chartAndRadioRow: some View {
        ProportionalSplitRow(leftFraction: 7.0 / 12.0, spacing: 14) {
            chartCard
                .frame(maxHeight: .infinity, alignment: .top)
            radioCard
                .frame(maxHeight: .infinity, alignment: .top)
        }
    }

    private var chartCard: some View {
        MacCard(padding: 16) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("实时网络吞吐")
                            .font(.app(size: 13.5, weight: .semibold))
                            .foregroundStyle(Color.textPrimary)
                        Text("近 60 秒采样趋势 · 悬停查看精确速率")
                            .font(.app(size: 11))
                            .foregroundStyle(Color.textTertiary)
                    }
                    Spacer(minLength: 10)
                    HStack(spacing: 10) {
                        legend("下载", .chartDown)
                        legend("上传", .chartUp)
                        Rectangle().fill(Color.divider).frame(width: 1, height: 10)
                        Text("峰值 \(Fmt.rate(peakRate))")
                            .font(.app(size: 11, design: .monospaced))
                            .foregroundStyle(Color.textTertiary)
                            .monospacedDigit()
                        MacButton(title: paused ? "继续" : "暂停", kind: .secondary) {
                            togglePause()
                        }
                    }
                }

                ThroughputChart(download: displayDown, upload: displayUp, paused: paused)
                    .frame(maxHeight: .infinity)
            }
            .frame(maxHeight: .infinity, alignment: .top)
        }
    }

    private func legend(_ title: String, _ color: Color) -> some View {
        HStack(spacing: 4) {
            Circle().fill(color).frame(width: 6, height: 6)
            Text(title).font(.app(size: 10.5)).foregroundStyle(Color.textSecondary)
        }
    }

    private func togglePause() {
        if paused {
            paused = false
            frozenDown = []
            frozenUp = []
        } else {
            frozenDown = live.dlHistory
            frozenUp = live.ulHistory
            paused = true
        }
    }

    private var radioCard: some View {
        MacCard(padding: 16) {
            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    Text("5G 射频与小区详情")
                        .font(.app(size: 13.5, weight: .semibold))
                        .foregroundStyle(Color.textPrimary)
                    Spacer()
                    Text("PCC · \(live.signal.mode == "-" ? "SA" : live.signal.mode) 模式")
                        .font(.app(size: 11, design: .monospaced))
                        .foregroundStyle(Color.textTertiary)
                }

                LazyVGrid(columns: [GridItem(.flexible(), spacing: 10),
                                    GridItem(.flexible(), spacing: 10)], spacing: 10) {
                    metricBlock("RSRP", live.signal.nrrsrp, unit: "dBm", value: rsrpValue)
                    metricBlock("SINR", live.signal.nrsinr, unit: "dB", value: sinrValue)
                    metricBlock("RSRQ", live.signal.nrrsrq, unit: "dB", value: rsrqValue)
                    metricBlock("RSSI", live.signal.nrrssi, unit: "dBm", value: rssiValue)
                }
                .padding(.top, 12)

                MacDivider().padding(.vertical, 12)

                VStack(spacing: 6) {
                    HStack(spacing: 16) {
                        kv("PCI", live.signal.pci)
                        kv("PLMN", store.device.plmn)
                    }
                    kv("CELL ID", store.device.cellID)
                    HStack(spacing: 16) {
                        kv("NR-ARFCN", live.signal.serving?.arfcn ?? "-")
                        kv("带宽", live.signal.serving?.bandwidth ?? "-")
                    }
                    HStack(spacing: 16) {
                        kv("5G MCS 下/上", "\(store.device.mcsDL) / \(store.device.mcsUL)")
                        kv("RANK / CQI", "\(store.device.rank) / \(store.device.cqi)")
                    }
                    kv("WAN IPv4", store.device.wanIP)
                }
                Spacer(minLength: 0)
            }
            .frame(maxHeight: .infinity, alignment: .top)
        }
    }

    private func metricBlock(_ title: String, _ raw: String, unit: String, value: Double?) -> some View {
        let level = RadioQuality.evaluate(title, value: value)
        let tint = RadioQuality.color(level.tone)
        return MacSubblock(padding: 10) {
            VStack(alignment: .leading, spacing: 2) {
                HStack {
                    Text(title).font(.app(size: 11)).foregroundStyle(Color.textSecondary)
                    Spacer()
                    Text(level.label)
                        .font(.app(size: 11))
                        .foregroundStyle(tint)
                }
                HStack(alignment: .firstTextBaseline, spacing: 3) {
                    Text(trimmedMetric(raw, unit: unit))
                        .font(.app(size: 16, weight: .semibold, design: .monospaced))
                        .foregroundStyle(Color.textPrimary)
                        .monospacedDigit()
                        .lineLimit(1)
                    Text(unit).font(.app(size: 10.5)).foregroundStyle(Color.textTertiary)
                }
                MetricBar(percent: level.percent, tint: tint)
                    .padding(.top, 4)
            }
        }
    }

    private func kv(_ key: String, _ value: String) -> some View {
        HStack(spacing: 8) {
            Text(key)
                .font(.app(size: 11.5))
                .foregroundStyle(Color.textTertiary)
                .lineLimit(1)
            Spacer(minLength: 6)
            Text(value.isEmpty ? "-" : value)
                .font(.app(size: 11.5, weight: .medium, design: .monospaced))
                .foregroundStyle(Color.textPrimary)
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.75)
        }
        .frame(maxWidth: .infinity)
    }

    // MARK: Hosts

    private var hostsCard: some View {
        MacCard {
            VStack(spacing: 0) {
                HStack(spacing: 8) {
                    Text("已接入终端")
                        .font(.app(size: 13.5, weight: .semibold))
                        .foregroundStyle(Color.textPrimary)
                    Text("共 \(store.hosts.count) 台 · 在线 \(onlineCount) 台 · 已隐藏 \(hiddenCount) 台")
                        .font(.app(size: 11.5))
                        .foregroundStyle(Color.textTertiary)
                        .monospacedDigit()
                    Spacer()
                    Button {
                        withAnimation(Motion.quick) { onlineOnly.toggle() }
                    } label: {
                        Text("仅看在线")
                            .font(.app(size: 11.5, weight: .medium))
                            .foregroundStyle(onlineOnly ? Color.accent : Color.textSecondary)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 4)
                            .background(Capsule().fill(onlineOnly ? Color.accentSoft : Color.subtle))
                            .overlay {
                                if !onlineOnly {
                                    Capsule().strokeBorder(Color.borderSubtle, lineWidth: 1)
                                }
                            }
                    }
                    .buttonStyle(.plain)
                    MacButton(title: "自定义", icon: "slider.horizontal.3", kind: .secondary) {
                        showingHostPicker = true
                    }
                    MacButton(title: "查看全部", icon: "chevron.right", kind: .secondary) {
                        nav.openHosts()
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)

                MacDivider()

                if store.hosts.isEmpty {
                    Text("暂无接入设备数据，点击右上角刷新同步")
                        .font(.app(size: 12))
                        .foregroundStyle(Color.textTertiary)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 26)
                } else if visibleHosts.isEmpty {
                    Text(onlineOnly ? "当前没有在线终端" : "还没有选择要显示的终端，点「自定义」勾选")
                        .font(.app(size: 12))
                        .foregroundStyle(Color.textTertiary)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 26)
                } else {
                    VStack(spacing: 0) {
                        ForEach(Array(displayedHosts.enumerated()), id: \.element.id) { index, host in
                            DashboardHostRow(host: host)
                            if index < displayedHosts.count - 1 { MacDivider() }
                        }
                        if visibleHosts.count > displayedHosts.count {
                            MacDivider()
                            Button { nav.openHosts() } label: {
                                Text("还有 \(visibleHosts.count - displayedHosts.count) 台 · 查看全部")
                                    .font(.app(size: 11.5, weight: .medium))
                                    .foregroundStyle(Color.accent)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 9)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
        }
    }

    // MARK: Host choices

    private var hostChoices: [HostChoice] {
        var items = store.hosts.map { host in
            HostChoice(id: hostID(host),
                       name: HostNameResolver.displayName(raw: host.name, mac: host.mac, ip: host.ip),
                       ip: host.ip, iface: host.iface, active: host.active, present: true)
        }
        let presentIDs = Set(items.map(\.id))
        for id in selectedIDs.subtracting(presentIDs).sorted() {
            items.append(HostChoice(id: id, name: id, ip: "", iface: "", active: false, present: false))
        }
        return items
    }
}

// MARK: - Equal-height 7:5 row & compact host row

/// Splits two cards horizontally by `leftFraction` and enforces equal height
/// so the throughput chart stretches cleanly to match the radio card.
private struct ProportionalSplitRow: SwiftUI.Layout {
    var leftFraction: CGFloat
    var spacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Self.Subviews, cache: inout ()) -> CGSize {
        guard subviews.count == 2 else { return .zero }
        let width = proposal.width ?? 800
        let usable = max(0, width - spacing)
        let w1 = usable * leftFraction
        let w2 = usable - w1
        let s1 = subviews[0].sizeThatFits(ProposedViewSize(width: w1, height: nil))
        let s2 = subviews[1].sizeThatFits(ProposedViewSize(width: w2, height: nil))
        return CGSize(width: width, height: max(s1.height, s2.height))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Self.Subviews, cache: inout ()) {
        guard subviews.count == 2 else { return }
        let usable = max(0, bounds.width - spacing)
        let w1 = usable * leftFraction
        let w2 = usable - w1
        let s1 = subviews[0].sizeThatFits(ProposedViewSize(width: w1, height: nil))
        let s2 = subviews[1].sizeThatFits(ProposedViewSize(width: w2, height: nil))
        let rowHeight = max(s1.height, s2.height)
        subviews[0].place(at: CGPoint(x: bounds.minX, y: bounds.minY),
                          proposal: ProposedViewSize(width: w1, height: rowHeight))
        subviews[1].place(at: CGPoint(x: bounds.minX + w1 + spacing, y: bounds.minY),
                          proposal: ProposedViewSize(width: w2, height: rowHeight))
    }
}

private struct DashboardHostRow: View {
    let host: CPEHost
    @State private var hovered = false

    var body: some View {
        let name = HostNameResolver.displayName(raw: host.name, mac: host.mac, ip: host.ip)
        HStack(spacing: 12) {
            HStack(spacing: 10) {
                Circle()
                    .fill(host.active ? Color.statusGood : Color.textTertiary.opacity(0.6))
                    .frame(width: 8, height: 8)
                Text(name)
                    .font(.app(size: 13, weight: .medium))
                    .foregroundStyle(Color.textPrimary)
                    .lineLimit(1)
            }
            Spacer(minLength: 8)
            HStack(spacing: 10) {
                if host.associatedSec > 0 {
                    Text(Fmt.duration(host.associatedSec))
                        .font(.app(size: 11, design: .monospaced))
                        .foregroundStyle(Color.textTertiary)
                        .monospacedDigit()
                }
                Text(host.ip)
                    .font(.app(size: 12, design: .monospaced))
                    .foregroundStyle(Color.textSecondary)
                    .monospacedDigit()
                Text(host.iface)
                    .font(.app(size: 11, weight: .medium))
                    .foregroundStyle(Color.textSecondary)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 2.5)
                    .background(RoundedRectangle(cornerRadius: 4, style: .continuous).fill(Color.subtle))
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .opacity(host.active ? 1 : 0.55)
        .background(hovered ? Color.hover : Color.clear)
        .onHover { inside in withAnimation(Motion.hover) { hovered = inside } }
    }
}

// MARK: - Host picker

private struct HostChoice: Identifiable {
    let id: String
    let name: String
    let ip: String
    let iface: String
    let active: Bool
    let present: Bool
}

private struct DashboardHostPicker: View {
    let choices: [HostChoice]
    let fallbackSelection: Set<String>

    @AppStorage("cpe.dashboardHosts") private var rawSelection = ""
    @Environment(\.dismiss) private var dismiss

    private var isConfigured: Bool {
        UserDefaults.standard.object(forKey: "cpe.dashboardHosts") != nil
    }

    private var selection: Set<String> {
        get { isConfigured ? Set(rawSelection.split(separator: ",").map(String.init)) : fallbackSelection }
        nonmutating set { rawSelection = newValue.sorted().joined(separator: ",") }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("选择在仪表盘显示的终端")
                        .font(.app(size: 15, weight: .semibold))
                        .foregroundStyle(Color.textPrimary)
                    Text("未勾选的终端不会出现在仪表盘，新接入的设备默认不显示。")
                        .font(.app(size: 11.5))
                        .foregroundStyle(Color.textSecondary)
                }
                Spacer(minLength: 12)
                Text("已选 \(selection.count) / \(choices.count)")
                    .font(.app(size: 11.5, weight: .semibold, design: .monospaced))
                    .foregroundStyle(Color.accent)
            }
            .padding(.horizontal, 20)
            .padding(.top, 18)
            .padding(.bottom, 12)

            MacDivider()

            if choices.isEmpty {
                StateView(kind: .empty, title: "暂无接入设备数据", message: "先在工具栏刷新一次")
                    .frame(height: 220)
            } else {
                ScrollView(showsIndicators: true) {
                    VStack(spacing: 4) {
                        ForEach(choices) { choice in
                            row(choice)
                        }
                    }
                    .padding(14)
                }
            }

            MacDivider()

            HStack(spacing: 10) {
                MacButton(title: "全选", kind: .secondary) {
                    selection = Set(choices.map(\.id))
                }
                MacButton(title: "清空", kind: .secondary) {
                    selection = []
                }
                Spacer()
                MacButton(title: "完成", kind: .primary) { dismiss() }
                    .keyboardShortcut(.defaultAction)
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 12)
        }
        .frame(minWidth: 460, minHeight: 380)
        .background(Color.canvas)
    }

    private func row(_ choice: HostChoice) -> some View {
        let selected = selection.contains(choice.id)
        return Button {
            var next = selection
            if selected { next.remove(choice.id) } else { next.insert(choice.id) }
            selection = next
        } label: {
            HStack(spacing: 10) {
                Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                    .font(.app(size: 15))
                    .foregroundStyle(selected ? Color.accent : Color.textTertiary)

                Image(systemName: choice.present ? (choice.iface == "有线" ? "cable.connector" : "wifi") : "questionmark.circle")
                    .font(.app(size: 12, weight: .semibold))
                    .foregroundStyle(choice.present ? Color.textSecondary : Color.textTertiary)
                    .frame(width: 26, height: 26)
                    .background(Circle().fill(Color.subtle))

                VStack(alignment: .leading, spacing: 1) {
                    Text(choice.name)
                        .font(.app(size: 12.5, weight: .medium))
                        .foregroundStyle(Color.textPrimary.opacity(choice.present ? 1 : 0.55))
                        .lineLimit(1)
                    Text(choice.present ? "\(choice.ip) · \(choice.iface) · \(choice.id)" : "\(choice.id) · 当前不在线")
                        .font(.app(size: 10.5, design: .monospaced))
                        .foregroundStyle(Color.textTertiary)
                        .lineLimit(1)
                }
                Spacer(minLength: 6)
                if choice.present {
                    Circle()
                        .fill(choice.active ? Color.statusGood : Color.textTertiary.opacity(0.4))
                        .frame(width: 6, height: 6)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(selected ? Color.accentSoft : Color.clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
