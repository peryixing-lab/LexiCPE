//
//  HWScram.swift
//  LexiCPE
//
//  SCRAM-SHA256 helpers for the Huawei gateway login handshake, implemented
//  natively with CryptoKit. No WebView or WebCrypto is involved.
//

import Foundation
import CryptoKit

// MARK: - SCRAM helpers

enum HWScram {

    /// pbkdf2(HMAC-SHA256) -> ClientKey/StoredKey -> proof, all hex.
    static func proof(password: String,
                      saltHex: String,
                      iterations: Int,
                      authMessage: String) -> String? {
        guard let salt = Data(hexString: saltHex) else { return nil }
        let pw = Data(password.utf8)
        let key = pbkdf2SHA256(password: pw, salt: salt, iterations: iterations, keyLength: 32)

        // firmware: A(e,t) = HMAC(key = t, msg = hexToBytes(e))  → t is the KEY
        let clientKey = hmac(key: Data("Client Key".utf8), message: key)
        let storedKey = Data(SHA256.hash(data: clientKey))
        let sig = hmac(key: Data(authMessage.utf8), message: storedKey)
        let proofBytes = xor(clientKey, sig)
        return proofBytes.hexString
    }

    static func hmac(key: Data, message: Data) -> Data {
        let k = SymmetricKey(data: key)
        return Data(HMAC<SHA256>.authenticationCode(for: message, using: k))
    }

    static func xor(_ a: Data, _ b: Data) -> Data {
        Data(zip(a, b).map { $0 ^ $1 })
    }

    /// PBKDF2-HMAC-SHA256 (small, portable Swift implementation).
    static func pbkdf2SHA256(password: Data, salt: Data,
                             iterations: Int, keyLength: Int) -> Data {
        let prf = SymmetricKey(data: password)
        var derived = Data()
        var block: UInt32 = 1
        while derived.count < keyLength {
            var msg = salt
            msg.append(contentsOf: withUnsafeBytes(of: block.bigEndian) { Array($0) })
            var u = Data(HMAC<SHA256>.authenticationCode(for: msg, using: prf))
            var t = u
            if iterations > 1 {
                for _ in 1..<iterations {
                    u = Data(HMAC<SHA256>.authenticationCode(for: u, using: prf))
                    t = xor(t, u)
                }
            }
            derived.append(t)
            block += 1
        }
        return derived.prefix(keyLength)
    }
}

// MARK: - Data helpers

extension Data {
    init?(hexString: String) {
        let s = hexString.trimmingCharacters(in: .whitespacesAndNewlines)
        guard s.count % 2 == 0 else { return nil }
        var d = Data(capacity: s.count / 2)
        var i = s.startIndex
        while i < s.endIndex {
            let j = s.index(i, offsetBy: 2)
            guard let b = UInt8(s[i..<j], radix: 16) else { return nil }
            d.append(b)
            i = j
        }
        self = d
    }

    var hexString: String {
        map { String(format: "%02x", $0) }.joined()
    }
}
