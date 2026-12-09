//
//  CPENative.swift
//  LexiCPE
//
//  Pure native URLSession HTTP client for Huawei 5G CPE gateways.
//  Owns an isolated SessionID cookie (captured across redirects and every API
//  response), fetches single-use 32-char CSRF tokens immediately before POSTs,
//  and implements SCRAM-SHA256 natively with CryptoKit.
//

import Foundation
import Security

// MARK: - Redirect cookie delegate

private final class RedirectCookieDelegate: NSObject, URLSessionTaskDelegate {
    var onResponse: ((HTTPURLResponse) -> Void)?

    func urlSession(_ session: URLSession,
                    task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest,
                    completionHandler: @escaping (URLRequest?) -> Void) {
        onResponse?(response)
        completionHandler(request)
    }
}

// MARK: - Response outcome

/// What the most recent request actually produced, so a silent `nil` can be explained
/// instead of surfacing as "no response".
struct ResponseOutcome {
    /// Human-readable reason the body could not be used; nil when a body came back.
    var failure: String?
    var status: Int?
    var byteCount: Int = 0
    /// Extra detail: a hex excerpt of an undecodable body, or a note about the encoding used.
    var preview: String = ""

    var describe: String {
        if let failure { return failure }
        let code = status.map { "HTTP \($0)" } ?? "无状态码"
        return "\(code)，\(byteCount) 字节" + (preview.isEmpty ? "" : "（\(preview)）")
    }
}

// MARK: - Serial gate

/// FIFO async mutex used to serialise authenticated POSTs so concurrent callers
/// cannot race for the gateway's single-use CSRF token.
actor AsyncSerialGate {
    private var locked = false
    private var waiters: [CheckedContinuation<Void, Never>] = []

    func acquire() async {
        if !locked {
            locked = true
            return
        }
        await withCheckedContinuation { continuation in
            waiters.append(continuation)
        }
    }

    func release() {
        if waiters.isEmpty {
            locked = false
        } else {
            let next = waiters.removeFirst()
            next.resume()
        }
    }
}

// MARK: - Native client

/// Talks to the gateway over plain HTTP with an isolated, explicitly managed
/// SessionID cookie and single-use CSRF verification tokens.
final class CPENative {

    var host: String
    private let session: URLSession
    private let redirectDelegate: RedirectCookieDelegate
    private let postGate = AsyncSerialGate()
    private let lock = NSLock()
    private var _sessionID: String = ""

    var sessionID: String {
        get { lock.withLock { _sessionID } }
        set { lock.withLock { _sessionID = newValue } }
    }

    /// Single-use CSRF token (last 32 chars of /api/webserver/token).
    /// Guarded by the same lock as sessionID.
    private var _token: String = ""

    var token: String {
        get { lock.withLock { _token } }
        set { lock.withLock { _token = newValue } }
    }

    private var _lastOutcome = ResponseOutcome()

    /// Result of the most recent getText/postText, including why it returned nil.
    var lastOutcome: ResponseOutcome {
        get { lock.withLock { _lastOutcome } }
        set { lock.withLock { _lastOutcome = newValue } }
    }

    init(host: String, userAgent: String = CPEBridge.desktopUA) {
        self.host = host
        let delegate = RedirectCookieDelegate()
        self.redirectDelegate = delegate

        let cfg = URLSessionConfiguration.ephemeral
        cfg.timeoutIntervalForRequest = 12
        cfg.timeoutIntervalForResource = 20
        // No shared cookie jar: every request explicitly carries our isolated
        // SessionID so neither WebKit nor stale cookies can interfere.
        cfg.httpCookieStorage = nil
        cfg.httpShouldSetCookies = false
        cfg.requestCachePolicy = .reloadIgnoringLocalAndRemoteCacheData
        cfg.httpAdditionalHeaders = [
            "User-Agent": userAgent
        ]
        self.session = URLSession(configuration: cfg, delegate: delegate, delegateQueue: nil)
        delegate.onResponse = { [weak self] http in
            self?.adoptSessionID(from: http)
        }
    }

    deinit {
        session.finishTasksAndInvalidate()
    }

    /// Abandon this client and cancel anything still in flight.
    ///
    /// A superseded login must not keep talking to the gateway: the device keeps
    /// one SCRAM challenge per account, so a late challenge or proof from an
    /// abandoned attempt makes the next login fail with a bogus 108006.
    func cancel() {
        session.invalidateAndCancel()
    }

    private var base: URL? { URL(string: "http://\(host)") }

    // MARK: Session bootstrap & cookie tracking

    private func adoptSessionID(from http: HTTPURLResponse) {
        if let sid = Self.sessionID(from: http), !sid.isEmpty {
            sessionID = sid
        }
    }

    /// Obtain a fresh SessionID directly from the gateway without loading the
    /// full Vue SPA in a WebView (which would poll and invalidate CSRF tokens).
    @discardableResult
    func bootstrap() async -> Bool {
        sessionID = ""
        token = ""

        // 1) GET / (captures Set-Cookie on both 302 redirects and final 200)
        if let url = base {
            var req = URLRequest(url: url)
            req.httpMethod = "GET"
            if let (_, resp) = try? await session.data(for: req),
               let http = resp as? HTTPURLResponse {
                adoptSessionID(from: http)
            }
        }
        if !sessionID.isEmpty { return true }

        // 2) Fallback: /api/webserver/SesTokInfo (standard Huawei HiLink endpoint)
        if let s = await getText("/api/webserver/SesTokInfo") {
            let x = CPEXML(raw: s, isError: false)
            if let sesInfo = x.str("SesInfo"), !sesInfo.isEmpty {
                if let r = sesInfo.range(of: "SessionID=") {
                    let sid = sesInfo[r.upperBound...].prefix { $0 != ";" && $0 != " " && $0 != "," }
                    if !sid.isEmpty { sessionID = String(sid) }
                } else {
                    sessionID = sesInfo
                }
            }
            if let tokInfo = x.str("TokInfo"), !tokInfo.isEmpty {
                token = tokInfo.count > 32 ? String(tokInfo.suffix(32)) : tokInfo
            }
        }
        if !sessionID.isEmpty { return true }

        // 3) Fallback: hitting state-login may also issue Set-Cookie: SessionID
        _ = await getText("/api/user/state-login")
        return !sessionID.isEmpty
    }

    /// Pull SessionID out of any Set-Cookie header on the response.
    static func sessionID(from http: HTTPURLResponse) -> String? {
        if let url = http.url {
            var stringHeaders: [String: String] = [:]
            for (k, v) in http.allHeaderFields {
                stringHeaders[String(describing: k)] = String(describing: v)
            }
            let cookies = HTTPCookie.cookies(withResponseHeaderFields: stringHeaders, for: url)
            if let sid = cookies.first(where: { $0.name == "SessionID" })?.value, !sid.isEmpty {
                return sid
            }
        }
        var found: String?
        for (k, v) in http.allHeaderFields {
            let key = String(describing: k).lowercased()
            let val = String(describing: v)
            guard key == "set-cookie" || val.contains("SessionID=") else { continue }
            if let r = val.range(of: "SessionID=") {
                let sid = val[r.upperBound...].prefix { $0 != ";" && $0 != " " && $0 != "," }
                if !sid.isEmpty { found = String(sid) }
            }
        }
        return found
    }

    // MARK: Requests

    /// Encodings tried when the body is not valid UTF-8. Some firmware answers in GB18030,
    /// and `String(data:encoding:.utf8)` returning nil used to look like "no response".
    private static let fallbackEncodings: [String.Encoding] = {
        let gb18030 = CFStringConvertEncodingToNSStringEncoding(
            CFStringEncoding(CFStringEncodings.GB_18030_2000.rawValue))
        return [String.Encoding(rawValue: gb18030), .isoLatin1]
    }()

    private static func hexPreview(_ data: Data, limit: Int = 48) -> String {
        data.prefix(limit).map { String(format: "%02x", $0) }.joined(separator: " ")
    }

    /// Turns a raw response into text and records what happened either way.
    private func decode(_ data: Data, response: URLResponse?, error: Error?) -> String? {
        let status = (response as? HTTPURLResponse)?.statusCode

        if let error {
            lastOutcome = ResponseOutcome(failure: "传输错误：\(error.localizedDescription)",
                                          status: status, byteCount: data.count)
            return nil
        }
        if data.isEmpty {
            lastOutcome = ResponseOutcome(failure: "响应体为空（HTTP \(status.map(String.init) ?? "?")）",
                                          status: status, byteCount: 0)
            return ""
        }
        if let text = String(data: data, encoding: .utf8) {
            lastOutcome = ResponseOutcome(status: status, byteCount: data.count)
            return text
        }
        for encoding in Self.fallbackEncodings {
            if let text = String(data: data, encoding: encoding) {
                lastOutcome = ResponseOutcome(status: status, byteCount: data.count,
                                              preview: "非 UTF-8，已按 \(encoding) 解码")
                return text
            }
        }
        lastOutcome = ResponseOutcome(failure: "响应不是 UTF-8（\(data.count) 字节）",
                                      status: status, byteCount: data.count,
                                      preview: "前 48 字节 " + Self.hexPreview(data))
        return nil
    }

    func refreshToken() async -> String {
        guard let s = await getText("/api/webserver/token") else { return "" }
        guard let full = CPEXML(raw: s, isError: false).str("token") else { return "" }
        let t = full.count > 32 ? String(full.suffix(32)) : full
        token = t
        return t
    }

    func getText(_ path: String) async -> String? {
        guard let url = URL(string: path, relativeTo: base) else {
            lastOutcome = ResponseOutcome(failure: "无效的请求地址：\(path)")
            return nil
        }
        var req = URLRequest(url: url)
        let sid = sessionID
        if !sid.isEmpty {
            req.setValue("SessionID=\(sid)", forHTTPHeaderField: "Cookie")
        }
        do {
            let (data, resp) = try await session.data(for: req)
            if let http = resp as? HTTPURLResponse {
                adoptSessionID(from: http)
            }
            return decode(data, response: resp, error: nil)
        } catch {
            return decode(Data(), response: nil, error: error)
        }
    }

    func postText(_ path: String, body: String, withToken: Bool = true) async -> String? {
        await postGate.acquire()
        let result = await performPostText(path, body: body, withToken: withToken)
        await postGate.release()
        return result
    }

    private func performPostText(_ path: String, body: String, withToken: Bool) async -> String? {
        guard let url = URL(string: path, relativeTo: base) else {
            lastOutcome = ResponseOutcome(failure: "无效的请求地址：\(path)")
            return nil
        }
        var activeToken = ""
        if withToken {
            // Gateway CSRF tokens are single-use: consume a freshly fetched
            // token (e.g. from login) or fetch a new one, then clear it.
            if token.isEmpty {
                activeToken = await refreshToken()
            } else {
                activeToken = token
            }
            token = ""
        }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.httpBody = body.data(using: .utf8)
        req.setValue("application/x-www-form-urlencoded; charset=UTF-8",
                     forHTTPHeaderField: "Content-Type")
        let sid = sessionID
        if !sid.isEmpty {
            req.setValue("SessionID=\(sid)", forHTTPHeaderField: "Cookie")
        }
        if withToken && !activeToken.isEmpty {
            req.setValue(activeToken, forHTTPHeaderField: "__RequestVerificationToken")
        }
        do {
            let (data, resp) = try await session.data(for: req)
            if let http = resp as? HTTPURLResponse {
                adoptSessionID(from: http)
            }
            return decode(data, response: resp, error: nil)
        } catch {
            return decode(Data(), response: nil, error: error)
        }
    }

    // MARK: Login & Logout

    struct LoginResult {
        var ok: Bool
        var code: String?
        var stage: String?
    }

    /// Full SCRAM-SHA256 login on an isolated native session.
    func login(user: String, password: String) async -> LoginResult {
        // 0) Establish a clean, isolated SessionID directly from the gateway.
        if sessionID.isEmpty {
            guard await bootstrap() else {
                return LoginResult(ok: false, code: "nocookie", stage: "bootstrap")
            }
        }

        // 1) Check login state & lock status.
        if let st = await getText("/api/user/state-login") {
            let x = CPEXML(raw: st, isError: false)
            if x.str("State") == "0" { return LoginResult(ok: true, code: nil, stage: "already") }
            if let lock = x.str("lockstatus"), lock != "0" {
                return LoginResult(ok: false, code: "108007",
                                   stage: "剩余 " + (x.str("remainwaittime") ?? "?") + " 分钟")
            }
        }

        // 2) Fetch a fresh token immediately before each challenge_login POST.
        //    Backoff and session re-bootstrap happen BEFORE fetching the token,
        //    never between token fetch and POST.
        var nonce = ""
        var cx = CPEXML(raw: "", isError: false)

        for attempt in 0..<3 {
            if attempt > 0 {
                try? await Task.sleep(nanoseconds: 350_000_000)
                if attempt == 2 {
                    _ = await bootstrap()
                }
            }
            _ = await refreshToken()
            nonce = Self.randomHex(32)
            let body = "<request><username>\(CPEXML.escape(user))</username>"
                + "<firstnonce>\(nonce)</firstnonce><mode>1</mode></request>"
            guard let resp = await postText("/api/user/challenge_login", body: body) else {
                return LoginResult(ok: false, code: nil, stage: "network")
            }
            cx = CPEXML(raw: resp, isError: false)
            if cx.str("salt") != nil { break }
            if cx.str("code") != "125003" { break }
        }

        // servernonce must be the XML-DECODED value, exactly like the CSRF token:
        // the firmware escapes "/" as &#x2F; and compares decoded text. Hashing the
        // escaped form (69 chars instead of 64) makes the proof mismatch, and the
        // gateway answers 108006 "wrong password" even though the password is right.
        guard let salt = cx.str("salt"),
              let iterStr = cx.str("iterations"),
              let srv = cx.str("servernonce") else {
            return LoginResult(ok: false, code: cx.str("code"), stage: "challenge")
        }
        let iters = Int(iterStr) ?? 1000

        // 3) Compute SCRAM proof and submit immediately with a fresh token.
        let authMsg = "\(nonce),\(srv),\(srv)"
        guard let proof = HWScram.proof(password: password, saltHex: salt,
                                        iterations: iters, authMessage: authMsg) else {
            return LoginResult(ok: false, code: nil, stage: "scram")
        }
        _ = await refreshToken()
        let authBody = "<request><clientproof>\(proof)</clientproof>"
            + "<finalnonce>\(CPEXML.escape(srv))</finalnonce></request>"
        let auth = await postText("/api/user/authentication_login", body: authBody) ?? ""

        // 4) Verify login state.
        let st2 = await getText("/api/user/state-login") ?? ""
        let state = CPEXML(raw: st2, isError: false)
        let ok = state.str("State") == "0"

        // A rejected proof may also be the last drop that trips the gateway lock;
        // report that instead of another "wrong password".
        if !ok, let lock = state.str("lockstatus"), lock != "0" {
            return LoginResult(ok: false, code: "108007",
                               stage: "剩余 " + (state.str("remainwaittime") ?? "?") + " 分钟")
        }
        return LoginResult(ok: ok,
                           code: ok ? nil : CPEXML(raw: auth, isError: false).str("code"),
                           stage: "auth")
    }

    func logout() async {
        guard !sessionID.isEmpty else { return }
        _ = await postText("/api/user/logout", body: "<request><Logout>1</Logout></request>")
        sessionID = ""
        token = ""
    }

    static func randomHex(_ bytes: Int) -> String {
        var d = Data(count: bytes)
        let status = d.withUnsafeMutableBytes { raw -> Int32 in
            guard let base = raw.baseAddress else { return errSecParam }
            return SecRandomCopyBytes(kSecRandomDefault, bytes, base)
        }
        guard status == errSecSuccess else {
            // Never fall back to an all-zero nonce.
            var fallback = ""
            while fallback.count < bytes * 2 {
                fallback += UUID().uuidString
                    .replacingOccurrences(of: "-", with: "")
                    .lowercased()
            }
            return String(fallback.prefix(bytes * 2))
        }
        return d.hexString
    }
}
