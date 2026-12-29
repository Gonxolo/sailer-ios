import Foundation

/// Where a page is: the course, community, institution or person it belongs to
/// (`title`), the sections that place has and its own actions (favourite, set as
/// home). The top bar shows them.
public struct SitePlace: Hashable, Sendable {
    public var title: String
    public var sections: [Section]
    public var actions: [Action]

    public init(title: String, sections: [Section], actions: [Action]) {
        self.title = title
        self.sections = sections
        self.actions = actions
    }

    public struct Section: Hashable, Sendable {
        public var label: String
        public var url: String
        public var icon: String?
        public var isSelected: Bool

        public init(label: String, url: String, icon: String?, isSelected: Bool) {
            self.label = label
            self.url = url
            self.icon = icon
            self.isSelected = isSelected
        }
    }

    public struct Action: Hashable, Sendable {
        public var label: String
        public var url: String
    }

    // `/<institution>/<year>/<semester>/<code>/<section>/`: a course or a community, or a group in one.
    private static let course = Pattern("^https://(?:www\\.)?u-cursos\\.cl/[^/]+/\\d{4}/\\d+/[^/]+/\\d+/(?:grupos/\\d+/\\d+/)?")
    private static let history = Pattern("/historial/?$")
    private static let iconName = Pattern("(/servicios/)[a-z0-9_]+?(_v\\d+\\.svg)$")

    /// Nil if `json` is some other message from the page.
    public init?(_ json: String) {
        guard let place = JSON(json)?["place"] else { return nil }
        self.init(
            title: place.text("title"),
            sections: (place["sections"]?.array ?? []).map { Section(label: $0.text("label"), url: $0.text("url"), icon: $0.text("icon").orNil, isSelected: $0["sel"]?.bool ?? false) },
            actions: (place["actions"]?.array ?? []).map { Action(label: $0.text("label"), url: $0.text("url")) }
        )
    }

    /// Every course and community has a Historial, but the site only lists it
    /// while it's open. Adds it in its alphabetical place.
    public func withHistory(_ label: String) -> SitePlace {
        var place = self
        place.sections = Self.withHistory(sections, label)
        return place
    }

    static func withHistory(_ sections: [Section], _ label: String) -> [Section] {
        guard !sections.contains(where: { history.isIn($0.url) }), let base = sections.lazy.compactMap({ course.find($0.url)?[0] }).first else { return sections }
        let icon = sections.lazy.compactMap(\.icon).first(where: iconName.isIn).map { iconName.replace($0) { $0[1] + "historial" + $0[2] } }
        var result = sections
        let at = sections.firstIndex { $0.label.caseInsensitiveCompare(label) == .orderedDescending } ?? sections.count
        result.insert(Section(label: label, url: base + "historial/", icon: icon, isSelected: false), at: at)
        return result
    }
}
