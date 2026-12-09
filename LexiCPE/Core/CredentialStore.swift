//
//  CredentialStore.swift
//  LexiCPE
//
//  Local storage for the gateway admin password.
//
//  This used to be the login keychain. The app is ad-hoc signed, so every build
//  has a different code identity, and macOS kept asking for the login password
//  before it would hand back an item created by an earlier build. The keychain
//  was therefore removed entirely.
//
//  The password now lives in a JSON file inside Application Support, readable
//  and writable only by the current user (0644 is narrowed to 0600 on write).
//  The trade-off is explicit: the file is not encrypted, so any process running
//  as this user can read it. It only ever holds one LAN gateway admin password.
//

import Foundation

enum CredentialError: Error, CustomStringConvertible {
    case writeFailed
    case unreadable

    var description: String {
        switch self {
        case .writeFailed: return "凭据文件写入失败"
        case .unreadable: return "凭据文件无法解析"
        }
    }
}

struct CredentialStore {

    let service: String
    let fileURL: URL

    /// - Parameters:
    ///   - service: namespace for the credentials file, e.g. "com.huaweicpe.ultra.cpe".
    ///   - directory: override for tests; defaults to ~/Library/Application Support/LexiCPE.
    init(service: String, directory: URL? = nil) {
        self.service = service
        let dir: URL
        if let directory {
            dir = directory
        } else {
            let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
                ?? URL(fileURLWithPath: NSTemporaryDirectory())
            dir = base.appendingPathComponent("LexiCPE", isDirectory: true)
        }
        self.fileURL = dir.appendingPathComponent("\(service).json")
    }

    /// Normalised account key for one gateway + user pair.
    static func account(host: String, user: String) -> String {
        let h = host.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let u = user.trimmingCharacters(in: .whitespacesAndNewlines)
        return "\(h)|\(u)"
    }

    // MARK: CRUD

    func set(_ value: String, account: String) throws {
        var map = load()
        map[account] = value
        try save(map)
    }

    func get(account: String) throws -> String? {
        load()[account]
    }

    func delete(account: String) throws {
        var map = load()
        guard map.removeValue(forKey: account) != nil else { return }
        try save(map)
    }

    // MARK: Migration

    /// One-time migration: move a legacy plaintext UserDefaults value into the
    /// credentials file, then delete the plaintext key.
    ///
    /// Returns true when a value was actually migrated. An existing entry wins,
    /// and the plaintext key is still removed.
    @discardableResult
    func migrateFromUserDefaults(key: String,
                                 account: String,
                                 defaults: UserDefaults = .standard) -> Bool {
        guard let legacy = defaults.string(forKey: key), !legacy.isEmpty else { return false }

        if let existing = load()[account], !existing.isEmpty {
            defaults.removeObject(forKey: key)
            return false
        }

        do {
            try set(legacy, account: account)
        } catch {
            // Keep the plaintext key so the user is not locked out; the next
            // launch retries the migration.
            return false
        }
        defaults.removeObject(forKey: key)
        return true
    }

    // MARK: File

    private func load() -> [String: String] {
        guard let data = try? Data(contentsOf: fileURL) else { return [:] }
        return (try? JSONDecoder().decode([String: String].self, from: data)) ?? [:]
    }

    private func save(_ map: [String: String]) throws {
        let dir = fileURL.deletingLastPathComponent()
        if !FileManager.default.fileExists(atPath: dir.path) {
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? encoder.encode(map) else { throw CredentialError.unreadable }
        do {
            try data.write(to: fileURL, options: .atomic)
            try? FileManager.default.setAttributes([.posixPermissions: 0o600],
                                                  ofItemAtPath: fileURL.path)
        } catch {
            throw CredentialError.writeFailed
        }
    }
}
