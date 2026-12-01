import Foundation

@main
struct ActivityOnlineTests {
    static func main() {
        // Off: Telegram's own 30 seconds. On: Telegram's 5-minute online after an action.
        precondition(ShadowActivityOnline.window(enabled: false) == 30)
        precondition(ShadowActivityOnline.window(enabled: true) == 300)
        // Automatic messages never count; scheduled ones count only with the toggle off (stock behaviour).
        precondition(!ShadowActivityOnline.messageCountsAsActivity(enabled: false, wasScheduled: false, isAutomatic: true))
        precondition(!ShadowActivityOnline.messageCountsAsActivity(enabled: true, wasScheduled: false, isAutomatic: true))
        precondition(ShadowActivityOnline.messageCountsAsActivity(enabled: false, wasScheduled: true, isAutomatic: false))
        precondition(!ShadowActivityOnline.messageCountsAsActivity(enabled: true, wasScheduled: true, isAutomatic: false))
        precondition(ShadowActivityOnline.messageCountsAsActivity(enabled: true, wasScheduled: false, isAutomatic: false))
        print("Activity online tests passed")
    }
}
