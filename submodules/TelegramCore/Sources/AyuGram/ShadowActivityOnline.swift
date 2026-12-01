import Foundation

// Shadow: «В сети по активности» (AyuGramSettings.activityOnline).
//
// Telegram already shows a user whose last seen is hidden ("был(а) недавно") as
// online for 30 seconds after the last activity this client saw: an incoming
// message from them or their read of your message (`TelegramUserPresence.lastActivity`,
// `relativeUserPresenceStatus`), and only in the chat header. With the toggle on,
// that lasts the chosen time (30 s to 5 min, 1 min by default), the chat list shows
// the dot as well, and typing,
// recording a voice or a video message, choosing a sticker and the like count
// as activity too (`StateReplay+Typing.swift`). Messages the server sent on
// someone's behalf (scheduled, "send when online") never count then.
//
// Nothing is sent anywhere and nothing about them changes on the server: it is
// how this client shows what it already receives.
//
// Foundation only, so the Foundation suite tests it.
public enum ShadowActivityOnline {
    /// Telegram's own window, used with the toggle off.
    public static let stockWindow: Int32 = 30
    /// How long the dot stays after the last activity, chosen in settings
    /// (AyuGramSettings.activityOnlineDuration is the choice number). The online
    /// status itself is not sent for such users (the privacy setting is «Последняя
    /// активность и онлайн»), so the tail after the last signal is a guess: short by
    /// default. Typing and recording repeat every few seconds while they last, so
    /// they keep the dot on for as long as they go on.
    public static let durations: [Int32] = [30, 60, 120, 300]
    public static let defaultChoice: Int32 = 1
    public static let choices: [Int32] = [Int32](0 ..< Int32(durations.count))

    public static func normalized(_ choice: Int32) -> Int32 {
        return choices.contains(choice) ? choice : defaultChoice
    }

    public static func title(_ choice: Int32) -> String {
        switch durations[Int(normalized(choice))] {
        case 30:
            return "30 секунд"
        case 60:
            return "1 минута"
        case 120:
            return "2 минуты"
        default:
            return "5 минут"
        }
    }

    public static func window(enabled: Bool, choice: Int32) -> Int32 {
        return enabled ? durations[Int(normalized(choice))] : stockWindow
    }

    /// Whether an incoming message counts as its author's activity: with the toggle
    /// on, a message the server delivered from a schedule does not.
    public static func messageCountsAsActivity(enabled: Bool, wasScheduled: Bool, isAutomatic: Bool) -> Bool {
        if isAutomatic {
            return false
        }
        return !(enabled && wasScheduled)
    }
}
