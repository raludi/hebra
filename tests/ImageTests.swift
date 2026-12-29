import Foundation

// Este protocolo solo devuelve datos del propio proyecto. No usa la red.
private final class ImageResponse: URLProtocol {
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}
    override func startLoading() {
        let url = request.url!
        let svg = try! Data(contentsOf: URL(fileURLWithPath: "assets/platform.svg"))
        let headers = ["Content-Type": url.path == "/html" ? "text/html" : "image/svg+xml"]
        let response = HTTPURLResponse(url: url, statusCode: url.path == "/redirect" ? 302 : 200,
                                       httpVersion: nil, headerFields: headers)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: url.path == "/invalid" ? Data("<script>x</script>".utf8) : svg)
        client?.urlProtocolDidFinishLoading(self)
    }
}

@main
struct ImageTests {
    static func main() async throws {
        let fs = FileManager.default
        let dir = fs.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let root = dir.appendingPathComponent("memoria")
        let folder = root.appendingPathComponent("adjuntos")
        let file = root.appendingPathComponent("notas/documento.md")
        try fs.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? fs.removeItem(at: dir) }
        try fs.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        let logo = try Data(contentsOf: URL(fileURLWithPath: "macos/Lazo.svg"))
        let icon = folder.appendingPathComponent("Lazo azul.svg")
        try logo.write(to: icon)
        try logo.write(to: dir.appendingPathComponent("privado.svg"))
        try fs.createSymbolicLink(at: root.appendingPathComponent("alias"), withDestinationURL: folder)
        func canLoad(_ path: String, library: Bool = true, wiki: Bool = false) -> Bool {
            (try? MarkdownImage.local(path, document: file, root: library ? root : nil, wiki: wiki)) != nil
        }
        precondition(canLoad("../adjuntos/Lazo%20azul.svg"))
        precondition(canLoad("adjuntos/Lazo azul.svg", wiki: true))
        precondition(canLoad("Lazo azul.svg", wiki: true))
        precondition(!canLoad("../adjuntos/Lazo%20azul.svg", library: false))
        precondition(!canLoad("../../privado.svg") && !canLoad("%2E%2E/%2E%2E/privado.svg"))
        precondition(!canLoad("../alias/Lazo%20azul.svg"))
        precondition(!canLoad("file:///etc/hosts") && !canLoad("https://example.invalid/a.png"))
        try logo.write(to: file.deletingLastPathComponent().appendingPathComponent("al lado.svg"))
        precondition(canLoad("al%20lado.svg", library: false))
        for bad in ["<html>no</html>", "<svg><script>alert(1)</script></svg>",
                    "<svg onload='x'></svg>", "<svg><image href='https://invalid'/></svg>"] {
            precondition((try? MarkdownImage.encoded(Data(bad.utf8))) == nil)
        }
        let png = Data(base64Encoded: "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=")!
        let result = try MarkdownImage.encoded(png)
        precondition(result.hasPrefix("data:image/png;base64,"))
        precondition(MarkdownImage.remoteURL("javascript:alert(1)") == nil)
        precondition(MarkdownImage.remoteURL("https://user@example.com/a.png") == nil)
        precondition(MarkdownImage.remoteURL("https://example.com/image.jpg") != nil)
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [ImageResponse.self]
        for path in ["image", "html", "invalid", "redirect"] {
            let image = try? await MarkdownImage.download("https://example.invalid/" + path, config: config)
            precondition((image != nil) == (path == "image"))
        }
        precondition(config.httpCookieStorage == nil && config.urlCredentialStorage == nil)
        print("Imágenes locales, límites de carpeta y contenido activo comprobados.")
    }
}
