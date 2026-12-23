import Foundation

@main
struct WebPushPreviewTests {
    static func main() {
        func alert(_ payload: [String: Any]) -> [String: String] {
            let shaped = ShadowWebPush.apnsShapedPayload(from: payload)
            let aps = shaped["aps"] as? [String: Any]
            return aps?["alert"] as? [String: String] ?? [:]
        }
        let route = ShadowWebPush.apnsShapedPayload(from: ["loc_key": "MESSAGE_TEXT", "custom": ["from_id": 88, "channel_id": 34, "msg_id": 15, "topic_id": 3]])
        precondition(route["from_id"] == nil && route["channel_id"] as? String == "34" && route["msg_id"] as? String == "15" && route["topic_id"] as? String == "3")
        precondition(!ShadowWebPush.isControl("MESSAGE_TEXT"))
        precondition(ShadowWebPush.isControl("READ_HISTORY") && ShadowWebPush.isControl("MESSAGE_DELETED"))
        precondition(alert(["loc_key": "MESSAGE_MUTED", "description": "hidden"]).isEmpty)
        precondition(alert(["loc_key": "MESSAGE_TEXT", "loc_args": ["Alex", "hello"]]) == ["title": "Alex", "body": "hello"])
        precondition(alert(["loc_key": "CHAT_MESSAGE_TEXT", "loc_args": ["Alex", "Team", "hello"]])["body"] == "hello")
        precondition(alert(["loc_key": "MESSAGE_NOTEXT", "title": "secret", "description": "hidden"]) == ["body": ShadowWebPush.genericBody])
        precondition(alert(["loc_key": "MESSAGE_PHOTO", "description": "caption"])["body"] == "caption")
        for (key, label) in [("PHOTO", "Фото"), ("VIDEO", "Видео"), ("ROUND", "Видеосообщение"), ("AUDIO", "Голосовое"), ("DOC", "Документ"), ("STICKER", "Стикер")] {
            precondition(alert(["loc_key": "CHAT_MESSAGE_" + key])["body"] == label)
        }
        precondition(ShadowWebPush.mediaTitle("VOICE", seconds: 65) == "Голосовое · 1:05")
        precondition(ShadowWebPush.normalizedServerUrl("http://example.com") == nil)
        precondition(ShadowWebPush.normalizedServerUrl(" https://example.com/ ") == "https://example.com")
        precondition(ShadowWebPush.compactMediaKind("MESSAGE_AUDIO") == "VOICE")
        precondition(ShadowWebPush.compactMediaKind("CHAT_MESSAGE_ROUND") == "ROUND")
        precondition(ShadowWebPush.compactMediaKind("CHANNEL_MESSAGE_STICKER") == "STICKER")
        for key in ["MESSAGE_TEXT", "MESSAGE_PHOTO", "MESSAGE_NOTEXT", "READ_HISTORY", "REACTION_STICKER", "MESSAGE_REACTION_STICKER"] {
            precondition(ShadowWebPush.compactMediaKind(key) == nil)
        }
        precondition(ShadowWebPush.compactMediaBody(kind: "VOICE", seconds: 24) == "🎙 0:24")
        precondition(ShadowWebPush.compactMediaBody(kind: "ROUND", seconds: 15) == "📹 0:15")
        precondition(ShadowWebPush.compactMediaBody(kind: "VOICE", languageCode: "ru") == "🎙 Голосовое")
        precondition(ShadowWebPush.compactMediaBody(kind: "STICKER", languageCode: "ru") == "Стикер")
        precondition(ShadowWebPush.compactMediaBody(kind: "STICKER", localizedLabel: "Aufkleber", languageCode: "de") == "Aufkleber")
        precondition(ShadowWebPush.compactMediaLocalizationKey("STICKER") == "Message.Sticker")
        precondition(ShadowWebPush.usesCompactMedia(nil))
        precondition(!ShadowWebPush.usesCompactMedia(0))
        precondition(ShadowWebPush.usesCompactMedia(1))
        print("Web push previews, hidden messages, service events and routes passed")
    }
}
