"""«В сети по активности» (AyuGramSettings.activityOnline, SHADOW_AGENT_MAP §5o)."""
from pathlib import Path
import unittest

ROOT = Path(__file__).resolve().parents[2]


def read(path):
    return (ROOT / path).read_text(encoding="utf-8")


class ActivityOnlineContracts(unittest.TestCase):
    def test_every_upstream_30_second_window_uses_the_setting(self):
        for path in ["submodules/TelegramStringFormatting/Sources/PresenceStrings.swift", "submodules/PeerPresenceStatusManager/Sources/PeerPresenceStatusManager.swift"]:
            source = read(path)
            self.assertNotIn("presence.lastActivity + 30", source, path)
            self.assertIn("presence.lastActivity + shadowActivityOnlineWindow()", source, path)

    def test_chat_list_follows_the_toggle_not_the_window(self):
        settings = read("submodules/TelegramCore/Sources/AyuGram/AyuGramSettings.swift")
        self.assertIn("return shadowActivityOnlineEnabled() ? lastActivity : 0", settings)

    def test_chat_list_keeps_last_activity_for_the_dot(self):
        source = read("submodules/ChatListUI/Sources/Node/ChatListItem.swift")
        self.assertEqual(source.count("shadowChatListLastActivity("), 3)
        self.assertNotIn("EnginePeer.Presence(status: presence.status, lastActivity: 0)", source)

    def test_typing_counts_and_scheduled_messages_do_not(self):
        self.assertIn("currentAyuGramSettings(transaction: transaction).activityOnline", read("submodules/TelegramCore/Sources/State/Sync/StateReplay+Typing.swift"))
        self.assertIn("ShadowActivityOnline.messageCountsAsActivity(", read("submodules/TelegramCore/Sources/State/Sync/StateReplayPrepass.swift"))

    def test_toggle_is_in_settings_transfer_links_and_search(self):
        self.assertIn('"activityOnline": \\.activityOnline', read("submodules/TelegramCore/Sources/AyuGram/ShadowSettingsTransfer.swift"))
        self.assertIn('"activityOnline"', read("submodules/TelegramCore/Sources/AyuGram/ShadowSettingsDocument.swift"))
        self.assertIn('slug: "activity-online", entryId: 41', read("submodules/TelegramCore/Sources/AyuGram/ShadowSettingLinks.swift"))
        self.assertIn('entryId: 41, title: "В сети по активности"', read("submodules/SettingsUI/Sources/ShadowSettingsSearchIndex.swift"))
        self.assertIn('slug: "activity-online-duration", entryId: 42, key: "activityOnlineDuration"', read("submodules/TelegramCore/Sources/AyuGram/ShadowSettingLinks.swift"))
        self.assertIn('"activityOnlineDuration": \\.activityOnlineDuration', read("submodules/TelegramCore/Sources/AyuGram/ShadowSettingLinksApply.swift"))
        self.assertIn('key == "activityOnlineDuration" && (0...3).contains(number)', read("submodules/TelegramCore/Sources/AyuGram/ShadowSettingsDocument.swift"))
        transfer = read("submodules/TelegramCore/Sources/AyuGram/ShadowSettingsTransfer.swift")
        self.assertIn('values["activityOnlineDuration"] = .integer(Int64(settings.activityOnlineDuration))', transfer)
        self.assertIn('case "activityOnlineDuration": updated.activityOnlineDuration = ShadowActivityOnline.normalized(', transfer)
        controller = read("submodules/SettingsUI/Sources/AyuGramSettingsController.swift")
        self.assertIn("case .activityOnlineDuration: return 42", controller)
        self.assertIn("s.activityOnlineDuration = choice", controller)
        self.assertIn("case .activityOnline: return 41", controller)
        self.assertIn("entries.append(.activityOnline(settings.activityOnline))", controller)


if __name__ == "__main__":
    unittest.main()
