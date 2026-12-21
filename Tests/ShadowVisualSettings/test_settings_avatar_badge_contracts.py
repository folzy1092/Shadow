"""Integration contracts for the numeric badge on the bottom Settings tab."""

import unittest
from test_source_contracts import CORE, UI, read_source, section

KEY = "hideOtherAccountsSettingsBadge"
OLD = UI + "Components/PeerInfo/PeerInfoScreen/Sources/"
NEW = UI + "Components/PeerInfo/ProfileScreen/Sources/Settings/"
SHADOW_UI = "submodules/SettingsUI/Sources/"


class SettingsAvatarBadgeContracts(unittest.TestCase):
    def test_preference_is_per_account_reactive_and_defaults_to_show(self):
        prefs = read_source(CORE + "AyuGramSettings.swift")
        self.assertIn(f"public var {KEY}: Bool = false", prefs)
        self.assertIn(f'self.{KEY} = ((try container.decodeIfPresent(Int32.self, forKey: "{KEY}")) ?? 0) != 0', prefs)
        self.assertIn(f'try container.encode((self.{KEY} ? 1 : 0) as Int32, forKey: "{KEY}")', prefs)
        for file in (OLD + "PeerInfoScreen.swift", NEW + "SettingsTabItem.swift"):
            with self.subTest(file=file):
                source = read_source(file)
                projection = section(source, "let hideUnreadBadge", "let accountTabBarAvatar:")
                self.assertIn("ayuGramSettings(postbox: context.account.postbox)", projection)
                self.assertIn(f"|> map {{ $0.{KEY} }}", projection)
                self.assertIn("combineLatest(notificationsFromAllAccounts, avatarPeerAndOthersBadge, hideUnreadBadge)", projection)
                self.assertIn("settingsTabOtherAccountsUnread(otherAccountsUnread: avatarPeerAndOthersBadge.1", projection)

    def test_only_the_tab_count_is_filtered(self):
        legacy = read_source(OLD + "PeerInfoScreen.swift")
        v2 = read_source(NEW + "SettingsTabItem.swift")
        self.assertIn('hasWarning ? "!" : otherAccountsBadge', legacy)
        self.assertIn('case .attention:', v2)
        self.assertIn('badgeValue = "!"', v2)
        self.assertIn("otherAccountsUnread: accountTabBarAvatarBadge", v2)
        for file in (OLD + "PeerInfoSettingsItems.swift", NEW + "SettingsRowViews.swift"):
            source = read_source(file)
            self.assertIn("badgeCount > 0", source)
            self.assertNotIn(KEY, source)
        for file in (OLD + "PeerInfoScreen.swift", NEW + "SettingsScreen.swift"):
            source = read_source(file)
            self.assertIn("self.accountsAndPeersValue", source)
            self.assertNotIn(KEY, source.split("guard let (maybePrimary, other)", 1)[-1])

    def test_visible_searchable_and_transferable_as_boolean(self):
        settings = read_source(SHADOW_UI + "AyuGramSettingsController.swift")
        self.assertIn(f"entries.append(.{KEY}(settings.{KEY}))", settings)
        self.assertIn(f"arguments.updateSetting {{ $0.{KEY} = value }}", settings)
        self.assertIn(f"case .{KEY}: return 144", settings)
        self.assertIn("entryId: 144", read_source(SHADOW_UI + "ShadowSettingsSearchIndex.swift"))
        self.assertIn(f'"{KEY}"', read_source(CORE + "ShadowSettingsDocument.swift"))
        self.assertIn(f'"{KEY}": \\.{KEY}', read_source(CORE + "ShadowSettingsTransfer.swift"))
        self.assertIn(f'slug: "hide-settings-avatar-count", entryId: 144, key: "{KEY}"', read_source(CORE + "ShadowSettingLinks.swift"))
