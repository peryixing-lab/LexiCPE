//
//  UpdateManager.swift
//  LexiCPE
//
//  In-app update: checks GitHub releases, downloads macOS packages to Downloads
//  and reveals them in Finder, or opens the release page in the browser.
//

import Foundation
import AppKit
import SwiftUI
import CryptoKit

// MARK: - Model

struct ReleaseInfo: Decodable, Identifiable {
    let id: Int
    let tagName: String
    let name: String?
    let body: String?
    let htmlUrl: String?
    let publishedAt: String
    let assets: [Asset]

    struct Asset: Decodable {
        let name: String
        let browserDownloadUrl: String
        let size: Int
        enum CodingKeys: String, CodingKey {
            case name
            case browserDownloadUrl = "browser_download_url"
            case size
        }
    }

    enum CodingKeys: String, CodingKey {
        case id, name, body, assets
        case tagName = "tag_name"
        case htmlUrl = "html_url"
        case publishedAt = "published_at"
    }

    var version: String {
        var s = tagName.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.hasPrefix("v") || s.hasPrefix("V") { s.removeFirst() }
        if let plus = s.firstIndex(of: "+") { s = String(s[..<plus]) }
        return s
    }

    var macAsset: Asset? {
        assets.first {
            let n = $0.name.lowercased()
            return n.hasSuffix(".dmg") || n.hasSuffix(".pkg")
                || (n.hasSuffix(".zip") && (n.contains("mac") || n.contains("lexicpe")))
        }
    }

    /// SHA256 published for an asset, parsed from the release notes.
    ///
    /// Accepted forms in the release body:
    ///   SHA256(LexiCPE-1.4.0-macOS.zip): <64 hex>
    ///   SHA256: <64 hex>            (applies to the macOS asset)
    func expectedSHA256(forAsset name: String) -> String? {
        guard let body, let re = Self.sha256Pattern else { return nil }
        let full = NSRange(body.startIndex..<body.endIndex, in: body)
        var unlabelled: String?

        for m in re.matches(in: body, options: [], range: full) {
            guard let hexRange = Range(m.range(at: 2), in: body) else { continue }
            let hex = String(body[hexRange]).lowercased()

            if m.range(at: 1).location != NSNotFound,
               let labelRange = Range(m.range(at: 1), in: body) {
                let label = String(body[labelRange]).trimmingCharacters(in: .whitespaces)
                if label.caseInsensitiveCompare(name) == .orderedSame { return hex }
            } else {
                unlabelled = hex
            }
        }
        return unlabelled
    }

    private static let sha256Pattern = try? NSRegularExpression(
        pattern: "SHA256(?:\\s*\\(([^)]+)\\))?\\s*:\\s*([0-9a-fA-F]{64})",
        options: [.caseInsensitive])
}

// MARK: - Manager

@MainActor
final class UpdateManager: ObservableObject {

    /// Set to your repository.
    static let repo = "peryixing-lab/LexiCPE"
    static let apiBase = "https://api.github.com/repos/\(repo)/releases/latest"

    @Published var latest: ReleaseInfo?
    @Published var checking = false
    @Published var downloading = false
    @Published var progress: Double = 0
    @Published var errorText: String?
    @Published var hasUpdate = false
    @Published var downloadedURL: URL?
    /// True when the release notes carried no SHA256 for the downloaded asset.
    @Published var checksumMissing = false

    var currentVersion: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0"
    }
    var currentBuild: String {
        Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "0"
    }

    // MARK: Check

    func check(silent: Bool = false) async {
        if checking { return }
        checking = true
        if !silent { errorText = nil }
        defer { checking = false }

        guard let url = URL(string: Self.apiBase) else { return }
        var req = URLRequest(url: url)
        req.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        req.timeoutInterval = 12

        do {
            let (data, resp) = try await URLSession.shared.data(for: req)
            guard let http = resp as? HTTPURLResponse, http.statusCode == 200 else {
                if !silent { errorText = "暂时无法获取版本信息" }
                return
            }
            let rel = try JSONDecoder().decode(ReleaseInfo.self, from: data)
            latest = rel
            hasUpdate = Self.hasUpdate(release: rel,
                                       currentVersion: currentVersion,
                                       currentBuild: currentBuild)
        } catch {
            if !silent { errorText = "检查失败：\(error.localizedDescription)" }
        }
    }

    static func parse(_ v: String) -> [Int] {
        var s = v.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.hasPrefix("v") || s.hasPrefix("V") { s.removeFirst() }
        if let plus = s.firstIndex(of: "+") { s = String(s[..<plus]) }
        if let dash = s.firstIndex(of: "-") { s = String(s[..<dash]) }
        return s.split(separator: ".").map { Int($0) ?? 0 }
    }

    static func isNewer(_ a: String, than b: String) -> Bool {
        let x = parse(a), y = parse(b)
        for i in 0..<max(x.count, y.count) {
            let l = i < x.count ? x[i] : 0
            let r = i < y.count ? y[i] : 0
            if l != r { return l > r }
        }
        return false
    }

    static func buildOf(_ r: ReleaseInfo) -> Int {
        // Tag may be "v1.1.2+5"; fall back to 0.
        guard let plus = r.tagName.split(separator: "+").last,
              r.tagName.contains("+") else { return 0 }
        return Int(plus.trimmingCharacters(in: .whitespacesAndNewlines)) ?? 0
    }

    static func hasUpdate(release: ReleaseInfo,
                          currentVersion: String,
                          currentBuild: String) -> Bool {
        if isNewer(release.version, than: currentVersion) { return true }
        if isNewer(currentVersion, than: release.version) { return false }
        return buildOf(release) > (Int(currentBuild) ?? 0)
    }

    // MARK: Install / Download

    func openReleasePage() {
        let raw = latest?.htmlUrl ?? "https://github.com/\(Self.repo)/releases"
        guard let url = URL(string: raw) else { return }
        NSWorkspace.shared.open(url)
    }

    /// Hex SHA256 of a file on disk.
    static func sha256(of url: URL) throws -> String {
        let data = try Data(contentsOf: url)
        return SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    /// Download the macOS release asset into ~/Downloads, verify its SHA256
    /// against the value published in the release notes, then reveal it.
    ///
    /// A mismatch deletes the downloaded file and reveals nothing.
    func downloadAndReveal() async -> URL? {
        guard let asset = latest?.macAsset, let url = URL(string: asset.browserDownloadUrl) else {
            errorText = "未找到 macOS 安装包"
            return nil
        }
        downloading = true
        progress = 0
        errorText = nil
        checksumMissing = false
        defer { downloading = false }

        do {
            let (tmp, resp) = try await URLSession.shared.download(from: url)
            guard let http = resp as? HTTPURLResponse, http.statusCode == 200 else {
                errorText = "下载失败"
                return nil
            }

            if let expected = latest?.expectedSHA256(forAsset: asset.name) {
                let actual = try Self.sha256(of: tmp)
                guard actual == expected else {
                    try? FileManager.default.removeItem(at: tmp)
                    errorText = "安装包校验失败，已删除下载文件"
                    return nil
                }
            } else {
                checksumMissing = true
            }

            let downloads = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first
                ?? FileManager.default.temporaryDirectory
            let dest = downloads.appendingPathComponent(asset.name)
            try? FileManager.default.removeItem(at: dest)
            try FileManager.default.moveItem(at: tmp, to: dest)
            progress = 1
            downloadedURL = dest
            NSWorkspace.shared.activateFileViewerSelecting([dest])
            return dest
        } catch {
            errorText = "下载失败：\(error.localizedDescription)"
            return nil
        }
    }
}

// MARK: - Dialog

struct UpdateSheet: View {
    @EnvironmentObject var updater: UpdateManager
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ZStack {
            Color.canvas.ignoresSafeArea()

            ScrollView(showsIndicators: true) {
                VStack(spacing: 16) {
                    header
                    if let rel = updater.latest {
                        versionCard(rel)
                        if let body = rel.body, !body.isEmpty {
                            notesCard(body)
                        }
                        actions(rel)
                    } else {
                        checking
                    }
                    Spacer(minLength: 20)
                }
                .padding(20)
            }
        }
        .frame(minWidth: 460, minHeight: 520)
    }

    private var header: some View {
        HStack {
            VStack(alignment: .leading, spacing: 3) {
                Text("软件更新")
                    .font(.app(size: 20, weight: .semibold))
                    .foregroundStyle(Color.textPrimary)
                Text("当前 v\(updater.currentVersion) (\(updater.currentBuild))")
                    .font(.app(size: 11))
                    .foregroundStyle(Color.textSecondary)
            }
            Spacer()
            MacIconButton(systemImage: "xmark", help: "关闭", size: 28) { dismiss() }
                .keyboardShortcut(.cancelAction)
        }
    }

    private var checking: some View {
        VStack(spacing: 10) {
            if updater.checking {
                ProgressView()
                Text("正在检查更新…")
                    .font(.app(size: 12)).foregroundStyle(Color.textSecondary)
            } else if let e = updater.errorText {
                Text(e).font(.app(size: 12)).foregroundStyle(Color.statusWarn)
                MacButton(title: "重新检查", icon: "arrow.clockwise", kind: .secondary) {
                    Task { await updater.check() }
                }
            } else {
                ProgressView()
                Text("正在检查更新…")
                    .font(.app(size: 12)).foregroundStyle(Color.textSecondary)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 40)
    }

    private func versionCard(_ r: ReleaseInfo) -> some View {
        MacCard(padding: 16) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    Text("v\(r.version)")
                        .font(.app(size: 20, weight: .bold))
                        .foregroundStyle(Color.textPrimary)
                    if updater.hasUpdate {
                        StatusPill(text: "可更新", tint: .statusGood, soft: .statusGoodSoft)
                    } else {
                        StatusPill(text: "已是最新", tint: .textSecondary, soft: .subtle)
                    }
                    Spacer()
                    Text(String(r.publishedAt.prefix(10)))
                        .font(.app(size: 10.5, design: .monospaced))
                        .foregroundStyle(Color.textTertiary)
                }
                if let a = r.macAsset {
                    Text("安装包 \(a.name) · \(String(format: "%.1f", Double(a.size) / 1_048_576)) MB")
                        .font(.app(size: 11))
                        .foregroundStyle(Color.textSecondary)
                }
            }
        }
    }

    private func notesCard(_ body: String) -> some View {
        MacCard(padding: 16) {
            VStack(alignment: .leading, spacing: 8) {
                Text("更新内容")
                    .font(.app(size: 12.5, weight: .semibold))
                    .foregroundStyle(Color.textPrimary)
                Text(body)
                    .font(.app(size: 11.5))
                    .foregroundStyle(Color.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func actions(_ r: ReleaseInfo) -> some View {
        VStack(spacing: 10) {
            if updater.hasUpdate {
                if r.macAsset != nil {
                    MacButton(title: updater.downloading ? "下载中…" : "下载并在访达中显示",
                              icon: "arrow.down.circle.fill",
                              kind: .primary,
                              enabled: !updater.downloading,
                              fullWidth: true) {
                        Task { _ = await updater.downloadAndReveal() }
                    }
                }
                MacButton(title: "前往发布页面", icon: "safari", kind: .secondary, fullWidth: true) {
                    updater.openReleasePage()
                }
                if let url = updater.downloadedURL {
                    Text("已保存至：\(url.path)")
                        .font(.app(size: 10.5))
                        .foregroundStyle(Color.statusGood)
                }
                if updater.checksumMissing {
                    Text("该发布未提供 SHA256 校验值，无法验证安装包完整性。")
                        .font(.app(size: 10.5))
                        .foregroundStyle(Color.statusWarn)
                }
                if let err = updater.errorText {
                    Text(err)
                        .font(.app(size: 11))
                        .foregroundStyle(Color.statusWarn)
                }
            } else {
                MacButton(title: "已是最新版本", icon: "checkmark.circle.fill", kind: .primary, fullWidth: true) {
                    dismiss()
                }
            }
        }
    }
}
