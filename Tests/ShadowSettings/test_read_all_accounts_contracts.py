"""Call-path guards for Shadow's multi-account, explicit server read."""
from pathlib import Path
import unittest

ROOT = Path(__file__).resolve().parents[2]


class ReadAllAccountsContracts(unittest.TestCase):
    def test_command_is_exposed_independently_and_requires_confirmation(self):
        actions = (ROOT / "submodules/TelegramCore/Sources/AyuGram/ShadowHeaderButtons.swift").read_text()
        chat = (ROOT / "submodules/ChatListUI/Sources/ChatListController.swift").read_text()
        action = (ROOT / "submodules/ChatListUI/Sources/ShadowReadAllAccountsAction.swift").read_text()
        self.assertIn(".readAllServer, .readAllAccountsServer, .readAllLocal", actions)
        self.assertIn("case .readAllAccountsServer:\n            ShadowReadAllAccountsAction.shared.present", chat)
        confirm = action.split('let alert = textAlertController', 1)[1].split('self.confirmation = alert', 1)[0]
        self.assertIn("targets.count", confirm)
        self.assertIn('title: "Отмена", action: {}', confirm)
        self.assertIn("self?.begin(context: context, confirmed: targets", confirm)
        self.assertEqual(action.count(".shadowReadVisibleChatsExplicitly("), 1)
        self.assertNotIn("switchToAccount", action)

    def test_snapshot_timeout_is_per_account_and_late_results_do_not_expand_consent(self):
        action = (ROOT / "submodules/ChatListUI/Sources/ShadowReadAllAccountsAction.swift").read_text()
        capture = action.split("return combineLatest(session.accounts.map { account", 1)[1].split("            })", 1)[0]
        self.assertIn("account.engine.messages.shadowVisibleReadBoundaries()", capture)
        self.assertIn("alternate: .single((record, identity, nil))", capture)
        self.assertIn("then(.single((record, identity, nil)))", capture)
        self.assertGreater(capture.index("|> take(1)"), capture.index("|> timeout("))
        self.assertNotIn("alternate: .single([])", action)
        self.assertIn("consentTargets(replies: replies, active: current.identities)", action)
        self.assertLess(action.index("guard !targets.isEmpty"), action.index("let alert = textAlertController"))
        self.assertIn("confirmed: targets", action)

    def test_single_account_header_uses_the_profile_queue_and_shares_the_prompt_guard(self):
        chat = (ROOT / "submodules/ChatListUI/Sources/ChatListController.swift").read_text()
        action = (ROOT / "submodules/ChatListUI/Sources/ShadowReadAllAccountsAction.swift").read_text()
        header = chat.split("fileprivate func shadowPerformHeaderAction", 1)[1]
        single = header.split("case .readAllServer:", 1)[1].split("case .readAllAccountsServer:", 1)[0]
        self.assertIn("ShadowReadAllAccountsAction.shared.presentSingleAccount", single)
        self.assertNotIn("OverlayStatusController", single)
        self.assertNotIn("result.failed", single)
        presenter = action.split("func presentSingleAccount(", 1)[1].split("private func begin(", 1)[0]
        self.assertIn("self.confirmation == nil", presenter)
        self.assertIn("guard !self.running", presenter)
        self.assertIn('title: "Отмена", action: {}', presenter)
        self.assertIn("messages.markAllChatsAsReadOnServerExplicitly().startStandalone()", presenter)
        self.assertLess(presenter.index('title: "Прочитать", action:'), presenter.index("messages.markAllChatsAsReadOnServerExplicitly()"))
        self.assertIn("self.confirmation = alert", presenter)
        self.assertNotIn("shadowReadVisibleChatsExplicitly", presenter)

    def test_revocation_is_fail_closed(self):
        action = (ROOT / "submodules/ChatListUI/Sources/ShadowReadAllAccountsAction.swift").read_text()
        for guard in ("primary.account === context.account", "!locked, !readsHeld", "old.running && session.canStart",
                      "current[record] == identity", "!ShadowHiddenAccounts.contains(target.context.account.peerId)",
                      "containsSameSession(record, session: identity", "!self.running", "timeout(75.0"):
            self.assertIn(guard, action)

    def test_engine_never_bulk_clears_failed_or_protected_local_history(self):
        engine = (ROOT / "submodules/TelegramCore/Sources/TelegramEngine/Messages/ShadowReadAllAccountsMessages.swift").read_text()
        action = (ROOT / "submodules/ChatListUI/Sources/ShadowReadAllAccountsAction.swift").read_text()
        for guard in ("canReadDialog(", "isLocked:", "isHidden:", "peerKeepsReadState", "guard canRead()", "timeout(12.0"):
            self.assertIn(guard, engine)
        self.assertIn("if case .boolTrue = response", engine)
        self.assertLess(engine.index("guard success"), engine.index("transaction.applyIncomingReadMaxId(boundary)"))
        self.assertLess(action.index("shadowVisibleReadBoundaries()"), action.index("let alert = textAlertController("))
        self.assertIn("boundaries: target.boundaries", action)
        self.assertEqual(engine.count("maxId: boundary.id"), 2)
        for prohibited in ("maxId: Int32.max", "markAllChatsAsReadLocally", "readEncryptedHistory", "readMentions"):
            self.assertNotIn(prohibited, engine)


if __name__ == "__main__":
    unittest.main()
