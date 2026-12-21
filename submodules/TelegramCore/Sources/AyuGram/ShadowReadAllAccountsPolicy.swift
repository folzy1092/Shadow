import Foundation

/// Pure decisions and result accounting for the explicitly confirmed action.
public enum ShadowReadAllAccountsPolicy {
    public static func canUseAccount(isAuthorized: Bool, isHidden: Bool) -> Bool {
        return isAuthorized && !isHidden
    }

    public static func canReadDialog(isOrdinary: Bool, isLocked: Bool, isHidden: Bool) -> Bool {
        return isOrdinary && !isLocked && !isHidden
    }

    /// Zero and the old server-maximum sentinel are not consent boundaries.
    public static func highestKnownBoundary(_ candidates: [Int32]) -> Int32? {
        return candidates.filter { $0 > 0 && $0 < Int32.max - 1 }.max()
    }

    /// The record and the underlying session instance both must match the
    /// confirmed snapshot. A logout/relogin cannot inherit permission.
    public static func containsSameSession<Record: Hashable, Session: Equatable>(_ record: Record, session: Session, in active: [Record: Session]) -> Bool {
        return active[record] == session
    }

    /// Order is the original consent order. A timeout is not an empty but valid snapshot.
    /// Removed/hidden/replaced sessions are neither targets nor part of the visible timeout count.
    public static func consentTargets<Record: Hashable, Session: Equatable, Target>(
        replies: [(record: Record, session: Session, target: Target?)],
        active: [Record: Session]
    ) -> (targets: [Target], timedOut: Int) {
        var targets: [Target] = []
        var timedOut = 0
        for reply in replies where containsSameSession(reply.record, session: reply.session, in: active) {
            if let target = reply.target {
                targets.append(target)
            } else {
                timedOut += 1
            }
        }
        return (targets, timedOut)
    }

    public enum Outcome {
        case succeeded
        case failed
        case timedOut
        case stopped
        case excluded
    }

    public struct Counts {
        public var succeeded: Int
        public var failed: Int
        public var timedOut: Int
        public var wasStopped: Bool

        public init(succeeded: Int = 0, failed: Int = 0, timedOut: Int = 0, wasStopped: Bool = false) {
            self.succeeded = succeeded
            self.failed = failed
            self.timedOut = timedOut
            self.wasStopped = wasStopped
        }

        public init(outcomes: [Outcome]) {
            self.init()
            for outcome in outcomes {
                switch outcome {
                case .succeeded: self.succeeded += 1
                case .failed: self.failed += 1
                case .timedOut: self.timedOut += 1
                case .stopped: self.wasStopped = true
                case .excluded: break
                }
            }
        }

        public static var stopped: Counts { return Counts(wasStopped: true) }

        public static func + (left: Counts, right: Counts) -> Counts {
            return Counts(succeeded: left.succeeded + right.succeeded, failed: left.failed + right.failed, timedOut: left.timedOut + right.timedOut, wasStopped: left.wasStopped || right.wasStopped)
        }
    }
}
