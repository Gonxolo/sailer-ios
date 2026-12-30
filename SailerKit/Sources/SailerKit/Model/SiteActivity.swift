import Foundation
import Observation

/// What the screens tell each other: that something was saved on the site, that
/// something unread was opened.
@MainActor @Observable
public final class SiteActivity {
    public private(set) var changes = 0
    public private(set) var openings = Openings()

    /// Hears of every page that's loaded, before it's read.
    @ObservationIgnored public var onPage: ((SiteClient.Page) -> Void)?

    public init() {}

    public func saved() { changes += 1 }
    func loaded(_ page: SiteClient.Page) { onPage?(page) }
    public func opened(_ url: String) { openings.add(url) }
}

/// What the screens need of the site; a `SiteClient`, or something made up in the tests.
public protocol SiteRequests: Sendable {
    func page(_ url: String, post: [FormValue]?, isMultipart: Bool) async throws -> SiteClient.Page
    func call(_ url: String, post: Bool) async throws -> String
    func upload(_ url: String, _ file: SiteClient.Upload) async throws -> String
}

extension SiteRequests {
    public func page(_ url: String) async throws -> SiteClient.Page { try await page(url, post: nil, isMultipart: false) }
    public func call(_ url: String) async throws -> String { try await call(url, post: false) }
}

extension SiteClient: SiteRequests {}

/// The app around a screen.
@MainActor
public protocol ScreenHost: AnyObject {
    /// The app's text for `key`, in its language.
    func text(_ key: String, _ arguments: [CVarArg]) -> String
    /// Says it in passing.
    func say(_ text: String)
    /// The session ended: log in again.
    func sessionExpired()
}

extension ScreenHost {
    func tr(_ key: String, _ arguments: CVarArg...) -> String { text(key, arguments) }
}

/// The app around a `PageModel`.
@MainActor
public protocol PageHost: ScreenHost {
    /// `url` turned out to have no native version, or to be another screen's.
    func page(_ page: PageModel, isNotNative url: String)
    /// The site sent it elsewhere: `url` is for a browser.
    func page(_ page: PageModel, leadsOutside url: String)
    /// Something was sent; the site went on to `url`.
    func page(_ page: PageModel, saved url: String)
}

/// `work`, if it's done in `seconds`.
func within<T: Sendable>(_ seconds: Double, _ work: @escaping @Sendable () async -> T) async -> T? {
    await withTaskGroup(of: T?.self) { group in
        group.addTask { await work() }
        group.addTask {
            try? await Task.sleep(nanoseconds: UInt64(max(seconds, 0) * 1e9))
            return nil
        }
        let first = await group.next() ?? nil
        group.cancelAll()
        return first
    }
}
