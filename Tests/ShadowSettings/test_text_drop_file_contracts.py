from pathlib import Path
import unittest

ROOT = Path(__file__).resolve().parents[2]
UI = ROOT / "submodules" / "TelegramUI"
ENGINE = UI / "Components/RichTextEditor/Sources/RichTextEngineEditor/RichTextEngineEditorView+DragAndDrop.swift"
LEGACY = UI / "Components/Chat/ChatInputTextNode/Sources/ChatInputTextNode.swift"
POLICY = UI / "Components/RichTextEditor/Sources/RichTextEditorUIKit/ShadowTextDropPolicy.swift"
CONTROLLER = UI / "Sources/ChatController.swift"


class TextDropFileContracts(unittest.TestCase):
    def test_engine_filters_external_provider_before_loading_text(self):
        source = ENGINE.read_text()
        before, loader = source.split("    static func loadSource(from session:", 1)
        self.assertIn("guard session.localDragSession == nil else { return providers }", before)
        self.assertIn("providers.filter { !ShadowTextDropPolicy.isFileProvider($0) }", before)
        self.assertIn("Self.textProviders(in: session).contains", before)
        self.assertIn("let providers = Self.textProviders(in: session)", loader)
        self.assertLess(loader.index("guard !providers.isEmpty"), loader.index("provider.loadObject"))

    def test_legacy_has_a_retained_delegate_and_ordinary_drops_keep_uikit_proposal(self):
        self.assertIn("self.textDropDelegate = self.shadowFileDropDelegate", LEGACY.read_text())
        source = POLICY.read_text()
        self.assertIn("session.localDragSession == nil", source)
        self.assertIn("return UITextDropProposal(operation: .cancel)", source)
        self.assertIn("return drop.suggestedProposal", source)
        self.assertNotIn("loadObject", source)

    def test_parent_photo_drop_is_unchanged(self):
        source = CONTROLLER.read_text()
        start = source.index("public func dropInteraction(_ interaction: UIDropInteraction, canHandle session:")
        block = source[start:source.index("public func dropInteraction(_ interaction: UIDropInteraction, sessionDidExit session:", start)]
        self.assertIn("session.loadObjects(ofClass: UIImage.self)", block)
        self.assertNotIn("ShadowTextDropPolicy", block)
