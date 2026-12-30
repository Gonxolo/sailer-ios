import MetricKit
import SailerKit
import UIKit

/// Bug reports: what's on screen, and what iOS says of the last crash.
extension AppModel {
    /// Leaves a report of what's on screen ready to be reviewed. `page` is asked for it only once the menu is gone.
    func startReport(_ page: @escaping @MainActor () async -> (url: String?, html: String?) = { (nil, nil) }) {
        Task {
            // The menu it was chosen in would be in the picture.
            try? await Task.sleep(for: .milliseconds(400))
            let screen = Self.picture()
            let (url, html) = await page()
            report = BugReport(url: url, html: html, screen: screen)
        }
    }

    private static func picture() -> Data? {
        guard let window = UIApplication.shared.connectedScenes.compactMap({ ($0 as? UIWindowScene)?.keyWindow }).first else { return nil }
        return UIGraphicsImageRenderer(bounds: window.bounds).pngData { _ in window.drawHierarchy(in: window.bounds, afterScreenUpdates: false) }
    }

    /// Keeps each page that's loaded, and listens for crashes.
    func watchForCrashes() {
        // What was open the last time, before this one writes over it.
        try? FileManager.default.removeItem(at: Self.pageBefore)
        try? FileManager.default.moveItem(at: Self.lastPage, to: Self.pageBefore)
        activity.onPage = { LastPage(url: $0.url, html: $0.html).write(to: Self.lastPage) }
        crashes.onCrash = { [weak self] crash in
            guard let self else { return }
            // Without a session anymore, whoever's page it was has gone.
            let page = phase == .home ? LastPage(from: Self.pageBefore) : nil
            toast = Toast(text: tr("crash_unseen"), action: tr("crash_report")) { self.report = BugReport(url: page?.url, html: page?.html, crash: crash) }
        }
        MXMetricManager.shared.add(crashes)
    }

    func forgetPages() {
        try? FileManager.default.removeItem(at: Self.lastPage)
        try? FileManager.default.removeItem(at: Self.pageBefore)
    }

    private static let lastPage = caches.appendingPathComponent("last_page.json")
    private static let pageBefore = caches.appendingPathComponent("page_before.json")
}

/// iOS hands over the crashes of the last time soon after the app is opened again.
final class CrashListener: NSObject, MXMetricManagerSubscriber {
    @MainActor var onCrash: ((String) -> Void)?

    func didReceive(_ payloads: [MXDiagnosticPayload]) {
        guard let crash = payloads.flatMap({ $0.crashDiagnostics ?? [] }).last else { return }
        let kind = crash.signal.map { "signal \($0)" } ?? crash.exceptionType.map { "exception \($0)" } ?? "unknown"
        let text = [kind, crash.terminationReason, String(decoding: crash.jsonRepresentation(), as: UTF8.self)].compactMap { $0 }.joined(separator: "\n")
        Task { @MainActor in onCrash?(text) }
    }
}
