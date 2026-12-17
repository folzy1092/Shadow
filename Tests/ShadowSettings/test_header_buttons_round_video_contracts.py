"""Source contracts: custom header buttons, round video from the gallery, settings sync."""
from pathlib import Path
import re
import unittest

ROOT = Path(__file__).resolve().parents[2]
SUB = ROOT / "submodules"


def read(path):
    return (SUB / path).read_text(encoding="utf-8")


class HeaderButtonsContracts(unittest.TestCase):
    def test_setting_is_stored_and_decoded(self):
        settings = read("TelegramCore/Sources/AyuGram/AyuGramSettings.swift")
        self.assertIn("public var headerButtons: ShadowHeaderButtons = .stock", settings)
        self.assertIn('forKey: "headerButtonsV1"', settings)
        self.assertEqual(settings.count('"headerButtonsV1"'), 2)

    def test_actions_are_stored_as_strings(self):
        # Postbox's Codable adapter traps on raw enums (test_shadow_postbox.py).
        model = read("TelegramCore/Sources/AyuGram/ShadowHeaderButtons.swift")
        self.assertNotIn("ShadowHeaderAction: String, Codable", model)
        self.assertIn("public var actionValue: String", model)
        self.assertIn("Foundation", model)
        self.assertNotIn("import Postbox", model)

    def test_every_action_is_handled(self):
        model = read("TelegramCore/Sources/AyuGram/ShadowHeaderButtons.swift")
        enum = model.split("public enum ShadowHeaderAction", 1)[1].split("public init(storedValue", 1)[0]
        actions = re.findall(r"^\s+case (\w+)$", enum, re.M)
        self.assertGreaterEqual(len(actions), 20)
        chat_list = read("ChatListUI/Sources/ChatListController.swift")
        perform = chat_list.split("fileprivate func shadowPerformHeaderAction", 1)[1]
        icons = chat_list.split("private func shadowHeaderButtonIcon", 1)[1].split("\n}\n", 1)[0]
        for action in actions:
            self.assertIn(f".{action}", perform, action)
            self.assertIn(f".{action}", icons, action)

    def test_header_uses_custom_buttons_outside_disguise(self):
        chat_list = read("ChatListUI/Sources/ChatListController.swift")
        self.assertIn("!ShadowDisguise.shared.isFull && !shadowHeader.buttons.isStock", chat_list)
        self.assertIn("extraLeftButtons: primaryContext.extraLeftButtons", chat_list)
        self.assertIn("if let shadowRightButtons = self.shadowRightButtons", chat_list)
        header = read("TelegramUI/Components/ChatListHeaderComponent/Sources/ChatListHeaderComponent.swift")
        # Telegram 13.1: the header hands them to the navigation bar's content,
        # which lays them out after the left button.
        self.assertIn("extraLeftButtons: content.extraLeftButtons", header)
        bar = read("TelegramUI/Components/NavigationBarComponent/Sources/NavigationBarContentView.swift")
        self.assertIn("for extraButton in content.extraLeftButtons", bar)

    def test_settings_screen_is_reachable(self):
        ui = read("SettingsUI/Sources/AyuGramSettingsController.swift")
        self.assertIn("controller?.push(shadowHeaderButtonsController(context: context))", ui)
        router = read("SettingsUI/Sources/ShadowLinkRouter.swift")
        self.assertIn('case "header", "buttons":', router)
        catalog = read("SettingsUI/Sources/ShadowSettingsSearchIndex.swift")
        self.assertIn('entryId: 111, title: "Кнопки шапки"', catalog)


class RoundVideoContracts(unittest.TestCase):
    def test_editor_toggle(self):
        interface = read("LegacyComponents/Sources/TGMediaPickerGalleryInterfaceView.m")
        self.assertIn("@selector(toggleSendAsRound)", interface)
        self.assertIn("_roundButton.selected = isRoundVideo;", interface)
        self.assertIn("if (adjustments.sendAsGif || isRoundVideo)", interface)
        item = read("LegacyComponents/Sources/TGMediaPickerGalleryVideoItemView.m")
        self.assertIn("- (void)toggleSendAsRound", item)
        self.assertIn("TGVideoEditMaximumRoundVideoDuration", item)
        self.assertIn("_playerView.layer.cornerRadius = isRound", item)

    def test_toggle_sits_above_mute_not_under_counter(self):
        # In portrait the right end of the mute row is the selection counter
        # ("1" after checking an item); the toggle used to sit under it.
        interface = read("LegacyComponents/Sources/TGMediaPickerGalleryInterfaceView.m")
        frame = interface.split("- (CGRect)_roundButtonFrameForMuteFrame:(CGRect)muteFrame", 1)[1].split("\n}\n", 1)[0]
        self.assertIn("muteFrame.origin.x, muteFrame.origin.y - size.height", frame)
        self.assertNotIn("screenEdges.right", frame)
        self.assertIn("_roundButton.frame = [self _roundButtonFrameForMuteFrame:_muteButton.frame];", interface)

    def test_video_track_readiness_refreshes_the_round_button_without_a_layout(self):
        # A first gallery layout can run before the asynchronous main video track arrives.
        # Toggling mute/GIF used to accidentally fix it by forcing another full layout.
        ui = "TelegramUI/Components/ChatMediaEditorScreen/Sources/"
        video = read(ui + "ChatMediaEditorScreenVideo.swift")
        observer = video.split("private func startPlayerStateUpdates(", 1)[1].split("@objc private func", 1)[0]
        self.assertLess(observer.index("let wasScrubberShown = self.isVideoScrubberShown"),
                        observer.index("self.playerState = playerState"))
        on_edge = observer.split("if wasScrubberShown != self.isVideoScrubberShown {", 1)[1].split("}", 1)[0]
        self.assertIn("self.shadowUpdateRoundButtonVisibility(", on_edge)
        self.assertNotIn("self.requestLayout(", on_edge)

        round_controls = read(ui + "ChatMediaEditorScreenShadowRound.swift")
        layout, visibility = round_controls.split("func shadowUpdateRoundButtonVisibility(", 1)
        self.assertIn("self.shadowUpdateRoundButtonVisibility(layout: layout, transition: transition)", layout)
        visibility = visibility.split("private func shadowUpdateRoundMask()", 1)[0]
        self.assertIn("guard let button = self.shadowRoundButton", visibility)
        self.assertIn("!self.isVideoScrubberShown", visibility)
        self.assertIn("alpha: isHidden ? 0.0 : 1.0", visibility)
        self.assertIn("button.isUserInteractionEnabled = !isHidden", visibility)

    def test_preview_and_converter_use_the_same_square(self):
        adjustments = read("LegacyComponents/Sources/TGVideoEditAdjustments.m")
        self.assertIn("const NSTimeInterval TGVideoEditMaximumRoundVideoDuration = 60.0;", adjustments)
        self.assertIn("roundVideoCropRectForCropRect:_cropRect originalSize:_originalSize", adjustments)
        item = read("LegacyComponents/Sources/TGMediaPickerGalleryVideoItemView.m")
        self.assertIn("[TGVideoEditAdjustments roundVideoCropRectForCropRect:cropRect originalSize:_videoDimensions]", item)

    def test_sent_as_round_video(self):
        pickers = read("LegacyMediaPickerUI/Sources/LegacyMediaPickers.swift")
        self.assertIn("roundAdjustments.isRoundVideo()", pickers)
        self.assertIn("isRoundVideo ? [.instantRoundVideo] : [.supportsStreaming]", pickers)
        self.assertIn("localGroupingKey: isRoundVideo ? nil : item.groupedId", pickers)
        self.assertIn("caption = nil", pickers)


class SettingsSyncContracts(unittest.TestCase):
    def test_sync_reads_stored_values(self):
        settings = read("TelegramCore/Sources/AyuGram/AyuGramSettings.swift")
        stored = settings.split("public func shadowStoredAyuGramSettings(postbox: Postbox)", 1)[1].split("\n}\n", 1)[0]
        self.assertNotIn("shadowDisguiseMasked", stored)
        manager = read("TelegramUI/Sources/ShadowSettingsSyncManager.swift")
        self.assertIn("shadowStoredAyuGramSettings(postbox:", manager)
        self.assertNotIn("currentAyuGramSettings", manager)
        self.assertNotIn("ayuGramSettingsCurrent", manager)

    def test_late_echoes_never_swap_values_between_accounts(self):
        manager = read("TelegramUI/Sources/ShadowSettingsSyncManager.swift")
        process = manager.split("private func process(", 1)[1]
        # `known` is what was last seen on an account, never what was written
        # to it: a stale value before the echo is not a change made there.
        self.assertNotIn("self.known[peerId] = target", process)
        self.assertIn("self.pending[peerId]?.firstIndex(of: synced)", process)
        self.assertIn("queue.append(target)", process)

        # The same algorithm in Python: two quick edits on A, B's echoes late,
        # and A re-emitting (ghostLastSeenTimestamp) before they land.
        known, pending, writes = {}, {}, []

        def process_values(values):
            source = None
            for peer, value in values:
                queue = pending.get(peer, [])
                if value in queue:
                    del queue[:queue.index(value) + 1]
                    known[peer] = value
                    continue
                if peer in known and known[peer] != value:
                    source = (peer, value)
                known[peer] = value
            if source is None:
                return
            for peer, value in values:
                if peer != source[0] and value != source[1]:
                    pending.setdefault(peer, []).append(source[1])
                    writes.append((peer, source[1]))

        process_values([("A", "W"), ("B", "W")])
        process_values([("A", "X"), ("B", "W")])  # edit 1
        process_values([("A", "X"), ("B", "W")])  # A re-emits before B's echo
        process_values([("A", "Y"), ("B", "W")])  # edit 2
        process_values([("A", "Y"), ("B", "X")])  # late echo of edit 1
        process_values([("A", "Y"), ("B", "Y")])  # echo of edit 2
        self.assertEqual(writes, [("B", "X"), ("B", "Y")])
        self.assertEqual(known, {"A": "Y", "B": "Y"})
        self.assertEqual(pending.get("A", []), [])
        self.assertEqual(pending["B"], [])

    def test_runtime_state_is_not_synced(self):
        sync = read("TelegramCore/Sources/AyuGram/ShadowSettingsSync.swift")
        self.assertIn("result.ghostLastSeenTimestamp = target.ghostLastSeenTimestamp", sync)

    def test_installed_and_reachable(self):
        shared = read("TelegramUI/Sources/SharedAccountContext.swift")
        self.assertIn("ShadowSettingsSyncManager.install(sharedContext: self)", shared)
        ui = read("SettingsUI/Sources/AyuGramSettingsController.swift")
        self.assertIn("func shadowSettingsSyncController(context: AccountContext)", ui)
        self.assertIn("shadowStoredAyuGramSettingsOnce(postbox: context.account.postbox)", ui)
        router = read("SettingsUI/Sources/ShadowLinkRouter.swift")
        self.assertIn('case "sync":', router)


if __name__ == "__main__":
    unittest.main()
