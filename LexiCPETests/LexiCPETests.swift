//
//  LexiCPETests.swift
//  LexiCPETests
//
//  Unit tests for the pure gateway logic: SCRAM/PBKDF2, hex helpers, XML
//  parsing, local credential storage and display formatting. No gateway hardware and
//  no network access are required.
//
//  Crypto expectations were generated with an independent Python
//  implementation (hashlib.pbkdf2_hmac + hmac), not with the code under test.
//

import XCTest
@testable import LexiCPE

// MARK: - Pipeline

final class LexiCPEPipelineTests: XCTestCase {

    func testPipelineRuns() {
        XCTAssertTrue(true)
    }
}

// MARK: - SCRAM / PBKDF2

final class HWScramTests: XCTestCase {

    func testPBKDF2SHA256Vectors() {
        let pw = Data("password".utf8)
        let salt = Data("salt".utf8)

        XCTAssertEqual(
            HWScram.pbkdf2SHA256(password: pw, salt: salt, iterations: 1, keyLength: 32).hexString,
            "120fb6cffcf8b32c43e7225256c4f837a86548c92ccc35480805987cb70be17b")

        XCTAssertEqual(
            HWScram.pbkdf2SHA256(password: pw, salt: salt, iterations: 4096, keyLength: 32).hexString,
            "c5e478d59288c841aa530db6845c4c8d962893a001ce4e11a4963873aa98134a")

        // Two blocks: exercises the block counter loop.
        XCTAssertEqual(
            HWScram.pbkdf2SHA256(password: pw, salt: salt, iterations: 2, keyLength: 64).hexString,
            "ae4d0c95af6b46d32d0adff928f06dd02a303f8ef3c251dfd6e2d85a95474c43" +
            "830651afcb5c862f0b249bd031f7a67520d136470f5ec271ece91c07773253d9")

        XCTAssertEqual(
            HWScram.pbkdf2SHA256(password: Data(), salt: Data(), iterations: 1, keyLength: 32).hexString,
            "f7ce0b653d2d72a4108cf5abe912ffdd777616dbbb27a70e8204f3ae2d0f6fad")
    }

    func testProofVectors() {
        XCTAssertEqual(
            HWScram.proof(password: "P@ssw0rd", saltHex: "0102030405060708",
                          iterations: 1000, authMessage: "abc,def,def"),
            "811f1c875927100511cb8f4cc1f6527d2967c139c832c03d40aabfea1daab405")

        XCTAssertEqual(
            HWScram.proof(password: "admin", saltHex: "aabbccdd",
                          iterations: 1, authMessage: "n1,srv,srv"),
            "4b5b1f8db81cfc4344b49b3d3952d25f9a7e680b2b402dd88b6ed6d1c1066718")
    }

    func testProofRejectsMalformedSalt() {
        XCTAssertNil(HWScram.proof(password: "x", saltHex: "abc",
                                   iterations: 1, authMessage: "a"))
        XCTAssertNil(HWScram.proof(password: "x", saltHex: "zz",
                                   iterations: 1, authMessage: "a"))
    }
}

// MARK: - Hex helpers

final class HexDataTests: XCTestCase {

    func testRoundTrip() {
        XCTAssertEqual(Data(hexString: "00ff10")?.hexString, "00ff10")
        XCTAssertEqual(Data(hexString: "  0a0B  ")?.hexString, "0a0b")
        XCTAssertEqual(Data([0xde, 0xad]).hexString, "dead")
    }

    func testEmptyInput() {
        XCTAssertEqual(Data(hexString: "")?.count, 0)
    }

    func testInvalidInput() {
        XCTAssertNil(Data(hexString: "abc"))
        XCTAssertNil(Data(hexString: "zz"))
        XCTAssertNil(Data(hexString: "0g"))
    }
}

// MARK: - XML

final class CPEXMLTests: XCTestCase {

    private func doc(_ s: String) -> CPEXML {
        CPEXML(raw: s, isError: false)
    }

    func testScalarAccessors() {
        let x = doc("""
        <?xml version="1.0" encoding="UTF-8"?>
        <response>
          <State>0</State>
          <Username>admin</Username>
          <Count>42</Count>
          <Ratio>1.5</Ratio>
        </response>
        """)

        XCTAssertEqual(x.str("State"), "0")
        XCTAssertEqual(x.str("Username"), "admin")
        XCTAssertEqual(x.int("Count"), 42)
        XCTAssertEqual(x.double("Ratio"), 1.5)
        XCTAssertTrue(x.exists("Username"))
        XCTAssertFalse(x.exists("Missing"))
        XCTAssertNil(x.str("Missing"))
        XCTAssertNil(x.int("Username"))
    }

    func testEntitiesAreDecodedByStr() {
        let x = doc("<response><Name>a&amp;b</Name><Path>x&#x2F;y</Path></response>")
        XCTAssertEqual(x.str("Name"), "a&b")
        XCTAssertEqual(x.str("Path"), "x/y")
    }

    func testRawStrKeepsEntities() {
        let x = doc("<response><servernonce>ab&#x2B;cd&#x2F;ef=</servernonce></response>")
        XCTAssertEqual(x.rawStr("servernonce"), "ab&#x2B;cd&#x2F;ef=")
        XCTAssertEqual(x.str("servernonce"), "ab+cd/ef=")
    }

    /// Regression: the SCRAM proof must be built from the DECODED nonce.
    ///
    /// The firmware escapes "/" as &#x2F;, so the raw form is 5 characters longer.
    /// Hashing the raw form makes the proof mismatch and the gateway answers
    /// 108006 "wrong password" even though the password is correct — which is
    /// what happened on roughly one handshake in three.
    func testServerNonceMustBeDecodedForScram() {
        let hex = String(repeating: "a", count: 32)
        let b64 = "Mt1oA6BRVpoHDx8fqvIRMYMLpyRBh7L/"
        let escaped = b64.replacingOccurrences(of: "/", with: "&#x2F;")
        let x = doc("<response><servernonce>\(hex)\(escaped)</servernonce><salt>43aa</salt><iterations>1000</iterations></response>")

        XCTAssertEqual(x.str("servernonce")?.count, 64)
        XCTAssertEqual(x.rawStr("servernonce")?.count, 69)
        XCTAssertFalse(x.str("servernonce")?.contains("&#x2F;") ?? true)
    }

    func testChildren() {
        let x = doc("""
        <response>
          <Message><Index>1</Index><Content>SGVsbG8=</Content><Smstat>0</Smstat></Message>
          <Message><Index>2</Index><Content>V29ybGQ=</Content><Smstat>1</Smstat></Message>
        </response>
        """)

        let messages = x.children("Message")
        XCTAssertEqual(messages.count, 2)
        XCTAssertEqual(messages[0].str("Index"), "1")
        XCTAssertEqual(messages[0].str("Content"), "SGVsbG8=")
        XCTAssertEqual(messages[1].str("Smstat"), "1")
        XCTAssertEqual(x.children("Missing").count, 0)
    }

    /// Regression: the gateway wraps the list in `<Messages>`, so a direct-children lookup
    /// returned nothing and the inbox rendered empty even though the response was fine.
    func testChildrenInsideWrapperElement() {
        let x = doc("""
        <response>
          <Count>2</Count>
          <Messages>
            <Message><Index>1</Index><Content>SGVsbG8=</Content><Smstat>0</Smstat></Message>
            <Message><Index>2</Index><Content>V29ybGQ=</Content><Smstat>1</Smstat></Message>
          </Messages>
        </response>
        """)

        let messages = x.children("Message")
        XCTAssertEqual(messages.count, 2)
        XCTAssertEqual(messages[0].str("Index"), "1")
        XCTAssertEqual(messages[0].str("Content"), "SGVsbG8=")
        XCTAssertEqual(messages[1].str("Smstat"), "1")
    }

    func testHostBlocksInsideWrapperElement() {
        let x = doc("""
        <response>
          <Hosts>
            <Host><HostName>phone</HostName><ActualName>My Phone</ActualName>
                  <IpAddress>192.168.8.100</IpAddress><MacAddress>aa:bb</MacAddress>
                  <InterfaceType>Ethernet</InterfaceType><Active>1</Active>
                  <AssociatedTime>120</AssociatedTime></Host>
          </Hosts>
        </response>
        """)

        let hosts = x.hostBlocks
        XCTAssertEqual(hosts.count, 1)
        XCTAssertEqual(hosts[0]["IpAddress"], "192.168.8.100")
        XCTAssertEqual(hosts[0]["ActualName"], "My Phone")
    }

    func testSubDocumentHasNoRawText() {
        let x = doc("<response><Message><Index>1</Index></Message></response>")
        let sub = x.children("Message")[0]
        XCTAssertEqual(sub.str("Index"), "1")
        XCTAssertNil(sub.rawStr("Index"))
    }

    func testNestedSameNameTags() {
        let x = doc("<response><Cell><Band>N78</Band><Cell><Band>N41</Band></Cell></Cell></response>")
        let cells = x.children("Cell")
        XCTAssertEqual(cells.count, 1)
        XCTAssertEqual(cells[0].str("Band"), "N78")
    }

    func testHostBlocks() {
        let x = doc("""
        <response>
          <Host><HostName>phone</HostName><ActualName>My Phone</ActualName>
                <IpAddress>192.168.8.100</IpAddress><MacAddress>aa:bb</MacAddress>
                <InterfaceType>Ethernet</InterfaceType><Active>1</Active>
                <AssociatedTime>120</AssociatedTime><AssociatedSsid></AssociatedSsid></Host>
          <Host><HostName>tv</HostName><ActualName></ActualName>
                <IpAddress>192.168.8.101</IpAddress><MacAddress>cc:dd</MacAddress>
                <InterfaceType>WiFi</InterfaceType><Active>0</Active>
                <AssociatedTime>0</AssociatedTime><AssociatedSsid>home</AssociatedSsid></Host>
        </response>
        """)

        let hosts = x.hostBlocks
        XCTAssertEqual(hosts.count, 2)
        XCTAssertEqual(hosts[0]["IpAddress"], "192.168.8.100")
        XCTAssertEqual(hosts[0]["ActualName"], "My Phone")
        XCTAssertEqual(hosts[0]["Active"], "1")
        XCTAssertEqual(hosts[1]["ActualName"], "")
        XCTAssertEqual(hosts[1]["AssociatedSsid"], "home")
    }

    func testMalformedInputFallsBackToLegacyScan() {
        // Unclosed root element: XMLParser rejects it, the legacy scan rescues it.
        let x = doc("<response><State>0</State>")
        XCTAssertEqual(x.str("State"), "0")
        XCTAssertTrue(x.exists("State"))

        // The legacy scan only decodes five entities, so &amp; stays literal.
        let y = doc("<response><Name>a&amp;b</Name>")
        XCTAssertEqual(y.str("Name"), "a&amp;b")
    }

    func testEmptyDocument() {
        let x = doc("")
        XCTAssertNil(x.str("State"))
        XCTAssertFalse(x.exists("State"))
        XCTAssertEqual(x.children("Message").count, 0)
    }

    func testEscapeRoundTrip() {
        let rawUser = "a&b<admin>"
        let escaped = CPEXML.escape(rawUser)
        XCTAssertEqual(escaped, "a&amp;b&lt;admin&gt;")
        XCTAssertEqual(doc("<request><username>\(escaped)</username></request>").str("username"), rawUser)

        let nonce = "abcdef0123456789Mt1oA6BRVpoHDx8fqvIRMYMLpyRBh7L/+="
        XCTAssertEqual(CPEXML.escape(nonce), nonce)
        XCTAssertEqual(CPEXML.escape("+8613800138000"), "+8613800138000")
    }
}

// MARK: - Credential storage

final class CredentialStoreTests: XCTestCase {

    private var tempDir: URL!

    override func setUpWithError() throws {
        tempDir = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("lexicpe-creds-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        if let tempDir { try? FileManager.default.removeItem(at: tempDir) }
    }

    private func uniqueService() -> String {
        "com.huaweicpe.ultra.tests.\(UUID().uuidString)"
    }

    private func makeStore() -> CredentialStore {
        CredentialStore(service: uniqueService(), directory: tempDir)
    }

    func testAccountNormalisation() {
        XCTAssertEqual(CredentialStore.account(host: " 192.168.8.1 ", user: " admin "),
                       "192.168.8.1|admin")
        XCTAssertEqual(CredentialStore.account(host: "CPE.Local", user: "Admin"),
                       "cpe.local|Admin")
    }

    func testRoundTrip() throws {
        let store = makeStore()
        let account = "192.168.8.1|admin"

        XCTAssertNil(try store.get(account: account))

        try store.set("s3cret", account: account)
        XCTAssertEqual(try store.get(account: account), "s3cret")

        try store.set("updated", account: account)
        XCTAssertEqual(try store.get(account: account), "updated")

        try store.delete(account: account)
        XCTAssertNil(try store.get(account: account))

        // Deleting a missing entry is not an error.
        XCTAssertNoThrow(try store.delete(account: account))
    }

    /// The credentials file holds a plaintext password, so it must stay owner-only.
    func testCredentialsFileIsOwnerOnly() throws {
        let store = makeStore()
        try store.set("s3cret", account: "192.168.8.1|admin")

        let attrs = try FileManager.default.attributesOfItem(atPath: store.fileURL.path)
        let perms = try XCTUnwrap(attrs[.posixPermissions] as? NSNumber)
        XCTAssertEqual(perms.intValue & 0o777, 0o600)
    }

    func testMigrateFromUserDefaults() throws {
        let suite = uniqueService()
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        let store = makeStore()
        let account = "192.168.8.1|admin"

        defaults.set("legacy-pw", forKey: "cpe.password")
        XCTAssertTrue(store.migrateFromUserDefaults(key: "cpe.password",
                                                   account: account,
                                                   defaults: defaults))
        XCTAssertEqual(try store.get(account: account), "legacy-pw")
        XCTAssertNil(defaults.string(forKey: "cpe.password"))

        // Nothing left to migrate.
        XCTAssertFalse(store.migrateFromUserDefaults(key: "cpe.password",
                                                    account: account,
                                                    defaults: defaults))

        // An existing entry wins, and the plaintext key is still removed.
        defaults.set("other", forKey: "cpe.password")
        XCTAssertFalse(store.migrateFromUserDefaults(key: "cpe.password",
                                                    account: account,
                                                    defaults: defaults))
        XCTAssertEqual(try store.get(account: account), "legacy-pw")
        XCTAssertNil(defaults.string(forKey: "cpe.password"))
    }
}

// MARK: - Formatting

final class FmtTests: XCTestCase {

    func testBytes() {
        XCTAssertEqual(Fmt.bytes(0), "0 B")
        XCTAssertEqual(Fmt.bytes(1023), "1023 B")
        XCTAssertEqual(Fmt.bytes(1024), "1 KB")
        XCTAssertEqual(Fmt.bytes(1_048_576), "1.0 MB")
        XCTAssertEqual(Fmt.bytes(1_073_741_824), "1.00 GB")
        XCTAssertEqual(Fmt.bytes(1_099_511_627_776), "1.00 TB")
    }

    func testRate() {
        XCTAssertEqual(Fmt.rate(512), "512 B/s")
        XCTAssertEqual(Fmt.rate(1024), "1 KB/s")
        XCTAssertEqual(Fmt.rate(1_048_576), "1.00 MB/s")

        XCTAssertEqual(Fmt.rateValue(1_048_576), "1.0")
        XCTAssertEqual(Fmt.rateUnit(1_048_576), "MB/s")
        XCTAssertEqual(Fmt.rateValue(2048), "2")
        XCTAssertEqual(Fmt.rateUnit(2048), "KB/s")
        XCTAssertEqual(Fmt.rateValue(512), "512")
        XCTAssertEqual(Fmt.rateUnit(512), "B/s")

        let mb = Fmt.rateDetailed(2_537_553)
        XCTAssertEqual(mb.value, "2.42")
        XCTAssertEqual(mb.unit, "MB/s")
        let kb = Fmt.rateDetailed(428_032)
        XCTAssertEqual(kb.value, "418")
        XCTAssertEqual(kb.unit, "KB/s")
        let b = Fmt.rateDetailed(512)
        XCTAssertEqual(b.value, "512")
        XCTAssertEqual(b.unit, "B/s")
    }

    func testDuration() {
        XCTAssertEqual(Fmt.duration(59), "0分")
        XCTAssertEqual(Fmt.duration(90), "1分")
        XCTAssertEqual(Fmt.duration(3660), "1小时 1分")
        XCTAssertEqual(Fmt.duration(90000), "1天 1小时")
    }

    func testMCSStripsGatewayIdentifier() {
        XCTAssertEqual(Fmt.mcs("NRmcsUpCarrier1:24"), "24")
        XCTAssertEqual(Fmt.mcs("NRmcsDownCarrier1Code: 20"), "20")
        XCTAssertEqual(Fmt.mcs(" 16 "), "16")
        XCTAssertEqual(Fmt.mcs("-"), "-")
        XCTAssertEqual(Fmt.mcs(""), "-")
        XCTAssertEqual(Fmt.mcs("NRmcsDownCarrier1Code:NRmcsDownCarrier1=16"), "16")
        XCTAssertEqual(Fmt.mcs("NRmcsDownCarrier1Code"), "-")
        XCTAssertEqual(Fmt.mcs("NRmcsDownCarrier1Code:NRmcsDownCarrier1Code0"), "-")
        XCTAssertEqual(Fmt.mcs("256QAM"), "256QAM")
        XCTAssertEqual(Fmt.mcs("QPSK"), "QPSK")
    }
}
// MARK: - SMS content decoding

final class SMSContentTests: XCTestCase {

    private func b64(_ s: String) -> String { Data(s.utf8).base64EncodedString() }

    func testDecodesAscii() {
        XCTAssertEqual(SMSView.decodeB64(b64("Hello, world!")), "Hello, world!")
    }

    /// Regression: the old character whitelist rejected full-width CJK punctuation, so an
    /// ordinary Chinese message rendered as its raw base64 string.
    func testDecodesChineseWithFullWidthPunctuation() {
        let text = "你好，世界！明天见。"
        XCTAssertEqual(SMSView.decodeB64(b64(text)), text)
    }

    func testDecodesEmoji() {
        let text = "收到啦 🎉✅"
        XCTAssertEqual(SMSView.decodeB64(b64(text)), text)
    }

    func testKeepsPlainTextThatIsNotBase64() {
        XCTAssertEqual(SMSView.decodeB64("明文短信"), "明文短信")
    }

    func testRejectsBinaryPayload() {
        // Decodes cleanly, but the result is control bytes and must not be shown as text.
        let control = Data([0x01, 0x02, 0x03, 0x04]).base64EncodedString()
        XCTAssertEqual(SMSView.decodeB64(control), control)
    }
}

// MARK: - Release checksum

final class ReleaseChecksumTests: XCTestCase {

    private func makeRelease(body: String?,
                             tagName: String = "v1.4.0",
                             assetName: String = "LexiCPE-1.4.0-macOS.zip") throws -> ReleaseInfo {
        let json: [String: Any] = [
            "id": 1,
            "tag_name": tagName,
            "name": tagName,
            "body": body ?? NSNull(),
            "html_url": "https://example.invalid",
            "published_at": "2026-01-01T00:00:00Z",
            "assets": [[
                "name": assetName,
                "browser_download_url": "https://example.invalid/a.zip",
                "size": 10
            ]]
        ]
        let data = try JSONSerialization.data(withJSONObject: json)
        return try JSONDecoder().decode(ReleaseInfo.self, from: data)
    }

    private let hex = "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad"

    func testLabelledChecksum() throws {
        let r = try makeRelease(body: "更新内容\n\nSHA256(LexiCPE-1.4.0-macOS.zip): \(hex)")
        XCTAssertEqual(r.expectedSHA256(forAsset: "LexiCPE-1.4.0-macOS.zip"), hex)
    }

    func testLabelledChecksumIsCaseInsensitive() throws {
        let r = try makeRelease(body: "SHA256(lexicpe-1.4.0-macos.zip): \(hex.uppercased())")
        XCTAssertEqual(r.expectedSHA256(forAsset: "LexiCPE-1.4.0-macOS.zip"), hex)
    }

    func testUnlabelledChecksum() throws {
        let r = try makeRelease(body: "SHA256: \(hex)")
        XCTAssertEqual(r.expectedSHA256(forAsset: "LexiCPE-1.4.0-macOS.zip"), hex)
    }

    func testChecksumForAnotherAssetIsIgnored() throws {
        let r = try makeRelease(body: "SHA256(other.zip): \(hex)")
        XCTAssertNil(r.expectedSHA256(forAsset: "LexiCPE-1.4.0-macOS.zip"))
    }

    func testMissingOrMalformedChecksum() throws {
        XCTAssertNil(try makeRelease(body: "no checksum here")
                     .expectedSHA256(forAsset: "LexiCPE-1.4.0-macOS.zip"))
        XCTAssertNil(try makeRelease(body: "SHA256: \(hex.dropLast())")
                     .expectedSHA256(forAsset: "LexiCPE-1.4.0-macOS.zip"))
        XCTAssertNil(try makeRelease(body: "SHA256: nothex")
                     .expectedSHA256(forAsset: "LexiCPE-1.4.0-macOS.zip"))
        XCTAssertNil(try makeRelease(body: nil).expectedSHA256(forAsset: "LexiCPE-1.4.0-macOS.zip"))
    }

    @MainActor
    func testFileSHA256() throws {
        let tmp = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: tmp) }
        try Data("abc".utf8).write(to: tmp)
        XCTAssertEqual(try UpdateManager.sha256(of: tmp), hex)
    }

    @MainActor
    func testVersionAndBuildComparison() throws {
        let sameVerNewerBuild = try makeRelease(body: nil, tagName: "v1.4.0+12")
        XCTAssertEqual(sameVerNewerBuild.version, "1.4.0")
        XCTAssertEqual(UpdateManager.buildOf(sameVerNewerBuild), 12)
        XCTAssertTrue(UpdateManager.hasUpdate(release: sameVerNewerBuild, currentVersion: "1.4.0", currentBuild: "11"))
        XCTAssertFalse(UpdateManager.hasUpdate(release: sameVerNewerBuild, currentVersion: "1.4.0", currentBuild: "12"))

        let olderVerHigherBuild = try makeRelease(body: nil, tagName: "v1.3.9+99")
        XCTAssertFalse(UpdateManager.hasUpdate(release: olderVerHigherBuild, currentVersion: "1.4.0", currentBuild: "11"))

        let devTag = try makeRelease(body: nil, tagName: "V1.5.0-dev+2")
        XCTAssertEqual(devTag.version, "1.5.0-dev")
        XCTAssertTrue(UpdateManager.hasUpdate(release: devTag, currentVersion: "1.4.0", currentBuild: "11"))
    }
}

// MARK: - Design refactor

final class HostNameResolverTests: XCTestCase {
    private let suite = "HostNameResolverTests"
    private var defaults: UserDefaults!

    override func setUp() {
        super.setUp()
        defaults = UserDefaults(suiteName: suite)
        defaults.removePersistentDomain(forName: suite)
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suite)
        defaults = nil
        super.tearDown()
    }

    func testStripsControlCharactersAndReplacement() {
        let raw = "Mac\u{0007}Book\u{FFFD} Pro"
        XCTAssertEqual(HostNameResolver.sanitize(raw: raw, mac: "AA:BB:CC:DD:EE:FF"), "MacBook Pro")
    }

    func testRepairsTruncatedMacBook() {
        let fixed = HostNameResolver.sanitize(raw: "thousandmiles鑽凪 acBook Air",
                                              mac: "AA:BB:CC:DD:EE:FF")
        XCTAssertEqual(fixed, "thousandmiles 的 MacBook Air")
    }

    func testKeepsPlainChineseName() {
        XCTAssertEqual(HostNameResolver.sanitize(raw: "客厅路由器", mac: "AA:BB"), "客厅路由器")
    }

    func testEmptyNameFallsBackToMacSuffix() {
        XCTAssertEqual(HostNameResolver.sanitize(raw: "   ", mac: "AA:BB:CC:DD:EE:FF"),
                       "未知设备 (EE:FF)")
    }

    func testAliasWinsAndCanBeCleared() {
        let key = HostNameResolver.key(mac: "AA:BB", ip: "192.168.8.9")
        XCTAssertEqual(key, "aa:bb")
        XCTAssertTrue(HostNameResolver.setAlias("客厅 MacBook", for: key, defaults: defaults))
        XCTAssertEqual(HostNameResolver.displayName(raw: "garbled", mac: "AA:BB",
                                                     ip: "192.168.8.9", defaults: defaults),
                       "客厅 MacBook")
        XCTAssertTrue(HostNameResolver.setAlias("", for: key, defaults: defaults))
        XCTAssertNil(HostNameResolver.alias(for: key, defaults: defaults))
    }
}

final class GatewayErrorTests: XCTestCase {

    func testKnownCodeMapping() {
        let session = GatewayError.named("125002")
        XCTAssertEqual(session.code, "125002")
        XCTAssertTrue(session.retryable)
        XCTAssertTrue(session.needsRelogin)

        let locked = GatewayError.named("108007")
        XCTAssertFalse(locked.retryable)
        XCTAssertFalse(locked.needsRelogin)

        let token = GatewayError.named("125003")
        XCTAssertTrue(token.needsRelogin)
    }

    func testParsesErrorDocument() {
        let xml = CPEXML(raw: "<error><code>125002</code><message>denied</message></error>",
                         isError: true)
        let error = GatewayError.from(xml)
        XCTAssertEqual(error?.code, "125002")
        XCTAssertEqual(error?.detail, "denied")
    }

    func testIgnoresSuccessfulDocument() {
        let xml = CPEXML(raw: "<response><code>125002</code></response>", isError: false)
        XCTAssertNil(GatewayError.from(xml))
    }

    func testUnknownCodeFallsBack() {
        let error = GatewayError.named("999999")
        XCTAssertEqual(error.code, "999999")
        XCTAssertTrue(error.retryable)
        XCTAssertTrue(error.title.contains("999999"))
    }

    func testMissingCodeReplacesActualNewlines() {
        let xml = CPEXML(raw: "<error>\n<msg>a\r\nb\nc</msg>\n</error>", isError: true)
        let error = GatewayError.from(xml)
        XCTAssertEqual(error?.code, "unknown")
        XCTAssertFalse(error?.detail.contains("\n") ?? true)
        XCTAssertFalse(error?.detail.contains("\r") ?? true)
    }
}

final class RadioQualityTests: XCTestCase {

    func testRSRPLevelsAndPercent() {
        XCTAssertEqual(RadioQuality.evaluate("RSRP", value: -79).tone, .good)
        XCTAssertEqual(RadioQuality.evaluate("RSRP", value: -95).tone, .warn)
        XCTAssertEqual(RadioQuality.evaluate("RSRP", value: -110).tone, .bad)
        XCTAssertEqual(RadioQuality.evaluate("RSRP", value: -79).percent, 82, accuracy: 0.0001)
    }

    func testSINRAndRSRQThresholds() {
        XCTAssertEqual(RadioQuality.evaluate("SINR", value: 18).tone, .good)
        XCTAssertEqual(RadioQuality.evaluate("SINR", value: 8).tone, .warn)
        XCTAssertEqual(RadioQuality.evaluate("SINR", value: 0).tone, .bad)
        XCTAssertEqual(RadioQuality.evaluate("RSRQ", value: -8).tone, .good)
        XCTAssertEqual(RadioQuality.evaluate("RSRQ", value: -18).tone, .bad)
    }

    func testMissingValue() {
        let level = RadioQuality.evaluate("RSRP", value: nil)
        XCTAssertEqual(level.tone, .none)
        XCTAssertEqual(level.percent, 0)
        XCTAssertEqual(level.label, "无数据")
    }

    func testPercentClamping() {
        XCTAssertEqual(RadioQuality.evaluate("RSRP", value: -200).percent, 4)
        XCTAssertEqual(RadioQuality.evaluate("RSRP", value: 0).percent, 100)
    }
}

final class PollingPolicyTests: XCTestCase {

    func testForegroundAndBackgroundCadence() {
        XCTAssertEqual(PollingPolicy.interval(foreground: 1, active: true), 1)
        XCTAssertEqual(PollingPolicy.interval(foreground: 1, active: false), 5)
        XCTAssertEqual(PollingPolicy.interval(foreground: 0.1, active: true), 0.5)
        XCTAssertEqual(PollingPolicy.interval(foreground: 10, active: false), 10)
    }
}

final class RateSamplerTests: XCTestCase {

    func testFirstSampleDoesNotSpikeFromCumulativeCounters() {
        var sampler = RateSampler()
        let t0 = Date(timeIntervalSince1970: 1000)

        let first = sampler.sample(downloadTotal: 5_000_000_000,
                                   uploadTotal: 1_000_000_000,
                                   firmwareDownloadRate: 0,
                                   firmwareUploadRate: 0,
                                   at: t0)
        XCTAssertEqual(first.dlRate, 0)
        XCTAssertEqual(first.ulRate, 0)

        let second = sampler.sample(downloadTotal: 5_002_000_000,
                                    uploadTotal: 1_000_500_000,
                                    firmwareDownloadRate: 0,
                                    firmwareUploadRate: 0,
                                    at: t0.addingTimeInterval(2.0))
        XCTAssertEqual(second.dlRate, 1_000_000)
        XCTAssertEqual(second.ulRate, 250_000)

        // Firmware advertised rate takes precedence when positive.
        let third = sampler.sample(downloadTotal: 5_002_000_000,
                                   uploadTotal: 1_000_500_000,
                                   firmwareDownloadRate: 8_000_000,
                                   firmwareUploadRate: 512_000,
                                   at: t0.addingTimeInterval(3.0))
        XCTAssertEqual(third.dlRate, 8_000_000)
        XCTAssertEqual(third.ulRate, 512_000)

        // Counter reset clamps to zero instead of negative.
        let reset = sampler.sample(downloadTotal: 100,
                                   uploadTotal: 50,
                                   firmwareDownloadRate: 0,
                                   firmwareUploadRate: 0,
                                   at: t0.addingTimeInterval(4.0))
        XCTAssertEqual(reset.dlRate, 0)
        XCTAssertEqual(reset.ulRate, 0)

        // Resetting clears the baseline again.
        sampler.reset()
        let afterSignOut = sampler.sample(downloadTotal: 9_000_000_000,
                                          uploadTotal: 2_000_000_000,
                                          firmwareDownloadRate: 0,
                                          firmwareUploadRate: 0,
                                          at: t0.addingTimeInterval(10.0))
        XCTAssertEqual(afterSignOut.dlRate, 0)
        XCTAssertEqual(afterSignOut.ulRate, 0)
    }
}

final class AsyncSerialGateTests: XCTestCase {

    func testSerialisesOverlappingCallers() async {
        let gate = AsyncSerialGate()
        actor Tracker {
            var active = 0
            var peak = 0
            var completed = 0
            func enter() {
                active += 1
                peak = max(peak, active)
            }
            func leave() {
                active -= 1
                completed += 1
            }
        }
        let tracker = Tracker()

        await withTaskGroup(of: Void.self) { group in
            for _ in 0..<5 {
                group.addTask {
                    await gate.acquire()
                    await tracker.enter()
                    try? await Task.sleep(nanoseconds: 15_000_000)
                    await tracker.leave()
                    await gate.release()
                }
            }
        }

        let peak = await tracker.peak
        let completed = await tracker.completed
        XCTAssertEqual(peak, 1)
        XCTAssertEqual(completed, 5)
    }
}

