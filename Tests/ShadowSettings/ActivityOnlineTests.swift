import Foundation

@main
struct ActivityOnlineTests {
    static func main() {
        // Off: Telegram's own 30 seconds whatever the choice.
        precondition(ShadowActivityOnline.window(enabled: false, choice: 3) == 30)
        // On: 30 s, 1, 2, 5 min; 1 minute by default and for unknown choices.
        precondition(ShadowActivityOnline.choices == [0, 1, 2, 3])
        precondition(ShadowActivityOnline.defaultChoice == 1)
        precondition(ShadowActivityOnline.window(enabled: true, choice: 0) == 30)
        precondition(ShadowActivityOnline.window(enabled: true, choice: 1) == 60)
        precondition(ShadowActivityOnline.window(enabled: true, choice: 2) == 120)
        precondition(ShadowActivityOnline.window(enabled: true, choice: 3) == 300)
        precondition(ShadowActivityOnline.window(enabled: true, choice: 9) == 60)
        precondition(ShadowActivityOnline.normalized(-1) == 1 && ShadowActivityOnline.normalized(2) == 2)
        precondition(ShadowActivityOnline.choices.map { ShadowActivityOnline.title($0) } == ["30 секунд", "1 минута", "2 минуты", "5 минут"])
        // Automatic messages never count; scheduled ones count only with the toggle off (stock behaviour).
        precondition(!ShadowActivityOnline.messageCountsAsActivity(enabled: false, wasScheduled: false, isAutomatic: true))
        precondition(!ShadowActivityOnline.messageCountsAsActivity(enabled: true, wasScheduled: false, isAutomatic: true))
        precondition(ShadowActivityOnline.messageCountsAsActivity(enabled: false, wasScheduled: true, isAutomatic: false))
        precondition(!ShadowActivityOnline.messageCountsAsActivity(enabled: true, wasScheduled: true, isAutomatic: false))
        precondition(ShadowActivityOnline.messageCountsAsActivity(enabled: true, wasScheduled: false, isAutomatic: false))
        print("Activity online tests passed")
    }
}
