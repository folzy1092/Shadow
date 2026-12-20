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
        print("Web push previews, hidden messages, service events and routes passed")
    }
}
