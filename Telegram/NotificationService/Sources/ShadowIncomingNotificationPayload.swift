import Foundation
import TelegramCore

/// The two shapes a notification reaches the extension in.
///
/// `direct` is Telegram's own APNs push: `p` is the encrypted payload.
/// `webPush` is a push Shadow's relay forwarded from Telegram's web push
/// (`ShadowWebPush`): the relay sends the `aesgcm` body with its salt and sender key,
/// plus the account's notification key id, because the account must be found before
/// its key can be loaded.
enum ShadowIncomingNotificationPayload {
    case direct(Data)
    case webPush(body: Data, salt: Data, senderPublicKey: Data, keyId: Data)

    init?(payload: [AnyHashable: Any]) {
        if let body = payload[ShadowWebPush.RelayPayloadKey.body] as? String {
            guard
                let bodyData = ShadowWebPush.dataFromBase64(body),
                let salt = (payload[ShadowWebPush.RelayPayloadKey.salt] as? String).flatMap(ShadowWebPush.dataFromBase64),
                let senderPublicKey = (payload[ShadowWebPush.RelayPayloadKey.senderKey] as? String).flatMap(ShadowWebPush.dataFromBase64),
                let keyId = (payload[ShadowWebPush.RelayPayloadKey.keyId] as? String).flatMap(ShadowWebPush.dataFromHex)
            else {
                return nil
            }
            self = .webPush(body: bodyData, salt: salt, senderPublicKey: senderPublicKey, keyId: keyId)
            return
        }
        guard let encrypted = payload["p"] as? String, let data = ShadowWebPush.dataFromBase64(encrypted) else {
            return nil
        }
        self = .direct(data)
    }

    var isWebPush: Bool {
        if case .webPush = self { return true }
        return false
    }

    /// The id of the notification key the push was encrypted for, used to find its account.
    var keyId: Data? {
        switch self {
        case let .direct(data):
            return notificationPayloadKeyId(data: data)
        case let .webPush(_, _, _, keyId):
            return keyId
        }
    }

    /// The encrypted payload `decryptedNotificationPayload(key:data:)` takes.
    func encryptedPayloadData(masterKeyData: Data, log: (String) -> Void) -> Data? {
        switch self {
        case let .direct(data):
            return data
        case let .webPush(body, salt, senderPublicKey, _):
            switch ShadowWebPush.decrypt(body: body, salt: salt, senderPublicKey: senderPublicKey, masterKeyData: masterKeyData) {
            case let .success(plaintext):
                guard let inner = ShadowWebPush.innerEncryptedPayload(from: plaintext) else {
                    log("Web push: no inner payload")
                    return nil
                }
                return inner
            case let .failure(error):
                log("Web push: couldn't decrypt (\(error))")
                return nil
            }
        }
    }

    /// The decrypted payload in the APNs shape the rest of the extension reads.
    func notificationPayload(decoded: [String: Any]) -> [String: Any] {
        switch self {
        case .direct:
            return decoded
        case .webPush:
            return ShadowWebPush.apnsShapedPayload(from: decoded)
        }
    }
}
