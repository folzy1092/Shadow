import Foundation
import UniformTypeIdentifiers

/// Shadow: pasting a COPIED FILE (a Word document, a PDF, a zip… copied in Files, Mail or another
/// app) into the chat composer sends it as a document. Upstream's paste only knows text and media
/// (`handlePastedMedia`), so a copied file used to do nothing at all.
///
/// Foundation-only so `build-system/ci/test_shadow_foundation.py` compiles it with its tests
/// (`Tests/ShadowSettings/PastedFilesTests.swift`). The decisions here only look at type
/// identifiers and the item's suggested name; reading the clipboard is the caller's business.
public enum ShadowPastedFiles {
    /// Pasteboard types that are a text, rich-text or app-private representation, never a file to
    /// send, whatever they conform to. `com.apple.flat-rtfd` and the web archive are not `public.text`.
    static let excludedTypes: Set<String> = [
        "public.file-url",
        "public.url",
        "public.rtf",
        "com.apple.rtfd",
        "com.apple.flat-rtfd",
        "com.apple.webarchive",
        "com.apple.notes.richtext",
        "com.apple.png-sticker",
        "iOS rich content paste pasteboard type"
    ]

    static let excludedPrefixes: [String] = [
        "private.",
        "dyn.",
        "com.apple.uikit.",
        "com.apple.WebKit.",
        "org.telegram.",
        "ph.telegra."
    ]

    /// Item types that mean "this item has a text form": an item carrying one of them is pasted as
    /// text unless its suggested name says it is a file (copied text in Word or Pages may carry the
    /// app's own document-like types beside the text).
    static let textTypes: Set<String> = [
        "public.plain-text",
        "public.utf8-plain-text",
        "public.utf16-plain-text",
        "public.text",
        "public.html",
        "public.rtf",
        "com.apple.flat-rtfd"
    ]

    /// Whether `identifier` is a type a copied file would carry: declared, data or a package, and not
    /// text, an image, audio/video or a link — those keep the text and media paste paths.
    public static func isFileType(_ identifier: String) -> Bool {
        if excludedTypes.contains(identifier) {
            return false
        }
        for prefix in excludedPrefixes where identifier.hasPrefix(prefix) {
            return false
        }
        guard let type = UTType(identifier), type.isDeclared, !type.isDynamic else {
            return false
        }
        if isMediaOrText(type) {
            return false
        }
        return type.conforms(to: .data) || type.conforms(to: .package)
    }

    private static func isMediaOrText(_ type: UTType) -> Bool {
        return type.conforms(to: .text) || type.conforms(to: .image) || type.conforms(to: .audiovisualContent) || type.conforms(to: .url)
    }

    /// Whether the clipboard MAY hold a file, from its type list alone (`UIPasteboard.types` does not
    /// raise the "Allow Paste" prompt). A false positive only offers Paste.
    public static func mayHoldFile(pasteboardTypes types: [String]) -> Bool {
        return types.contains(where: { $0 == "public.file-url" || isFileType($0) })
    }

    /// The type identifier to load one pasteboard item's file from, or nil when the item is not a file.
    ///
    /// 1. A suggested name with an extension wins: the item's type matching that extension is the file
    ///    (a copied `notes.txt` is sent as a file too), unless the extension is an image or a video,
    ///    which the media paste owns.
    /// 2. Otherwise the first file type (`isFileType`), but only for an item without a text form.
    /// 3. Otherwise a bare file URL (`public.file-url`), loaded through the URL.
    public static func fileType(itemTypes types: [String], suggestedName: String?) -> String? {
        let pathExtension = ((suggestedName ?? "") as NSString).pathExtension
        if !pathExtension.isEmpty, let extensionType = UTType(filenameExtension: pathExtension), extensionType.isDeclared {
            if extensionType.conforms(to: .image) || extensionType.conforms(to: .audiovisualContent) {
                return nil
            }
            let genericTypes: Set<UTType> = [.data, .item, .content, .text, .plainText, .compositeContent]
            for identifier in types {
                if excludedTypes.contains(identifier) || excludedPrefixes.contains(where: { identifier.hasPrefix($0) }) {
                    continue
                }
                guard let type = UTType(identifier) else {
                    continue
                }
                if type == extensionType || type.conforms(to: extensionType) || (extensionType.conforms(to: type) && !genericTypes.contains(type)) {
                    return identifier
                }
            }
        }
        if !types.contains(where: { textTypes.contains($0) }), let identifier = types.first(where: { isFileType($0) }) {
            return identifier
        }
        if types.contains("public.file-url") {
            return "public.file-url"
        }
        return nil
    }

    /// The name the document is sent under: the suggested name (path parts stripped), with the type's
    /// extension appended when it has none; "Документ.<ext>" when there is no name.
    public static func fileName(suggestedName: String?, typeIdentifier: String) -> String {
        let preferredExtension = UTType(typeIdentifier)?.preferredFilenameExtension
        var name = (suggestedName ?? "").replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: ":", with: "_").trimmingCharacters(in: .whitespacesAndNewlines)
        while name.hasPrefix(".") {
            name.removeFirst()
        }
        if name.isEmpty {
            name = "Документ"
        }
        if (name as NSString).pathExtension.isEmpty, let preferredExtension {
            name += "." + preferredExtension
        }
        return name
    }

    /// MIME type for the sent document, from the name's extension, then the type.
    public static func mimeType(fileName: String, typeIdentifier: String) -> String {
        let pathExtension = (fileName as NSString).pathExtension
        if !pathExtension.isEmpty, let mime = UTType(filenameExtension: pathExtension)?.preferredMIMEType {
            return mime
        }
        return UTType(typeIdentifier)?.preferredMIMEType ?? "application/octet-stream"
    }
}
