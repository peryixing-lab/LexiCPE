//
//  HostNameResolver.swift
//  LexiCPE
//
//  Repairs the garbled host names the gateway produces when it mixes GBK and UTF-8
//  fragments, and lets the user assign a local alias per MAC address.
//

import Foundation

enum HostNameResolver {

    static let aliasKey = "cpe.hostAliases"

    // MARK: Sanitising

    /// Removes control characters and U+FFFD, repairs truncated "…acBook / …Phone / …Pad"
    /// fragments, and falls back to a MAC-based placeholder for an empty name.
    static func sanitize(raw: String, mac: String) -> String {
        var text = ""
        for scalar in raw.unicodeScalars {
            if scalar.value == 0xFFFD { continue }
            if CharacterSet.controlCharacters.contains(scalar) { continue }
            text.unicodeScalars.append(scalar)
        }
        text = text.replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)

        if let regex = garbledRegex, !text.isEmpty {
            let source = text as NSString
            let matches = regex.matches(in: text, range: NSRange(location: 0, length: source.length))
            if !matches.isEmpty {
                let mutable = NSMutableString(string: text)
                for match in matches.reversed() {
                    guard match.numberOfRanges >= 3,
                          let modelRange = Range(match.range(at: 2), in: text) else { continue }
                    let token = String(text[modelRange]).lowercased()
                    let model: String
                    if token.hasPrefix("ac") { model = "MacBook" }
                    else if token.hasPrefix("phone") { model = "iPhone" }
                    else { model = "iPad" }
                    mutable.replaceCharacters(in: match.range, with: " 的 \(model)")
                }
                text = (mutable as String)
                    .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
                    .trimmingCharacters(in: .whitespacesAndNewlines)
            }
        }

        if text.isEmpty {
            let suffix = mac.isEmpty ? "----" : String(mac.suffix(5))
            return "未知设备 (\(suffix))"
        }
        return text
    }

    private static let garbledRegex = try? NSRegularExpression(
        pattern: "([\u{4E00}-\u{9FFF}]{1,3})\\s*(acBook|Phone|Pad)",
        options: [.caseInsensitive])

    // MARK: Aliases

    /// Stable identity for an alias: MAC when present, otherwise the IP.
    static func key(mac: String, ip: String) -> String {
        let normalized = mac.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return normalized.isEmpty ? "ip:\(ip)" : normalized
    }

    static func aliases(defaults: UserDefaults = .standard) -> [String: String] {
        guard let data = defaults.data(forKey: aliasKey),
              let map = try? JSONDecoder().decode([String: String].self, from: data) else { return [:] }
        return map
    }

    static func alias(for key: String, defaults: UserDefaults = .standard) -> String? {
        aliases(defaults: defaults)[key]
    }

    @discardableResult
    static func setAlias(_ alias: String?, for key: String, defaults: UserDefaults = .standard) -> Bool {
        var map = aliases(defaults: defaults)
        let trimmed = (alias ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            map.removeValue(forKey: key)
        } else {
            map[key] = trimmed
        }
        guard let data = try? JSONEncoder().encode(map) else { return false }
        defaults.set(data, forKey: aliasKey)
        return true
    }

    /// Alias first, then the sanitised gateway name.
    static func displayName(raw: String, mac: String, ip: String,
                            defaults: UserDefaults = .standard) -> String {
        let id = key(mac: mac, ip: ip)
        if let alias = alias(for: id, defaults: defaults), !alias.isEmpty { return alias }
        return sanitize(raw: raw, mac: mac)
    }
}
