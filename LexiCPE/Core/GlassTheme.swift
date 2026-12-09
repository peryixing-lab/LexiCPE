//
//  GlassTheme.swift
//  LexiCPE
//
//  Motion vocabulary, type scale, signal indicators and the live throughput chart.
//  Colours come from DesignTokens.
//

import SwiftUI
import Combine

// MARK: - Motion

enum Motion {
    static let hover = Animation.easeOut(duration: 0.14)
    static let press = Animation.easeOut(duration: 0.12)
    static let quick = Animation.easeOut(duration: 0.16)
    static let pill = Animation.spring(response: 0.28, dampingFraction: 0.85)
    static let page = Animation.easeOut(duration: 0.20)
    static let entrance = Animation.easeOut(duration: 0.28)
    static let value = Animation.easeOut(duration: 0.35)
}

extension Animation {
    static func app(_ base: Animation, reduce: Bool) -> Animation? {
        reduce ? nil : base
    }
}

enum EntranceGate {
    private static var played: Set<String> = []
    static func claim(_ key: String) -> Bool { played.insert(key).inserted }
}

private struct NumericTransition: ViewModifier {
    func body(content: Content) -> some View {
        if #available(macOS 14.0, *) {
            content.contentTransition(.numericText())
        } else {
            content.contentTransition(.opacity)
        }
    }
}

extension View {
    func numericTransition() -> some View { modifier(NumericTransition()) }
}

// MARK: - Type scale

enum AppMetrics {
    static var typeScale: CGFloat = 1
}

extension Font {
    static func app(size: CGFloat,
                    weight: Font.Weight = .regular,
                    design: Font.Design = .default) -> Font {
        .system(size: size * AppMetrics.typeScale, weight: weight, design: design)
    }
}

extension DynamicTypeSize {
    var appScale: CGFloat {
        switch self {
        case .xSmall: return 0.85
        case .small: return 0.92
        case .medium: return 0.96
        case .large: return 1
        case .xLarge: return 1.08
        case .xxLarge: return 1.16
        case .xxxLarge: return 1.24
        default: return 1.24
        }
    }
}

struct TypeScaleProbe: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    var body: some View {
        Color.clear
            .frame(width: 0, height: 0)
            .task(id: dynamicTypeSize) { AppMetrics.typeScale = dynamicTypeSize.appScale }
    }
}

// MARK: - Controls & indicators

struct SpinningSymbol: View {
    let systemImage: String
    var isSpinning: Bool
    var font: Font = .app(size: 12.5, weight: .semibold)
    var tint: Color = Color.textSecondary
    var speed: Double = 400

    @State private var angle: Double = 0

    var body: some View {
        Image(systemName: systemImage)
            .font(font)
            .foregroundStyle(tint)
            .rotationEffect(.degrees(angle))
            .onAppear { update(isSpinning) }
            .onChange(of: isSpinning) { update($0) }
    }

    private func update(_ spinning: Bool) {
        if spinning {
            angle = 0
            withAnimation(.linear(duration: max(0.4, 360 / max(speed, 1))).repeatForever(autoreverses: false)) {
                angle = 360
            }
        } else {
            withAnimation(.easeOut(duration: 0.15)) { angle = 0 }
        }
    }
}

struct PulsingDot: View {
    var color: Color = .statusGood
    var size: CGFloat = 7
    var active: Bool = true
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var pulse = false

    var body: some View {
        Circle()
            .fill(color)
            .frame(width: size, height: size)
            .opacity(active && pulse ? 0.55 : 1)
            .scaleEffect(active && pulse ? 0.92 : 1)
            .onAppear { update() }
            .onChange(of: active) { _ in update() }
    }

    private func update() {
        guard active, !reduceMotion else { pulse = false; return }
        withAnimation(.easeInOut(duration: 1.2).repeatForever(autoreverses: true)) { pulse = true }
    }
}

struct SignalBars: View {
    var bars: Int
    var height: CGFloat = 14
    var tint: Color = .statusGood

    var body: some View {
        HStack(alignment: .bottom, spacing: 2) {
            ForEach(0..<5, id: \.self) { index in
                let active = index < bars
                Capsule()
                    .fill(active ? tint : Color.textSecondary.opacity(0.25))
                    .frame(width: 2.5, height: height * (0.28 + 0.18 * CGFloat(index)))
            }
        }
        .frame(height: height, alignment: .bottom)
    }
}

extension Color {
    static func cellTint(_ cell: NeighborCell) -> Color {
        let sinr = cell.sinrValue
        if sinr >= 15 { return .statusGood }
        if sinr >= 10 { return .accent }
        if sinr >= 5 { return .statusWarn }
        if sinr <= -3 || cell.rsrpValue <= -110 { return .statusDanger }
        return .textPrimary
    }

    static func signalColor(sinr: Double) -> Color {
        if sinr >= 15 { return .statusGood }
        if sinr >= 5 { return .statusWarn }
        if sinr == 0 { return .textTertiary }
        return .statusDanger
    }
}

// MARK: - Brand mark

struct BrandMark: View {
    var tint: Color = .white
    var accent: Color = .white.opacity(0.92)

    var body: some View {
        Image(systemName: "wifi.router.fill")
            .resizable()
            .scaledToFit()
            .foregroundStyle(tint)
    }
}

// MARK: - Skeleton

struct SkeletonBlock: View {
    var height: CGFloat = 12
    var width: CGFloat? = nil
    var body: some View {
        RoundedRectangle(cornerRadius: 5, style: .continuous)
            .fill(Color.textTertiary.opacity(0.16))
            .frame(width: width, height: height)
    }
}

struct SkeletonList: View {
    var rows: Int = 5
    var body: some View {
        VStack(spacing: 10) {
            ForEach(0..<max(rows, 1), id: \.self) { index in
                HStack(spacing: 10) {
                    Circle().fill(Color.textTertiary.opacity(0.14)).frame(width: 24, height: 24)
                    VStack(alignment: .leading, spacing: 6) {
                        SkeletonBlock(height: 10, width: index % 2 == 0 ? 140 : 90)
                        SkeletonBlock(height: 8, width: index % 2 == 0 ? 220 : 160)
                    }
                    Spacer()
                }
                .padding(.vertical, 4)
            }
        }
    }
}

// MARK: - Banners

struct BannerStack: View {
    @ObservedObject private var notifier = Notifier.shared

    var body: some View {
        VStack(spacing: 8) {
            ForEach(notifier.banners) { banner in
                HStack(spacing: 10) {
                    Image(systemName: "bell.badge.fill")
                        .font(.app(size: 13))
                        .foregroundStyle(Color.accent)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(banner.title)
                            .font(.app(size: 12, weight: .semibold))
                            .foregroundStyle(Color.textPrimary)
                        if !banner.body.isEmpty {
                            Text(banner.body)
                                .font(.app(size: 11))
                                .foregroundStyle(Color.textSecondary)
                                .lineLimit(2)
                        }
                    }
                    Spacer(minLength: 8)
                    Button { notifier.dismissBanner(banner.id) } label: {
                        Image(systemName: "xmark")
                            .font(.app(size: 9, weight: .bold))
                            .foregroundStyle(Color.textTertiary)
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 9)
                .frame(width: 360, alignment: .leading)
                .background {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(Color.surface)
                        .shadow(color: .black.opacity(0.12), radius: 10, y: 4)
                }
                .overlay {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .strokeBorder(Color.borderSubtle, lineWidth: 1)
                }
            }
        }
        .padding(.top, 10)
        .animation(.easeOut(duration: 0.18), value: notifier.banners)
    }
}

// MARK: - Live throughput chart

struct ThroughputChart: View {
    let download: [Int]
    let upload: [Int]
    var capacity: Int = 60
    var paused: Bool = false

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var hoverX: CGFloat?
    @State private var ceiling: Double = 64 * 1024
    @State private var calmSamples = 0

    private var peak: Double {
        max(Double(download.max() ?? 0), Double(upload.max() ?? 0), 512 * 1024)
    }

    private var labels: [String] {
        (0...3).map { i in
            let value = ceiling * Double(3 - i) / 3
            return Self.axisLabel(value)
        }
    }

    var body: some View {
        GeometryReader { outer in
            let chartH = max(140, outer.size.height)
            HStack(alignment: .top, spacing: 8) {
                VStack(alignment: .trailing, spacing: 0) {
                    ForEach(labels.indices, id: \.self) { index in
                        Text(labels[index])
                            .font(.app(size: 9.5, design: .monospaced))
                            .foregroundStyle(Color.textTertiary)
                        if index < labels.count - 1 { Spacer(minLength: 0) }
                    }
                }
                .frame(width: 38, height: chartH, alignment: .top)

                GeometryReader { geo in
                    let w = geo.size.width
                    let h = geo.size.height
                    let recentDL = Array(download.suffix(capacity))
                    let recentUL = Array(upload.suffix(capacity))
                    let dl = points(values: recentDL, w: w, h: h)
                    let ul = points(values: recentUL, w: w, h: h)
                    ZStack(alignment: .topLeading) {
                        ForEach(0..<4, id: \.self) { i in
                            Path { path in
                                let y = h * CGFloat(i) / 3
                                path.move(to: CGPoint(x: 0, y: y))
                                path.addLine(to: CGPoint(x: w, y: y))
                            }
                            .stroke(Color.gridLine, style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
                        }

                        ZStack(alignment: .topLeading) {
                            Sparkline(points: dl, closed: true)
                                .fill(LinearGradient(colors: [Color.chartDown.opacity(0.22), Color.chartDown.opacity(0.0)],
                                                     startPoint: .top, endPoint: .bottom))
                            Sparkline(points: ul, closed: true)
                                .fill(LinearGradient(colors: [Color.chartUp.opacity(0.18), Color.chartUp.opacity(0.0)],
                                                     startPoint: .top, endPoint: .bottom))
                            Sparkline(points: dl)
                                .stroke(Color.chartDown, style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
                            Sparkline(points: ul)
                                .stroke(Color.chartUp, style: StrokeStyle(lineWidth: 1.75, lineCap: .round, lineJoin: .round))
                        }
                        .frame(width: w, height: h)
                        .animation(paused || reduceMotion ? nil : .easeOut(duration: 0.30), value: download)

                        if let hx = hoverX,
                           let idx = nearestIndex(x: hx, count: recentDL.count, w: w),
                           idx < dl.count {
                            let p = dl[idx]
                            Path { path in
                                path.move(to: CGPoint(x: p.x, y: 0))
                                path.addLine(to: CGPoint(x: p.x, y: h))
                            }
                            .stroke(Color.textTertiary, style: StrokeStyle(lineWidth: 1, dash: [3, 3]))

                            Circle()
                                .fill(Color.chartDown)
                                .frame(width: 7, height: 7)
                                .overlay(Circle().stroke(Color.surface, lineWidth: 1.5))
                                .position(p)
                            if idx < ul.count {
                                Circle()
                                    .fill(Color.chartUp)
                                    .frame(width: 7, height: 7)
                                    .overlay(Circle().stroke(Color.surface, lineWidth: 1.5))
                                    .position(ul[idx])
                            }

                            VStack(alignment: .leading, spacing: 2) {
                                Text(idx == recentDL.count - 1 ? "刚刚" : "\(recentDL.count - 1 - idx) 秒前")
                                    .foregroundStyle(Color.textTertiary)
                                HStack(spacing: 10) {
                                    Text("↓ 下载").foregroundStyle(Color.chartDown)
                                    Spacer(minLength: 6)
                                    Text(Fmt.rate(recentDL[idx])).foregroundStyle(Color.textPrimary)
                                }
                                if idx < recentUL.count {
                                    HStack(spacing: 10) {
                                        Text("↑ 上传").foregroundStyle(Color.chartUp)
                                        Spacer(minLength: 6)
                                        Text(Fmt.rate(recentUL[idx])).foregroundStyle(Color.textPrimary)
                                    }
                                }
                            }
                            .font(.app(size: 10.5, weight: .medium, design: .monospaced))
                            .monospacedDigit()
                            .fixedSize()
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background {
                                ZStack {
                                    VisualEffectView(material: .popover, blending: .withinWindow)
                                    Color.modalBg
                                }
                                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                                .shadow(color: .black.opacity(0.12), radius: 8, y: 2)
                            }
                            .overlay {
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .strokeBorder(Color.borderStrong, lineWidth: 1)
                            }
                            .offset(x: p.x > w - 145 ? max(0, p.x - 138) : min(p.x + 10, max(w - 138, 0)), y: 6)
                        }
                    }
                    .contentShape(Rectangle())
                    .onContinuousHover { phase in
                        switch phase {
                        case .active(let location): hoverX = location.x
                        case .ended: hoverX = nil
                        }
                    }
                }
            }
        }
        .frame(minHeight: 200)
        .task(id: download) { retuneCeiling() }
    }

    static func axisLabel(_ value: Double) -> String {
        if value >= 1_048_576 { return String(format: "%.1fM", value / 1_048_576) }
        if value >= 1024 { return String(format: "%.0fK", value / 1024) }
        return "0"
    }

    /// Samples always span the full width, so a short history does not leave the left
    /// half of the chart empty.
    private func step(_ w: CGFloat, count: Int) -> CGFloat {
        w / CGFloat(max(count - 1, 1))
    }

    private func nearestIndex(x: CGFloat, count: Int, w: CGFloat) -> Int? {
        guard count > 1 else { return count == 1 ? 0 : nil }
        let s = step(w, count: count)
        return min(max(Int((x / s).rounded()), 0), count - 1)
    }

    private func points(values: [Int], w: CGFloat, h: CGFloat) -> [CGPoint] {
        let recent = Array(values.suffix(capacity))
        guard !recent.isEmpty else { return [] }
        let s = step(w, count: recent.count)
        let top = max(ceiling, 1)
        return recent.enumerated().map { offset, value in
            let ratio = min(1.0, Double(max(0, value)) / top)
            return CGPoint(x: CGFloat(offset) * s,
                           y: h - max(2, CGFloat(ratio) * (h - 8)))
        }
    }

    private func retuneCeiling() {
        // Use a high percentile rather than the absolute peak: one burst should not
        // flatten the other 59 samples against the baseline.
        var samples = download.map(Double.init)
        samples.append(contentsOf: upload.map(Double.init))
        samples.sort()
        let index = min(samples.count - 1, Int(Double(samples.count) * 0.9))
        let observed = samples.isEmpty ? 0 : samples[max(index, 0)]
        let target = Self.niceCeiling(max(observed * 1.2, 8 * 1024))
        if target > ceiling {
            ceiling = target
            calmSamples = 0
        } else if target < ceiling * 0.75 {
            calmSamples += 1
            if calmSamples >= 3 {
                ceiling = target
                calmSamples = 0
            }
        } else {
            calmSamples = 0
        }
    }

    /// Picks a ceiling that divides into three readable steps, snapped to KiB or MiB.
    private static func niceCeiling(_ value: Double) -> Double {
        guard value > 1 else { return 64 * 1024 }
        let unit: Double = value >= 1_048_576 ? 1_048_576 : 1024
        let rawStep = value / 3 / unit
        let base = pow(10, floor(log10(max(rawStep, 1))))
        let n = rawStep / base
        let nice: Double
        if n <= 1 { nice = 1 }
        else if n <= 1.5 { nice = 1.5 }
        else if n <= 2 { nice = 2 }
        else if n <= 2.5 { nice = 2.5 }
        else if n <= 3 { nice = 3 }
        else if n <= 4 { nice = 4 }
        else if n <= 5 { nice = 5 }
        else if n <= 6 { nice = 6 }
        else if n <= 8 { nice = 8 }
        else { nice = 10 }
        return nice * base * unit * 3
    }
}

private struct Sparkline: Shape {
    var points: [CGPoint]
    var closed: Bool = false

    func path(in rect: CGRect) -> Path {
        var path = Path()
        guard let first = points.first, let last = points.last else { return path }
        path.move(to: first)
        if points.count < 3 {
            for point in points.dropFirst() { path.addLine(to: point) }
        } else {
            for index in 0..<(points.count - 1) {
                let p0 = points[max(index - 1, 0)]
                let p1 = points[index]
                let p2 = points[index + 1]
                let p3 = points[min(index + 2, points.count - 1)]
                let lowY = min(p1.y, p2.y)
                let highY = max(p1.y, p2.y)
                let c1y = min(max(p1.y + (p2.y - p0.y) / 6, lowY), highY)
                let c2y = min(max(p2.y - (p3.y - p1.y) / 6, lowY), highY)
                let c1 = CGPoint(x: p1.x + (p2.x - p0.x) / 6, y: c1y)
                let c2 = CGPoint(x: p2.x - (p3.x - p1.x) / 6, y: c2y)
                path.addCurve(to: p2, control1: c1, control2: c2)
            }
        }
        if closed {
            path.addLine(to: CGPoint(x: last.x, y: rect.maxY))
            path.addLine(to: CGPoint(x: first.x, y: rect.maxY))
            path.closeSubpath()
        }
        return path
    }
}
