import Foundation

@main
struct EditorTests {
    static func reject(_ action: () throws -> Void) {
        do { try action(); fatalError("Se aceptó una operación inválida") } catch {}
    }

    static func main() throws {
        let fs = FileManager.default
        let tmp = fs.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent(UUID().uuidString)
        let root = tmp.appendingPathComponent("memoria")
        try fs.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? fs.removeItem(at: tmp) }
        let name = "Guía rápida.md"
        let file = root.appendingPathComponent(name)
        let other = tmp.appendingPathComponent("externo.markdown")
        let contents = try String(contentsOfFile: "HEBRA.md", encoding: .utf8)
        let original = Data(("\u{feff}" + contents.replacingOccurrences(of: "\n", with: "\r\n")).utf8)
        try original.write(to: file)
        try fs.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
        try Data(contents.utf8).write(to: other)

        let draft = try MarkdownDraft(home: root, note: name)
        precondition(draft.text == contents)
        // El título puede repetirse en la cabecera y en varios párrafos.
        let heading = String(contents.prefix(while: { $0 != "\n" }).dropFirst(2))
        let header = "---\ntitle: \(heading)\n---\n"
        let repeated = (header + contents + contents) as NSString
        let caret = MarkdownEditor.insertionPoint(in: repeated, at: ["fragment": heading, "offset": 3, "occurrence": 1])
        precondition(caret == (header + contents).utf16.count + 2 + 3)
        precondition(MarkdownEditor.insertionPoint(in: "", at: [:]) == 0)
        precondition(MarkdownEditor.insertionPoint(in: repeated, at: ["fragment": heading, "offset": -1]) == 0)
        for path in ["", "../externo.md", file.path, "./\(name)", ".oculto.md", "sub/../\(name)", "HEBRA.md",
                     "_index.md", "a.txt", "a\r\nb.md", "a\0b.md", String(repeating: "a", count: 16384) + ".md"] {
            reject { _ = try MarkdownDraft.noteURL(home: root, note: path) }
        }
        try fs.createSymbolicLink(at: root.appendingPathComponent("enlace.md"), withDestinationURL: other)
        try fs.createSymbolicLink(at: root.appendingPathComponent("alias"), withDestinationURL: root)
        reject { _ = try MarkdownDraft(home: root, note: "enlace.md") }
        reject { _ = try MarkdownDraft(home: root, note: "alias/" + name) }
        try draft.save(contents + "\n")
        let saved = try Data(contentsOf: file)
        let attrs = try fs.attributesOfItem(atPath: file.path)
        precondition(saved == original + Data("\r\n".utf8))
        precondition((attrs[.posixPermissions] as? NSNumber)?.intValue == 0o600)
        reject { try draft.save("x") }
        let untouched = try Data(contentsOf: file)
        precondition(untouched == saved)
        let loose = try MarkdownDraft(url: other)
        try loose.save("")
        let empty = try MarkdownDraft(url: other)
        precondition(empty.text.isEmpty)
        reject { try empty.save(String(repeating: "a", count: 16 * 1024 * 1024 + 1)) }
        try fs.removeItem(at: other)
        reject { try empty.save(contents) }
        precondition(!fs.fileExists(atPath: other.path))
        try Data([0xff]).write(to: other)
        reject { _ = try MarkdownDraft(url: other) }
        print("Correctas la edición de notas y archivos, los permisos, el formato y la detección de conflictos.")
    }
}
