//
//  CPEModels.swift
//  LexiCPE
//
//  Data models + the store that polls the gateway.
//

import Foundation
import SwiftUI
import AppKit
import UserNotifications

// MARK: - Polling policy

enum PollingPolicy {
    /// Foreground cadence is the user's choice; background/occluded windows fall back to
    /// 5 s so a hidden window does not keep two requests per second running.
    static func interval(foreground: TimeInterval, active: Bool) -> TimeInterval {
        let base = max(0.5, foreground)
        return active ? base : max(5, base)
    }
}

/// Computes throughput from firmware-reported rates with a delta fallback that
/// never emits a bogus spike on the first sample (when cumulative counters are
/// already non-zero but no baseline exists yet).
struct RateSampler {
    private(set) var prevDl: Int = 0
    private(set) var prevUl: Int = 0
    private(set) var prevTime: Date?

    mutating func reset() {
        prevDl = 0
        prevUl = 0
        prevTime = nil
    }

    mutating func sample(downloadTotal dl: Int,
                         uploadTotal ul: Int,
                         firmwareDownloadRate fwDl: Int,
                         firmwareUploadRate fwUl: Int,
                         at now: Date = Date()) -> (dlRate: Int, ulRate: Int) {
        let rateDl: Int
        let rateUl: Int
        if let lastTime = prevTime {
            let dt = max(0.2, now.timeIntervalSince(lastTime))
            let dDl = Double(max(0, dl - prevDl)) / dt
            let dUl = Double(max(0, ul - prevUl)) / dt
            rateDl = fwDl > 0 ? fwDl : Int(dDl)
            rateUl = fwUl > 0 ? fwUl : Int(dUl)
        } else {
            rateDl = max(0, fwDl)
            rateUl = max(0, fwUl)
        }
        prevDl = dl
        prevUl = ul
        prevTime = now
        return (rateDl, rateUl)
    }
}

// MARK: - Radio quality

/// Thresholds from the design guide, shared by the dashboard and the tests.
enum RadioQuality {
    enum Tone: Equatable { case good, warn, bad, none }

    struct Level: Equatable {
        var tone: Tone
        var percent: Double
        var label: String
    }

    static func evaluate(_ metric: String, value: Double?) -> Level {
        guard let value else { return Level(tone: .none, percent: 0, label: "无数据") }
        let bounds: (min: Double, max: Double, good: Double, warn: Double)
        switch metric.uppercased() {
        case "RSRP": bounds = (-120, -70, -85, -100)
        case "SINR": bounds = (-5, 30, 15, 5)
        case "RSRQ": bounds = (-20, -3, -10, -15)
        default:     bounds = (-110, -55, -75, -90)
        }
        let raw = (value - bounds.min) / (bounds.max - bounds.min) * 100
        let percent = max(4, min(100, raw))
        if value >= bounds.good { return Level(tone: .good, percent: percent, label: "优秀") }
        if value >= bounds.warn { return Level(tone: .warn, percent: percent, label: "良好") }
        return Level(tone: .bad, percent: percent, label: "较弱")
    }

    static func color(_ tone: Tone) -> Color {
        switch tone {
        case .good: return .statusGood
        case .warn: return .statusWarn
        case .bad:  return .statusDanger
        case .none: return .textTertiary
        }
    }
}

// MARK: - Models

struct SignalCell: Identifiable, Equatable {
    var id = UUID()
    var arfcn: String = ""
    var band: String = ""
    var bandwidth: String = ""
    var pci: String = ""
    var rsrp: String = ""
    var rsrq: String = ""
    var rssi: String = ""
    var sinr: String = ""
    var isServing = false

    /// Numeric SINR for colouring.
    var sinrValue: Double { Double(sinr.replacingOccurrences(of: "dB", with: "")) ?? -99 }
    var rsrpValue: Double { Double(rsrp.replacingOccurrences(of: "dBm", with: "")) ?? -999 }

    /// `id` is a fresh UUID on every poll, so equality deliberately ignores it:
    /// an unchanged serving cell has to compare equal or each tick would republish.
    static func == (a: SignalCell, b: SignalCell) -> Bool {
        a.arfcn == b.arfcn && a.band == b.band && a.bandwidth == b.bandwidth
            && a.pci == b.pci && a.rsrp == b.rsrp && a.rsrq == b.rsrq
            && a.rssi == b.rssi && a.sinr == b.sinr && a.isServing == b.isServing
    }
}

struct NeighborCell: Identifiable, Equatable {
    var id = UUID()
    var arfcn: String, band: String, pci: String
    var rsrp: String, rsrq: String, rssi: String, sinr: String
    var sinrValue: Double { Double(sinr.replacingOccurrences(of: "dB", with: "")) ?? -99 }
    var rsrpValue: Double { Double(rsrp.replacingOccurrences(of: "dBm", with: "")) ?? -999 }
}

struct CPEHost: Identifiable, Equatable {
    var id = UUID()
    var name: String
    var ip: String
    var mac: String
    var iface: String
    var active: Bool
    var associatedSec: Int
}

struct CPESms: Identifiable, Equatable {
    var id = UUID()
    var index: String
    var phone: String
    var content: String
    var date: String
    var unread: Bool
    var box: String      // inbox / outbox
}

// MARK: - SMS content

enum SMSContent {
    /// `Content` is base64 on this firmware, but some responses carry plain text. The decoded
    /// value is only accepted when it reads as text, so anything else falls back to the raw
    /// string. The test is "no control characters and no replacement character" rather than a
    /// character whitelist: full-width CJK punctuation and emoji are ordinary message content.
    static func decodeBase64(_ s: String) -> String {
        guard let d = Data(base64Encoded: s, options: [.ignoreUnknownCharacters]),
              let t = String(data: d, encoding: .utf8),
              !t.isEmpty else { return s }
        let readsAsText = t.unicodeScalars.allSatisfy { scalar in
            scalar == "\n" || scalar == "\r" || scalar == "\t"
                || (scalar.properties.generalCategory != .control && scalar != "\u{FFFD}")
        }
        return readsAsText ? t : s
    }
}

struct CPETraffic: Equatable {
    var currentDownload: Int = 0
    var currentUpload: Int = 0
    var dlRate: Int = 0
    var ulRate: Int = 0
    var monthDown: Int = 0
    var monthUp: Int = 0
    var todayUsed: Int = 0
    var connectTime: Int = 0
    var totalDown: Int = 0
    var totalUp: Int = 0
}

struct CPEDeviceInfo: Equatable {
    var model = "-"
    var software = "-"
    var webUI = "-"
    var imei = "-"
    var imsi = "-"
    var msisdn = "-"
    var serial = "-"
    var hardware = "-"
    var mac = "-"
    var wanIP = "-"
    var wanIPv6 = "-"
    var cellID = "-"
    var plmn = "-"
    var band = "-"
    var mcsUL = "-"
    var mcsDL = "-"
    var rank = "-"
    var cqi = "-"
    var uptime = 0
    var operatorName = "-"
    var networkType = "-"
}

struct CPESignalState: Equatable {
    var serving: SignalCell?
    var neighbors: [NeighborCell] = []
    var nrrsrp: String = "-"
    var nrrsrq: String = "-"
    var nrsinr: String = "-"
    var nrrssi: String = "-"
    var band: String = "-"
    var pci: String = "-"
    var mode: String = "-"
    var bars: Int = 0
}

// MARK: - System notifications

/// Thin wrapper over `UNUserNotificationCenter`.
///
/// The app is ad-hoc signed and may run without notification permission, so every call is
/// defensive: a denied or unavailable centre must never break the polling that triggers it.
@MainActor
final class Notifier: ObservableObject {
    static let shared = Notifier()

    @Published private(set) var authorized = false
    @Published private(set) var denied = false
    /// Raw authorization status, shown in Settings so a silent failure is visible.
    @Published private(set) var statusText = "尚未查询"
    /// Outcome of the most recent authorization request, including the error if it threw.
    @Published private(set) var lastRequestResult: String?
    /// How the most recent `post` was delivered.
    @Published private(set) var lastDelivery: String?

    /// A reminder shown inside the window.
    struct Banner: Identifiable, Equatable {
        let id = UUID()
        let title: String
        let body: String
    }

    /// In-app reminders, used when the system notification centre is unavailable.
    @Published private(set) var banners: [Banner] = []

    private var available: Bool { Bundle.main.bundleIdentifier != nil }

    private init() {
        Task { await refreshStatus() }
    }

    private static func describe(_ status: UNAuthorizationStatus) -> String {
        switch status {
        case .notDetermined: return "尚未决定"
        case .denied: return "已拒绝"
        case .authorized: return "已授权"
        case .provisional: return "临时授权"
        case .ephemeral: return "临时"
        @unknown default: return "未知（\(status.rawValue)）"
        }
    }

    func refreshStatus() async {
        guard available else {
            statusText = "应用没有 bundle identifier"
            return
        }
        let settings = await UNUserNotificationCenter.current().notificationSettings()
        authorized = settings.authorizationStatus == .authorized
        denied = settings.authorizationStatus == .denied
        statusText = Self.describe(settings.authorizationStatus)
    }

    /// Asks for permission; safe to call more than once.
    @discardableResult
    func requestAuthorization() async -> Bool {
        guard available else {
            lastRequestResult = "应用没有 bundle identifier，无法使用系统通知"
            return false
        }
        do {
            let granted = try await UNUserNotificationCenter.current()
                .requestAuthorization(options: [.alert, .sound])
            lastRequestResult = granted
                ? "系统已授权"
                : "系统返回未授权，但没有弹出授权窗口"
            await refreshStatus()
            return granted
        } catch {
            lastRequestResult = "请求失败：\(error.localizedDescription)"
            await refreshStatus()
            return false
        }
    }

    func post(title: String, body: String, identifier: String) {
        guard available, authorized else {
            // No permission, or the notification centre never registered this ad-hoc signed
            // app: fall back to an in-window banner so the reminder is not simply lost.
            lastDelivery = "系统通知不可用（\(statusText)），已改用应用内提示"
            pushBanner(title: title, body: body)
            return
        }
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        let request = UNNotificationRequest(identifier: identifier, content: content, trigger: nil)
        Task { try? await UNUserNotificationCenter.current().add(request) }
        lastDelivery = "已发送系统通知"
    }

    func pushBanner(title: String, body: String) {
        let banner = Banner(title: title, body: body)
        banners.append(banner)
        Task {
            try? await Task.sleep(nanoseconds: 6_000_000_000)
            banners.removeAll { $0.id == banner.id }
        }
    }

    func dismissBanner(_ id: UUID) {
        banners.removeAll { $0.id == id }
    }
}

// MARK: - Live telemetry

/// The 1 Hz half of the app: throughput, signal and the rolling rate history.
///
/// Split out of `CPEStore` so a poll tick only invalidates the views that show live
/// numbers. Everything slow (device info, hosts, SMS, timestamps) stays on the store
/// and is only republished by a full refresh.
@MainActor
final class LiveTelemetry: ObservableObject {

    @Published private(set) var traffic = CPETraffic()
    @Published private(set) var signal = CPESignalState()
    @Published private(set) var connected = false
    @Published private(set) var dlHistory: [Int] = []
    @Published private(set) var ulHistory: [Int] = []

    let capacity = 60

    func reset() {
        traffic = CPETraffic()
        signal = CPESignalState()
        connected = false
        dlHistory = []
        ulHistory = []
    }

    /// Publishes only when the value really changed, so an idle tick costs no redraw.
    func updateTraffic(_ mutate: (inout CPETraffic) -> Void) {
        var next = traffic
        mutate(&next)
        guard next != traffic else { return }
        traffic = next
    }

    func updateSignal(_ mutate: (inout CPESignalState) -> Void) {
        var next = signal
        mutate(&next)
        guard next != signal else { return }
        signal = next
    }

    func setConnected(_ value: Bool) {
        guard connected != value else { return }
        connected = value
    }

    func appendSample(download: Int, upload: Int) {
        var dl = dlHistory
        var ul = ulHistory
        dl.append(download)
        ul.append(upload)
        if dl.count > capacity { dl.removeFirst(dl.count - capacity) }
        if ul.count > capacity { ul.removeFirst(ul.count - capacity) }
        dlHistory = dl
        ulHistory = ul
    }
}

/// Snapshot of the most recent SMS poll.
struct SMSPollDiagnostic: Equatable {
    var lastPoll: Date?
    var localInbox = 0
    var localUnread = 0
    var simInbox = 0
    var simUnread = 0
    var fetched = 0
    var notified = 0
    var note = "尚未轮询"
}

// MARK: - Store

@MainActor
final class CPEStore: ObservableObject {

    @Published var device = CPEDeviceInfo()
    @Published var hosts: [CPEHost] = []
    @Published var sms: [CPESms] = []
    @Published var smsUnread = 0
    @Published var isLoggedIn = false
    @Published var lastUpdate = Date()
    @Published var busy = false

    /// 1 Hz telemetry, observed separately by the views that display it.
    let live = LiveTelemetry()

    /// True while the Debug-only demo data is driving the UI.
    private(set) var demoMode = false

    // Live rate smoothing
    private var rateSampler = RateSampler()
    private var task: Task<Void, Never>?


    /// Foreground polling cadence; the effective cadence drops when the window is
    /// hidden or the app is in the background so an idle window stops burning power.

    private var foregroundInterval: TimeInterval = 1.0

    private var isAppActive = true

    private var activityObservers: [NSObjectProtocol] = []

    // Slow poll: new SMS and monthly usage, which the 1 Hz loop does not fetch.
    private var slowTask: Task<Void, Never>?
    private var slowTick = 0
    private var lastCounts: (inbox: Int, unread: Int, simInbox: Int, simUnread: Int)?
    private var notifiedSMSIndexes: Set<String> = []

    /// What the last SMS poll saw, so a missed reminder can be explained instead of guessed at.
    @Published private(set) var smsPoll = SMSPollDiagnostic()

    let bridge = CPEBridge.shared

    var effectiveInterval: TimeInterval {
        PollingPolicy.interval(foreground: foregroundInterval, active: isAppActive)
    }

    func start(interval: TimeInterval = 1.0) {
        foregroundInterval = max(0.5, interval)
        installActivityObservers()
        guard task == nil else { return }

        task = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { break }
                if self.isLoggedIn { await self.refreshLive() }
                let delay = self.effectiveInterval
                try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
            }
        }

        slowTask = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { break }
                await self.pollSlow()
                try? await Task.sleep(nanoseconds: 30_000_000_000)
            }
        }
    }

    func stop() {
        task?.cancel(); task = nil
        slowTask?.cancel(); slowTask = nil
        for observer in activityObservers {
            NotificationCenter.default.removeObserver(observer)
        }
        activityObservers.removeAll()
        isAppActive = true
    }

    /// Refresh immediately when the window comes back, then resume the foreground cadence.
    private func installActivityObservers() {
        guard activityObservers.isEmpty else { return }
        let center = NotificationCenter.default
        activityObservers.append(center.addObserver(forName: NSApplication.didBecomeActiveNotification,
                                                   object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                self.isAppActive = NSApp.occlusionState.contains(.visible)
                if self.isLoggedIn { await self.refreshLive() }
            }
        })
        activityObservers.append(center.addObserver(forName: NSApplication.didResignActiveNotification,
                                                   object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.isAppActive = false }
        })
        activityObservers.append(center.addObserver(forName: NSApplication.didChangeOcclusionStateNotification,
                                                   object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                self.isAppActive = NSApp.isActive && NSApp.occlusionState.contains(.visible)
            }
        })
    }

    // MARK: Slow poll (30 s): new SMS + monthly usage

    private func pollSlow() async {
        guard isLoggedIn, !demoMode else { return }
        await bridge.boot()
        await checkNewSMS()
        slowTick += 1
        if slowTick % 10 == 0 { await refreshMonthUsage() }
    }

    private func checkNewSMS() async {
        var diag = SMSPollDiagnostic(lastPoll: Date())

        guard let c = try? await bridge.call("/api/sms/sms-count") else {
            diag.note = "读取短信计数失败（网关无响应）"
            smsPoll = diag
            return
        }

        let counts = (inbox: c.int("LocalInbox") ?? 0,
                      unread: c.int("LocalUnread") ?? 0,
                      simInbox: c.int("SimInbox") ?? 0,
                      simUnread: c.int("SimUnread") ?? 0)
        diag.localInbox = counts.inbox
        diag.localUnread = counts.unread
        diag.simInbox = counts.simInbox
        diag.simUnread = counts.simUnread
        defer {
            lastCounts = counts
            smsPoll = diag
        }

        // The first poll only establishes a baseline, so an existing backlog does not fire a
        // burst of notifications on launch.
        guard let previous = lastCounts else {
            diag.note = "首次轮询，已建立基线"
            return
        }

        let localGrew = counts.inbox > previous.inbox || counts.unread > previous.unread
        let simGrew = counts.simInbox > previous.simInbox || counts.simUnread > previous.simUnread
        guard localGrew || simGrew else {
            diag.note = "没有新短信"
            return
        }
        guard pref("cpe.notifySMS", default: true) else {
            diag.note = "检测到新短信，但通知开关已关闭"
            return
        }

        // UnreadPreferred keeps this independent of the gateway's sort direction.
        let body = "<request><PageIndex>1</PageIndex><ReadCount>20</ReadCount><BoxType>1</BoxType>"
            + "<SortType>0</SortType><Ascending>0</Ascending><UnreadPreferred>1</UnreadPreferred></request>"
        guard let r = await bridge.action("/api/sms/sms-list", body: body) else {
            diag.note = "检测到新短信，但读取列表失败"
            return
        }

        for m in CPEXML(raw: r.raw, isError: false).children("Message") {
            diag.fetched += 1
            guard m.str("Smstat") == "0",
                  let index = m.str("Index"), !index.isEmpty,
                  !notifiedSMSIndexes.contains(index) else { continue }
            notifiedSMSIndexes.insert(index)
            diag.notified += 1
            let phone = m.str("Phone") ?? ""
            let text = SMSContent.decodeBase64(m.str("Content") ?? "")
            Notifier.shared.post(
                title: phone.isEmpty ? "收到新短信" : "新短信 · \(phone)",
                body: text.isEmpty ? "（无正文）" : String(text.prefix(90)),
                identifier: "sms-\(index)")
        }

        if diag.notified > 0 {
            diag.note = "已通知 \(diag.notified) 条"
        } else if simGrew && !localGrew {
            diag.note = "新短信在 SIM 卡上，本地列表里没有"
        } else {
            diag.note = "检测到新短信，但列表里没有未读的新条目"
        }
    }

    private func refreshMonthUsage() async {
        guard let m = try? await bridge.call("/api/monitoring/month_statistics") else { return }
        live.updateTraffic { tr in
            tr.monthDown = m.int("CurrentMonthDownload") ?? tr.monthDown
            tr.monthUp = m.int("CurrentMonthUpload") ?? tr.monthUp
            tr.todayUsed = m.int("CurrentDayUsed") ?? tr.todayUsed
        }
        evaluateQuota()
    }

    /// Warns once per threshold per calendar month, so a long session does not repeat itself.
    private func evaluateQuota() {
        let quotaGB = Double(UserDefaults.standard.string(forKey: "cpe.monthlyQuota") ?? "") ?? 0
        guard quotaGB > 0, pref("cpe.notifyQuota", default: true) else { return }
        let used = live.traffic.monthDown + live.traffic.monthUp
        guard used > 0 else { return }
        let percent = Double(used) / (quotaGB * 1_073_741_824) * 100

        let month = Self.monthKey()
        var notified = Set((UserDefaults.standard.string(forKey: "cpe.quotaNotified") ?? "")
            .split(separator: ",").map(String.init))
        notified = notified.filter { $0.hasPrefix(month + ":") }

        var changed = false
        for threshold in [80, 90, 100] where percent >= Double(threshold) {
            let key = "\(month):\(threshold)"
            guard !notified.contains(key) else { continue }
            notified.insert(key)
            changed = true
            let quota = quotaGB.formatted(.number.precision(.fractionLength(0...1)))
            Notifier.shared.post(
                title: threshold >= 100 ? "本月流量已用完" : "本月流量已用 \(threshold)%",
                body: "已用 \(Fmt.bytes(used))，套餐 \(quota) GB",
                identifier: "quota-\(key)")
        }
        if changed {
            UserDefaults.standard.set(notified.sorted().joined(separator: ","),
                                     forKey: "cpe.quotaNotified")
        }
    }

    private func pref(_ key: String, default fallback: Bool) -> Bool {
        UserDefaults.standard.object(forKey: key) == nil
            ? fallback
            : UserDefaults.standard.bool(forKey: key)
    }

    private static func monthKey() -> String {
        let c = Calendar.current.dateComponents([.year, .month], from: Date())
        return String(format: "%04d-%02d", c.year ?? 0, c.month ?? 0)
    }

    func signOut() {
        stop()
        bridge.signOut()
        isLoggedIn = false
        demoMode = false
        rateSampler.reset()
        live.reset()
    }

    // MARK: Live (1s): rate + signal

    func refreshLive() async {
        if demoMode { return }
        await bridge.boot()
        if let t = try? await bridge.call("/api/monitoring/traffic-statistics") {
            let now = Date()
            let dl = t.int("CurrentDownload") ?? 0
            let ul = t.int("CurrentUpload") ?? 0

            // Prefer firmware's advertised rate, fall back to delta once a baseline exists.
            let fwDl = t.int("CurrentDownloadRate") ?? 0
            let fwUl = t.int("CurrentUploadRate") ?? 0
            let sampled = rateSampler.sample(downloadTotal: dl,
                                             uploadTotal: ul,
                                             firmwareDownloadRate: fwDl,
                                             firmwareUploadRate: fwUl,
                                             at: now)
            let rateDl = sampled.dlRate
            let rateUl = sampled.ulRate

            live.updateTraffic { tr in
                tr.currentDownload = dl
                tr.currentUpload = ul
                tr.totalDown = t.int("TotalDownload") ?? tr.totalDown
                tr.totalUp = t.int("TotalUpload") ?? tr.totalUp
                tr.connectTime = t.int("CurrentConnectTime") ?? tr.connectTime
                tr.dlRate = rateDl
                tr.ulRate = rateUl
            }
            live.appendSample(download: rateDl, upload: rateUl)
            live.setConnected(true)
        } else {
            live.setConnected(false)
        }

        if let s = try? await bridge.call("/api/device/signal") {
            let rsrp = s.str("nrrsrp") ?? s.str("rsrp") ?? "-"
            let rsrq = s.str("nrrsrq") ?? s.str("rsrq") ?? "-"
            let sinr = s.str("nrsinr") ?? s.str("sinr") ?? "-"
            let rssi = s.str("nrrssi") ?? s.str("rssi") ?? "-"
            let band = s.str("band") ?? s.str("bandInfo") ?? "-"
            let pci = s.str("pci") ?? "-"
            live.updateSignal { sig in
                sig.nrrsrp = rsrp
                sig.nrrsrq = rsrq
                sig.nrsinr = sinr
                sig.nrrssi = rssi
                sig.band = band
                sig.pci = pci
                sig.mode = s.str("mode") ?? "-"
                sig.bars = CPEStore.bars(rsrp: rsrp, sinr: sinr)
                sig.serving = SignalCell(
                    arfcn: s.str("nrarfcn") ?? s.str("NRARFCN") ?? s.str("arfcn") ?? "",
                    band: band,
                    bandwidth: s.str("nrdlbandwidth") ?? "",
                    pci: pci,
                    rsrp: rsrp,
                    rsrq: rsrq,
                    rssi: rssi,
                    sinr: sinr,
                    isServing: true
                )
            }
        }
        // lastUpdate deliberately stays untouched here. It belongs to full refreshes, so the
        // page header no longer re-renders (and cross-fades its subtitle) once per second.
    }

    static func bars(rsrp: String, sinr: String) -> Int {
        let r = Double(rsrp.replacingOccurrences(of: "dBm", with: "")) ?? -140
        let s = Double(sinr.replacingOccurrences(of: "dB", with: "")) ?? 0
        if r <= -115 || s < -3 { return 1 }
        if r <= -105 || s < 3 { return 2 }
        if r <= -95 || s < 8 { return 3 }
        if r <= -85 || s < 15 { return 4 }
        return 5
    }

    // MARK: Full refresh

    func refreshAll() async {
        if demoMode { return }
        busy = true
        defer { busy = false }
        await bridge.boot()

        // Device info
        if let d = try? await bridge.call("/api/device/information") {
            var x = CPEDeviceInfo()
            x.model = d.str("DeviceName") ?? "-"
            x.software = d.str("SoftwareVersion") ?? "-"
            x.webUI = d.str("WebUIVersion") ?? "-"
            x.imei = d.str("Imei") ?? "-"
            x.imsi = d.str("Imsi") ?? "-"
            x.msisdn = d.str("Msisdn") ?? "-"
            x.serial = d.str("SerialNumber") ?? "-"
            x.hardware = d.str("HardwareVersion") ?? "-"
            x.mac = d.str("MacAddress1") ?? "-"
            device = x
        }
        // Extended (PC-version fields)
        if let e = try? await bridge.call("/api/device/basic_information") {
            if let ip = e.str("WanIPAddress"), !ip.isEmpty { device.wanIP = ip }
            if let ip6 = e.str("WanIPv6Address"), !ip6.isEmpty { device.wanIPv6 = ip6 }
        }
        if let b = try? await bridge.call("/api/device/boot_time") {
            device.uptime = b.int("bootTime") ?? b.int("BootTime") ?? 0
        }
        if let p = try? await bridge.call("/api/net/current-plmn") {
            device.operatorName = p.str("FullName") ?? "-"
        }
        if let st = try? await bridge.call("/api/monitoring/status") {
            device.networkType = Self.networkType(st.int("CurrentNetworkType") ?? 0)
        }
        // Signal details
        if let s = try? await bridge.call("/api/device/signal") {
            device.cellID = s.str("cell_id") ?? "-"
            device.plmn = s.str("plmn") ?? "-"
            device.band = s.str("band") ?? "-"
            device.mcsUL = Fmt.mcs(s.str("nrulmcs") ?? "-")
            device.mcsDL = Fmt.mcs(s.str("nrdlmcs") ?? "-")
        }
        if let sc = try? await bridge.call("/api/device/status_info") {
            device.rank = sc.str("rank") ?? device.rank
            device.cqi = sc.str("cqi") ?? device.cqi
        }
        // Traffic (month/day)
        if let m = try? await bridge.call("/api/monitoring/month_statistics") {
            live.updateTraffic { tr in
                tr.monthDown = m.int("CurrentMonthDownload") ?? 0
                tr.monthUp = m.int("CurrentMonthUpload") ?? 0
                tr.todayUsed = m.int("CurrentDayUsed") ?? 0
            }
        }
        // Hosts
        if let h = try? await bridge.call("/api/lan/HostInfo") {
            hosts = h.hostBlocks.compactMap { d in
                guard let ip = d["IpAddress"], !ip.isEmpty else { return nil }
                let rawName = (d["ActualName"].flatMap { $0.isEmpty ? nil : $0 })
                    ?? (d["HostName"].flatMap { $0.isEmpty ? nil : $0 })
                    ?? ""
                let mac = d["MacAddress"] ?? ""
                let nm = HostNameResolver.sanitize(raw: rawName, mac: mac)
                return CPEHost(name: nm,
                               ip: ip.components(separatedBy: ";").first ?? ip,
                               mac: d["MacAddress"] ?? "",
                               iface: d["InterfaceType"] == "Ethernet" ? "有线" : "Wi-Fi",
                               active: d["Active"] == "1",
                               associatedSec: Int(d["AssociatedTime"] ?? "0") ?? 0)
            }
        }
        // SMS count
        if let c = try? await bridge.call("/api/sms/sms-count") {
            smsUnread = c.int("LocalUnread") ?? 0
        }
        lastUpdate = Date()
        evaluateQuota()
    }


// MARK: - Demo data (Debug preview)

    static func networkType(_ code: Int) -> String {
        switch code {
        case 19, 20, 30: return "5G NR"
        case 9, 10, 11, 12: return "4G LTE"
        case 3, 4: return "3G"
        case 1, 2: return "2G"
        default: return "未知"
        }
    }
}

#if DEBUG
extension CPEStore {
    /// Fills the store with representative data so the UI can be reviewed without a
    /// reachable gateway. Never used by Release builds.
    func enterDemoMode() {
        demoMode = true

        var info = CPEDeviceInfo()
        info.model = "H153-381"
        info.software = "11.0.2.1(H329SP1C00)"
        info.webUI = "WEBUI 11.0.2.1(W2SP1C00)"
        info.imei = "864920051847291"
        info.imsi = "460001234567890"
        info.serial = "8TFPM20412001234"
        info.hardware = "WL1H153M"
        info.mac = "48:57:02:9A:3C:1E"
        info.wanIP = "10.142.38.91"
        info.cellID = "0000000261AAD03D"
        info.plmn = "46000"
        info.band = "N78"
        info.mcsUL = "19"
        info.mcsDL = "24"
        info.rank = "4"
        info.cqi = "14"
        info.uptime = 3 * 86400 + 2 * 3600 + 18 * 60
        info.operatorName = "中国移动"
        info.networkType = "5G NR"
        device = info

        hosts = [
            CPEHost(name: "thousandmiles鑽凪 acBook Air", ip: "192.168.8.102",
                    mac: "A4:83:E7:11:22:33", iface: "Wi-Fi", active: true, associatedSec: 7320),
            CPEHost(name: "客厅的 iPad", ip: "192.168.8.101",
                    mac: "F0:18:98:44:55:66", iface: "Wi-Fi", active: true, associatedSec: 2140),
            CPEHost(name: "iPhone 15", ip: "192.168.8.103",
                    mac: "3C:2E:F5:77:88:99", iface: "Wi-Fi", active: false, associatedSec: 0),
            CPEHost(name: "DESKTOP-7K2L", ip: "192.168.8.104",
                    mac: "9C:6B:00:AA:BB:CC", iface: "有线", active: false, associatedSec: 0),
            CPEHost(name: "NAS", ip: "192.168.8.110",
                    mac: "00:11:32:DD:EE:FF", iface: "有线", active: false, associatedSec: 0)
        ]

        live.updateTraffic { traffic in
            traffic.dlRate = 5_660_000
            traffic.ulRate = 149_000
            traffic.monthDown = Int(36.12 * 1_073_741_824)
            traffic.monthUp = Int(4.2 * 1_073_741_824)
            traffic.todayUsed = Int(3.47 * 1_073_741_824)
            traffic.connectTime = 3 * 86400 + 2 * 3600 + 18 * 60
            traffic.totalDown = Int(182.4 * 1_073_741_824)
            traffic.totalUp = Int(21.6 * 1_073_741_824)
        }

        live.updateSignal { signal in
            signal.nrrsrp = "-79dBm"
            signal.nrrsrq = "-8dB"
            signal.nrsinr = "18dB"
            signal.nrrssi = "-52dBm"
            signal.band = "N78"
            signal.pci = "284"
            signal.mode = "SA"
            signal.bars = 5
            signal.serving = SignalCell(arfcn: "633984", band: "N78", bandwidth: "100MHz",
                                        pci: "284", rsrp: "-79dBm", rsrq: "-8dB",
                                        rssi: "-52dBm", sinr: "18dB", isServing: true)
        }

        for index in 0..<60 {
            let down = 900_000 + sin(Double(index) * 0.25) * 650_000 + 420_000
            let up = 180_000 + cos(Double(index) * 0.2) * 90_000 + 40_000
            live.appendSample(download: max(0, Int(down)), upload: max(0, Int(up)))
        }
        live.setConnected(true)

        smsUnread = 2
        lastUpdate = Date()
        isLoggedIn = true
    }
}

enum DemoSupport {
    static var servingCell: SignalCell {
        SignalCell(arfcn: "633984", band: "N78", bandwidth: "100MHz",
                   pci: "284", rsrp: "-79dBm", rsrq: "-8dB",
                   rssi: "-52dBm", sinr: "18dB", isServing: true)
    }

    static func messages(inbox: Bool) -> [CPESms] {
        if inbox {
            return [
                CPESms(index: "1", phone: "10086",
                       content: "您本月套餐已使用 36.12GB，剩余 63.88GB。回复 CXTC 查询套餐详情。",
                       date: "2026-12-05 18:42", unread: true, box: "inbox"),
                CPESms(index: "2", phone: "95555",
                       content: "【招商银行】您尾号 3821 的账户于 12 月 5 日入账人民币 1,200.00 元。",
                       date: "2026-12-05 16:08", unread: true, box: "inbox"),
                CPESms(index: "3", phone: "10690000",
                       content: "【验证码】您的登录验证码为 482913，5 分钟内有效，请勿泄露给他人。",
                       date: "2026-12-04 21:17", unread: false, box: "inbox")
            ]
        }
        return [
            CPESms(index: "101", phone: "10086",
                   content: "CXTC", date: "2026-12-05 18:40", unread: false, box: "outbox")
        ]
    }

    static var neighbors: [NeighborCell] {
        [
            NeighborCell(arfcn: "633984", band: "N78", pci: "284", rsrp: "-79dBm",
                         rsrq: "-8dB", rssi: "-52dBm", sinr: "18dB"),
            NeighborCell(arfcn: "633984", band: "N78", pci: "291", rsrp: "-88dBm",
                         rsrq: "-10dB", rssi: "-58dBm", sinr: "12dB"),
            NeighborCell(arfcn: "627264", band: "N78", pci: "302", rsrp: "-95dBm",
                         rsrq: "-12dB", rssi: "-63dBm", sinr: "7dB"),
            NeighborCell(arfcn: "504990", band: "N41", pci: "118", rsrp: "-101dBm",
                         rsrq: "-14dB", rssi: "-70dBm", sinr: "2dB"),
            NeighborCell(arfcn: "152650", band: "N28", pci: "76", rsrp: "-108dBm",
                         rsrq: "-16dB", rssi: "-76dBm", sinr: "-2dB"),
            NeighborCell(arfcn: "428000", band: "N77", pci: "255", rsrp: "-99dBm",
                         rsrq: "-13dB", rssi: "-68dBm", sinr: "4dB")
        ]
    }
}
#endif
