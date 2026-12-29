import XCTest
@testable import SailerKit
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// The client against a site that isn't there.
final class SiteClientTest: XCTestCase {
    private final class Session: SiteSession, @unchecked Sendable {
        var stored: [HTTPCookie] = []
        func cookies(for url: URL) async -> String? { "s=1" }
        func store(_ cookies: [HTTPCookie]) async { stored += cookies }
        func userAgent() async -> String? { "Sailer" }
    }

    private final class Site: URLProtocol {
        nonisolated(unsafe) static var answers: [String: (status: Int, headers: [String: String], body: Data)] = [:]
        nonisolated(unsafe) static var asked: [URLRequest] = []

        override class func canInit(with request: URLRequest) -> Bool { true }
        override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
        override func stopLoading() {}
        override func startLoading() {
            Self.asked.append(request)
            let answer = Self.answers[request.url!.absoluteString] ?? (404, [:], Data())
            let response = HTTPURLResponse(url: request.url!, statusCode: answer.status, httpVersion: nil, headerFields: answer.headers)!
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: answer.body)
            client?.urlProtocolDidFinishLoading(self)
        }
    }

    private let site = "https://www.u-cursos.cl/"
    private let session = Session()

    private func client(isReadOnly: Bool = false) -> SiteClient {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [Site.self]
        return SiteClient(session, isReadOnly: isReadOnly, configuration: configuration)
    }

    override func setUp() { (Site.answers, Site.asked) = ([:], []) }

    private func failure(_ work: () async throws -> Void) async -> SiteError? {
        do { try await work() } catch { return error as? SiteError }
        return nil
    }

    func testAPageIsReadInTheSitesCharset() async throws {
        Site.answers[site + "x"] = (200, ["Content-Type": "text/html; charset=iso-8859-1"], Data([0x61, 0xF1, 0x6F]))
        let page = try await client().page(site + "x#abajo")
        XCTAssertEqual("año", page.html)
        XCTAssertEqual(site + "x", page.url)
        XCTAssertEqual(["s=1", "Sailer", site + "x"], ["Cookie", "User-Agent", "Referer"].map { Site.asked[0].value(forHTTPHeaderField: $0) })
    }

    func testRedirectsStayInTheSite() async throws {
        Site.answers[site + "a"] = (302, ["Location": "http://www.u-cursos.cl/b", "Set-Cookie": "t=2; path=/"], Data())
        Site.answers[site + "b"] = (200, [:], Data("fin".utf8))
        let page = try await client().page(site + "a")
        XCTAssertEqual(site + "b", page.url)
        XCTAssertEqual(["t"], session.stored.map(\.name))

        Site.answers[site + "c"] = (302, ["Location": "https://example.com/"], Data())
        let outside = await failure { _ = try await self.client().page(self.site + "c") }
        XCTAssertEqual(.outside("https://example.com/"), outside)
        XCTAssertFalse(Site.asked.contains { $0.url?.host == "example.com" })

        Site.answers[site + "d"] = (302, ["Location": "/login?x=1"], Data())
        let ended = await failure { _ = try await self.client().page(self.site + "d") }
        XCTAssertEqual(.notLoggedIn, ended)
    }

    func testAReadOnlyBuildSendsNothing() async throws {
        Site.answers[site + "x"] = (200, [:], Data())
        let blocked = await failure { _ = try await self.client(isReadOnly: true).page(self.site + "x", post: [FormValue("accion", "guardar")]) }
        XCTAssertEqual(.readOnly, blocked)
        let upload = await failure { _ = try await self.client(isReadOnly: true).call(self.site + "x", post: true) }
        XCTAssertEqual(.readOnly, upload)
        XCTAssertTrue(Site.asked.isEmpty)
        _ = try await client(isReadOnly: true).page(site + "x", post: [FormValue("accion", "bajar")])
        XCTAssertEqual("POST", Site.asked.single.httpMethod)
    }

    func testDownloadsKeepTheirName() {
        XCTAssertEqual("año.pdf", SiteClient.fileName("attachment; filename=\"aÃ±o.pdf\""))
        XCTAssertEqual("a b.pdf", SiteClient.fileName("attachment; filename=x; filename*=UTF-8''a%20b.pdf"))
        XCTAssertNil(SiteClient.fileName("inline"))
    }
}
