"""Source contracts: «Ускорение отправки медиа» (2.6.0): the toggle changes nothing while it is off."""
from pathlib import Path
import unittest

ROOT = Path(__file__).resolve().parents[2]
SUB = ROOT / "submodules"


def read(path):
    return (SUB / path).read_text(encoding="utf-8")


class UploadAcceleratorContracts(unittest.TestCase):
    def test_setting_is_wired_everywhere(self):
        settings = read("TelegramCore/Sources/AyuGram/AyuGramSettings.swift")
        self.assertIn("public var mediaUploadAccelerator: Bool = false", settings)
        self.assertIn('forKey: "mediaUploadAccelerator")) ?? 0) != 0', settings)
        self.assertIn('forKey: "mediaUploadAccelerator")', settings.split("func encode")[1])
        self.assertIn("settings.mediaUploadAccelerator = false", settings)
        self.assertIn('"mediaUploadAccelerator"', read("TelegramCore/Sources/AyuGram/ShadowSettingsDocument.swift"))
        self.assertIn('"mediaUploadAccelerator": \\.mediaUploadAccelerator', read("TelegramCore/Sources/AyuGram/ShadowSettingsTransfer.swift"))
        self.assertIn('slug: "upload-accelerator", entryId: 143, key: "mediaUploadAccelerator"', read("TelegramCore/Sources/AyuGram/ShadowSettingLinks.swift"))
        screen = read("SettingsUI/Sources/AyuGramSettingsController.swift")
        self.assertIn("case .mediaUploadAccelerator: return 143", screen)
        self.assertIn("entries.append(.mediaUploadAccelerator(settings.mediaUploadAccelerator))", screen)
        self.assertIn("entryId: 143, title: \"Ускорение отправки медиа\"", read("SettingsUI/Sources/ShadowSettingsSearchIndex.swift"))
        self.assertIn("`shadow://customization/upload-accelerator`", (ROOT / "docs/shadow-links.md").read_text(encoding="utf-8"))

    def test_uploader_asks_the_tuning_not_constants(self):
        upload = read("TelegramCore/Sources/Network/MultipartUpload.swift")
        self.assertIn("ShadowUploadTuning.parallelParts(accelerated: shadowAccelerated, increaseParallelParts: increaseParallelParts)", upload)
        self.assertIn("ShadowUploadTuning.smallFilePartSize(accelerated: self.shadowAccelerated, useLargerParts: self.useLargerParts)", upload)
        # Only chat uploads ask, and the account's own toggle decides.
        self.assertIn("shadowAccelerate && currentAyuGramSettings(mediaBox: postbox.mediaBox).mediaUploadAccelerator", upload)
        self.assertIn("shadowAccelerate: Bool = false", upload)
        # The 30 parts of the history import and the 3 of everything else stay as numbers in one place.
        self.assertNotIn("self.parallelParts = 30", upload)
        tuning = read("TelegramCore/Sources/AyuGram/ShadowUploadTuning.swift")
        self.assertIn("stockSmallFilePartSize: Int64 = 16 * 1024", tuning)
        self.assertIn("stockParallelParts = 3", tuning)
        self.assertIn("increasedParallelParts = 30", tuning)
        self.assertIn("shadowAccelerate: true", read("TelegramCore/Sources/State/MessageMediaPreuploadManager.swift"))

    def test_album_overlap_only_inside_one_album(self):
        manager = read("TelegramCore/Sources/State/PendingMessageManager.swift")
        self.assertIn("ShadowUploadTuning.canStartUpload(accelerated: accelerated, isAlbumMember: groupId != nil, uploadingInGroup: uploadingInGroup, otherUploading: otherUploading)", manager)
        self.assertIn("canBeginUploadingMessage(id: message.id, type: type, groupId: message.groupingKey)", manager)
        self.assertIn("canBeginUploadingMessage(id: contextId, type: context.contentType ?? .media, groupId: groupId)", manager)
        self.assertIn("if groupId != nil && currentAyuGramSettings(mediaBox: self.postbox.mediaBox).mediaUploadAccelerator {", manager)

    def test_every_upload_is_logged(self):
        upload = read("TelegramCore/Sources/Network/MultipartUpload.swift")
        self.assertIn('Logger.shared.log("ShadowUpload", ShadowUploadTuning.logLine(', upload)
        # No completion bypasses the one log line.
        body = upload.split("final class MultipartUploadManager")[1].split("enum MultipartUploadResult")[0]
        self.assertEqual(body.count("self.completed("), 1)
        self.assertEqual(body.count("self?.completed("), 0)
        manager = read("TelegramCore/Sources/State/PendingMessageManager.swift")
        self.assertIn('Logger.shared.log("ShadowUpload", "queue msg=', manager)

    def test_foundation_tests_are_registered(self):
        ci = (ROOT / "build-system/ci/test_shadow_foundation.py").read_text(encoding="utf-8")
        self.assertIn("ShadowUploadTuning.swift", ci)
        self.assertIn("UploadTuningTests.swift", ci)


if __name__ == "__main__":
    unittest.main()
