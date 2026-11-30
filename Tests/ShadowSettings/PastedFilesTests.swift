import Foundation

@main
struct PastedFilesTests {
    static func main() {
        let docx = "org.openxmlformats.wordprocessingml.document"
        // A copied Word document, a PDF and a zip are files.
        precondition(ShadowPastedFiles.isFileType(docx))
        precondition(ShadowPastedFiles.isFileType("com.adobe.pdf"))
        precondition(ShadowPastedFiles.isFileType("public.zip-archive"))
        // Text, rich text, images, video, links and app-private types are not.
        for type in ["public.utf8-plain-text", "public.html", "public.rtf", "com.apple.flat-rtfd", "public.png", "public.jpeg", "public.mpeg-4", "public.url", "public.file-url", "private.telegramtext", "com.apple.webarchive"] {
            precondition(!ShadowPastedFiles.isFileType(type), type)
        }
        precondition(ShadowPastedFiles.mayHoldFile(pasteboardTypes: [docx]))
        precondition(ShadowPastedFiles.mayHoldFile(pasteboardTypes: ["public.file-url"]))
        precondition(!ShadowPastedFiles.mayHoldFile(pasteboardTypes: ["public.utf8-plain-text", "public.html"]))

        // Document item, with or without a name.
        precondition(ShadowPastedFiles.fileType(itemTypes: [docx], suggestedName: "Отчёт.docx") == docx)
        precondition(ShadowPastedFiles.fileType(itemTypes: [docx], suggestedName: nil) == docx)
        // Its name also present as text: the name decides.
        precondition(ShadowPastedFiles.fileType(itemTypes: ["public.utf8-plain-text", docx], suggestedName: "Отчёт_2026_.docx") == docx)
        // Copied text with document-like types beside it and no name stays text.
        precondition(ShadowPastedFiles.fileType(itemTypes: ["public.utf8-plain-text", docx], suggestedName: nil) == nil)
        // Plain text is never a file without a name; a copied .txt file is.
        precondition(ShadowPastedFiles.fileType(itemTypes: ["public.utf8-plain-text"], suggestedName: nil) == nil)
        precondition(ShadowPastedFiles.fileType(itemTypes: ["public.utf8-plain-text"], suggestedName: "notes.txt") == "public.utf8-plain-text")
        // Images and video stay with the media paste.
        precondition(ShadowPastedFiles.fileType(itemTypes: ["public.jpeg"], suggestedName: "photo.jpg") == nil)
        precondition(ShadowPastedFiles.fileType(itemTypes: ["public.mpeg-4"], suggestedName: "clip.mp4") == nil)
        precondition(ShadowPastedFiles.fileType(itemTypes: ["public.png"], suggestedName: nil) == nil)
        // A bare file URL.
        precondition(ShadowPastedFiles.fileType(itemTypes: ["public.file-url"], suggestedName: nil) == "public.file-url")

        precondition(ShadowPastedFiles.fileName(suggestedName: "Отчёт.docx", typeIdentifier: docx) == "Отчёт.docx")
        precondition(ShadowPastedFiles.fileName(suggestedName: "Отчёт", typeIdentifier: docx) == "Отчёт.docx")
        precondition(ShadowPastedFiles.fileName(suggestedName: nil, typeIdentifier: docx) == "Документ.docx")
        precondition(ShadowPastedFiles.fileName(suggestedName: "../a/b.pdf", typeIdentifier: "com.adobe.pdf") == "_a_b.pdf")
        precondition(ShadowPastedFiles.mimeType(fileName: "a.pdf", typeIdentifier: "com.adobe.pdf") == "application/pdf")
        precondition(ShadowPastedFiles.mimeType(fileName: "a.docx", typeIdentifier: docx) == "application/vnd.openxmlformats-officedocument.wordprocessingml.document")
        print("Pasted files tests passed")
    }
}
