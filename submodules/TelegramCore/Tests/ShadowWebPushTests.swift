import XCTest
import CryptoKit
@testable import TelegramCore

/// Vectors produced by Python's `http_ece` (`version="aesgcm"`), the encoder Telegram's
/// web push follows. The receiver key and auth secret were derived in Python with the
/// same HKDF labels as `ShadowWebPush`, so these also pin the key derivation: a change
/// to it makes every subscription already registered with Telegram undecryptable.
final class ShadowWebPushTests: XCTestCase {
    private let masterKey = Data((0 ..< 256).map { UInt8(($0 * 7 + 3) % 256) })
    private let salt = ShadowWebPush.dataFromHex("000102030405060708090a0b0c0d0e0f")!
    private let senderPublicKey = Data(base64Encoded: "BEccPnWMSQQoW7p+UxGO0PUkresHV9Jb0vjnsNdt+nFM3VIPesqKi5F6zDf1HejwybvjrYWDgucC3CWhLQn3qFg=")!
    private let shortBody = Data(base64Encoded: "/YeMHSO0ChjipDhvizqKUvVGXLmV84Rxc8BCbcOEkRiea4AXM2fuQeaF6m5Motyi89h24fiLdg==")!
    private let longBody = Data(base64Encoded:
        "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" +
        "PDKht3KLdwEnzcI="
    )!

    func testDerivedKeysMatchPython() throws {
        guard #available(iOS 14.0, macOS 11.0, *) else { throw XCTSkip("CryptoKit") }
        let key = try XCTUnwrap(ShadowWebPush.privateKey(masterKeyData: self.masterKey))
        XCTAssertEqual(key.publicKey.x963Representation.base64EncodedString(), "BKK0QBJ+8BhvcRHBwvUJBhAfUwnTKu9htEvGa06/1Lkmo+aL14gWaStbzZ/E5G/q6I/6DGeYmVZDg1NMTyTBB4o=")
        XCTAssertEqual(ShadowWebPush.hexEncoded(ShadowWebPush.authSecret(masterKeyData: self.masterKey)), "1ad406c44c2414f55b8663a9f10d4276")
    }

    func testDecryptsSingleRecordAndExtractsInnerPayload() throws {
        let plaintext = try ShadowWebPush.decrypt(body: self.shortBody, salt: self.salt, senderPublicKey: self.senderPublicKey, masterKeyData: self.masterKey).get()
        XCTAssertEqual(ShadowWebPush.innerEncryptedPayload(from: plaintext), Data("inner-mtproto-payload".utf8))
    }

    func testDecryptsMultipleRecords() throws {
        let plaintext = try ShadowWebPush.decrypt(body: self.longBody, salt: self.salt, senderPublicKey: self.senderPublicKey, masterKeyData: self.masterKey).get()
        XCTAssertEqual(plaintext, Data(repeating: UInt8(ascii: "x"), count: 5000))
    }

    func testRejectsTamperedBody() {
        var body = self.shortBody
        body[body.count - 1] ^= 0x01
        let result = ShadowWebPush.decrypt(body: body, salt: self.salt, senderPublicKey: self.senderPublicKey, masterKeyData: self.masterKey)
        XCTAssertEqual(try? result.get(), nil)
    }

    func testRejectsWrongMasterKey() {
        let result = ShadowWebPush.decrypt(body: self.shortBody, salt: self.salt, senderPublicKey: self.senderPublicKey, masterKeyData: Data(repeating: 1, count: 256))
        XCTAssertEqual(try? result.get(), nil)
    }

    func testSubscriptionTokenCarriesDerivedKeys() throws {
        let token = try XCTUnwrap(ShadowWebPush.subscriptionToken(endpoint: "https://push.example.com/push/sandbox/aa/bb", masterKeyData: self.masterKey))
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(token.utf8)) as? [String: Any])
        XCTAssertEqual(object["endpoint"] as? String, "https://push.example.com/push/sandbox/aa/bb")
        let keys = try XCTUnwrap(object["keys"] as? [String: String])
        XCTAssertEqual(ShadowWebPush.dataFromBase64(keys["p256dh"] ?? "")?.base64EncodedString(), "BKK0QBJ+8BhvcRHBwvUJBhAfUwnTKu9htEvGa06/1Lkmo+aL14gWaStbzZ/E5G/q6I/6DGeYmVZDg1NMTyTBB4o=")
        XCTAssertEqual(ShadowWebPush.dataFromBase64(keys["auth"] ?? "").map(ShadowWebPush.hexEncoded), "1ad406c44c2414f55b8663a9f10d4276")
    }

    func testEndpointLayout() {
        let endpoint = ShadowWebPush.endpoint(serverUrl: "https://push.example.com", apnsToken: Data([0xab, 0x01]), sandbox: true, keyId: Data([0, 1, 2, 3, 4, 5, 6, 7]))
        XCTAssertEqual(endpoint, "https://push.example.com/push/sandbox/ab01/0001020304050607")
        XCTAssertTrue(ShadowWebPush.endpoint(serverUrl: "https://a.b", apnsToken: Data([1]), sandbox: false, keyId: Data([2])).contains("/push/production/"))
    }

    func testNormalizedServerUrl() {
        XCTAssertEqual(ShadowWebPush.normalizedServerUrl(" push.example.com/ "), "https://push.example.com")
        XCTAssertEqual(ShadowWebPush.normalizedServerUrl("https://example.com/relay//"), "https://example.com/relay")
        XCTAssertNil(ShadowWebPush.normalizedServerUrl(""))
        XCTAssertNil(ShadowWebPush.normalizedServerUrl("http://example.com"))
        XCTAssertNil(ShadowWebPush.normalizedServerUrl("https://example.com/?a=1"))
        XCTAssertNil(ShadowWebPush.normalizedServerUrl("https://user@example.com"))
        XCTAssertNil(ShadowWebPush.normalizedServerUrl("https://exa mple.com"))
    }

    func testApnsShapedPayloadForMessage() throws {
        let web: [String: Any] = [
            "loc_key": "MESSAGE_TEXT",
            "loc_args": ["Alice", "hi"],
            "custom": ["msg_id": "42", "from_id": 1000],
            "title": "Alice",
            "description": "hi",
            "badge": "3"
        ]
        let shaped = ShadowWebPush.apnsShapedPayload(from: web)
        XCTAssertEqual(shaped["loc-key"] as? String, "MESSAGE_TEXT")
        XCTAssertEqual(shaped["loc-args"] as? [String], ["Alice", "hi"])
        XCTAssertEqual(shaped["msg_id"] as? String, "42")
        XCTAssertEqual(shaped["from_id"] as? String, "1000")
        let aps = try XCTUnwrap(shaped["aps"] as? [String: Any])
        XCTAssertEqual(aps["mutable-content"] as? Int, 1)
        XCTAssertEqual(aps["badge"] as? Int, 3)
        XCTAssertEqual(aps["sound"] as? String, "default")
        let alert = try XCTUnwrap(aps["alert"] as? [String: Any])
        XCTAssertEqual(alert["title"] as? String, "Alice")
        XCTAssertEqual(alert["body"] as? String, "hi")
    }

    func testApnsShapedPayloadMutedAndSilentHaveNoSound() throws {
        let muted = ShadowWebPush.apnsShapedPayload(from: ["mute": "1", "description": "x"])
        XCTAssertNil((muted["aps"] as? [String: Any])?["sound"])
        let silent = ShadowWebPush.apnsShapedPayload(from: ["custom": ["silent": 1], "description": "x"])
        XCTAssertNil((silent["aps"] as? [String: Any])?["sound"])
        let empty = ShadowWebPush.apnsShapedPayload(from: [:])
        XCTAssertNil((empty["aps"] as? [String: Any])?["alert"])
    }

    func testProfileSandboxDetection() {
        func profile(_ environment: String?) -> Data {
            let entitlement = environment.map { "<key>aps-environment</key><string>\($0)</string>" } ?? ""
            let plist = "<?xml version=\"1.0\" encoding=\"UTF-8\"?><plist version=\"1.0\"><dict><key>Entitlements</key><dict>\(entitlement)</dict></dict></plist>"
            return Data("binary-cms-prefix".utf8) + Data(plist.utf8) + Data("binary-cms-suffix".utf8)
        }
        XCTAssertTrue(ShadowPushRelaySettings.profileUsesSandboxApns(profile("development")))
        XCTAssertFalse(ShadowPushRelaySettings.profileUsesSandboxApns(profile("production")))
        XCTAssertFalse(ShadowPushRelaySettings.profileUsesSandboxApns(profile(nil)))
        XCTAssertFalse(ShadowPushRelaySettings.profileUsesSandboxApns(Data()))
    }
}
