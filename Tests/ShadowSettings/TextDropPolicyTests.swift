import Foundation

@main
struct TextDropPolicyTests {
    @MainActor
    static func main() {
        func file(_ name: String? = nil, url: Bool = false, text: Bool = false, open: Bool = false, media: Bool = false) -> Bool {
            ShadowTextDropPolicy.isFile(
                suggestedName: name, hasFileURL: url, hasText: text, hasOpenInPlaceText: open, hasMedia: media
            )
        }

        // The file URL may coexist with a string, or the provider can offer the text and a filename.
        precondition(file("synthetic.txt", url: true, text: true))
        precondition(file("synthetic.TXT", text: true))
        precondition(file("synthetic", text: true, open: true))
        precondition(file(nil, text: true, open: true))
        precondition(file(nil, url: true))
        precondition(file("synthetic.pdf", url: true))
        // Ordinary unnamed text, a document's selected text, rich text, links, and photos are not files here.
        precondition(!file(nil, text: true))
        precondition(!file("A text selection", text: true))
        precondition(!file("selection.rtf", text: true))
        precondition(!file("https://example.invalid", text: true))
        precondition(!file("photo.jpg", url: true, media: true))
        precondition(!file("movie.mov", url: true, media: true))
        precondition(!file("only-a-name.txt"))
        #if canImport(Darwin)
        // These synthetic item providers fail the test if classification ever requests their contents.
        let named = NSItemProvider()
        named.suggestedName = "synthetic.txt"
        named.registerDataRepresentation(forTypeIdentifier: "public.utf8-plain-text", visibility: .all) { _ in
            fatalError("classification must not read a document as text")
        }
        precondition(ShadowTextDropPolicy.isFileProvider(named))

        let inPlace = NSItemProvider()
        inPlace.registerFileRepresentation(forTypeIdentifier: "public.utf8-plain-text", fileOptions: .openInPlace, visibility: .all) { _ in
            fatalError("classification must not open a file")
        }
        precondition(ShadowTextDropPolicy.isFileProvider(inPlace))

        let fileURL = NSItemProvider()
        fileURL.registerDataRepresentation(forTypeIdentifier: "public.file-url", visibility: .all) { _ in
            fatalError("classification must not load a URL")
        }
        precondition(ShadowTextDropPolicy.isFileProvider(fileURL))

        let fragment = NSItemProvider()
        fragment.registerDataRepresentation(forTypeIdentifier: "public.utf8-plain-text", visibility: .all) { _ in
            fatalError("classification must not request selected text")
        }
        precondition(!ShadowTextDropPolicy.isFileProvider(fragment))
        print("13 policy checks and 4 synthetic NSItemProvider checks passed")
        #else
        print("13 text drop policy checks passed")
        #endif
    }
}
