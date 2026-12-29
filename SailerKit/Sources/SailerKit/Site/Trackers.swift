import Foundation

/// What the site's pages report to others about whoever reads them. None of it leaves the app.
public enum Trackers {
    // These and their subdomains. Only what watches people: the sign-in's bot
    // check and the libraries some pages draw their charts with have to load.
    static let hosts = [
        // Google Analytics (on every page of the site) and ads.
        "google-analytics.com", "analytics.google.com", "googletagmanager.com", "doubleclick.net",
        "googlesyndication.com", "googleadservices.com",
        // Fonts: the text shows in one of the phone's.
        "fonts.googleapis.com", "fonts.gstatic.com",
        // Firebase, for notifications a web view can't show.
        "firebaseinstallations.googleapis.com", "fcmregistrations.googleapis.com", "firebaselogging.googleapis.com",
        // Not seen on the site so far.
        "connect.facebook.net", "hotjar.com", "clarity.ms", "cloudflareinsights.com",
    ]

    // The site's count of who's online: gets the name and session of whoever opens a page.
    static let presence = "https://proxy.ucampus.cl:51102"

    /// The addresses to block, in the few regular expressions WebKit's rules know.
    static func filters(allowsPresence: Bool) -> [String] {
        func plain(_ text: String) -> String { text.replacingOccurrences(of: ".", with: "\\.") }
        return hosts.map { "^[a-z]+://([^/:?#]+\\.)?\(plain($0))[:/]" } + (allowsPresence ? [] : ["^[a-z]+://\(plain(presence.after("://")))/"])
    }

    /// For `WKContentRuleListStore`. `allowsPresence` leaves the site's socket
    /// alone, where it might be for something else.
    public static func rules(allowsPresence: Bool) -> String {
        JSON.write(filters(allowsPresence: allowsPresence).map { ["trigger": ["url-filter": $0], "action": ["type": "block"]] })
    }
}
