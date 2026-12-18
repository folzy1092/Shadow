import Foundation

/// Text editors may read a document provider's string representation even when the user lifted
/// the file itself. Decide from provider metadata; never read file contents or paths to classify it.
public enum ShadowTextDropPolicy {
    public static func isFile(
        suggestedName: String?,
        hasFileURL: Bool,
        hasText: Bool,
        hasOpenInPlaceText: Bool,
        hasMedia: Bool
    ) -> Bool {
        let suffix = ((suggestedName ?? "") as NSString).pathExtension.lowercased()
        if hasOpenInPlaceText || (hasText && suffix == "txt") {
            return true
        }
        // Do not take photos/videos away from UIKit or the chat's existing media drop handler.
        return hasFileURL && !hasMedia
    }
}

#if canImport(Darwin)
extension ShadowTextDropPolicy {
    @MainActor
    public static func isFileProvider(_ provider: NSItemProvider) -> Bool {
        return isFile(
            suggestedName: provider.suggestedName,
            hasFileURL: provider.hasItemConformingToTypeIdentifier("public.file-url"),
            hasText: provider.hasItemConformingToTypeIdentifier("public.text") || provider.canLoadObject(ofClass: NSString.self),
            hasOpenInPlaceText: provider.hasRepresentationConforming(toTypeIdentifier: "public.text", fileOptions: .openInPlace),
            hasMedia: provider.hasItemConformingToTypeIdentifier("public.image") || provider.hasItemConformingToTypeIdentifier("public.audiovisual-content")
        )
    }
}
#endif

#if canImport(UIKit)
import UIKit

/// UIKit's legacy text view handles the whole session as a single text drop. Reject a mixed
/// session here if it contains a document; even its text fallback must not reach the text view.
/// The parent chat's media handler and the normal attachment picker are unchanged.
@MainActor
public final class ShadowLegacyTextFileDropDelegate: NSObject, UITextDropDelegate {
    public override init() {
        super.init()
    }

    public func textDroppableView(_ textDroppableView: UIView & UITextDroppable, proposalForDrop drop: UITextDropRequest) -> UITextDropProposal {
        let session = drop.dropSession
        if session.localDragSession == nil && session.items.contains(where: { ShadowTextDropPolicy.isFileProvider($0.itemProvider) }) {
            return UITextDropProposal(operation: .cancel)
        }
        return drop.suggestedProposal
    }
}
#endif
