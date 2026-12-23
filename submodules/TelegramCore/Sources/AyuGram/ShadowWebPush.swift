import Foundation
#if canImport(CryptoKit)
import CryptoKit
#endif

/// Shadow notifications through the user's own relay server.
///
/// Telegram has no APNs key for Shadow's bundle, so Shadow registers a web push
/// subscription (`token_type = 10`) whose endpoint is the user's relay. The relay
/// forwards Telegram's `aesgcm` body to APNs unchanged, and the notification
/// service extension decrypts it here. The subscription's P-256 key and auth secret
/// are derived from the account's master notification key, so nothing new is stored
/// and the extension can rebuild them from the key it already reads.
public enum ShadowWebPush {
    public static let tokenType: Int32 = 10

    /// Keys the relay puts next to `aps` in the APNs payload.
    public enum RelayPayloadKey {
        public static let body = "wp"
        public static let salt = "salt"
        public static let senderKey = "dh"
        public static let keyId = "k"
        public static let compactMedia = "shadow_compact_media"
    }

    public enum DecryptionError: Error, Equatable {
        case unavailable
        case invalidInput
        case invalidSenderKey
        case authenticationFailed
        case invalidPadding
    }

    static let privateKeyLabel = "shadow-webpush-p256-v1"
    static let authLabel = "shadow-webpush-auth-v1"
    static let authSecretLength = 16
    static let defaultRecordSize = 4096
    static let tagLength = 16
    static let maxPrivateKeyAttempts: UInt8 = 16

    // MARK: Server address

    /// The relay's base URL as the user typed it, normalised: `https` only, no query,
    /// no trailing slash. A bare host gets `https://`. Returns nil for anything else.
    public static func normalizedServerUrl(_ text: String) -> String? {
        var value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if value.isEmpty {
            return nil
        }
        if !value.contains("://") {
            value = "https://" + value
        }
        while value.hasSuffix("/") {
            value.removeLast()
        }
        guard let components = URLComponents(string: value),
              components.scheme?.lowercased() == "https",
              let host = components.host, !host.isEmpty,
              components.query == nil, components.fragment == nil,
              components.user == nil, components.password == nil else {
            return nil
        }
        return value
    }

    public static func endpoint(serverUrl: String, apnsToken: Data, sandbox: Bool, keyId: Data) -> String {
        let environment = sandbox ? "sandbox" : "production"
        return "\(serverUrl)/push/\(environment)/\(hexEncoded(apnsToken))/\(hexEncoded(keyId))"
    }

    public static func hexEncoded(_ data: Data) -> String {
        return data.map { String(format: "%02x", $0) }.joined()
    }

    public static func dataFromHex(_ text: String) -> Data? {
        guard text.count % 2 == 0 else {
            return nil
        }
        var result = Data(capacity: text.count / 2)
        var index = text.startIndex
        while index < text.endIndex {
            let next = text.index(index, offsetBy: 2)
            guard let byte = UInt8(text[index ..< next], radix: 16) else {
                return nil
            }
            result.append(byte)
            index = next
        }
        return result
    }

    public static func base64UrlEncoded(_ data: Data) -> String {
        return data.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    /// Accepts standard and URL-safe base64, with or without padding.
    public static func dataFromBase64(_ text: String) -> Data? {
        var value = text.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        while value.count % 4 != 0 {
            value.append("=")
        }
        return Data(base64Encoded: value)
    }

    // MARK: Keys and subscription

    #if canImport(CryptoKit)
    @available(iOS 14.0, macOS 11.0, *)
    static func privateKey(masterKeyData: Data) -> P256.KeyAgreement.PrivateKey? {
        for attempt in 0 ..< maxPrivateKeyAttempts {
            let info = Data(privateKeyLabel.utf8) + Data([attempt])
            let material = derive(masterKeyData: masterKeyData, info: info, length: 32)
            if let key = try? P256.KeyAgreement.PrivateKey(rawRepresentation: material) {
                return key
            }
        }
        return nil
    }

    @available(iOS 14.0, macOS 11.0, *)
    static func authSecret(masterKeyData: Data) -> Data {
        return derive(masterKeyData: masterKeyData, info: Data(authLabel.utf8), length: authSecretLength)
    }

    @available(iOS 14.0, macOS 11.0, *)
    private static func derive(masterKeyData: Data, info: Data, length: Int) -> Data {
        let key = HKDF<SHA256>.deriveKey(inputKeyMaterial: SymmetricKey(data: masterKeyData), salt: Data(), info: info, outputByteCount: length)
        return key.withUnsafeBytes { Data($0) }
    }
    #endif

    /// The `token` string for `account.registerDevice`: a W3C push subscription.
    public static func subscriptionToken(endpoint: String, masterKeyData: Data) -> String? {
        #if canImport(CryptoKit)
        guard #available(iOS 14.0, macOS 11.0, *), let key = privateKey(masterKeyData: masterKeyData) else {
            return nil
        }
        let object: [String: Any] = [
            "endpoint": endpoint,
            "keys": [
                "p256dh": base64UrlEncoded(key.publicKey.x963Representation),
                "auth": base64UrlEncoded(authSecret(masterKeyData: masterKeyData))
            ]
        ]
        guard let data = try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys, .withoutEscapingSlashes]) else {
            return nil
        }
        return String(data: data, encoding: .utf8)
        #else
        return nil
        #endif
    }

    // MARK: Decryption (draft "aesgcm" content encoding)

    public static func decrypt(body: Data, salt: Data, senderPublicKey: Data, masterKeyData: Data) -> Result<Data, DecryptionError> {
        #if canImport(CryptoKit)
        guard #available(iOS 14.0, macOS 11.0, *) else {
            return .failure(.unavailable)
        }
        guard let receiverKey = privateKey(masterKeyData: masterKeyData) else {
            return .failure(.unavailable)
        }
        return decrypt(body: body, salt: salt, senderPublicKey: senderPublicKey, receiverKey: receiverKey, authSecret: authSecret(masterKeyData: masterKeyData))
        #else
        return .failure(.unavailable)
        #endif
    }

    #if canImport(CryptoKit)
    @available(iOS 14.0, macOS 11.0, *)
    static func decrypt(body: Data, salt: Data, senderPublicKey: Data, receiverKey: P256.KeyAgreement.PrivateKey, authSecret: Data) -> Result<Data, DecryptionError> {
        guard salt.count == 16, !body.isEmpty else {
            return .failure(.invalidInput)
        }
        guard let senderKey = try? P256.KeyAgreement.PublicKey(x963Representation: senderPublicKey),
              let shared = try? receiverKey.sharedSecretFromKeyAgreement(with: senderKey) else {
            return .failure(.invalidSenderKey)
        }
        let sharedData = shared.withUnsafeBytes { Data($0) }
        let receiverPublic = receiverKey.publicKey.x963Representation
        let senderPublic = senderKey.x963Representation
        let context = Data("P-256".utf8) + Data([0]) + lengthPrefixed(receiverPublic) + lengthPrefixed(senderPublic)

        let prk = hkdf(salt: authSecret, ikm: sharedData, info: info("auth", context: Data()), length: 32)
        let contentKey = SymmetricKey(data: hkdf(salt: salt, ikm: prk, info: info("aesgcm", context: context), length: 16))
        let baseNonce = hkdf(salt: salt, ikm: prk, info: info("nonce", context: context), length: 12)

        let chunkLength = defaultRecordSize + tagLength
        var plaintext = Data()
        var offset = 0
        var sequence: UInt64 = 0
        while offset < body.count {
            let end = min(offset + chunkLength, body.count)
            let record = body.subdata(in: offset ..< end)
            guard record.count > tagLength,
                  let nonce = try? AES.GCM.Nonce(data: recordNonce(base: baseNonce, sequence: sequence)),
                  let box = try? AES.GCM.SealedBox(nonce: nonce, ciphertext: record.prefix(record.count - tagLength), tag: record.suffix(tagLength)),
                  let opened = try? AES.GCM.open(box, using: contentKey) else {
                return .failure(.authenticationFailed)
            }
            guard let unpadded = removePadding(opened) else {
                return .failure(.invalidPadding)
            }
            plaintext.append(unpadded)
            offset = end
            sequence += 1
        }
        return .success(plaintext)
    }

    @available(iOS 14.0, macOS 11.0, *)
    private static func hkdf(salt: Data, ikm: Data, info: Data, length: Int) -> Data {
        let key = HKDF<SHA256>.deriveKey(inputKeyMaterial: SymmetricKey(data: ikm), salt: salt, info: info, outputByteCount: length)
        return key.withUnsafeBytes { Data($0) }
    }
    #endif

    private static func info(_ label: String, context: Data) -> Data {
        return Data("Content-Encoding: \(label)".utf8) + Data([0]) + context
    }

    private static func lengthPrefixed(_ data: Data) -> Data {
        return Data([UInt8((data.count >> 8) & 0xff), UInt8(data.count & 0xff)]) + data
    }

    static func recordNonce(base: Data, sequence: UInt64) -> Data {
        var nonce = [UInt8](base)
        for index in 0 ..< 8 {
            let shift = UInt64(8 * index)
            nonce[nonce.count - 1 - index] ^= UInt8((sequence >> shift) & 0xff)
        }
        return Data(nonce)
    }

    /// aesgcm records start with a big-endian 2-byte padding length, then that many zero bytes.
    static func removePadding(_ record: Data) -> Data? {
        let bytes = [UInt8](record)
        guard bytes.count >= 2 else {
            return nil
        }
        let paddingLength = Int(bytes[0]) << 8 | Int(bytes[1])
        guard 2 + paddingLength <= bytes.count, bytes[2 ..< 2 + paddingLength].allSatisfy({ $0 == 0 }) else {
            return nil
        }
        return Data(bytes[(2 + paddingLength)...])
    }

    // MARK: Payload

    /// The decrypted web push body is `{"p":"<base64url>"}`, the same encrypted
    /// payload an APNs push carries in `p`.
    public static func innerEncryptedPayload(from plaintext: Data) -> Data? {
        guard let object = try? JSONSerialization.jsonObject(with: plaintext) as? [String: Any],
              let value = object["p"] as? String else {
            return nil
        }
        return dataFromBase64(value)
    }

    // Only control pushes belong to the NSE's service switch. Web clients
    // also get loc_key on regular messages (MESSAGE_TEXT, CHAT_MESSAGE_PHOTO…).
    public static func isControl(_ key: String) -> Bool {
        switch key {
        case "SESSION_REVOKE", "MESSAGE_MUTED", "MESSAGE_DELETED", "READ_REACTION", "READ_HISTORY", "READ_STORIES":
            return true
        default:
            return false
        }
    }

    public static let genericBody = "Новое сообщение"

    public static func hiddenPreview(_ key: String) -> Bool {
        return key.hasSuffix("_NOTEXT") || key.hasSuffix("_NO_TEXT") || key.hasPrefix("ENCRYPTED_") || key == "MESSAGE"
    }

    public static func mediaTitle(_ key: String, seconds: Int? = nil) -> String? {
        switch key.split(separator: "_").last {
        case "PHOTO", "PHOTOS": return "Фото"
        case "VIDEO", "VIDEOS": return "Видео"
        case "ROUND", "ROUNDVIDEO": return "Видеосообщение"
        case "AUDIO", "VOICE":
            if let seconds, seconds > 0 {
                return "Голосовое · \(seconds / 60):" + String(format: "%02d", seconds % 60)
            }
            return "Голосовое"
        case "MUSIC": return "Музыка"
        case "DOC", "DOCUMENT", "FILE", "FILES": return "Документ"
        case "STICKER": return "Стикер"
        case "GIF": return "GIF"
        case "CONTACT": return "Контакт"
        case "GEO", "GEOLIVE", "VENUE": return "Геопозиция"
        case "POLL", "QUIZ": return "Опрос"
        case "GAME": return "Игра"
        case "ALBUM", "MEDIA": return "Вложения"
        default: return nil
        }
    }

    /// Only message media types whose description cannot contain a caption.
    /// Do not rewrite text, reactions, or control pushes based on their contents.
    public static func compactMediaKind(_ key: String) -> String? {
        guard !hiddenPreview(key), let prefix = ["MESSAGE_", "CHAT_MESSAGE_", "CHANNEL_MESSAGE_"].first(where: { key.hasPrefix($0) }) else {
            return nil
        }
        switch String(key.dropFirst(prefix.count)) {
        case "AUDIO", "VOICE": return "VOICE"
        case "ROUND", "ROUNDVIDEO": return "ROUND"
        case "STICKER": return "STICKER"
        default: return nil
        }
    }

    public static func compactMediaLocalizationKey(_ kind: String) -> String? {
        switch kind {
        case "VOICE": return "Message.Audio"
        case "ROUND": return "Message.VideoMessage"
        case "STICKER": return "Message.Sticker"
        default: return nil
        }
    }

    public static func compactMediaBody(kind: String, seconds: Int? = nil, localizedLabel: String? = nil, languageCode: String = "en") -> String? {
        let russian = languageCode.lowercased().split(separator: "-").first == "ru"
        let fallback: String
        let icon: String
        switch kind {
        case "VOICE":
            fallback = russian ? "Голосовое" : "Voice message"
            icon = "🎙"
        case "ROUND":
            fallback = russian ? "Видеосообщение" : "Video message"
            icon = "📹"
        case "STICKER":
            return localizedLabel.flatMap { $0.isEmpty ? nil : $0 } ?? (russian ? "Стикер" : "Sticker")
        default: return nil
        }
        if let seconds, seconds > 0 {
            return "\(icon) \(seconds / 60):" + String(format: "%02d", seconds % 60)
        }
        return icon + " " + (localizedLabel.flatMap { $0.isEmpty ? nil : $0 } ?? fallback)
    }

    /// Older relays omit this key. Compact previews are the default; only an
    /// explicit opt-out from the relay restores the legacy formatting.
    public static func usesCompactMedia(_ value: Any?) -> Bool {
        guard let value = value as? NSNumber else { return true }
        return value.intValue != 0
    }

    public static func previewBody(key: String, description: String?, arguments: [String]) -> String {
        guard !hiddenPreview(key) else { return genericBody }
        if let description, !description.isEmpty { return description }
        // A group text has sender, group, body. A name alone is never a body.
        if key.hasSuffix("_TEXT"), arguments.count >= (key.hasPrefix("CHAT_") ? 3 : 2),
           let text = arguments.last, !text.isEmpty {
            return text
        }
        return mediaTitle(key) ?? genericBody
    }

    /// Maps Telegram's web push payload (the format web clients receive) to the
    /// APNs payload the notification service extension parses.
    public static func apnsShapedPayload(from webPayload: [String: Any]) -> [String: Any] {
        var result: [String: Any] = [:]
        if let locKey = webPayload["loc_key"] as? String {
            result["loc-key"] = locKey
        }
        if let locArgs = webPayload["loc_args"] as? [Any] {
            result["loc-args"] = locArgs
        }
        if let custom = webPayload["custom"] as? [String: Any] {
            for (key, value) in custom {
                result[key] = stringValue(value) ?? value
            }
        }

        // In groups Telegram may provide both the sender and the chat.
        // The direct-push parser takes from_id first, so preserve the chat route.
        if result["channel_id"] != nil || result["chat_id"] != nil {
            result.removeValue(forKey: "from_id")
        }
        if result["channel_id"] != nil {
            result.removeValue(forKey: "chat_id")
        }
        var alert: [String: Any] = [:]
        let key = webPayload["loc_key"] as? String ?? ""
        let arguments = webPayload["loc_args"] as? [String] ?? []
        let title = webPayload["title"] as? String ?? arguments.first
        if let title, !title.isEmpty, !hiddenPreview(key) {
            alert["title"] = title
        }
        let description = webPayload["description"] as? String
        if !isControl(key), !key.isEmpty || description != nil || title != nil || result["msg_id"] != nil {
            alert["body"] = previewBody(key: key, description: description, arguments: arguments)
        }
        var aps: [String: Any] = ["mutable-content": 1]
        if !alert.isEmpty {
            aps["alert"] = alert
        }
        if let badge = webPayload["badge"].flatMap(stringValue).flatMap(Int.init) {
            aps["badge"] = badge
        }
        let isMuted = stringValue(webPayload["mute"] as Any) == "1"
        let isSilent = (result["silent"] as? String).map { $0 == "1" || $0 == "true" } ?? false
        if !isMuted && !isSilent {
            aps["sound"] = (webPayload["sound"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? "default"
        }
        result["aps"] = aps
        return result
    }

    private static func stringValue(_ value: Any) -> String? {
        if let string = value as? String {
            return string
        }
        if let number = value as? NSNumber {
            return number.stringValue
        }
        return nil
    }
}
