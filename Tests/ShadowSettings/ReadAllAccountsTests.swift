import Foundation

@main
struct ReadAllAccountsTests {
    static func main() {
        typealias Policy = ShadowReadAllAccountsPolicy
        let authorized = [true, true, true, true, true, true, false]
        let hidden = [false, false, false, true, false, false, false]
        let selected = authorized.indices.filter { Policy.canUseAccount(isAuthorized: authorized[$0], isHidden: hidden[$0]) }
        precondition(selected == [0, 1, 2, 4, 5])

        // Account 2 logged out and back in after confirmation; account 4 was removed.
        // A newly authorized account was never in the consent snapshot.
        let currentSessions = [0: "s0", 1: "s1", 2: "new", 5: "s5", 6: "s6"]
        let stillAllowed = selected.filter { Policy.containsSameSession($0, session: "s\($0)", in: currentSessions) }
        precondition(stillAllowed == [0, 1, 5])

        precondition(Policy.canReadDialog(isOrdinary: true, isLocked: false, isHidden: false))
        precondition(!Policy.canReadDialog(isOrdinary: true, isLocked: true, isHidden: false))
        precondition(!Policy.canReadDialog(isOrdinary: true, isLocked: false, isHidden: true))
        precondition(!Policy.canReadDialog(isOrdinary: false, isLocked: false, isHidden: false))

        let beforeConfirmation: [Int32] = [1, 2, 0, Int32.max - 1, Int32.max]
        let frozen = Policy.highestKnownBoundary(beforeConfirmation)
        let afterConfirmation = beforeConfirmation + [3]
        precondition(frozen == 2 && Policy.highestKnownBoundary(afterConfirmation) == 3)
        precondition(Policy.highestKnownBoundary([0, Int32.max - 1]) == nil)

        let first = Policy.Counts(outcomes: [.succeeded, .excluded, .failed])
        let second = Policy.Counts(outcomes: [.timedOut, .stopped, .succeeded])
        let result = first + second
        precondition(result.succeeded == 2 && result.failed == 1 && result.timedOut == 1 && result.wasStopped)
        print("Read all accounts: policy and simulated partial results passed")
    }
}
