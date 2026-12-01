import Foundation

// Shadow: «В сети по активности» (AyuGramSettings.activityOnline).
//
// Telegram already shows a user whose last seen is hidden ("был(а) недавно") as
// online for 30 seconds after the last activity this client saw: an incoming
// message from them or their read of your message (`TelegramUserPresence.lastActivity`,
// `relativeUserPresenceStatus`). With the toggle on, that lasts as long as
// Telegram's own online status does after an action (5 minutes), and typing,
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
    /// With the toggle on: Telegram keeps a user online for 5 minutes after an action.
    public static let activityWindow: Int32 = 5 * 60

    public static func window(enabled: Bool) -> Int32 {
        return enabled ? activityWindow : stockWindow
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
