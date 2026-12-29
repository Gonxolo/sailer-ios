import Foundation

/// Which of the site's pages Sailer draws itself, by address.
public enum SiteRoutes {
    public static let home = "https://www.u-cursos.cl/"

    // Sections read by PageParser, wherever they hang from: a course, a
    // community, an institution or a person.
    private static let sections: Set = [
        "clases", "correo", "encuestas", "historial", "integrantes", "material_alumnos", "material_docente", "materiales",
        "notas", "actas", "novedades", "datos_curso", "tareas", "foro", "blog", "enlaces", "reservas", "votaciones", "galeria",
        "asistencias2", "afiches", "cursos_departamento", "foro_institucion", "notas_institucion", "novedades_institucion",
        "datos_institucion", "comunidades", "mis_canales", "todos_cursos", "favoritos", "datos_usuario", "mi_blog",
        "correo_usuario", "tareas_usuario", "buscador", "datos_ramo",
        "tests", "coevaluaciones", "rubricas", "servicios_comunidades", "estadisticas_curso", "servicios", "paginas",
    ]

    // The calendar's own views are CalendarView's; these are its other pages.
    private static let calendars: Set = ["horario", "calendario", "calendario_institucion"]
    private static let calendarPages: Set = ["evento", "detalle", "o"]

    // Pages that are applications of their own: answering a survey, taking
    // attendance, tagging and uploading photos, joining a community, taking a test,
    // grouping a course's members, writing to the site's team (with its own uploader).
    private static let webOnly = Pattern("^(encuestas/o/.*|encuestas/responder.*|asistencias2/attendance.*|galeria/(objeto|agregar|editar).*|integrantes/(?!stats$).+|servicios/(?!visibilidades$).+|tests/(?!(responder|preguntas_revisar)$).+|coevaluaciones/(?!detalle$).+|rubricas/.+|paginas/contact.*)$")

    // A place's root, which redirects to one of its sections.
    private static let root = Pattern("^/(usuario/[0-9a-f]{32}|[^/]+/\\d+|[^/]+/\\d{4}/\\d+/[^/]+/\\d+(/grupos/\\d+/\\d+)?|[a-z]+/[A-Z]{2}[A-Z0-9]*)/?$")
    private static let download = Pattern("/(bajar|bajar_[a-z]+)$|/r/[^/]+$")
    private static let scanner = Pattern("/asistencias2/attendance_take/?$")

    public static func isSite(_ url: String) -> Bool { path(url) != nil }
    public static func isDownload(_ url: String) -> Bool { path(url).map(download.isIn) ?? false }

    /// The site's attendance scanner, which the app has its own screen for.
    public static func isScanner(_ url: String) -> Bool { path(url).map(scanner.isIn) ?? false }

    public static func isNative(_ url: String) -> Bool {
        guard let path = path(url), !isDownload(url) else { return false }
        if root.matches(path) { return true }
        let segments = path.split(separator: "/").map(String.init)
        guard let at = segments.lastIndex(where: { sections.contains($0) || calendars.contains($0) }) else { return false }
        let rest = segments.dropFirst(at + 1)
        if calendars.contains(segments[at]) { return rest.first.map(calendarPages.contains) ?? false }
        return !webOnly.matches(([segments[at]] + rest).joined(separator: "/"))
    }

    /// `link`, from another app, as this one opens it; nil if it isn't the site's.
    public static func fromOutside(_ link: String) -> String? {
        guard let found = outside.find(link.trimmed) else { return nil }
        let rest = found[1]
        // Signing in is the app's own business: whoever follows this wants the site.
        if rest.before("#").before("?").withoutTrailingSlash == "/login" { return home }
        return home + rest.without(prefix: "/")
    }

    private static let outside = Pattern("^https?://(?:www\\.)?u-cursos\\.cl(?::\\d+)?((?:[/?#].*)?)$", .caseInsensitive)

    /// What the share sheet's button opens the app with, as iOS gives it no other
    /// way to: `scheme` is the app's own, and `link` goes inside.
    public static func handover(_ link: String, scheme: String) -> URL? {
        var parts = URLComponents()
        (parts.scheme, parts.host) = (scheme, "open")
        parts.queryItems = [URLQueryItem(name: "url", value: link)]
        // A + in the query would be a space for some.
        parts.percentEncodedQuery = parts.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        return parts.url
    }

    /// The site's address in what `handover` made; nil for anything else, as any app can open this one.
    public static func handedOver(_ url: URL) -> String? {
        guard url.host == "open", let parts = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return nil }
        return parts.queryItems?.first { $0.name == "url" }?.value.flatMap(fromOutside)
    }

    /// The path of an https u-cursos.cl address, nil for anything else.
    static func path(_ url: String) -> String? {
        guard let parts = SiteURL.parts(url), parts.scheme == "https", parts.host == "www.u-cursos.cl" || parts.host == "u-cursos.cl" else { return nil }
        return parts.path.orNil ?? "/"
    }
}
