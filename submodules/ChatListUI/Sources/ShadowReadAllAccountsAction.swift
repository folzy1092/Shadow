import Foundation
import Display
import SwiftSignalKit
import TelegramCore
import AccountContext
import PresentationDataUtils

/// Runs only after the user confirms an exact snapshot of visible accounts.
final class ShadowReadAllAccountsAction {
    static let shared = ShadowReadAllAccountsAction()

    private struct Session {
        let canStart: Bool
        let accounts: [AccountContext]

        var identities: [AccountRecordId: ObjectIdentifier] {
            return Dictionary(self.accounts.map { ($0.account.id, ObjectIdentifier($0.account)) }, uniquingKeysWith: { first, _ in first })
        }

        static var unavailable: Session { return Session(canStart: false, accounts: []) }
    }

    private struct Target {
        let context: AccountContext
        let boundaries: [EngineMessage.Id]
    }

    private typealias SnapshotReply = (record: AccountRecordId, session: ObjectIdentifier, target: Target?)
    private typealias Consent = (targets: [Target], timedOut: Int)

    private struct LiveAccess {
        var running: Bool
        var accounts: [AccountRecordId: ObjectIdentifier]
    }

    private enum AccountResult {
        case reported(ShadowReadAllAccountsPolicy.Counts)
        case timedOut
        case notStarted
    }

    private struct Summary {
        var confirmed = 0
        var withErrors = 0
        var timedOut = 0
        var notCompleted = 0
        var chats = ShadowReadAllAccountsPolicy.Counts()

        mutating func add(_ result: AccountResult) {
            switch result {
            case let .reported(counts):
                self.chats = self.chats + counts
                if counts.wasStopped {
                    self.notCompleted += 1
                } else if counts.failed == 0 && counts.timedOut == 0 {
                    self.confirmed += 1
                } else {
                    self.withErrors += 1
                }
            case .timedOut:
                self.timedOut += 1
            case .notStarted:
                self.notCompleted += 1
            }
        }

        var text: String {
            var text = "Аккаунты без ошибок: \(self.confirmed). Подтверждено чатов: \(self.chats.succeeded)."
            if self.withErrors != 0 || self.chats.failed != 0 || self.chats.timedOut != 0 {
                text += " Не подтверждено чатов: \(self.chats.failed + self.chats.timedOut)."
            }
            if self.timedOut != 0 || self.notCompleted != 0 {
                text += " Не завершено аккаунтов: \(self.timedOut + self.notCompleted). Часть запросов могла пройти."
            }
            return text
        }
    }

    private let run = MetaDisposable()
    private let authorization = MetaDisposable()
    private var checking = false
    private var running = false
    private weak var confirmation: ViewController?

    private func session(_ context: AccountContext) -> Signal<Session, NoError> {
        let shared = context.sharedContext
        return combineLatest(shared.activeAccountContexts, shared.appLockContext.isPasscodeLocked, shared.applicationBindings.applicationIsActive, shared.applicationBindings.chatReadsHeld, ShadowHiddenAccounts.signal())
        |> map { snapshot, locked, active, readsHeld, hidden in
            guard let primary = snapshot.primary, primary.account === context.account, active, !locked, !readsHeld,
                  !ShadowDisguise.shared.hidesSettings, !hidden.contains(context.account.peerId.toInt64()) else {
                return .unavailable
            }
            // Only already-authorized accounts in this build's environment.
            // Never consider snapshot.currentAuth: it is not a logged-in session.
            var seen = Set<AccountRecordId>()
            let accounts = snapshot.accounts.compactMap { recordId, account, _ -> AccountContext? in
                guard ShadowReadAllAccountsPolicy.canUseAccount(
                    isAuthorized: account.account.id == recordId && account.account.testingEnvironment == context.account.testingEnvironment,
                    isHidden: hidden.contains(account.account.peerId.toInt64())
                ), seen.insert(recordId).inserted else { return nil }
                return account
            }
            return Session(canStart: true, accounts: accounts)
        }
    }

    func present(context: AccountContext, show: @escaping (ViewController) -> Void, toast: @escaping (String) -> Void) {
        assert(Thread.isMainThread)
        guard !ShadowDisguise.shared.hidesSettings, !self.checking, !self.running, self.confirmation == nil else { return }
        self.checking = true
        let _ = (self.session(context)
        |> then(.single(.unavailable))
        |> take(1)
        |> timeout(5.0, queue: .mainQueue(), alternate: .single(.unavailable))
        |> mapToSignal { session -> Signal<[SnapshotReply], NoError> in
            guard session.canStart, !session.accounts.isEmpty else { return .single([]) }
            return combineLatest(session.accounts.map { account -> Signal<SnapshotReply, NoError> in
                let record = account.account.id
                let identity = ObjectIdentifier(account.account)
                // A slow Postbox must not discard snapshots already available on other accounts.
                return account.engine.messages.shadowVisibleReadBoundaries()
                |> map { boundaries -> SnapshotReply in
                    return (record, identity, Target(context: account, boundaries: boundaries))
                }
                // A disposed account may complete without producing a Postbox value.
                |> then(.single((record, identity, nil)))
                |> timeout(5.0, queue: .mainQueue(), alternate: .single((record, identity, nil)))
                |> take(1)
            })
        }
        |> deliverOnMainQueue
        |> mapToSignal { [weak self] replies -> Signal<Consent, NoError> in
            guard let self, !replies.isEmpty else { return .single(([], 0)) }
            // Revalidate before even counting or showing accounts, not only after consent.
            return self.session(context)
            |> then(.single(.unavailable))
            |> take(1)
            |> timeout(5.0, queue: .mainQueue(), alternate: .single(.unavailable))
            |> map { current -> Consent in
                guard current.canStart else { return ([], 0) }
                return ShadowReadAllAccountsPolicy.consentTargets(replies: replies, active: current.identities)
            }
        }
        |> deliverOnMainQueue).startStandalone(next: { [weak self] consent in
            guard let self else { return }
            self.checking = false
            guard !ShadowDisguise.shared.hidesSettings else { return }
            let targets = consent.targets
            guard !targets.isEmpty else {
                toast(consent.timedOut == 0 ? "Нет доступных аккаунтов для этой команды." : "Аккаунты не ответили. Прочтения не отправлены.")
                return
            }
            let skipped = consent.timedOut == 0 ? "" : " Не ответили: \(consent.timedOut). Они будут пропущены."
            let alert = textAlertController(context: context, title: "Прочитать на сервере?", text: "Аккаунтов: \(targets.count).\(skipped) Отметки уйдут для уже известных сообщений в обычных чатах и архиве, даже при включённом Призраке. Скрытые аккаунты, защищённые и секретные чаты, отдельные метки @ и тем не затрагиваются. Отменить отправленные прочтения нельзя.", actions: [
                TextAlertAction(type: .genericAction, title: "Отмена", action: {}),
                TextAlertAction(type: .defaultAction, title: "Прочитать", action: { [weak self] in
                    self?.begin(context: context, confirmed: targets, toast: toast)
                })
            ])
            self.confirmation = alert
            show(alert)
        })
    }

    // The single-account shortcut uses the same persisted queue as the
    // profile action. Share the prompt guard, not the multi-account sender.
    func presentSingleAccount(context: AccountContext, show: (ViewController) -> Void, toast: (String) -> Void) {
        assert(Thread.isMainThread)
        guard !ShadowDisguise.shared.hidesSettings, !self.checking, self.confirmation == nil else { return }
        guard !self.running else {
            toast("Дождись завершения прочтения на всех аккаунтах.")
            return
        }
        let messages = context.engine.messages
        let alert = textAlertController(context: context, title: "Прочитать на сервере?", text: "Известные сообщения этого аккаунта будут отмечены локально. Прочтения отправятся в фоне, когда будет связь. Это действие работает и при включённом Призраке.", actions: [
            TextAlertAction(type: .genericAction, title: "Отмена", action: {}),
            TextAlertAction(type: .defaultAction, title: "Прочитать", action: {
                guard !ShadowDisguise.shared.hidesSettings else { return }
                let _ = messages.markAllChatsAsReadOnServerExplicitly().startStandalone()
            })
        ])
        self.confirmation = alert
        show(alert)
    }

    private func begin(context: AccountContext, confirmed: [Target], toast: @escaping (String) -> Void) {
        assert(Thread.isMainThread)
        guard !self.running, !ShadowDisguise.shared.hidesSettings else { return }
        self.running = true
        let _ = (self.session(context)
        |> take(1)
        |> timeout(5.0, queue: .mainQueue(), alternate: .single(.unavailable))
        |> deliverOnMainQueue).startStandalone(next: { [weak self] validated in
            guard let self else { return }
            guard validated.canStart else {
                self.running = false
                if !ShadowDisguise.shared.hidesSettings { toast("Активная сессия изменилась. Подтверди команду заново.") }
                return
            }
            self.perform(context: context, confirmed: confirmed, validated: validated, toast: toast)
        })
    }

    private func perform(context: AccountContext, confirmed: [Target], validated: Session, toast: @escaping (String) -> Void) {
        let access = Atomic(value: LiveAccess(running: true, accounts: validated.identities))
        self.authorization.set(self.session(context).start(next: { session in
            let _ = access.modify { old in
                // Do not resume after locking the app, leaving it, or changing the active account.
                // A session removed and re-added during this run does not regain authorization.
                let current = session.identities
                let continuing = old.accounts.filter { record, identity in current[record] == identity }
                return LiveAccess(running: old.running && session.canStart, accounts: continuing)
            }
        }))
        // One account at a time; each engine does its own small bounded batches.
        var results: Signal<Summary, NoError> = .single(Summary())
        for target in confirmed {
            let record = target.context.account.id
            let identity = ObjectIdentifier(target.context.account)
            let one: () -> Signal<AccountResult, NoError> = {
                let allowed = {
                    !ShadowDisguise.shared.hidesSettings
                        && !ShadowHiddenAccounts.contains(context.account.peerId)
                        && !ShadowHiddenAccounts.contains(target.context.account.peerId)
                        && access.with { $0.running && ShadowReadAllAccountsPolicy.containsSameSession(record, session: identity, in: $0.accounts) }
                }
                guard allowed() else { return .single(.notStarted) }
                return target.context.engine.messages.shadowReadVisibleChatsExplicitly(boundaries: target.boundaries, stillAllowed: allowed)
                |> map { AccountResult.reported($0) }
                |> timeout(75.0, queue: .mainQueue(), alternate: .single(.timedOut))
            }
            results = results
            |> mapToSignal { summary -> Signal<Summary, NoError> in
                return one() |> map { result in
                    var updated = summary
                    updated.add(result)
                    return updated
                }
            }
        }
        self.run.set((results |> deliverOnMainQueue).start(next: { [weak self] summary in
            guard let self else { return }
            self.running = false
            self.authorization.set(nil)
            if !ShadowDisguise.shared.hidesSettings {
                toast(summary.text)
            }
        }))
    }
}
