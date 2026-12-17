"""Source contracts: ghost offer before stories, hidden greeting sticker,
deletion time in the message menu (Shadow 1.4.0)."""
from pathlib import Path
import unittest

SUB = Path(__file__).resolve().parents[2] / "submodules"


def read(path):
    return (SUB / path).read_text(encoding="utf-8")


class StoryGhostOfferContracts(unittest.TestCase):
    def test_offer_runs_only_with_ghost_off(self):
        stories = read("TelegramUI/Components/Stories/StoryContainerScreen/Sources/OpenStories.swift")
        policy = stories.split("private static func shadowStoryWarning(", 1)[1].split(
            "static func presentShadowStoryLinkWarningIfNeeded(", 1
        )[0]
        self.assertIn("guard peerId != context.account.peerId else", policy)
        self.assertIn("if ayuSettings.offerGhostBeforeStories, !ayuSettings.ghostMode {", policy)
        # Preserve the order of the two viewing actions above Cancel.
        self.assertIn('title: "Включить призрака"', stories)
        self.assertIn('title: "Смотреть так"', stories)
        self.assertLess(stories.index('title: "Включить призрака"'), stories.index('title: "Смотреть так"'))
        self.assertIn("actionLayout: .vertical", stories)
        self.assertIn("ShadowStoryGhostSession.begin(context: context", stories)
        # Checked before the older "hide this view?" prompt.
        self.assertLess(policy.index("offerGhostBeforeStories"), policy.index("effectiveAskBeforeStoryView, !ayuSettings.effectiveHideStoryViews"))

    def test_story_warning_uses_the_account_that_opens_the_viewer(self):
        stories = read("TelegramUI/Components/Stories/StoryContainerScreen/Sources/OpenStories.swift")
        gate = stories.split("private static func shadowStoryWarning(", 1)[1].split(
            "private static func openPeerStoriesCustomProceed(", 1
        )[0]
        self.assertIn("let ayuSettings = currentAyuGramSettings(accountId: context.account.id)", gate)
        self.assertNotIn("ayuGramSettingsCurrent", gate)
        self.assertEqual(gate.count("shadowStoryWarning(context: context, peerId: peerId)"), 2)

    def test_each_warning_offers_an_explicit_cancel_without_opening(self):
        stories = read("TelegramUI/Components/Stories/StoryContainerScreen/Sources/OpenStories.swift")
        feed = stories.split("static func openPeerStoriesCustom(", 1)[1]
        alerts = feed.split("let alertController = standardTextAlertController(")[1:]
        self.assertEqual(len(alerts), 2)
        for block in alerts:
            actions = block.split("parentController.present(alertController", 1)[0]
            self.assertIn('title: "Смотреть так"', actions)
            self.assertIn("title: presentationData.strings.Common_Cancel, action: {}", actions)
            self.assertIn("actionLayout: .vertical", actions)

    def test_toggle_is_on_the_ghost_screen(self):
        hub = read("SettingsUI/Sources/AyuGramSettingsController.swift")
        self.assertIn(".offerGhostBeforeStories(settings.offerGhostBeforeStories),", hub)
        self.assertIn("case .offerGhostBeforeStories: return 5.5", hub)


class DirectStoryLinkContracts(unittest.TestCase):
    def test_only_confirm_continues_and_does_not_change_view_settings(self):
        stories = read("TelegramUI/Components/Stories/StoryContainerScreen/Sources/OpenStories.swift")
        self.assertIn("static func presentShadowStoryLinkWarningIfNeeded(", stories)
        link = stories.split("static func presentShadowStoryLinkWarningIfNeeded(", 1)[1].split(
            "static func openPeerStoriesCustom(", 1
        )[0]
        self.assertIn("guard shadowStoryWarning(context: context, peerId: peerId) != nil else", link)
        self.assertIn("title: presentationData.strings.Common_Cancel, action: {}", link)
        self.assertEqual(link.count("onConfirm()"), 1)
        self.assertLess(link.index("guard !confirmed"), link.index("onConfirm()"))
        self.assertNotIn("updateAyuGramSettings", link)
        self.assertNotIn("ShadowStoryGhostSession.begin", link)

    def test_keeps_exact_story_and_rechecks_after_confirmation(self):
        urls = read("TelegramUI/Sources/OpenResolvedUrl.swift")
        link = urls.split("case let .story(peerId, id):", 1)[1].split("case let .boost(", 1)[0]
        self.assertIn("let storyId = EngineStoryId(peerId: peerId, id: id)", link)
        self.assertIn("transaction.getStory(id: storyId)", link)
        self.assertIn("SingleStoryContentContextImpl(context: context, storyId: storyId, readGlobally: true)", link)
        self.assertIn("navigationController?.pushViewController(storyContainerScreen)", link)
        self.assertIn("completion?()", link)
        self.assertLess(link.index("guard exists else"), link.index("presentShadowStoryLinkWarningIfNeeded("))
        confirm = link.split("onConfirm:", 1)[1]
        self.assertIn("storyExists().startStandalone", confirm)
        self.assertIn("if stillExists {\n                                openStory()", confirm)
        self.assertIn("} else {\n                                showExpired()", confirm)
        self.assertIn(") {\n                    return\n                }\n                openStory()", confirm)


class StoryGhostSessionContracts(unittest.TestCase):
    """Ghost from the offer lasts only while the stories are open."""

    def test_session_turns_ghost_on_and_saves_snapshot_first(self):
        session = read("TelegramUI/Components/Stories/StoryContainerScreen/Sources/ShadowStoryGhostSession.swift")
        self.assertIn('static let defaultsKey = "shadow.storyGhostSession.v1"', session)
        self.assertIn("settings.ghostMode = true", session)
        self.assertIn("settings.hideStoryViews = true", session)
        # The snapshot is written before the settings change.
        self.assertLess(session.index("ShadowStoryGhostSession.save(snapshot!)"), session.index("settings.ghostMode = true"))

    def test_session_ends_with_the_screen(self):
        screen = read("TelegramUI/Components/Stories/StoryContainerScreen/Sources/StoryContainerScreen.swift")
        self.assertIn("var shadowGhostSession: ShadowStoryGhostSession?", screen)
        self.assertEqual(screen.count("self.shadowGhostSession?.end()"), 2)
        stories = read("TelegramUI/Components/Stories/StoryContainerScreen/Sources/OpenStories.swift")
        self.assertIn("storyContainerScreen.shadowGhostSession = ghostSession", stories)
        # Stories that never opened end the session at once.
        self.assertIn("if !didHandOverGhostSession {", stories)

    def test_killed_app_restores_on_launch(self):
        shared = read("TelegramUI/Sources/SharedAccountContext.swift")
        self.assertIn("ShadowStoryGhostSession.recoverAfterLaunch(sharedContext: self)", shared)


class GreetingStickerContracts(unittest.TestCase):
    def test_greeting_card_can_be_hidden(self):
        empty = read("TelegramUI/Components/Chat/ChatEmptyNode/Sources/ChatEmptyNode.swift")
        self.assertIn("} else if currentAyuGramSettings(accountId: self.context.account.id).hideGreetingSticker {", empty)
        hub = read("SettingsUI/Sources/AyuGramSettingsController.swift")
        self.assertIn("entries.append(.hideGreetingSticker(settings.hideGreetingSticker))", hub)


class DeletedTimeContracts(unittest.TestCase):
    def test_menu_shows_deletion_time(self):
        menu = read("TelegramUI/Sources/ChatInterfaceStateContextMenus.swift")
        self.assertIn("as? DeletedMessageAttribute, deleted.date > 0", menu)
        self.assertIn("info: .deleted(deleted.date)", menu)
        self.assertIn("case deleted(Int32)", menu)
        # The row is wide enough for the time (it was cut to «удалено сегодня в 16:…»).
        self.assertIn("if case .deleted = self.item.info {\n            rightTextInset = 8.0\n            self.textNode.maximumNumberOfLines = 2", menu)
        self.assertIn('"удалено сегодня в \\($0)"', menu)
        self.assertIn('UIImage(bundleImageName: "Chat/Context Menu/Delete")', menu)


if __name__ == "__main__":
    unittest.main()
