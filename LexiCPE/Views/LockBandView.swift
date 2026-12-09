//
//  LockBandView.swift
//  LexiCPE
//
//  RF workbench: serving cell + band/target lock on top, a full-width sortable
//  neighbour-cell table below.
//

import SwiftUI

struct LockBandView: View {
    @EnvironmentObject var store: CPEStore
    @EnvironmentObject var live: LiveTelemetry
    @EnvironmentObject var nav: AppNavigation

    private enum SortColumn { case sinr, rsrp, pci }

    @State private var neighbors: [NeighborCell] = []
    @State private var serving: SignalCell?
    @State private var scanning = false
    @State private var selectedBand = "auto"
    @State private var selectedPCI: String?
    @State private var sortColumn: SortColumn = .sinr
    @State private var sortAscending = false
    @State private var working = false
    @State private var toast: String?

    private let bands: [(String, String, String)] = [
        ("auto", "自动", "全频段"),
        ("n78", "N78", "3.5 GHz"),
        ("n77", "N77", "3.3 GHz"),
        ("n41", "N41", "2.6 GHz"),
        ("n1",  "N1",  "2.1 GHz"),
        ("n28", "N28", "700 MHz")
    ]

    private var sortedNeighbors: [NeighborCell] {
        neighbors.sorted { a, b in
            let asc: Bool
            switch sortColumn {
            case .sinr: asc = a.sinrValue < b.sinrValue
            case .rsrp: asc = a.rsrpValue < b.rsrpValue
            case .pci:  asc = (Int(a.pci) ?? 0) < (Int(b.pci) ?? 0)
            }
            return sortAscending ? asc : !asc
        }
    }

    private var selectedNeighbor: NeighborCell? {
        guard let selectedPCI else { return nil }
        return neighbors.first { $0.pci == selectedPCI }
    }

    private var servingBand: String {
        bandShort(serving?.band ?? live.signal.band)
    }

    private var lockSummary: String {
        if let pci = selectedPCI {
            return "小区 PCI \(pci)（\(bandShort(selectedNeighbor?.band ?? serving?.band ?? "N78"))）"
        }
        return selectedBand == "auto" ? "自动选网（未锁定）" : "锁定频段 \(selectedBand.uppercased())"
    }

    var body: some View {
        VStack(spacing: 14) {
            workbenchCard
            neighborCard
                .frame(maxHeight: .infinity)
        }
        .padding(Layout.pagePadding)
        .background(Color.canvas)
        .macToast($toast)
        .task { if neighbors.isEmpty { await scan() } }
        .onChange(of: nav.refreshTick) { _ in
            Task { await scan() }
        }
    }

    // MARK: Workbench

    private var workbenchCard: some View {
        MacCard(padding: 16) {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .center, spacing: 20) {
                    servingBlock
                        .frame(maxWidth: .infinity, alignment: .leading)

                    Rectangle().fill(Color.borderSubtle).frame(width: 1, height: 120)

                    lockBlock
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(minWidth: 740)

                VStack(alignment: .leading, spacing: 14) {
                    servingBlock
                    MacDivider()
                    lockBlock
                }
            }
        }
    }

    private var servingBlock: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("当前驻留小区")
                    .font(.app(size: 13, weight: .semibold))
                    .foregroundStyle(Color.textPrimary)
                Spacer()
                Text("PCC · \(store.device.operatorName == "-" ? "—" : store.device.operatorName)")
                    .font(.app(size: 10.5, design: .monospaced))
                    .foregroundStyle(Color.textTertiary)
            }

            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3),
                      spacing: 8) {
                metric("PCI", serving?.pci ?? live.signal.pci)
                metric("频段", servingBand)
                metric("SINR", live.signal.nrsinr, tint: Color.signalColor(sinr: num(live.signal.nrsinr)))
                metric("RSRP", live.signal.nrrsrp)
                metric("RSRQ", live.signal.nrrsrq)
                metric("带宽", serving?.bandwidth ?? live.signal.serving?.bandwidth ?? "-")
            }
        }
    }

    private func metric(_ title: String, _ value: String, tint: Color = .textPrimary) -> some View {
        MacSubblock(padding: 8) {
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.app(size: 10)).foregroundStyle(Color.textTertiary)
                Text(value.isEmpty ? "-" : value)
                    .font(.app(size: 13.5, weight: .semibold, design: .monospaced))
                    .foregroundStyle(tint)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .monospacedDigit()
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var lockBlock: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("频段与目标锁定")
                    .font(.app(size: 13, weight: .semibold))
                    .foregroundStyle(Color.textPrimary)
                Spacer()
                Text("目标：\(lockSummary)")
                    .font(.app(size: 11, design: .monospaced))
                    .foregroundStyle(Color.accent)
                    .lineLimit(1)
            }

            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3),
                      spacing: 8) {
                ForEach(bands, id: \.0) { band in
                    MacChip(title: band.1, subtitle: band.2,
                            active: selectedBand == band.0 && selectedPCI == nil) {
                        withAnimation(Motion.quick) {
                            selectedPCI = nil
                            selectedBand = band.0
                        }
                    }
                }
            }

            HStack(spacing: 10) {
                Spacer()
                if working { ProgressView().controlSize(.small) }
                MacButton(title: "解除锁定", kind: .secondary, enabled: !working) {
                    Task { await unlock() }
                }
                MacButton(title: "应用锁定", icon: "lock.fill", kind: .primary, enabled: !working) {
                    Task { await applyLock() }
                }
            }
        }
    }

    // MARK: Neighbour table

    private var neighborCard: some View {
        MacCard {
            VStack(spacing: 0) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("周边 5G 邻区列表")
                            .font(.app(size: 13, weight: .semibold))
                            .foregroundStyle(Color.textPrimary)
                        Text("点击任意行选中目标 PCI，点击表头可排序")
                            .font(.app(size: 10.5))
                            .foregroundStyle(Color.textTertiary)
                    }
                    Spacer()
                    MacButton(title: scanning ? "扫描中…" : "扫描邻区",
                              icon: "arrow.clockwise",
                              kind: .secondary, enabled: !scanning) {
                        Task { await scan() }
                    }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 11)

                MacDivider()

                GeometryReader { geo in
                    let showExtra = geo.size.width >= 560
                    VStack(spacing: 0) {
                        headerRow(showExtra: showExtra)

                        if neighbors.isEmpty && scanning {
                            SkeletonList(rows: 5).padding(14)
                        } else if neighbors.isEmpty {
                            StateView(kind: .empty,
                                      icon: "antenna.radiowaves.left.and.right.slash",
                                      title: "暂无周边 5G 邻区数据",
                                      message: "请确认已开启电脑版 UA，或点击下方按钮重新扫描",
                                      primary: StateAction(title: "立即扫描邻区", kind: .primary, icon: "arrow.clockwise") {
                                          Task { await scan() }
                                      })
                        } else {
                            ScrollView {
                                LazyVStack(spacing: 0) {
                                    ForEach(sortedNeighbors) { cell in
                                        NeighborCellRow(
                                            cell: cell,
                                            isCurrent: cell.pci == (serving?.pci ?? live.signal.pci),
                                            selected: selectedPCI == cell.pci,
                                            showExtra: showExtra,
                                            bandShort: bandShort(cell.band)
                                        ) {
                                            withAnimation(Motion.quick) {
                                                if selectedPCI == cell.pci {
                                                    selectedPCI = nil
                                                } else {
                                                    selectedPCI = cell.pci
                                                    selectedBand = "auto"
                                                }
                                            }
                                        }
                                        MacDivider(inset: 10)
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    private func headerRow(showExtra: Bool) -> some View {
        HStack(spacing: 6) {
            sortHeader("PCI", .pci, width: 88, alignment: .leading)
            Text("频段").frame(width: 56, alignment: .leading)
            Text("NR-ARFCN").frame(minWidth: 72, maxWidth: .infinity, alignment: .leading)
            sortHeader("RSRP (dBm)", .rsrp, width: 82, alignment: .trailing)
            if showExtra {
                Text("RSRQ (dB)").frame(width: 68, alignment: .trailing)
                Text("RSSI (dBm)").frame(width: 76, alignment: .trailing)
            }
            sortHeader("SINR (dB)", .sinr, width: 68, alignment: .trailing)
        }
        .font(.app(size: 10.5, weight: .semibold))
        .foregroundStyle(Color.textSecondary)
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(Color.subtle)
    }

    private func sortHeader(_ title: String, _ column: SortColumn,
                            width: CGFloat, alignment: Alignment) -> some View {
        Button {
            withAnimation(Motion.quick) {
                if sortColumn == column {
                    sortAscending.toggle()
                } else {
                    sortColumn = column
                    sortAscending = column == .pci
                }
            }
        } label: {
            HStack(spacing: 3) {
                if alignment == .trailing { Spacer(minLength: 0) }
                Text(title)
                if sortColumn == column {
                    Image(systemName: sortAscending ? "chevron.up" : "chevron.down")
                        .font(.app(size: 8, weight: .bold))
                        .foregroundStyle(Color.accent)
                }
                if alignment == .leading { Spacer(minLength: 0) }
            }
            .foregroundStyle(sortColumn == column ? Color.textPrimary : Color.textSecondary)
            .frame(width: width, alignment: alignment)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    // MARK: Actions

    private func num(_ raw: String) -> Double {
        Double(raw.replacingOccurrences(of: "dB", with: "")
                .replacingOccurrences(of: "dBm", with: "")) ?? 0
    }

    private func bandShort(_ band: String) -> String {
        let upper = band.uppercased()
        for candidate in ["N78", "N77", "N41", "N28", "N1"] where upper.contains(candidate) {
            return candidate
        }
        return band.isEmpty ? "-" : String(band.prefix(12))
    }

    private func bandNumber(_ band: String) -> String {
        let upper = band.uppercased()
        if upper.contains("N78") || upper == "78" { return "78" }
        if upper.contains("N77") || upper == "77" { return "77" }
        if upper.contains("N41") || upper == "41" { return "41" }
        if upper.contains("N28") || upper == "28" { return "28" }
        if upper.range(of: #"(^|[^0-9])N?1([^0-9]|$)"#, options: .regularExpression) != nil { return "1" }
        return "0"
    }

    private func scan() async {
        scanning = true
        defer { scanning = false }

        #if DEBUG
        if store.demoMode {
            serving = DemoSupport.servingCell
            withAnimation(Motion.page) { neighbors = DemoSupport.neighbors }
            return
        }
        #endif

        if let signal = try? await store.bridge.call("/api/device/signal") {
            serving = SignalCell(
                arfcn: signal.str("nrarfcn") ?? "",
                band: signal.str("band") ?? "",
                bandwidth: signal.str("nrdlbandwidth") ?? "",
                pci: signal.str("pci") ?? "",
                rsrp: signal.str("nrrsrp") ?? "",
                rsrq: signal.str("nrrsrq") ?? "",
                rssi: signal.str("nrrssi") ?? "",
                sinr: signal.str("nrsinr") ?? "",
                isServing: true)
        }

        var found: [NeighborCell] = []
        if let response = try? await store.bridge.call("/api/device/nbrcellinfo") {
            for node in CPEXML(raw: response.raw, isError: false).children("Cell") {
                let band = node.str("Band") ?? node.str("band") ?? ""
                if band.isEmpty && (node.str("nrrsrp") ?? "").isEmpty { continue }
                found.append(NeighborCell(
                    arfcn: node.str("NRARFCN") ?? node.str("arfcn") ?? "",
                    band: band.isEmpty ? "N77/N78" : band,
                    pci: node.str("PCI") ?? node.str("pci") ?? "",
                    rsrp: node.str("nrrsrp") ?? node.str("rsrp") ?? "-",
                    rsrq: node.str("nrrsrq") ?? node.str("rsrq") ?? "-",
                    rssi: node.str("nrrssi") ?? node.str("rssi") ?? "-",
                    sinr: node.str("nrsinr") ?? node.str("sinr") ?? "-"))
            }
        }
        withAnimation(Motion.page) { neighbors = found }
    }

    private func pairFailure(first: CPEXML?, second: CPEXML?, fallback: String) -> String? {
        if first == nil && second == nil {
            return store.bridge.lastActionFailure ?? fallback
        }
        if let first, let error = GatewayError.from(first) {
            return error.summary
        }
        if let second, let error = GatewayError.from(second) {
            return error.summary
        }
        return nil
    }

    private func applyLock() async {
        #if DEBUG
        if store.demoMode {
            toast = "演示模式：已模拟应用锁定（\(lockSummary)）"
            return
        }
        #endif
        working = true
        defer { working = false }

        let body: String
        if let pci = selectedPCI {
            let cellBand = neighbors.first { $0.pci == pci }?.band ?? serving?.band ?? "n78"
            let resolved = bandNumber(cellBand)
            let band = resolved == "0" ? "78" : resolved
            body = "<request><Band>\(band)</Band><LTEBand></LTEBand><NRBand>\(band)</NRBand><PCI>\(CPEXML.escape(pci))</PCI></request>"
        } else if selectedBand == "auto" {
            body = "<request></request>"
        } else {
            body = "<request><NRBand>\(selectedBand.replacingOccurrences(of: "n", with: ""))</NRBand></request>"
        }

        let first = await store.bridge.action("/api/net/net-mode", body: body)
        let second = await store.bridge.action("/api/device/netsel-rule", body: body)
        if let error = pairFailure(first: first, second: second, fallback: "锁定未生效") {
            toast = error
        } else {
            toast = "锁定已应用，设备将重新搜网（约 30 秒）"
        }
    }

    private func unlock() async {
        #if DEBUG
        if store.demoMode {
            selectedPCI = nil
            selectedBand = "auto"
            toast = "演示模式：已模拟解除锁定"
            return
        }
        #endif
        working = true
        defer { working = false }
        let first = await store.bridge.action("/api/net/net-mode", body: "<request></request>")
        let second = await store.bridge.action("/api/device/netsel-rule", body: "<request></request>")
        if let error = pairFailure(first: first, second: second, fallback: "解除锁定失败") {
            toast = error
        } else {
            selectedPCI = nil
            selectedBand = "auto"
            toast = "已解除锁定，恢复自动选网"
        }
    }
}

private struct NeighborCellRow: View {
    let cell: NeighborCell
    let isCurrent: Bool
    let selected: Bool
    let showExtra: Bool
    let bandShort: String
    let action: () -> Void

    @State private var hovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                HStack(spacing: 5) {
                    if selected {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.app(size: 10))
                            .foregroundStyle(Color.accent)
                    }
                    Text(cell.pci)
                        .font(.app(size: 12.5, weight: .semibold, design: .monospaced))
                        .foregroundStyle(Color.textPrimary)
                        .lineLimit(1)
                    if isCurrent {
                        Text("当前")
                            .font(.app(size: 9.5, weight: .medium))
                            .foregroundStyle(Color.statusGood)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1.5)
                            .background(RoundedRectangle(cornerRadius: 4, style: .continuous).fill(Color.statusGoodSoft))
                    }
                }
                .frame(width: 88, alignment: .leading)

                Text(bandShort)
                    .font(.app(size: 12, weight: .medium, design: .monospaced))
                    .foregroundStyle(Color.textPrimary)
                    .frame(width: 56, alignment: .leading)

                Text(cell.arfcn.isEmpty ? "-" : cell.arfcn)
                    .font(.app(size: 12, design: .monospaced))
                    .foregroundStyle(Color.textSecondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                    .frame(minWidth: 72, maxWidth: .infinity, alignment: .leading)

                Text(cell.rsrp)
                    .font(.app(size: 12, design: .monospaced))
                    .foregroundStyle(Color.textPrimary)
                    .frame(width: 82, alignment: .trailing)

                if showExtra {
                    Text(cell.rsrq)
                        .font(.app(size: 12, design: .monospaced))
                        .foregroundStyle(Color.textPrimary)
                        .frame(width: 68, alignment: .trailing)
                    Text(cell.rssi)
                        .font(.app(size: 12, design: .monospaced))
                        .foregroundStyle(Color.textPrimary)
                        .frame(width: 76, alignment: .trailing)
                }

                Text(cell.sinr)
                    .font(.app(size: 12.5, weight: .semibold, design: .monospaced))
                    .foregroundStyle(Color.cellTint(cell))
                    .frame(width: 68, alignment: .trailing)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 9)
            .background(selected ? Color.accentSoft : (hovered ? Color.hover : Color.clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { inside in withAnimation(Motion.hover) { hovered = inside } }
    }
}
