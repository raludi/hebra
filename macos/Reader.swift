import AppKit
import UniformTypeIdentifiers
import WebKit

enum MarkdownFile {
    static let extensions = ["md", "markdown", "mdown", "mkd"]

    static func accepts(_ file: URL) -> Bool {
        file.isFileURL && extensions.contains(file.pathExtension.lowercased())
    }

    static let maxBytes = 16 * 1024 * 1024

    static func openFile(_ url: URL) throws -> FileHandle {
        guard accepts(url) else { throw CocoaError(.fileReadUnsupportedScheme) }
        return try openRegular(url)
    }

    static func openRegular(_ url: URL) throws -> FileHandle {
        // Foundation acorta /private/var y /private/tmp. Darwin exige la ruta física.
        guard let physical = realpath(url.path, nil) else { throw CocoaError(.fileReadNoSuchFile) }
        defer { free(physical) }
        let resolved = URL(fileURLWithPath: String(cString: physical))
        guard resolved.standardizedFileURL.path == url.standardizedFileURL.path else {
            throw CocoaError(.fileReadNoPermission)
        }
        let fd = open(physical, O_RDONLY | O_CLOEXEC | O_NOFOLLOW_ANY | O_NONBLOCK)
        guard fd >= 0 else { throw CocoaError(.fileReadNoPermission) }
        let file = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        var info = stat()
        guard fstat(fd, &info) == 0, info.st_mode & S_IFMT == S_IFREG,
              info.st_size <= maxBytes else { throw CocoaError(.fileReadUnknown) }
        return file
    }

    // Solo se entrega al proceso el descriptor ya abierto por la app. El HTML
    // del documento nunca decide qué archivo leer ni recibe acceso a su carpeta.
    static func render(_ url: URL, reply: @escaping (Any?, String?) -> Void) {
        DispatchQueue.global(qos: .userInitiated).async {
            do {
                let file = try openFile(url)
                defer { try? file.close() }
                let process = Process()
                let output = Pipe()
                process.executableURL = Bundle.main.url(forAuxiliaryExecutable: "hebra-engine")
                process.arguments = ["--render-stdin"]
                process.environment = [:]
                process.standardInput = file
                process.standardOutput = output
                try process.run()
                let data = try output.fileHandleForReading.readToEnd() ?? Data()
                process.waitUntilExit()
                guard process.terminationStatus == 0 else { throw CocoaError(.fileReadUnknown) }
                let html = String(decoding: data, as: UTF8.self)
                DispatchQueue.main.async { reply(["html": html, "name": url.lastPathComponent], nil) }
            } catch {
                DispatchQueue.main.async { reply(nil, "No se pudo leer el archivo Markdown.") }
            }
        }
    }
}

@MainActor
final class MarkdownView: WKWebView {
    var openFiles: (([URL]) -> Void)?

    // Cada acción conserva su destino aunque cambie la selección de la lista.
    func noteMenu(for url: URL, editor: NSTextView? = nil) -> NSMenu {
        let menu = NSMenu()
        func add(_ title: String, _ symbol: String, _ action: Selector, object: Any? = nil) {
            let item = menu.addItem(withTitle: title, action: action, keyEquivalent: "")
            item.target = self
            item.representedObject = object ?? url
            item.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
        }
        if window?.representedURL == nil && editor == nil {
            add("Abrir en otra ventana", "macwindow.badge.plus", #selector(openNote))
        }
        add("Mostrar en Finder", "folder", #selector(revealNote))
        menu.addItem(.separator())
        add("Copiar contenido", "doc.on.doc", #selector(copyNote), object: editor)
        add("Copiar ruta", "link", #selector(copyNotePath))
        menu.addItem(.separator())
        let share = NSSharingServicePicker(items: [url]).standardShareMenuItem
        share.title = editor != nil && window?.isDocumentEdited == true ? "Compartir archivo guardado…" : "Compartir…"
        menu.addItem(share)
        return menu
    }

    @objc private func openNote(_ item: NSMenuItem) {
        if let file = item.representedObject as? URL { openFiles?([file]) }
    }

    @objc private func revealNote(_ item: NSMenuItem) {
        if let file = item.representedObject as? URL { NSWorkspace.shared.activateFileViewerSelecting([file]) }
    }

    private func copyString(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }

    @objc private func copyNotePath(_ item: NSMenuItem) {
        if let file = item.representedObject as? URL { copyString(file.path) }
    }

    @objc private func copyNote(_ item: NSMenuItem) {
        if let editor = item.representedObject as? NSTextView {
            copyString(editor.string)
        } else if let file = item.representedObject as? URL {
            do { copyString(try MarkdownDraft(url: file).text) }
            catch { evaluateJavaScript("editNotice('No se pudo copiar el contenido de la nota.')") }
        }
    }

    static func files(on board: NSPasteboard) -> [URL] {
        let options: [NSPasteboard.ReadingOptionKey: Any] = [.urlReadingFileURLsOnly: true]
        let urls = board.readObjects(forClasses: [NSURL.self], options: options) as? [URL] ?? []
        return urls.filter(MarkdownFile.accepts)
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        Self.files(on: sender.draggingPasteboard).isEmpty ? [] : .copy
    }

    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation { draggingEntered(sender) }
    override func prepareForDragOperation(_ sender: NSDraggingInfo) -> Bool { !draggingEntered(sender).isEmpty }
    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        let urls = Self.files(on: sender.draggingPasteboard)
        guard !urls.isEmpty, let openFiles else { return false }
        openFiles(urls)
        return true
    }
}
