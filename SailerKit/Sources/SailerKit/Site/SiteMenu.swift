/// u-cursos.cl's own side menu (profile, contact, logout, and the lists of
/// favourites, this semester's courses, communities and institutions), as
/// `SiteScripts.readMenu` reads it off a logged-in page. The app's menu is built from it.
public struct SiteMenu: Hashable, Sendable {
    public var user: User?
    public var actions: [Row]
    public var sections: [Section]
    public var doodle: Doodle?

    /// The drawing the site puts up on special days, with what it's for and the page about it.
    public struct Doodle: Hashable, Sendable {
        public var image: String
        public var title: String
        public var href: String?
    }

    public struct User: Hashable, Sendable {
        public var name: String
        public var href: String
        public var avatar: String?

        /// Their Horario; the site's menu only links it for whoever has it in Favoritos.
        public var schedule: String? { SiteMenu.person.find(href).map { $0[0] + "horario/" } }
    }

    /// `id` is the site's name for the list; the semesters of `cursos` share one.
    public struct Section: Hashable, Sendable {
        public var title: String
        public var rows: [Row]
        public var id = ""
    }

    public struct Row: Hashable, Sendable {
        public var isLogout = false
        public var label: String
        public var sub = ""
        public var href: String?
        public var icon: String?
        /// `icon` is a white glyph mask, to be tinted like the app's own icons.
        public var isGlyph = false
        public var isSelected = false
        /// The bubble with how much is unread ("2", "+99"), empty without one.
        public var badge = ""
        /// The sections with something unread, each with its own `badge`.
        public var news: [Row] = []
        /// Whether `news` are unfolded; the site keeps this per list, see `SiteScripts.toggleNews`.
        public var isOpen = false
        /// The user's groups in the course.
        public var groups: [Row] = []
    }

    /// This menu with the news of the list `id` folded, or unfolded if they were.
    public func togglingNews(_ id: String) -> SiteMenu {
        var menu = self
        for i in menu.sections.indices where menu.sections[i].id == id {
            for j in menu.sections[i].rows.indices { menu.sections[i].rows[j].isOpen.toggle() }
        }
        return menu
    }

    private static let person = Pattern("^https://(?:www\\.)?u-cursos\\.cl/usuario/([^/]+)/")

    /// Who the address `href` is about, whichever of their pages it is.
    public static func personID(_ href: String) -> String? { person.find(href)?[1] }

    public init?(_ json: String) {
        guard let all = JSON(json), let sections = all["sections"]?.array, let actions = all["actions"]?.array else { return nil }
        user = all["user"].map { User(name: $0.text("name"), href: $0.text("href"), avatar: $0.text("avatar").orNil) }
        self.actions = actions.map(Self.row)
        self.sections = sections.map { Section(title: $0.text("title"), rows: ($0["rows"]?.array ?? []).map(Self.row), id: $0.text("id")) }
        doodle = all["doodle"].map { Doodle(image: $0.text("image"), title: $0.text("title"), href: $0.text("href").orNil) }
    }

    private static func row(_ json: JSON) -> Row {
        Row(
            isLogout: json.text("kind") == "logout", label: json.text("label"), sub: json.text("sub"), href: json.text("href").orNil,
            icon: json.text("icon").orNil, isGlyph: json["glyph"]?.bool ?? false, isSelected: json["sel"]?.bool ?? false, badge: json.text("badge"),
            news: (json["news"]?.array ?? []).map(row), isOpen: json["open"]?.bool ?? false, groups: (json["groups"]?.array ?? []).map(row)
        )
    }
}

/// The icon of what the user is in each of their groups. The side menu has it for
/// courses, but not for groups: it's in the group's Integrantes.
public enum GroupRoles {
    private static let members = Pattern("^(https://(?:www\\.)?u-cursos\\.cl/[^?#]+/grupos/\\d+/\\d+/)integrantes/?(?:[?#].*)?$")

    /// The group whose members `url` lists.
    public static func group(ofMembers url: String) -> String? { members.find(url)?[1] }
    public static func members(of group: String) -> String { group.withoutTrailingSlash + "/integrantes/" }

    public static func key(user: String, group: String) -> String? { SiteMenu.personID(user).map { $0 + " " + group.withoutTrailingSlash } }

    /// `user`'s, in the `page` of a group's members.
    public static func icon(in page: SitePage, user: String) -> String? {
        guard let id = SiteMenu.personID(user) else { return nil }
        return page.blocks.compactMap(\.item).first { item in
            [item.url, item.person?.url].compactMap { $0 }.contains { SiteMenu.personID($0) == id }
        }?.person?.role?.icon
    }
}
