//
//  CPEBridge.swift
//  LexiCPE
//
//  Gateway session manager backed directly by CPENative (pure URLSession +
//  CryptoKit SCRAM-SHA256). No hidden WebView runs against the gateway, so
//  background WebUI polling can never race or invalidate CSRF tokens.
//

import Foundation
import SwiftUI

// MARK: - Bridge

@MainActor
final class CPEBridge: NSObject, ObservableObject {

    static let shared = CPEBridge()

    static var appVersion: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0"
    }
    static var appBuild: String {
        Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "1"
    }

    static let defaultHost = "192.168.8.1"

    /// Accepts "192.168.8.1", "http://192.168.8.1/" and similar pasted values.
    static func normalizeHost(_ raw: String) -> String {
        var host = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        for prefix in ["http://", "https://"] where host.lowercased().hasPrefix(prefix) {
            host = String(host.dropFirst(prefix.count))
        }
        while host.hasSuffix("/") { host.removeLast() }
        return host
    }
    static let defaultUser = "admin"

    override init() {
        super.init()
        // Older builds kept the password in UserDefaults as plaintext; fold it
        // into the credentials file once and drop the plaintext key.
        credentials.migrateFromUserDefaults(key: "cpe.password", account: credentialAccount)
    }

    var host: String {
        get { UserDefaults.standard.string(forKey: "cpe.host") ?? Self.defaultHost }
        set { UserDefaults.standard.set(newValue, forKey: "cpe.host") }
    }
    var user: String {
        get { UserDefaults.standard.string(forKey: "cpe.user") ?? Self.defaultUser }
        set { UserDefaults.standard.set(newValue, forKey: "cpe.user") }
    }
    var baseURL: String { "http://\(host)" }

    /// Local store holding the persisted admin password (no keychain, so macOS
    /// never asks for authorisation).
    private let credentials = CredentialStore(service: "com.huaweicpe.ultra.cpe")

    /// Account key derived from the currently configured gateway + user.
    private var credentialAccount: String {
        CredentialStore.account(host: host, user: user)
    }

    /// Persisted password (only when "记住密码" is on), stored on disk.
    /// Setting it to an empty string removes the entry.
    var storedPassword: String {
        get { (try? credentials.get(account: credentialAccount)) ?? "" }
        set {
            if newValue.isEmpty {
                try? credentials.delete(account: credentialAccount)
            } else {
                try? credentials.set(newValue, account: credentialAccount)
            }
        }
    }

    /// In-memory password used for session re-auth; survives even when the
    /// user opted out of remembering it.
    var sessionSecret: String = ""
    /// Active gateway session cookie.
    var sessionID: String = ""
    /// Pure native HTTP client.
    var native: CPENative?

    @Published var sessionReady = false
    @Published var lastError: String?
    @Published var isLoggingIn = false
    @Published var isLoggedIn = false

    /// Login currently in flight; concurrent callers await it instead of
    /// silently getting a half-initialised session.
    private var bootTask: Task<Bool, Never>?
    private var bootGeneration = 0
    /// Client of the handshake currently in flight, so a forced re-login can
    /// cancel its requests instead of letting them reach the gateway.
    private var inflightClient: CPENative?
    /// host|user|password of that handshake, used to join instead of restarting.
    private var inflightKey: String?

    var autoLoginEnabled: Bool {
        UserDefaults.standard.object(forKey: "cpe.autoLogin") == nil
            ? true
            : UserDefaults.standard.bool(forKey: "cpe.autoLogin")
    }

    var rememberPassword: Bool {
        UserDefaults.standard.object(forKey: "cpe.remember") == nil
            ? true
            : UserDefaults.standard.bool(forKey: "cpe.remember")
    }

    // MARK: User-Agent

    nonisolated static let desktopUA = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) "
        + "AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.4 Safari/605.1.15"

    nonisolated static let mobileUA = "Mozilla/5.0 (iPhone; CPU iPhone OS 17_4 like Mac OS X) "
        + "AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.4 Mobile/15E148 Safari/604.1"

    var isDesktopUA: Bool {
        UserDefaults.standard.object(forKey: "cpe.desktopUA") == nil
            ? true
            : UserDefaults.standard.bool(forKey: "cpe.desktopUA")
    }

    private var currentUA: String {
        isDesktopUA ? Self.desktopUA : Self.mobileUA
    }

    func setUserAgent(desktop: Bool) async {
        UserDefaults.standard.set(desktop, forKey: "cpe.desktopUA")
        objectWillChange.send()
        await boot(force: true)
    }

    // MARK: Auth lifecycle

    /// Pure native login needs no WebView warm-up (avoids burning a SessionID
    /// before credentials are submitted).
    func prepare() async { }

    @discardableResult
    func signIn(host: String, user: String, password: String,
                remember: Bool, autoLogin: Bool) async -> Bool {
        let trimmedHost = host.trimmingCharacters(in: .whitespaces)
        let trimmedUser = user.trimmingCharacters(in: .whitespaces)
        self.host = trimmedHost.isEmpty ? Self.defaultHost : Self.normalizeHost(trimmedHost)
        self.user = trimmedUser.isEmpty ? Self.defaultUser : trimmedUser

        self.sessionSecret = password
        if remember { storedPassword = password }
        UserDefaults.standard.set(remember, forKey: "cpe.remember")
        UserDefaults.standard.set(autoLogin, forKey: "cpe.autoLogin")

        // A handshake for these exact credentials may already be running (the
        // auto-login that starts with the window, then a click on 登录). Join it:
        // two concurrent SCRAM challenges for one account make the gateway reject
        // the later proof as "wrong password" and burn a failed-login attempt.
        let key = "\(self.host)|\(self.user)|\(password)"
        if let inFlight = bootTask, inflightKey == key, !inFlight.isCancelled {
            let ok = await inFlight.value
            if sessionReady && !remember { storedPassword = "" }
            isLoggedIn = ok
            return ok
        }

        sessionReady = false
        lastError = nil
        await boot(force: true)

        if sessionReady && !remember {
            storedPassword = ""
        }
        isLoggedIn = sessionReady
        return sessionReady
    }

    func signOut() {
        let oldClient = native
        native = nil
        sessionID = ""
        isLoggedIn = false
        sessionReady = false
        lastError = nil
        if let oldClient {
            Task { await oldClient.logout() }
        }
    }

    /// Establish (or re-establish) the gateway session.
    ///
    /// Concurrent callers await the login already in flight rather than
    /// returning immediately with no session. `force` cancels the in-flight
    /// login and starts a fresh one.
    @discardableResult
    func boot(force: Bool = false) async -> Bool {
        if sessionReady && !force { return true }
        if !force, let existing = bootTask { return await existing.value }

        // Stop the previous handshake for real. Cancelling the Task alone leaves
        // its URLSession requests running, and a late challenge/proof from the
        // abandoned attempt makes the new login fail with a bogus 108006.
        inflightClient?.cancel()
        inflightClient = nil

        bootTask?.cancel()
        bootGeneration += 1
        let generation = bootGeneration
        isLoggingIn = true
        let secret = sessionSecret.isEmpty ? storedPassword : sessionSecret
        inflightKey = "\(host)|\(user)|\(secret)"

        let task = Task { () -> Bool in
            let ok = await self.performBoot(secret: secret)
            if self.bootGeneration == generation { self.isLoggingIn = false }
            return ok
        }
        bootTask = task
        let ok = await task.value
        if bootGeneration == generation { bootTask = nil }
        return ok
    }

    private func performBoot(secret: String) async -> Bool {
        guard !secret.isEmpty else {
            lastError = "请先输入密码"
            inflightKey = nil
            return false
        }

        // Always create a clean native client so stale SessionID cookies never leak.
        let client = CPENative(host: host, userAgent: currentUA)
        inflightClient = client
        let r = await client.login(user: user, password: secret)

        // A newer forced boot superseded this one: drop this handshake entirely
        // and do not clobber the newer result.
        if Task.isCancelled {
            client.cancel()
            if inflightClient === client { inflightClient = nil }
            return false
        }
        inflightClient = nil
        inflightKey = nil

        sessionReady = r.ok
        if r.ok {
            lastError = nil
            sessionID = client.sessionID
            native = client
        } else {
            sessionID = ""
            native = nil
            var msg = Self.loginMessage(r.code ?? r.stage ?? "?")
            if let st = r.stage, st != "auth", st != "already", st != "bootstrap" {
                msg += " · \(st)"
            }
            lastError = msg
        }
        return r.ok
    }

    static func loginMessage(_ code: String) -> String {
        switch code {
        case "108006": return "密码错误"
        case "108007": return "错误次数超限，已被锁定，请稍后再试"
        case "108003": return "该账号已在其他地方登录"
        case "125003": return "会话令牌失效（请重试，或确认未在其他设备登录）"
        case "nocookie": return "无法建立网关会话（Cookie 未下发），请确认电脑已连接该 CPE 网络"
        case "network": return "无法连接网关，请确认地址正确且已接入 CPE 局域网"
        case "challenge": return "握手失败（设备未响应，请确认地址）"
        case "nosalt": return "设备未返回密钥参数"
        default: return "登录失败（\(code)）"
        }
    }

    // MARK: API

    func call(_ path: String) async throws -> CPEXML {
        if !sessionReady || native == nil { await boot() }
        guard let n = native else { throw CPEBridgeError.empty }

        if let text = await n.getText(path) {
            if text.contains("125003") {
                sessionReady = false
                await boot(force: true)
                if let retryNative = native,
                   let retryText = await retryNative.getText(path),
                   !retryText.isEmpty {
                    sessionID = retryNative.sessionID
                    let xml = CPEXML(raw: retryText, isError: retryText.contains("<error>"))
                    lastGatewayError = GatewayError.from(xml)
                    return xml
                }
            } else if !text.isEmpty {
                sessionID = n.sessionID
                let xml = CPEXML(raw: text, isError: text.contains("<error>"))
                lastGatewayError = GatewayError.from(xml)
                return xml
            }
        }
        throw CPEBridgeError.empty
    }

    /// Why the most recent `action()` returned nil, so callers can say what went wrong.
    private(set) var lastActionFailure: String?

    /// Structured gateway error from the most recent response, if it was an error document.
    private(set) var lastGatewayError: GatewayError?

    /// Fire an authenticated POST action endpoint (e.g. reboot, SMS, band lock).
    @discardableResult
    func action(_ path: String, body: String = "<request></request>") async -> CPEXML? {
        if !sessionReady || native == nil { await boot() }
        guard let n = native else {
            lastActionFailure = "无法建立网关会话（主机 \(host) 不可达）"
            return nil
        }

        guard let text = await n.postText(path, body: body) else {
            lastActionFailure = n.lastOutcome.describe
            lastGatewayError = GatewayError.network(n.lastOutcome.describe)
            return nil
        }

        if text.contains("125003") {
            sessionReady = false
            await boot(force: true)
            guard let retryNative = native,
                  let retryText = await retryNative.postText(path, body: body) else {
                lastActionFailure = "令牌失效，重建会话后仍无响应（\(native?.lastOutcome.describe ?? "原因未知")）"
                return nil
            }
            sessionID = retryNative.sessionID
            lastActionFailure = nil
            let xml = CPEXML(raw: retryText, isError: retryText.contains("<error>"))
            lastGatewayError = GatewayError.from(xml)
            return xml
        }

        guard !text.isEmpty else {
            lastActionFailure = n.lastOutcome.describe
            return nil
        }
        sessionID = n.sessionID
        lastActionFailure = nil
        let xml = CPEXML(raw: text, isError: text.contains("<error>"))
        lastGatewayError = GatewayError.from(xml)
        return xml
    }
}

enum CPEBridgeError: Error { case empty }
