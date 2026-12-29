import Foundation
import ImageIO
import UniformTypeIdentifiers

// El lector recibe una imagen validada, nunca acceso directo al disco ni a la red.
enum MarkdownImage {
    static let maxBytes = 16 * 1024 * 1024
    static let invalid = CocoaError(.fileReadCorruptFile)

    static func local(_ source: String, document: URL, root: URL?, wiki: Bool) throws -> String {
        let path = source.prefix { $0 != "?" && $0 != "#" }
        guard let decoded = String(path).removingPercentEncoding, !decoded.isEmpty,
              !decoded.hasPrefix("/"), !decoded.contains(":"), !decoded.contains("\\"),
              !decoded.utf8.contains(0) else { throw invalid }
        let directory = document.deletingLastPathComponent()
        let base = root ?? directory
        let prefix = base.path == "/" ? "/" : base.path + "/"
        guard directory.path == base.path || directory.path.hasPrefix(prefix) else { throw invalid }
        let trimmed = directory.path.dropFirst(prefix.count)
        var parts = trimmed.split(separator: "/").map(String.init)
        for part in decoded.split(separator: "/") {
            if part == "." { continue }
            if part == ".." {
                guard parts.popLast() != nil else { throw invalid }
            } else {
                guard !part.hasPrefix(".") else { throw invalid }
                parts.append(String(part))
            }
        }
        let candidate = base.appendingPathComponent(parts.joined(separator: "/"))
        if let result = try? read(candidate) { return result }
        guard wiki, let root, !decoded.contains("..") else { throw invalid }
        if decoded.contains("/") {
            guard !decoded.split(separator: "/").contains(where: { $0.hasPrefix(".") }) else { throw invalid }
            return try read(root.appendingPathComponent(decoded))
        }
        // Un adjunto sin ruta solo se resuelve si su nombre es inequívoco.
        let files = FileManager.default.enumerator(at: root, includingPropertiesForKeys: nil,
                                                    options: [.skipsHiddenFiles, .skipsPackageDescendants])
        var match: URL?
        while let url = files?.nextObject() as? URL {
            if url.lastPathComponent == decoded {
                guard match == nil else { throw invalid }
                match = url
            }
        }
        guard let match else { throw invalid }
        return try read(match)
    }

    private static func read(_ url: URL) throws -> String {
        let extensions = ["png","jpg","jpeg","gif","webp","avif","heic","heif","svg","bmp","tiff","tif"]
        guard extensions.contains(url.pathExtension.lowercased()) else { throw invalid }
        let file = try MarkdownFile.openRegular(url)
        defer { try? file.close() }
        return try encoded(file.read(upToCount: maxBytes + 1) ?? Data())
    }

    static func encoded(_ data: Data) throws -> String {
        guard !data.isEmpty, data.count <= maxBytes else { throw invalid }
        let mime: String
        if data.prefix(2048).range(of: Data("<svg".utf8)) != nil && StaticSVG.accepts(data) {
            mime = "image/svg+xml"
        } else {
            guard let source = CGImageSourceCreateWithData(data as CFData, nil),
                  let kind = CGImageSourceGetType(source) as String?,
                  let type = UTType(kind)?.preferredMIMEType,
                  ["image/png","image/jpeg","image/gif","image/webp","image/heic","image/heif",
                   "image/avif","image/bmp","image/tiff"].contains(type),
                  let info = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
                  let w = info[kCGImagePropertyPixelWidth] as? Int,
                  let h = info[kCGImagePropertyPixelHeight] as? Int,
                  w > 0, h > 0, w <= 40_000_000 / h else { throw invalid }
            mime = type
        }
        return "data:\(mime);base64," + data.base64EncodedString()
    }

    static func remoteURL(_ source: String) -> URL? {
        guard let url = URL(string: source), url.scheme?.lowercased() == "https",
              let host = url.host, !host.isEmpty, url.user == nil, url.password == nil,
              url.port == nil || url.port == 443 else { return nil }
        return url
    }

    private final class NoRedirect: NSObject, URLSessionTaskDelegate {
        func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                        newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void) {
            completionHandler(nil)
        }
    }

    static func download(_ source: String, config: URLSessionConfiguration = .ephemeral) async throws -> String {
        guard let url = remoteURL(source) else { throw invalid }
        config.urlCache = nil
        config.httpCookieStorage = nil
        config.urlCredentialStorage = nil
        config.timeoutIntervalForResource = 20
        let session = URLSession(configuration: config)
        defer { session.invalidateAndCancel() }
        let (bytes, response) = try await session.bytes(from: url, delegate: NoRedirect())
        guard (response as? HTTPURLResponse)?.statusCode == 200,
              response.mimeType?.hasPrefix("image/") == true,
              response.expectedContentLength <= maxBytes else { throw invalid }
        var data = Data()
        for try await byte in bytes {
            guard data.count < maxBytes else { throw invalid }
            data.append(byte)
        }
        return try encoded(data)
    }

    static func load(_ source: String, document: URL, root: URL?, wiki: Bool,
                     remote: Bool, reply: @escaping (Any?, String?) -> Void) {
        Task.detached(priority: .userInitiated) {
            let result: String?
            if remote { result = try? await download(source) }
            else { result = try? local(source, document: document, root: root, wiki: wiki) }
            DispatchQueue.main.async { reply(result, nil) }
        }
    }
}

// SVG se usa solo como imagen. Rechaza documentos activos y referencias externas.
private final class StaticSVG: NSObject, XMLParserDelegate {
    private var root = false
    private var valid = true
    static func accepts(_ data: Data) -> Bool {
        guard data.count <= 2 * 1024 * 1024, let xml = String(data: data, encoding: .utf8),
              !xml.contains("<!DOCTYPE"), !xml.contains("<!ENTITY") else { return false }
        let delegate = StaticSVG()
        let parser = XMLParser(data: data)
        parser.shouldResolveExternalEntities = false
        parser.delegate = delegate
        return parser.parse() && delegate.root && delegate.valid
    }
    func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?,
                qualifiedName: String?, attributes: [String: String]) {
        let tag = name.lowercased()
        if (!root && tag != "svg") || tag.contains(":") ||
            ["script","foreignobject","style","image","iframe","embed","object","set","a"].contains(tag) ||
            tag.hasPrefix("animate") || attributes.contains(where: { key, value in
                let attr = key.lowercased(), v = value.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
                return attr.hasPrefix("on") || (attr.hasSuffix("href") && !v.hasPrefix("#")) ||
                       v.contains("javascript:") || (v.contains("url(") && !v.hasPrefix("url(#"))
            }) {
            valid = false
            parser.abortParsing()
        }
        root = true
    }
}
