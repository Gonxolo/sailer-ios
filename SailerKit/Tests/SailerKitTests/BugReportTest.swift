import XCTest
@testable import SailerKit

final class BugReportTest: XCTestCase {
    func testTheCommentGoesFirst() {
        let report = BugReport(url: "https://www.u-cursos.cl/x", html: "<p>ñ</p>")
        XCTAssertEqual("No carga\n\n---\niPhone\nhttps://www.u-cursos.cl/x", report.body(" No carga\n", device: "iPhone"))
        XCTAssertEqual("Sailer iOS 1.0: bug", report.subject("1.0"))
        XCTAssertEqual("---\niPhone", BugReport().body(" ", device: "iPhone"))
    }

    func testOnlyTheStartOfACrashIsInTheText() {
        let report = BugReport(crash: (["signal 5"] + (1...30).map { "line \($0)." }).joined(separator: "\n"))
        XCTAssertEqual("Sailer iOS 1.0: crash, signal 5", report.subject("1.0"))
        let body = report.body("", device: "iPhone")
        XCTAssertTrue(body.contains("line 11."))
        XCTAssertFalse(body.contains("line 12."))
        XCTAssertTrue(String(decoding: report.attachments(page: true, screen: true).single.data, as: UTF8.self).contains("line 30."))
    }

    func testOnlyWhatIsChosenGoesAttached() {
        let report = BugReport(html: "<p>ñ</p>", screen: Data([1]))
        XCTAssertEqual(["page.html", "screen.png"], report.attachments(page: true, screen: true).map(\.name))
        XCTAssertTrue(report.attachments(page: false, screen: false).isEmpty)
        XCTAssertEqual(Data([0xEF, 0xBB, 0xBF]) + Data("<p>ñ</p>".utf8), report.attachments(page: true, screen: false).single.data)
        XCTAssertTrue(BugReport(html: "").attachments(page: true, screen: true).isEmpty)
    }

    func testTheLastPageIsKept() {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: file) }
        XCTAssertNil(LastPage(from: file))
        LastPage(url: "u", html: "<p>ñ</p>").write(to: file)
        XCTAssertEqual("<p>ñ</p>", LastPage(from: file)?.html)
    }
}
