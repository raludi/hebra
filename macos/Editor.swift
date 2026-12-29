import AppKit
import WebKit

// La vista web solo propone una nota. El editor nativo lee y guarda el original.
struct MarkdownDraft {
    let url: URL
    let text: String
    private let original: Data
    private let crlf: Bool
    private static let bom = Data([0xef, 0xbb, 0xbf])

    enum Failure: LocalizedError {
        case conflict, size, invalid
        var errorDescription: String? {
            switch self {
            case .conflict: return "El archivo cambió en disco. Copia tus cambios y vuelve a abrirlo para comparar las versiones."
            case .size: return "El documento supera el límite de 16 MiB."
            case .invalid: return "Elige un archivo Markdown local en UTF-8."
            }
        }
    }

    static func noteURL(home: URL, note: String) throws -> URL {
        let parts = note.components(separatedBy: "/")
        guard note.hasSuffix(".md"), note != "HEBRA.md", note != "_index.md",
              note.utf8.count <= 16384, !note.utf8.contains(where: { $0 == 0 || $0 == 10 || $0 == 13 }),
              parts.allSatisfy({ !$0.isEmpty && !$0.hasPrefix(".") }) else {
            throw Failure.invalid
        }
        return home.appendingPathComponent(note)
    }

    init(home: URL, note: String) throws {
        try self.init(url: Self.noteURL(home: home, note: note))
    }

    private static func read(_ url: URL) throws -> Data {
        let handle = try MarkdownFile.openFile(url)
        defer { try? handle.close() }
        let bytes = try handle.read(upToCount: MarkdownFile.maxBytes + 1) ?? Data()
        guard bytes.count <= MarkdownFile.maxBytes else { throw Failure.size }
        return bytes
    }

    init(url: URL) throws {
        self.url = url
        original = try Self.read(url)
        let bytes = original.dropFirst(original.starts(with: Self.bom) ? 3 : 0)
        guard let source = String(data: bytes, encoding: .utf8), !bytes.contains(0) else { throw Failure.invalid }
        crlf = source.contains("\r\n") && !source.contains("\n")
        text = crlf ? source.replacingOccurrences(of: "\r\n", with: "\n") : source
    }

    var changedOnDisk: Bool { (try? Self.read(url)) != original }

    func save(_ value: String) throws {
        let source = crlf ? value.replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\n", with: "\r\n") : value
        var bytes = original.starts(with: Self.bom) ? Self.bom : Data()
        bytes.append(contentsOf: source.utf8)
        guard bytes.count <= MarkdownFile.maxBytes else { throw Failure.size }
        guard !bytes.contains(0) else { throw Failure.invalid }
        var error: NSError?
        var write: Result<Void, Error>?
        NSFileCoordinator().coordinate(writingItemAt: url, options: .forReplacing, error: &error) { target in
            write = Result {
                guard target.standardizedFileURL == url.standardizedFileURL,
                      try Self.read(target) == original else { throw Failure.conflict }
                guard FileManager.default.isWritableFile(atPath: target.path) else {
                    throw CocoaError(.fileWriteNoPermission)
                }
                try bytes.write(to: target, options: .atomic)
            }
        }
        if let error { throw error }
        guard let write else { throw Failure.conflict }
        try write.get()
    }
}

@MainActor
final class MarkdownEditor: NSObject, NSTextViewDelegate {
    let draft: MarkdownDraft
    private let scroll = NSTextView.scrollableTextView()
    private var text: NSTextView { scroll.documentView as! NSTextView }
    private weak var view: WKWebView?

    init(_ draft: MarkdownDraft) {
        self.draft = draft
        super.init()
        text.isRichText = false
        text.isAutomaticQuoteSubstitutionEnabled = false
        text.isAutomaticDashSubstitutionEnabled = false
        text.isAutomaticSpellingCorrectionEnabled = false
        text.isAutomaticTextReplacementEnabled = false
        text.isAutomaticTextCompletionEnabled = false
        text.usesFindPanel = true
        text.font = .monospacedSystemFont(ofSize: 15, weight: .regular)
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineSpacing = 4
        text.defaultParagraphStyle = paragraph
        text.drawsBackground = false
        text.string = draft.text
        text.allowsUndo = true
        text.delegate = self
        text.setAccessibilityLabel("Editar Markdown")
        scroll.drawsBackground = false
        scroll.borderType = .noBorder
    }

    // WebKit mide desde la esquina superior izquierda en puntos de la ventana.
    func layout(_ box: [CGFloat]) {
        guard let view, box.count == 5, box.allSatisfy({ $0.isFinite }) else { return }
        let y = view.isFlipped ? box[1] : view.bounds.height - box[1] - box[3]
        let frame = NSRect(x: box[0], y: y, width: box[2], height: box[3]).intersection(view.bounds)
        guard !frame.isEmpty else { return }
        scroll.frame = frame
        text.textContainerInset = NSSize(width: max(8, min(box[4], frame.width / 3) - 5), height: 18)
    }

    // Tanto los rangos de AppKit como los desplazamientos del DOM usan UTF-16.
    static func insertionPoint(in source: NSString, at point: [String: Any]) -> Int {
        let progress = min(1, max(0, point["progress"] as? Double ?? 0))
        let fallback = source.lineRange(for: NSRange(location: Int(Double(source.length) * progress), length: 0)).location
        guard let fragment = point["fragment"] as? String, !fragment.isEmpty, fragment.utf16.count <= 128,
              let offset = point["offset"] as? Int, (0...fragment.utf16.count).contains(offset),
              let occurrence = point["occurrence"] as? Int, (0...4096).contains(occurrence) else { return fallback }
        var start = 0
        if source.hasPrefix("---\n") {
            let end = source.range(of: "\n---\n", range: NSRange(location: 3, length: min(16384, source.length) - 3))
            if end.location != NSNotFound { start = NSMaxRange(end) }
        }
        var cursor = fallback
        for _ in 0...occurrence {
            let match = source.range(of: fragment, options: .literal,
                                     range: NSRange(location: start, length: source.length - start))
            if match.location == NSNotFound { break }
            cursor = match.location + offset
            start = NSMaxRange(match)
        }
        return cursor
    }

    func focus() { view?.window?.makeFirstResponder(text) }

    func present(in view: WKWebView, box: [CGFloat], point: [String: Any]) {
        self.view = view
        view.addSubview(scroll)
        layout(box)
        focus()
        let caret = NSRange(location: Self.insertionPoint(in: draft.text as NSString, at: point), length: 0)
        text.setSelectedRange(caret)
        text.scrollRangeToVisible(caret)
    }

    func textDidChange(_ notification: Notification) {
        let changed = !text.string.utf8.elementsEqual(draft.text.utf8)
        guard let window = view?.window, changed != window.isDocumentEdited else { return }
        window.isDocumentEdited = changed
        view?.evaluateJavaScript("editorChanged(\(changed))")
    }

    func textView(_ textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
        guard commandSelector == #selector(NSResponder.cancelOperation(_:)) else { return false }
        view?.evaluateJavaScript("endEditing('leave')")
        return true
    }

    func textView(_ textView: NSTextView, menu: NSMenu, for event: NSEvent, at charIndex: Int) -> NSMenu? {
        guard let view = view as? MarkdownView else { return menu }
        menu.addItem(.separator())
        let note = menu.addItem(withTitle: "Nota", action: nil, keyEquivalent: "")
        note.image = NSImage(systemSymbolName: "doc.text", accessibilityDescription: nil)
        note.submenu = view.noteMenu(for: draft.url, editor: textView)
        return menu
    }

    func finish(save: Bool) throws -> Bool {
        if save { try draft.save(text.string) }
        view?.window?.isDocumentEdited = false
        view?.window?.makeFirstResponder(view)
        scroll.removeFromSuperview()
        return save || draft.changedOnDisk
    }
}
