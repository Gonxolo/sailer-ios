import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// The session the app is in, kept by its web view.
public protocol SiteSession: Sendable {
    /// The `Cookie` header for `url`.
    func cookies(for url: URL) async -> String?
    func store(_ cookies: [HTTPCookie]) async
    func userAgent() async -> String?
}

public enum SiteError: Error, Equatable {
    case notLoggedIn
    /// The site sent us elsewhere: the address is for a browser.
    case outside(String)
    case network
    case status(Int)
    /// The build that never sends anything, to try pages that can save.
    case readOnly
}

/// Requests to u-cursos.cl with the web view's session: same cookies, same
/// User-Agent. Follows redirects itself, to know where a page ended up and so that
/// the cookies never leave the site.
public final class SiteClient: Sendable {
    public struct Page: Sendable {
        public let url: String
        public let html: String
    }

    /// A file picked by the user.
    public struct Upload: Hashable, Sendable {
        public let name: String
        public let type: String
        public let file: URL

        public init(name: String, type: String, file: URL) {
            self.name = name
            self.type = type
            self.file = file
        }
    }

    public struct Download: Sendable {
        public let name: String?
        public let type: String
        /// Temporary: to be moved.
        public let file: URL
    }

    private let session: SiteSession
    private let isReadOnly: Bool
    private let connection: URLSession

    public init(_ session: SiteSession, isReadOnly: Bool = false, configuration: URLSessionConfiguration = .ephemeral) {
        self.session = session
        self.isReadOnly = isReadOnly
        configuration.httpShouldSetCookies = false
        configuration.httpCookieAcceptPolicy = .never
        configuration.httpCookieStorage = nil
        configuration.urlCache = nil
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.timeoutIntervalForRequest = 20
        connection = URLSession(configuration: configuration, delegate: NoRedirects(), delegateQueue: nil)
    }

    public func page(_ url: String, post: [FormValue]? = nil, isMultipart: Bool = false) async throws -> Page {
        let (data, response, address) = try await send(url, body: post.map { isMultipart ? Self.multipart($0) : Self.plain($0) }, post)
        return Page(url: address, html: SiteEncoding.decode(data, SiteEncoding.charset(of: response.value(forHTTPHeaderField: "Content-Type"))))
    }

    /// Runs one of the page's small actions (a star, a switch) and returns what it answers.
    public func call(_ url: String, post: Bool = false) async throws -> String { try await page(url, post: post ? [] : nil).html }

    /// Sends `file` as the site's own uploader does, and returns what it answers.
    public func upload(_ url: String, _ file: Upload) async throws -> String {
        let body = Self.multipart([], file: ("_upload[]", file.name, file.type, try Data(contentsOf: file.file, options: .mappedIfSafe)))
        let (data, response, _) = try await send(url, body: body, [])
        return SiteEncoding.decode(data, SiteEncoding.charset(of: response.value(forHTTPHeaderField: "Content-Type")))
    }

    public func download(_ url: String, post: [FormValue]? = nil) async throws -> Download {
        let (data, response, _) = try await send(url, body: post.map(Self.plain), post)
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try data.write(to: file)
        return Download(
            name: response.value(forHTTPHeaderField: "Content-Disposition").flatMap(Self.fileName),
            type: (response.value(forHTTPHeaderField: "Content-Type") ?? "").before(";").trimmed, file: file
        )
    }

    // --- Requests ---

    private struct Body { let type: String, data: Data }

    private static let login = Pattern("^https?://(www\\.)?u-cursos\\.cl/login")

    private func send(_ url: String, body: Body?, _ fields: [FormValue]?) async throws -> (Data, HTTPURLResponse, String) {
        if isReadOnly, let fields, !fields.contains(FormValue("accion", "bajar")) { throw SiteError.readOnly }
        var target = url.before("#")
        var body = body
        for _ in 0..<6 {
            guard SiteRoutes.isSite(target), let address = SiteURL.url(target) else { throw SiteError.outside(target) }
            var request = URLRequest(url: address)
            request.setValue(await session.cookies(for: address), forHTTPHeaderField: "Cookie")
            if let agent = await session.userAgent() { request.setValue(agent, forHTTPHeaderField: "User-Agent") }
            // Some of the site's links only work coming from the site.
            request.setValue(address.absoluteString, forHTTPHeaderField: "Referer")
            if let body {
                request.httpMethod = "POST"
                request.setValue(body.type, forHTTPHeaderField: "Content-Type")
                request.httpBody = body.data
            }
            let (data, response) = try await answer(request)
            let headers = response.allHeaderFields.reduce(into: [String: String]()) { if let name = $1.key as? String, let value = $1.value as? String { $0[name] = value } }
            let cookies = HTTPCookie.cookies(withResponseHeaderFields: headers, for: address)
            if !cookies.isEmpty { await session.store(cookies) }
            if (300..<400).contains(response.statusCode) {
                guard let location = response.value(forHTTPHeaderField: "Location") else { throw SiteError.status(response.statusCode) }
                let next = SiteURL.resolve(target, location)
                if Self.login.isIn(next) { throw SiteError.notLoggedIn }
                // The site answers in http now and then; never follow it down.
                target = next.hasPrefix("http://www.u-cursos.cl") ? "https:" + next.dropFirst("http:".count) : next
                body = nil
                continue
            }
            guard response.statusCode == 200 else { throw SiteError.status(response.statusCode) }
            return (data, response, target)
        }
        throw SiteError.network
    }

    private func answer(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        do {
            let (data, response) = try await connection.data(for: request)
            guard let response = response as? HTTPURLResponse else { throw SiteError.network }
            return (data, response)
        } catch {
            try Task.checkCancellation()
            throw SiteError.network
        }
    }

    private static func plain(_ fields: [FormValue]) -> Body {
        Body(type: "application/x-www-form-urlencoded", data: Data(SiteEncoding.encode(fields).utf8))
    }

    private static func multipart(_ fields: [FormValue], file: (field: String, name: String, type: String, data: Data)? = nil) -> Body {
        let boundary = "----Sailer" + UUID().uuidString.replacingOccurrences(of: "-", with: "")
        var data = Data()
        func quoted(_ name: String) -> String { name.replacingOccurrences(of: "\"", with: "%22").replacingOccurrences(of: "\r", with: "").replacingOccurrences(of: "\n", with: " ") }
        for field in fields {
            data += SiteEncoding.bytes("--\(boundary)\r\nContent-Disposition: form-data; name=\"\(quoted(field.name))\"\r\n\r\n\(field.value)\r\n")
        }
        if let file {
            data += SiteEncoding.bytes("--\(boundary)\r\nContent-Disposition: form-data; name=\"\(quoted(file.field))\"; filename=\"\(quoted(file.name))\"\r\nContent-Type: \(file.type)\r\n\r\n")
            data += file.data
            data += Data("\r\n".utf8)
        }
        data += Data("--\(boundary)--\r\n".utf8)
        return Body(type: "multipart/form-data; boundary=\(boundary)", data: data)
    }

    private static let encodedName = Pattern("filename\\*=UTF-8''([^;]+)", .caseInsensitive)
    private static let plainName = Pattern("filename=\"?([^\";]+)", .caseInsensitive)

    static func fileName(_ disposition: String) -> String? {
        if let encoded = encodedName.find(disposition)?[1] { return encoded.removingPercentEncoding }
        guard let raw = plainName.find(disposition)?[1] else { return nil }
        // Headers are read as ISO-8859-1; the site writes UTF-8 names in them too.
        return raw.data(using: .isoLatin1).flatMap { String(data: $0, encoding: .utf8) } ?? raw
    }

    private final class NoRedirects: NSObject, URLSessionTaskDelegate {
        func urlSession(
            _ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
            completionHandler: @escaping (URLRequest?) -> Void
        ) { completionHandler(nil) }
    }
}
