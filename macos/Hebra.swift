import AppKit
import WebKit
import UniformTypeIdentifiers

// Solo esta cola usa los dos extremos del canal. Una petición y una línea JSON por turno.
final class Engine {
    private let process = Process()
    private let input = Pipe()
    private let output = Pipe()
    private let queue = DispatchQueue(label: "hebra.notes", qos: .userInitiated)

    init(home: URL) throws {
        process.executableURL = Bundle.main.url(forAuxiliaryExecutable: "hebra-engine")
        process.arguments = ["--window-stdio"]
        process.environment = ["HOME": NSHomeDirectory(), "HEBRA_HOME": home.path]
        process.standardInput = input
        process.standardOutput = output
        try process.run()
    }

    func request(_ path: String, reply: @escaping (Any?, String?) -> Void) {
        queue.async { [self] in
            do {
                guard process.isRunning else { throw CocoaError(.fileReadUnknown) }
                try input.fileHandleForWriting.write(contentsOf: Data((path + "\n").utf8))
                var data = Data()
                repeat {
                    let chunk = output.fileHandleForReading.availableData
                    guard !chunk.isEmpty else { throw CocoaError(.fileReadUnknown) }
                    data.append(chunk)
                } while data.last != 10
                let result = String(decoding: data, as: UTF8.self)
                DispatchQueue.main.async { reply(result, nil) }
            } catch {
                DispatchQueue.main.async { reply(nil, "No se pudo consultar la memoria.") }
            }
        }
    }

    func stop() {
        try? input.fileHandleForWriting.close()
        if process.isRunning { process.terminate() }
    }
}

@MainActor
final class Hebra: NSObject, NSApplicationDelegate, NSWindowDelegate, NSMenuItemValidation, WKNavigationDelegate, WKScriptMessageHandlerWithReply {
    private var library: NSWindow?
    private var documents: [URL: NSWindow] = [:]
    private var editors: [NSWindow: MarkdownEditor] = [:]
    private var launchFiles: [URL] = []
    private var engine: Engine?
    private var home: URL!
    private var page: URL!
    var web: WKWebView? { library?.contentView as? WKWebView }
    private var front: WKWebView? { NSApp.keyWindow?.contentView as? WKWebView }

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.activate(ignoringOtherApps: true)
        guard let html = Bundle.main.url(forResource: "panel", withExtension: "html"),
              Bundle.main.url(forAuxiliaryExecutable: "hebra-engine") != nil else {
            fail("Faltan archivos de Hebra. Vuelve a abrir la aplicación completa.")
            return
        }
        page = html
        if let stored = UserDefaults.standard.string(forKey: "theme") {
            NSApp.appearance = NSAppearance(named: stored == "dark" ? .darkAqua : .aqua)
        }
        installMenu()
        if launchFiles.isEmpty { showLibrary() } else { openDocuments(launchFiles) }
        launchFiles.removeAll()
    }

    // Finder puede entregar documentos antes de applicationDidFinishLaunching.
    func application(_ application: NSApplication, open urls: [URL]) {
        if page == nil { launchFiles += urls } else { openDocuments(urls) }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        // Un segundo «hebra panel» vuelve a abrir la memoria aunque haya un lector visible.
        showLibrary()
        return false
    }

    @objc private func showLibrary() {
        if let library { library.makeKeyAndOrderFront(nil); return }
        let env = ProcessInfo.processInfo.environment
        home = URL(fileURLWithPath: env["HEBRA_HOME"].flatMap { $0.isEmpty ? nil : $0 }
                   ?? NSHomeDirectory() + "/Hebra", isDirectory: true).resolvingSymlinksInPath()
        var folder: ObjCBool = false
        if !FileManager.default.fileExists(atPath: home.path, isDirectory: &folder) || !folder.boolValue ||
            !FileManager.default.isReadableFile(atPath: home.path) {
            let choose = NSOpenPanel()
            choose.canChooseFiles = false
            choose.canChooseDirectories = true
            choose.message = "Selecciona la carpeta de tus notas Markdown."
            guard choose.runModal() == .OK, let url = choose.url else {
                if documents.isEmpty { NSApp.terminate(nil) }
                return
            }
            home = url.resolvingSymlinksInPath()
        }
        do { engine = try Engine(home: home) }
        catch { fail("No se pudo iniciar el motor de Hebra."); return }
        library = makeWindow(file: nil)
    }

    @objc private func openFile() {
        let picker = NSOpenPanel()
        picker.allowedContentTypes = MarkdownFile.extensions.compactMap { UTType(filenameExtension: $0) }
        picker.allowsMultipleSelection = true
        picker.canChooseDirectories = false
        picker.begin { [weak self] result in
            if result == .OK { self?.openDocuments(picker.urls) }
        }
    }

    private func openDocuments(_ files: [URL]) {
        for url in files where MarkdownFile.accepts(url) {
            let file = url.standardizedFileURL.resolvingSymlinksInPath()
            guard MarkdownFile.accepts(file) else { continue }
            if let existing = documents[file] {
                existing.makeKeyAndOrderFront(nil)
                if editors[existing] == nil { (existing.contentView as? WKWebView)?.reload() }
            } else {
                documents[file] = makeWindow(file: file)
            }
        }
    }

    private func makeWindow(file: URL?) -> NSWindow {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        for name in [file == nil ? "hebra" : "reader", "copyPath", "theme", "edit", "noteMenu", "image"] {
            config.userContentController.addScriptMessageHandler(self, contentWorld: .page, name: name)
        }
        let view = MarkdownView(frame: .zero, configuration: config)
        view.navigationDelegate = self
        view.underPageBackgroundColor = .windowBackgroundColor
        view.allowsBackForwardNavigationGestures = file == nil
        view.openFiles = { [weak self] in self?.openDocuments($0) }
        view.registerForDraggedTypes([.fileURL])
        let area = NSScreen.main?.visibleFrame.size ?? NSSize(width: 1280, height: 800)
        let frame = NSMakeRect(0, 0, min(file == nil ? 1360 : 820, area.width - 64), min(860, area.height - 96))
        let window = NSWindow(contentRect: frame, styleMask: [.titled, .closable, .miniaturizable, .resizable],
                              backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.title = file?.lastPathComponent ?? "Hebra"
        window.representedURL = file
        window.contentMinSize = NSSize(width: file == nil ? 900 : 390, height: 420)
        window.contentView = view
        window.center()
        if let current = NSApp.keyWindow, file != nil, current.representedURL != nil {
            window.cascadeTopLeft(from: NSPoint(x: current.frame.minX + 24, y: current.frame.maxY - 24))
        }
        window.makeKeyAndOrderFront(nil)
        view.loadFileURL(page, allowingReadAccessTo: page.deletingLastPathComponent())
        return window
    }

    func windowShouldClose(_ window: NSWindow) -> Bool {
        guard window.isDocumentEdited else { return true }
        window.makeKeyAndOrderFront(nil)
        (window.contentView as? WKWebView)?.evaluateJavaScript("editReminder()")
        return false
    }

    func windowWillClose(_ notification: Notification) {
        guard let window = notification.object as? NSWindow else { return }
        editors.removeValue(forKey: window)
        if window === library {
            engine?.stop()
            engine = nil
            library = nil
        } else if let file = window.representedURL {
            documents.removeValue(forKey: file)
        }
    }

    private func documentURL(in window: NSWindow, note: String) throws -> URL {
        if let file = window.representedURL, documents[file] === window, note.isEmpty { return file }
        guard window === library else { throw MarkdownDraft.Failure.invalid }
        return try MarkdownDraft.noteURL(home: home, note: note)
    }

    private func editDocument(in window: NSWindow, command: [String: Any]) throws -> Bool {
        guard let view = window.contentView as? WKWebView, let action = command["action"] as? String
        else { throw MarkdownDraft.Failure.invalid }
        switch action {
        case "open":
            guard editors[window] == nil, let note = command["note"] as? String,
                  let box = command["box"] as? [CGFloat], box.count == 5 else { throw MarkdownDraft.Failure.invalid }
            let draft = try MarkdownDraft(url: documentURL(in: window, note: note))
            let editor = MarkdownEditor(draft)
            editors[window] = editor
            view.allowsBackForwardNavigationGestures = false
            editor.present(in: view, box: box, point: command)
            return true
        case "focus":
            editors[window]?.focus()
            return true
        case "layout":
            if let box = command["box"] as? [CGFloat] { editors[window]?.layout(box) }
            return true
        case "save", "cancel", "leave":
            guard let editor = editors[window], action != "leave" || !window.isDocumentEdited
            else { throw MarkdownDraft.Failure.invalid }
            let changed = try editor.finish(save: action == "save")
            editors.removeValue(forKey: window)
            view.allowsBackForwardNavigationGestures = window === library
            let url = editor.draft.url
            if changed, window === library, let other = documents[url], editors[other] == nil {
                (other.contentView as? WKWebView)?.reload()
            } else if changed, window !== library, let home, url.path.hasPrefix(home.path + "/") {
                web?.evaluateJavaScript("refreshLibrary()")
            }
            return changed
        default: throw MarkdownDraft.Failure.invalid
        }
    }

    private func fail(_ message: String) {
        let alert = NSAlert()
        alert.messageText = message
        alert.runModal()
        NSApp.terminate(nil)
    }

    private func isPage(_ url: URL?) -> Bool {
        guard let url, url.isFileURL else { return false }
        return url.standardizedFileURL.path == page.standardizedFileURL.path
    }

    func webView(_ view: WKWebView, decidePolicyFor action: WKNavigationAction,
                 decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        let editing = view.window.map { editors[$0] != nil } ?? false
        decisionHandler(!editing && action.targetFrame?.isMainFrame == true && isPage(action.request.url) ? .allow : .cancel)
    }

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage,
                               replyHandler: @escaping (Any?, String?) -> Void) {
        guard message.frameInfo.isMainFrame, isPage(message.frameInfo.request.url),
              let window = message.webView?.window else { replyHandler(nil, "Petición inválida."); return }
        if message.name == "noteMenu", let view = message.webView as? MarkdownView,
           let context = message.body as? [String: Any], let note = context["note"] as? String,
           let x = context["x"] as? CGFloat, let y = context["y"] as? CGFloat {
            let point = NSPoint(x: x, y: view.isFlipped ? y : view.bounds.height - y)
            do {
                guard view.bounds.contains(point) else { throw MarkdownDraft.Failure.invalid }
                let url = try documentURL(in: window, note: note)
                try MarkdownFile.openFile(url).close()
                let menu = view.noteMenu(for: url)
                replyHandler(menu.popUp(positioning: nil, at: point, in: view), nil)
            } catch {
                replyHandler(nil, "No se pudo abrir la nota. Comprueba que sigue disponible.")
            }
            return
        }
        if message.name == "image", let data = message.body as? [String: Any],
           let note = data["note"] as? String, let source = data["source"] as? String,
           source.utf8.count <= 8192, let file = try? documentURL(in: window, note: note) {
            MarkdownImage.load(source, document: file, root: window === library ? home : nil,
                               wiki: data["wiki"] as? Bool == true, remote: data["remote"] as? Bool == true,
                               reply: replyHandler)
            return
        }
        if message.name == "edit", let command = message.body as? [String: Any] {
            do { replyHandler(try editDocument(in: window, command: command), nil) }
            catch { replyHandler(nil, error.localizedDescription) }
            return
        }
        guard let value = message.body as? String, value.utf8.count <= 16384,
              !value.contains("\n"), !value.contains("\r") else {
            replyHandler(nil, "Petición inválida.")
            return
        }
        let file = window.representedURL
        switch message.name {
        case "theme" where value == "light" || value == "dark":
            NSApp.appearance = NSAppearance(named: value == "dark" ? .darkAqua : .aqua)
            UserDefaults.standard.set(value, forKey: "theme")
            for other in NSApp.windows where other !== window {
                (other.contentView as? WKWebView)?.evaluateJavaScript("changeTheme(theme='\(value)')")
            }
            replyHandler(true, nil)
        case "reader" where value == "read":
            guard let file, documents[file] === window else { replyHandler(nil, "Archivo cerrado."); return }
            MarkdownFile.render(file, reply: replyHandler)
        case "copyPath":
            let path: String
            if let file, documents[file] === window { path = file.path }
            else if window === library, value.hasPrefix(home.path + "/"), value.hasSuffix(".md") { path = value }
            else { replyHandler(nil, "Ruta inválida."); return }
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(path, forType: .string)
            replyHandler(true, nil)
        case "hebra" where window === library && engine != nil:
            engine?.request(value, reply: replyHandler)
        default:
            replyHandler(nil, "Petición inválida.")
        }
    }

    private func installMenu() {
        let bar = NSMenu()
        func menu(_ title: String) -> NSMenu {
            let item = bar.addItem(withTitle: title, action: nil, keyEquivalent: "")
            let group = NSMenu(title: title)
            item.submenu = group
            return group
        }
        let app = menu("Hebra")
        app.addItem(withTitle: "Ocultar Hebra", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        app.addItem(withTitle: "Salir de Hebra", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        let files = menu("Archivo")
        files.addItem(withTitle: "Abrir Markdown…", action: #selector(openFile), keyEquivalent: "o").target = self
        files.addItem(withTitle: "Editar Markdown", action: #selector(startEditing), keyEquivalent: "e").target = self
        files.addItem(withTitle: "Guardar", action: #selector(saveEditing), keyEquivalent: "s").target = self
        files.addItem(withTitle: "Mostrar memoria", action: #selector(showLibrary), keyEquivalent: "1").target = self
        let edit = menu("Edición")
        for (title, action, key) in [("Deshacer", "undo:", "z"), ("Rehacer", "redo:", "z"), ("Cortar", "cut:", "x"),
                                    ("Copiar", "copy:", "c"), ("Pegar", "paste:", "v"),
                                    ("Seleccionar todo", "selectAll:", "a")] {
            let item = edit.addItem(withTitle: title, action: Selector(action), keyEquivalent: key)
            if action == "redo:" { item.keyEquivalentModifierMask = [.command, .shift] }
        }
        let view = menu("Visualización")
        view.addItem(withTitle: "Mostrar u ocultar lista de notas", action: #selector(toggleNoteList), keyEquivalent: "b").target = self
        view.addItem(withTitle: "Buscar notas", action: #selector(search), keyEquivalent: "k").target = self
        view.addItem(withTitle: "Actualizar", action: #selector(reload), keyEquivalent: "r").target = self
        view.addItem(withTitle: "Atrás", action: #selector(back), keyEquivalent: "[").target = self
        view.addItem(withTitle: "Adelante", action: #selector(forward), keyEquivalent: "]").target = self
        let win = menu("Ventana")
        win.addItem(withTitle: "Minimizar", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        win.addItem(withTitle: "Cerrar", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        NSApp.mainMenu = bar
    }

    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        item.action != #selector(toggleNoteList) || (library != nil && NSApp.keyWindow === library)
    }

    @objc private func toggleNoteList() {
        if NSApp.keyWindow === library { web?.evaluateJavaScript("toggleNoteList()") }
    }

    @objc private func search() {
        showLibrary()
        guard let web else { return }
        if let library, library.isDocumentEdited { web.evaluateJavaScript("editReminder()"); return }
        library?.makeFirstResponder(web)
        web.evaluateJavaScript("focusSearch()")
    }
    @objc private func startEditing() {
        front?.evaluateJavaScript("toggleEditing()")
    }
    @objc private func saveEditing() {
        front?.evaluateJavaScript("document.getElementById('saveEdit').click()")
    }
    private var navigable: WKWebView? {
        guard let window = NSApp.keyWindow, editors[window] != nil else { return front }
        if window.isDocumentEdited { front?.evaluateJavaScript("editReminder()") }
        else { front?.evaluateJavaScript("endEditing('leave')") }
        return nil
    }
    @objc private func reload() { navigable?.reload() }
    @objc private func back() { navigable?.goBack() }
    @objc private func forward() { navigable?.goForward() }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        editors.keys.allSatisfy { windowShouldClose($0) } ? .terminateNow : .terminateCancel
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
    func applicationWillTerminate(_ notification: Notification) { engine?.stop() }
}
