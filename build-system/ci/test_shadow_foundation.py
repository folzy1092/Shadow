#!/usr/bin/env python3
"""Compile and run Foundation-only tests with the actual Swift compiler."""
from collections import deque
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path
import argparse
import os
import shutil
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[2]


def compile_and_run(cases, compile_case, run_case, jobs):
    """Compile a bounded window, but run tests serially in their original order.

    Some suites touch the same process-external state (e.g. UserDefaults).
    One failing compile or executable stops consumption of new cases.
    """
    if jobs < 1:
        raise ValueError("jobs must be positive")
    remaining = iter(cases)
    pending = deque()
    with ThreadPoolExecutor(max_workers=jobs) as pool:
        def submit_one():
            case = next(remaining, None)
            if case is not None:
                pending.append(pool.submit(compile_case, case))

        try:
            for _ in range(jobs):
                submit_one()
            while pending:
                executable = pending.popleft().result()
                run_case(executable)
                submit_one()
        finally:
            for future in pending:
                future.cancel()


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--jobs", type=int, choices=(1, 2), default=min(2, os.cpu_count() or 1),
                        help="parallel Swift compilations; test executables always run serially")
    args = parser.parse_args()
    compiler = shutil.which('swiftc')
    if compiler is None:
        raise SystemExit('Swift compiler unavailable. Foundation tests were NOT run.')
    cases = [
        ('round-button-layout', 'submodules/TelegramUI/Components/ChatMediaSend/Sources/ShadowRoundVideoButtonLayout.swift', 'Tests/ShadowSettings/RoundButtonLayoutTests.swift'),
        ('screenshot-anonymizer', 'submodules/TelegramCore/Sources/AyuGram/ShadowScreenshotAnonymizer.swift', 'Tests/ShadowSettings/ScreenshotAnonymizerTests.swift'),
        ('saved-media-files', 'submodules/TelegramCore/Sources/AyuGram/ShadowSavedMediaFiles.swift', 'Tests/ShadowSettings/SavedMediaFilesTests.swift'),
        ('web-push-preview', 'submodules/TelegramCore/Sources/AyuGram/ShadowWebPush.swift', 'Tests/ShadowSettings/WebPushPreviewTests.swift'),
        ('push-diagnostics', 'submodules/TelegramCore/Sources/AyuGram/ShadowPushDiagnostics.swift', 'Tests/ShadowSettings/PushDiagnosticsTests.swift'),
        ('code-signature', 'submodules/TelegramCore/Sources/AyuGram/ShadowCodeSignature.swift', 'Tests/ShadowSettings/CodeSignatureTests.swift'),
        ('own-server-presence', 'submodules/TelegramCore/Sources/AyuGram/ShadowOwnServerPresence.swift', 'Tests/ShadowSettings/OwnServerPresenceTests.swift'),
        ('screenshot-grouping', 'submodules/TelegramUI/Sources/Chat/ShadowMessageScreenshotGrouping.swift', 'Tests/ShadowSettings/ScreenshotGroupingTests.swift'),
        ('peer-name', 'submodules/TelegramCore/Sources/AyuGram/ShadowPeerName.swift', 'Tests/ShadowSettings/PeerNameTests.swift'),
        ('message-screenshot', 'submodules/TelegramCore/Sources/AyuGram/ShadowMessageScreenshotSettings.swift', 'Tests/ShadowSettings/MessageScreenshotTests.swift'),
        ('document', 'submodules/TelegramCore/Sources/AyuGram/ShadowSettingsDocument.swift', 'Tests/ShadowSettings/DocumentTests.swift'),
        ('update-check', 'submodules/TelegramCore/Sources/AyuGram/ShadowUpdateCheck.swift', 'Tests/ShadowSettings/UpdateCheckTests.swift'),
        ('chat-lock', ('submodules/TelegramCore/Sources/AyuGram/ShadowChatLock.swift', 'submodules/TelegramCore/Sources/AyuGram/ShadowDisguise.swift'), 'Tests/ShadowSettings/ChatLockTests.swift'),
        ('crash-reports', 'submodules/TelegramCore/Sources/AyuGram/ShadowCrashReports.swift', 'Tests/ShadowSettings/CrashReportsTests.swift'),
        ('online-history', 'submodules/TelegramCore/Sources/AyuGram/ShadowOnlineHistory.swift', 'Tests/ShadowSettings/OnlineHistoryTests.swift'),
        ('account-loss-log', 'submodules/TelegramCore/Sources/AyuGram/ShadowAccountLossLog.swift', 'Tests/ShadowSettings/AccountLossLogTests.swift'),
        ('intruder-log', ('submodules/TelegramCore/Sources/AyuGram/ShadowIntruderLog.swift', 'submodules/TelegramCore/Sources/AyuGram/ShadowDisguise.swift'), 'Tests/ShadowSettings/IntruderLogTests.swift'),
        ('disguise', 'submodules/TelegramCore/Sources/AyuGram/ShadowDisguise.swift', 'Tests/ShadowSettings/DisguiseTests.swift'),
        ('spaces', ('submodules/TelegramCore/Sources/AyuGram/ShadowSpaces.swift', 'submodules/TelegramCore/Sources/AyuGram/ShadowChatLock.swift', 'submodules/TelegramCore/Sources/AyuGram/ShadowDisguise.swift'), 'Tests/ShadowSettings/SpacesTests.swift'),
        ('duress', ('submodules/TelegramCore/Sources/AyuGram/ShadowDuress.swift', 'submodules/TelegramCore/Sources/AyuGram/ShadowSpaces.swift', 'submodules/TelegramCore/Sources/AyuGram/ShadowChatLock.swift', 'submodules/TelegramCore/Sources/AyuGram/ShadowDisguise.swift'), 'Tests/ShadowSettings/DuressTests.swift'),
        ('device-access', ('submodules/TelegramCore/Sources/AyuGram/ShadowDeviceAccess.swift', 'submodules/TelegramCore/Sources/AyuGram/ShadowPaperclip.swift', 'submodules/TelegramCore/Sources/AyuGram/ShadowActivityImitationMode.swift'), 'Tests/ShadowSettings/DeviceAccessTests.swift'),
        ('message-filters', 'submodules/TelegramCore/Sources/AyuGram/ShadowMessageFilters.swift', 'Tests/ShadowSettings/MessageFiltersTests.swift'),
        ('ad-filter', 'submodules/TelegramCore/Sources/AyuGram/ShadowAdFilter.swift', 'Tests/ShadowSettings/AdFilterTests.swift'),
        ('read-all-accounts', 'submodules/TelegramCore/Sources/AyuGram/ShadowReadAllAccountsPolicy.swift', 'Tests/ShadowSettings/ReadAllAccountsTests.swift'),
        ('feed', 'submodules/TelegramCore/Sources/AyuGram/ShadowFeed.swift', 'Tests/ShadowSettings/FeedTests.swift'),
        ('chat-streak', 'submodules/TelegramCore/Sources/AyuGram/ShadowChatStreak.swift', 'Tests/ShadowSettings/ChatStreakTests.swift'),
        ('chat-banners', 'submodules/TelegramCore/Sources/AyuGram/ShadowChatBanners.swift', 'Tests/ShadowSettings/ChatBannersTests.swift'),
        ('business-bot-panel', 'submodules/TelegramCore/Sources/AyuGram/ShadowBusinessBotPanel.swift', 'Tests/ShadowSettings/BusinessBotPanelTests.swift'),
        ('stars-balance', 'submodules/TelegramCore/Sources/AyuGram/ShadowStarsBalance.swift', 'Tests/ShadowSettings/StarsBalanceTests.swift'),
        ('fake-gift', 'submodules/TelegramCore/Sources/AyuGram/ShadowFakeGift.swift', 'Tests/ShadowSettings/FakeGiftTests.swift'),
        ('silent-send', 'submodules/TelegramCore/Sources/AyuGram/ShadowSilentSend.swift', 'Tests/ShadowSettings/SilentSendTests.swift'),
        ('input-translation', 'submodules/TelegramCore/Sources/AyuGram/ShadowInputTranslation.swift', 'Tests/ShadowSettings/InputTranslationTests.swift'),
        ('input-toolbar', ('submodules/TelegramCore/Sources/AyuGram/ShadowInputToolbar.swift', 'submodules/TelegramCore/Sources/AyuGram/ShadowPaperclip.swift', 'submodules/TelegramCore/Sources/AyuGram/ShadowActivityImitationMode.swift'), 'Tests/ShadowSettings/InputToolbarTests.swift'),
        ('activity-imitation', ('submodules/TelegramCore/Sources/AyuGram/ShadowActivityImitationMode.swift', 'submodules/TelegramCore/Sources/AyuGram/ShadowPaperclip.swift'), 'Tests/ShadowSettings/ActivityImitationTests.swift'),
        ('local-pins', 'submodules/TelegramCore/Sources/AyuGram/ShadowLocalPins.swift', 'Tests/ShadowSettings/LocalPinsTests.swift'),
        ('chat-titles', 'submodules/TelegramCore/Sources/AyuGram/ShadowChatTitles.swift', 'Tests/ShadowSettings/ChatTitlesTests.swift'),
        ('chat-stats', ('submodules/TelegramCore/Sources/AyuGram/ShadowChatStats.swift', 'submodules/TelegramCore/Sources/AyuGram/ShadowChatStatsPage.swift'), 'Tests/ShadowSettings/ChatStatsTests.swift'),
        ('links', 'submodules/TelegramCore/Sources/AyuGram/ShadowLinks.swift', 'Tests/ShadowSettings/LinksTests.swift'),
        ('header-buttons', 'submodules/TelegramCore/Sources/AyuGram/ShadowHeaderButtons.swift', 'Tests/ShadowSettings/HeaderButtonsTests.swift'),
        ('setting-links', ('submodules/TelegramCore/Sources/AyuGram/ShadowSettingLinks.swift', 'submodules/TelegramCore/Sources/AyuGram/ShadowLinks.swift', 'submodules/TelegramCore/Sources/AyuGram/ShadowVoiceTime.swift', 'submodules/TelegramCore/Sources/AyuGram/ShadowReplyTimecode.swift', 'submodules/TelegramCore/Sources/AyuGram/ShadowFeed.swift', 'submodules/TelegramCore/Sources/AyuGram/ShadowBusinessBotPanel.swift', 'submodules/TelegramCore/Sources/AyuGram/ShadowSilentSend.swift', 'submodules/TelegramCore/Sources/AyuGram/ShadowMediaSendQuality.swift', 'submodules/TelegramCore/Sources/AyuGram/ShadowEditHistoryRetention.swift', 'submodules/TelegramCore/Sources/AyuGram/ShadowActivityOnline.swift'), 'Tests/ShadowSettings/SettingLinksTests.swift'),
        ('voice-time', 'submodules/TelegramCore/Sources/AyuGram/ShadowVoiceTime.swift', 'Tests/ShadowSettings/VoiceTimeTests.swift'),
        ('chat-voice-speed', 'submodules/TelegramCore/Sources/AyuGram/ShadowChatVoiceSpeed.swift', 'Tests/ShadowSettings/ChatVoiceSpeedTests.swift'),
        ('reply-timecode', ('submodules/TelegramCore/Sources/AyuGram/ShadowReplyTimecode.swift', 'submodules/TelegramCore/Sources/AyuGram/ShadowVoiceTime.swift'), 'Tests/ShadowSettings/ReplyTimecodeTests.swift'),
        ('edit-history-retention', 'submodules/TelegramCore/Sources/AyuGram/ShadowEditHistoryRetention.swift', 'Tests/ShadowSettings/EditHistoryRetentionTests.swift'),
        ('registration-date', 'submodules/TelegramCore/Sources/AyuGram/ShadowRegistrationDate.swift', 'Tests/ShadowSettings/RegistrationDateTests.swift'),
        ('build-status', 'submodules/TelegramCore/Sources/AyuGram/ShadowBuildStatus.swift', 'Tests/ShadowSettings/BuildStatusTests.swift'),
        ('chat-export', 'submodules/TelegramCore/Sources/AyuGram/ShadowChatExport.swift', 'Tests/ShadowSettings/ChatExportTests.swift'),
        ('search', 'submodules/SettingsUI/Sources/ShadowSettingsSearchIndex.swift', 'Tests/ShadowSettings/SearchTests.swift'),
        ('tab-bar-scroll', 'submodules/Display/Source/TabBarScrollState.swift', 'Tests/ShadowSettings/TabBarScrollTests.swift'),
        ('activity-online', 'submodules/TelegramCore/Sources/AyuGram/ShadowActivityOnline.swift', 'Tests/ShadowSettings/ActivityOnlineTests.swift'),
        ('upload-tuning', 'submodules/TelegramCore/Sources/AyuGram/ShadowUploadTuning.swift', 'Tests/ShadowSettings/UploadTuningTests.swift'),
        ('pasted-files', 'submodules/TelegramUI/Components/Chat/ChatTextInputPanelNode/Sources/ShadowPastedFiles.swift', 'Tests/ShadowSettings/PastedFilesTests.swift'),
        ('text-drop-policy', 'submodules/TelegramUI/Components/RichTextEditor/Sources/RichTextEditorUIKit/ShadowTextDropPolicy.swift', 'Tests/ShadowSettings/TextDropPolicyTests.swift'),
        ('self-update', ('submodules/ShadowSelfUpdate/Sources/ShadowProvisioningProfile.swift', 'submodules/ShadowSelfUpdate/Sources/ShadowBundlePreparer.swift', 'submodules/ShadowSelfUpdate/Sources/ShadowLocalTLSIdentity.swift', 'submodules/ShadowSelfUpdate/Sources/ShadowInstallLinks.swift', 'submodules/ShadowSelfUpdate/Sources/ShadowInstallDiagnostics.swift', 'submodules/ShadowSelfUpdate/Sources/ShadowNotificationServiceSigning.swift'), 'Tests/ShadowSettings/SelfUpdateTests.swift'),
    ]
    with tempfile.TemporaryDirectory(prefix='shadow-foundation-tests-') as directory:
        def compile_case(case):
            name, sources, tests = case
            if isinstance(sources, str):
                sources = (sources,)
            executable = Path(directory) / (name + '-tests')
            subprocess.run([
                compiler, '-warnings-as-errors', '-o', str(executable),
                *(str(ROOT / source) for source in sources), str(ROOT / tests),
            ], check=True)
            return executable

        compile_and_run(cases, compile_case, lambda exe: subprocess.run([str(exe)], check=True), args.jobs)


if __name__ == '__main__':
    main()
