import SailerKit
import SwiftUI

/// A piece of a page.
struct BlockView: View {
    let page: PageModel
    let row: PageModel.Row
    let open: (Link) -> Void
    let comment: (Entry) -> Void
    @Environment(AppModel.self) private var app
    @Environment(\.palette) private var palette

    var body: some View {
        switch row.block {
        case .heading(let text):
            Text(text).font(.subheadline.bold()).foregroundStyle(Color(palette.accentText)).padding(.horizontal, 16).padding(.top, 20).padding(.bottom, 6)
                .accessibilityAddTraits(.isHeader)
        case .fold(let fold): FoldRow(fold: fold) { Task { await page.toggle(fold) } }
        case .text(let html, let tone): text(html, tone)
        case .empty(let text): Text(text).foregroundStyle(Color(palette.onSurfaceMuted)).multilineTextAlignment(.center).frame(maxWidth: .infinity).padding(32)
        case .doodle(let url): SiteImage(url: url, shape: .whole(160)).frame(maxWidth: .infinity, minHeight: 160).padding(.vertical, 16).accessibilityHidden(true)
        case .item(let item): ItemRow(page: page, item: item, open: open)
        case .entry(let entry): EntryRow(page: page, entry: entry, comment: { comment(entry) })
        case .tally: TallyRow(page: page)
        case .grade(let grade): GradeHeader(grade: grade, open: open)
        case .post(let post): PostRow(page: page, post: post, thread: row.thread, isFirst: row.id == page.rows.first?.id, open: open)
        case .field(let field): FieldRow(page: page, field: field, isCentered: false).padding(.horizontal, 16).padding(.vertical, 10)
        case .profile(let person, let fields): ProfileView(page: page, person: person, fields: fields)
        case .preview(let preview): PreviewCard(preview: preview)
        case .bar(let bar): BarRow(bar: bar)
        case .shares(let shares): SharesView(shares: shares).padding(16)
        case .charts(let charts): ChartsView(charts: charts).padding(16)
        case .question(let question): QuestionView(question: question)
        case .photos(let photos): PhotosView(photos: photos)
        case .switches(let label, let switches): SwitchesView(page: page, label: label, switches: switches)
        case .filter(let label, let options): FilterRow(label: label, options: options) { url in Task { await page.load(url) } }
        case .search(let search): SearchRow(search: search) { url in Task { await page.load(url) } }
        case .form: if let form = page.form { FormView(page: page, form: form) }
        }
    }

    @ViewBuilder private func text(_ html: String, _ tone: Tone) -> some View {
        if tone == .none { RichTextView(html: html).padding(.horizontal, 16).padding(.vertical, 8) } else {
            RichTextView(html: html).padding(12)
                .background(Color(tone == .warn ? palette.warnContainer : palette.tone(tone, none: palette.onSurface).opacity(0.12)), in: RoundedRectangle(cornerRadius: 12))
                .padding(.horizontal, 16).padding(.vertical, 8)
        }
    }
}

// --- Small parts ---

/// A round photo that opens itself, with what they are on its corner.
struct AvatarView: View {
    let person: Person
    var size: CGFloat = 40
    @Environment(AppModel.self) private var app
    @Environment(\.palette) private var palette

    var body: some View {
        if let avatar = person.avatar {
            Button { app.openPhoto(of: person) } label: {
                SiteImage(url: avatar, shape: .square(size)).background(Color(palette.onSurface).opacity(0.07)).clipShape(Circle())
                    .overlay(alignment: .bottomTrailing) {
                        if let role = person.role {
                            SiteImage(url: role.icon, shape: .square(size * 0.4)).padding(2).background(Color(palette.background), in: Circle()).offset(x: 4, y: 4).accessibilityLabel(role.name)
                        }
                    }
            }
            .buttonStyle(.plain)
            .disabled(person.photo == nil)
            .accessibilityLabel(tr("page_photo_of", person.name))
            .accessibilityHidden(person.photo == nil)
        }
    }
}

struct PersonRow: View {
    let person: Person
    @Environment(\.palette) private var palette

    var body: some View {
        HStack(spacing: 12) {
            AvatarView(person: person)
            VStack(alignment: .leading, spacing: 2) {
                Text(person.name)
                if let role = person.role { Text(role.name).font(.caption).foregroundStyle(Color(palette.onSurfaceMuted)) }
            }
            Spacer(minLength: 0)
        }
        .frame(minHeight: 48).contentShape(Rectangle())
    }
}

private struct PillView: View {
    let pill: Pill
    var showPeople: ((String) -> Void)?
    @Environment(\.palette) private var palette

    var body: some View {
        let tint = palette.tone(pill.tone, none: palette.onSurfaceMuted)
        if let people = pill.people, let showPeople {
            // It opens something: larger, and in the links' colour.
            Button { showPeople(people) } label: {
                Label(pill.text, systemImage: "eye").font(.subheadline).padding(.horizontal, 14).frame(minHeight: 34).foregroundStyle(Color(palette.accentText))
                    .background(Color(palette.onSurface).opacity(0.1), in: Capsule()).padding(.vertical, 5).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(tr("page_readers") + ": " + pill.text.filter(\.isNumber))
        } else {
            Text(pill.text).font(.caption).padding(.horizontal, 8).padding(.vertical, 3).foregroundStyle(Color(tint))
                .background(Color(pill.tone == .none ? palette.onSurface : tint).opacity(0.1), in: RoundedRectangle(cornerRadius: 10))
        }
    }
}

private struct StarButton: View {
    let page: PageModel
    let star: Star
    @Environment(\.palette) private var palette

    var body: some View {
        let isOn = page.star(star).isOn
        Button { Task { await page.toggle(star) } } label: {
            Image(systemName: isOn ? "star.fill" : "star").foregroundStyle(Color(isOn ? palette.accentText : palette.onSurfaceMuted)).tappable()
        }
        .buttonStyle(.plain).disabled(page.isBusy(star.url)).sensoryFeedback(.selection, trigger: isOn)
        .accessibilityLabel(tr(isOn ? "page_star_remove" : "page_star_add"))
    }
}

/// How a whole splits up, as one bar. The pills beside it say what each part is.
private struct PartsBar: View {
    let parts: [Part]
    @Environment(\.palette) private var palette

    var body: some View {
        let total = max(parts.reduce(0) { $0 + $1.amount }, 0.0001)
        GeometryReader { room in
            HStack(spacing: 1) {
                ForEach(Array(parts.enumerated()), id: \.offset) { _, part in
                    Color(part.color.map { Tint($0) } ?? palette.chart(part.tone)).frame(width: max((room.size.width - CGFloat(parts.count - 1)) * part.amount / total, 0))
                }
            }
        }
        .frame(height: 8).background(Color(palette.onSurface).opacity(0.1)).clipShape(Capsule()).accessibilityHidden(true)
    }
}

private struct LinksView: View {
    let links: [Link]
    let open: (Link) -> Void

    var body: some View { ForEach(Array(links.enumerated()), id: \.offset) { _, link in Button(link.label) { open(link) }.buttonStyle(ChipButton()) } }
}

/// The dot of what's unread.
private struct UnreadDot: View {
    @Environment(\.palette) private var palette
    var body: some View { Circle().fill(Color(palette.accentText)).frame(width: 8, height: 8).accessibilityHidden(true) }
}

private extension Brand {
    /// iOS has no symbols of others' brands; their colour and initial tell them apart.
    var mark: (text: String?, tint: Tint) {
        switch self {
        case .link: (nil, Tint(0x808080))
        case .whatsapp: ("W", Tint(0x1FA855))
        case .telegram: ("T", Tint(0x2394D2))
        case .instagram: ("I", Tint(0xD62976))
        case .x: ("X", Tint(0x606060))
        case .facebook: ("f", Tint(0x1877F2))
        case .linkedin: ("in", Tint(0x0A66C2))
        }
    }
}

// --- Rows ---

private struct FoldRow: View {
    let fold: Fold
    let toggle: () -> Void
    @Environment(\.palette) private var palette

    var body: some View {
        Button { withAnimation(.snappy) { toggle() } } label: {
            HStack {
                Text(fold.text).font(.headline).multilineTextAlignment(.leading)
                Spacer()
                if fold.isLoading { ProgressView() } else { Image(systemName: "chevron.down").rotationEffect(.degrees(fold.isOpen ? 180 : 0)).foregroundStyle(Color(palette.onSurfaceMuted)) }
            }
            .padding(.horizontal, 16).frame(minHeight: 56).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .overlay(alignment: .bottom) { Color(palette.divider).frame(height: 0.5) }
        .accessibilityValue(tr(fold.isOpen ? "menu_unfolded" : "menu_folded"))
    }
}

private struct ItemRow: View {
    let page: PageModel
    let item: Item
    let open: (Link) -> Void
    @State private var isOpen = false
    @Environment(AppModel.self) private var app
    @Environment(\.palette) private var palette

    private var isUnread: Bool { page.isUnread(item.isUnread, item.url) }

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            picture
            VStack(alignment: .leading, spacing: 4) {
                Button { act() } label: { words.frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle()) }.buttonStyle(.plain).disabled(!acts)
                if !item.pills.isEmpty || !item.cells.isEmpty {
                    Flow(spacing: 6) {
                        ForEach(Array(item.pills.enumerated()), id: \.offset) { _, pill in PillView(pill: pill) { url in Task { await page.showPeople(tr("page_readers"), url) } } }
                        ForEach(Array(item.cells.enumerated()), id: \.offset) { _, it in PillView(pill: Pill([it.label, it.text].filter { !$0.isEmpty }.joined(separator: ": "), it.tone)) }
                    }
                }
                if !item.parts.isEmpty { PartsBar(parts: item.parts).padding(.top, 4) }
                if !item.links.isEmpty { Flow { LinksView(links: item.links, open: open) } }
                if isOpen { RichTextView(html: item.detail, size: .subheadline).padding(.top, 4) }
            }
            if let value = item.value, !value.text.isEmpty {
                // A figure stands out; a word doesn't need to.
                Text(value.text).font(value.text.contains(where: \.isNumber) ? .title2.bold() : .subheadline).foregroundStyle(Color(palette.tone(value.tone, none: palette.onSurface)))
                    .accessibilityLabel("\(value.label) \(value.text)")
            }
            if let star = item.star { StarButton(page: page, star: star) }
            if let download = item.download {
                Button { app.startDownload(download) } label: { Image(systemName: "arrow.down.to.line").foregroundStyle(Color(palette.onSurfaceMuted)).tappable() }
                    .buttonStyle(.plain).accessibilityLabel(tr("page_download"))
            }
        }
        .padding(.leading, item.isNested ? 32 : 16).padding(.trailing, item.star == nil && item.download == nil ? 16 : 4)
        .padding(.vertical, item.isNested ? 8 : 12)
        .frame(minHeight: item.isNested ? 44 : 64)
        .background { if isUnread { Color(palette.accent).opacity(0.08) } }
        .contentShape(Rectangle())
        .onTapGesture { act() }
        .overlay(alignment: .bottom) { Color(palette.divider).frame(height: 0.5).padding(.leading, 16) }
    }

    private var words: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                if isUnread { UnreadDot() }
                Text(item.title).font(item.isNested ? .subheadline : .body).fontWeight(isUnread ? .bold : .regular)
                    .accessibilityLabel(isUnread ? tr("page_unread", item.title) : item.title)
            }
            let author = item.person?.name == item.title ? nil : item.person?.name
            let byline = [author, item.date].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
            if !byline.isEmpty { Text(byline).font(.footnote).foregroundStyle(Color(palette.onSurfaceMuted)) }
            // Course lists name the teacher twice.
            let more = item.subtitle.components(separatedBy: "\n").filter { !$0.isEmpty && $0 != item.person?.name }.joined(separator: "\n")
            if !more.isEmpty { Text(more).font(.footnote).foregroundStyle(Color(palette.onSurfaceMuted)) }
        }
        .multilineTextAlignment(.leading)
    }

    // Whose it is tells more than what kind of thing it is, except where kinds are mixed.
    @ViewBuilder private var picture: some View {
        if let brand = item.brand {
            let mark = brand.mark
            ZStack {
                Circle().fill(Color(mark.tint).opacity(0.18))
                if let text = mark.text { Text(text).font(.headline).foregroundStyle(Color(mark.tint)) } else { Image(systemName: "link").foregroundStyle(Color(palette.accentText)) }
            }
            .frame(width: 40, height: 40).accessibilityHidden(true)
        } else if let icon = item.icon {
            // A role on its own is a plain face: it needs less room than a logo.
            let isRole = icon.contains("/cargos/")
            SiteImage(url: icon, shape: .square(isRole ? 30 : 40)).frame(width: 40, height: 40)
                .overlay(alignment: .bottomTrailing) {
                    if icon.contains("/servicios/"), let role = item.person?.role {
                        SiteImage(url: role.icon, shape: .square(16)).padding(2).background(Color(palette.background), in: Circle()).offset(x: 4, y: 4)
                    }
                }
                .accessibilityHidden(true)
        } else if let person = item.person { AvatarView(person: person) }
    }

    private var acts: Bool { item.url != nil || item.preview != nil || item.download != nil || !item.detail.isEmpty }

    private func act() {
        if let url = item.url {
            app.activity.opened(url)
            app.open(url)
        } else if let preview = item.preview { app.open(preview) } else if let download = item.download { app.startDownload(download) } else if !item.detail.isEmpty { withAnimation(.snappy) { isOpen.toggle() } }
    }
}

private struct PostRow: View {
    let page: PageModel
    let post: Post
    let thread: PageModel.Thread?
    let isFirst: Bool
    let open: (Link) -> Void
    @Environment(AppModel.self) private var app
    @Environment(\.palette) private var palette

    /// In a list; otherwise it's the message itself.
    private var isPreview: Bool { post.url != nil }
    private var isUnread: Bool { page.isUnread(post.isUnread, post.url) }
    private var isReply: Bool { (thread?.depth ?? 0) > 0 }
    private static let picture: CGFloat = 28
    private static let top: CGFloat = 12

    /// Where a message so many levels down starts; the first replies, at the edge like the message they answer.
    private static func start(_ depth: Int) -> CGFloat { 16 + 24 * CGFloat(max(depth - 1, 0)) }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if !isReply { heading }
            if hasAuthor { author }
            if isReply && !post.title.isEmpty { Text(post.title).font(.headline) }
            Group {
                if !post.html.isEmpty { RichTextView(html: post.html, isMuted: isPreview, limit: isPreview && !post.html.contains("<img") ? 3 : nil) }
                if !post.pills.isEmpty { Flow(spacing: 6) { ForEach(Array(post.pills.enumerated()), id: \.offset) { _, pill in PillView(pill: pill) { url in Task { await page.showPeople(tr("page_readers"), url) } } } } }
                if post.canReply || !post.links.isEmpty || (thread?.replies ?? 0) > 0 { buttons }
            }
            .padding(.leading, isReply ? Self.picture + 12 : 0)
        }
        .padding(.leading, Self.start(thread?.depth ?? 0)).padding(.trailing, 16).padding(.top, Self.top).padding(.bottom, 12)
        .background { if isReply { lines } }
        .background { if isUnread { Color(palette.accent).opacity(0.08) } }
        .overlay(alignment: .top) { if !isFirst && (thread?.depth ?? 0) <= 1 { Color(palette.divider).frame(height: 0.5) } }
        .contentShape(Rectangle())
        .onTapGesture { act() }
        .accessibilityElement(children: .contain)
        .accessibilityAction { act() }
    }

    private func act() {
        guard let url = post.url else { return }
        app.activity.opened(url)
        app.open(url)
    }

    private var hasAuthor: Bool { post.person != nil || !post.date.isEmpty || (post.star != nil && post.title.isEmpty) }

    @ViewBuilder private var heading: some View {
        if !post.title.isEmpty {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                if isUnread { UnreadDot() }
                Text(post.title).font(isPreview ? .headline : .title3.bold()).multilineTextAlignment(.leading).accessibilityLabel(isUnread ? tr("page_unread", post.title) : post.title)
                Spacer(minLength: 0)
                if !hasAuthor, let star = post.star { StarButton(page: page, star: star).padding(.vertical, -12).padding(.trailing, -12) }
            }
        }
    }

    private var author: some View {
        HStack(spacing: 12) {
            if let person = post.person { AvatarView(person: person, size: isReply ? Self.picture : 36) }
            VStack(alignment: .leading, spacing: 1) {
                if let person = post.person {
                    Button { if let url = person.url { app.open(url) } } label: {
                        HStack(spacing: 6) {
                            if isUnread && post.title.isEmpty { UnreadDot() }
                            Text(person.name).font(.subheadline.weight(.semibold))
                        }
                    }
                    .buttonStyle(.plain).disabled(person.url == nil)
                }
                let about = [post.isByStarter ? tr("page_starter") : "", post.date, post.answers.isEmpty ? "" : tr("page_answers", post.answers)].filter { !$0.isEmpty }
                if !about.isEmpty { Text(about.joined(separator: " · ")).font(.caption).foregroundStyle(Color(palette.onSurfaceMuted)) }
            }
            Spacer(minLength: 0)
            if let star = post.star { StarButton(page: page, star: star).padding(.vertical, -8).padding(.trailing, -12) }
        }
        .frame(minHeight: isReply ? Self.picture : 36)
    }

    private var buttons: some View {
        Flow {
            if post.canReply { Button(tr("page_reply")) { if !page.startReply(to: post), let url = page.page?.url { app.openWeb(url) } }.buttonStyle(ChipButton()) }
            if let thread, thread.replies > 0 {
                Button(thread.isFolded ? tr("page_unfold", count: thread.replies) : tr("page_fold")) { withAnimation(.snappy) { page.toggleReplies(to: post) } }.buttonStyle(ChipButton())
            }
            LinksView(links: post.links, open: open)
        }
    }

    /// Who answers whom: a line goes down from each message's picture and turns into the ones that reply to it.
    private var lines: some View {
        Canvas { context, size in
            guard let thread else { return }
            func x(_ level: Int) -> CGFloat { Self.start(level - 1) + Self.picture / 2 }
            let middle = Self.top + Self.picture / 2
            var path = Path()
            if thread.depth >= 2 {
                for level in 2...thread.depth {
                    if level == thread.depth {
                        path.move(to: CGPoint(x: x(level), y: 0))
                        path.addLine(to: CGPoint(x: x(level), y: middle - 8))
                        path.addQuadCurve(to: CGPoint(x: x(level) + 8, y: middle), control: CGPoint(x: x(level), y: middle))
                        path.addLine(to: CGPoint(x: Self.start(thread.depth) - 2, y: middle))
                    }
                    if thread.open.contains(level) {
                        path.move(to: CGPoint(x: x(level), y: 0))
                        path.addLine(to: CGPoint(x: x(level), y: size.height))
                    }
                }
            }
            if thread.leadsDown {
                path.move(to: CGPoint(x: x(thread.depth + 1), y: Self.top + Self.picture + 2))
                path.addLine(to: CGPoint(x: x(thread.depth + 1), y: size.height))
            }
            context.stroke(path, with: .color(Color(palette.onSurfaceMuted).opacity(0.6)), lineWidth: 1.5)
        }
        .accessibilityHidden(true)
    }
}

/// A row of a details table.
private struct FieldRow: View {
    let page: PageModel
    let field: SailerKit.Field
    let isCentered: Bool
    @Environment(AppModel.self) private var app
    @Environment(\.palette) private var palette

    var body: some View {
        VStack(alignment: isCentered ? .center : .leading, spacing: 4) {
            if !field.label.isEmpty { Text(field.label).font(.footnote).foregroundStyle(Color(palette.onSurfaceMuted)) }
            ForEach(Array(field.people.enumerated()), id: \.offset) { _, person in
                Button { if let url = person.url { app.open(url) } } label: { PersonRow(person: person) }.buttonStyle(.plain).disabled(person.url == nil)
            }
            if !field.html.isEmpty {
                if isCentered { Text(RichTextView.read(field.html).plainText).multilineTextAlignment(.center).textSelection(.enabled) } else {
                    // The site's headings inside a cell are just its main text.
                    RichTextView(html: field.html.replacingOccurrences(of: "<(/?)h[12]", with: "<$1p", options: .regularExpression))
                }
            }
            if let more = field.more { Button(more.label) { Task { await page.showPeople(field.label, more.url) } }.foregroundStyle(Color(palette.accentText)).frame(minHeight: 44) }
        }
        .frame(maxWidth: .infinity, alignment: isCentered ? .center : .leading)
    }
}

/// Someone's page, as their university card.
private struct ProfileView: View {
    let page: PageModel
    let person: Person
    let fields: [SailerKit.Field]
    @Environment(AppModel.self) private var app
    @Environment(\.palette) private var palette

    var body: some View {
        VStack(spacing: 12) {
            Capsule().fill(Color(palette.background)).frame(width: 56, height: 10).padding(.top, 16).accessibilityHidden(true)
            if let avatar = person.avatar {
                Button { app.openPhoto(of: person) } label: {
                    // Official photos are upright, like an ID's; initials come as a circle.
                    SiteImage(url: person.largePhoto ?? avatar, shape: person.largePhoto == nil ? .square(136) : .whole(204)).frame(width: 136, height: person.largePhoto == nil ? 136 : 204)
                        .background(Color(palette.background)).clipShape(RoundedRectangle(cornerRadius: person.photo == nil ? 68 : 16))
                }
                .buttonStyle(.plain).disabled(person.photo == nil).accessibilityLabel(tr("page_photo_of", person.name))
            }
            Text(person.name).font(.title2.bold()).multilineTextAlignment(.center)
            ForEach(Array(fields.enumerated()), id: \.offset) { _, field in FieldRow(page: page, field: field, isCentered: true).padding(.top, 8) }
        }
        .padding(.horizontal, 16).padding(.bottom, 24).frame(maxWidth: .infinity)
        .background(alignment: .top) { Color(palette.primary).opacity(0.25).frame(height: 128) }
        .background(Color(palette.surface)).clipShape(RoundedRectangle(cornerRadius: 28)).overlay(RoundedRectangle(cornerRadius: 28).strokeBorder(Color(palette.divider))).padding(16)
    }
}

private struct PreviewCard: View {
    let preview: Preview
    @Environment(AppModel.self) private var app
    @Environment(\.palette) private var palette

    var body: some View {
        Button { app.open(preview) } label: {
            VStack(spacing: 0) {
                if preview.isImage { PictureView(url: preview.url).padding(8) }
                HStack(spacing: 12) {
                    Image(systemName: preview.isImage ? "photo" : "doc.richtext").foregroundStyle(Color(palette.accentText))
                    Text(tr("pdf_preview")).fontWeight(.medium)
                    Spacer()
                    Image(systemName: "chevron.right").foregroundStyle(Color(palette.onSurfaceMuted))
                }
                .padding(.horizontal, 16).frame(minHeight: 56)
            }
            .background(Color(palette.surface), in: RoundedRectangle(cornerRadius: 16)).overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(Color(palette.divider)))
        }
        .buttonStyle(.plain).padding(.horizontal, 16).padding(.vertical, 8)
    }
}

private struct BarRow: View {
    let bar: Bar
    @Environment(\.palette) private var palette

    var body: some View {
        VStack(spacing: 6) {
            HStack { Text(bar.label).font(.subheadline); Spacer(); Text(bar.value).font(.subheadline).foregroundStyle(Color(palette.onSurfaceMuted)) }
            GeometryReader { room in
                Capsule().fill(Color(palette.onSurface).opacity(0.1))
                Capsule().fill(Color(bar.tone == .ok ? palette.ok : palette.accentText)).frame(width: room.size.width * min(max(bar.percent, 0), 100) / 100)
            }
            .frame(height: 8)
        }
        .padding(.horizontal, 16).padding(.vertical, 8).accessibilityElement(children: .combine)
    }
}

private struct GradeHeader: View {
    let grade: Grade
    let open: (Link) -> Void
    @Environment(\.palette) private var palette

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(grade.title).font(.title2.bold())
            let about = [grade.category, grade.date].filter { !$0.isEmpty }.joined(separator: " · ")
            if !about.isEmpty { Text(about).font(.subheadline).foregroundStyle(Color(palette.onSurfaceMuted)) }
            if let consult = grade.consult { Button(tr("page_consult")) { open(consult) }.buttonStyle(ChipButton()) }
            // The site knows which ones fail, in any scale.
            Text(grade.value.flatMap { $0.text.isEmpty ? nil : $0.text } ?? "–").font(.system(size: 64, weight: .bold))
                .foregroundStyle(Color(palette.tone(grade.value?.tone ?? .none, none: palette.onSurface)))
                .accessibilityLabel(tr("page_your_grade") + ": " + (grade.value?.text ?? "–"))
            Flow(spacing: 6) { ForEach(Array(grade.cells.enumerated()), id: \.offset) { _, it in PillView(pill: Pill("\(it.label): \(it.text)", it.tone)) } }
        }
        .padding(16).frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct QuestionView: View {
    let question: Question
    @Environment(\.palette) private var palette

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if !question.number.isEmpty {
                HStack {
                    Text(tr("page_question", question.number)).font(.subheadline.bold()).foregroundStyle(Color(palette.accentText)).accessibilityAddTraits(.isHeader)
                    Spacer()
                    if !question.points.isEmpty { PillView(pill: Pill(question.points, question.tone)) }
                }
            }
            if !question.html.isEmpty { RichTextView(html: question.html) }
            ForEach(Array(question.options.enumerated()), id: \.offset) { _, option in answer(option) }
            if !question.answer.isEmpty {
                if question.number.isEmpty { RichTextView(html: question.answer) } else {
                    RichTextView(html: question.answer).padding(12).background(Color(palette.onSurface).opacity(0.07), in: RoundedRectangle(cornerRadius: 12))
                }
            }
            if !question.comments.isEmpty { RichTextView(html: question.comments, isMuted: true) }
        }
        .padding(.horizontal, 16).padding(.vertical, 12)
    }

    private func answer(_ option: Answer) -> some View {
        let isRight = !option.points.isEmpty
        let tint = isRight ? palette.ok : option.isChosen && question.tone == .wrong ? palette.wrong : palette.onSurface
        return HStack(spacing: 12) {
            Image(systemName: option.isChosen ? "checkmark.circle.fill" : "circle").foregroundStyle(Color(option.isChosen ? tint : palette.onSurfaceMuted))
            VStack(alignment: .leading, spacing: 2) {
                Text(option.text).font(.subheadline)
                if isRight { Text(option.points).font(.footnote).foregroundStyle(Color(palette.ok)) }
            }
            Spacer(minLength: 0)
        }
        .padding(12).background(Color(tint).opacity(option.isChosen ? 0.12 : 0), in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Color(isRight || option.isChosen ? tint : palette.divider)))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel([option.isChosen ? tr("page_chosen") : "", option.text, option.points].filter { !$0.isEmpty }.joined(separator: ". "))
    }
}

private struct PhotosView: View {
    let photos: [Photo]
    @Environment(AppModel.self) private var app
    @Environment(\.palette) private var palette

    var body: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: 3), spacing: 4) {
            ForEach(Array(photos.enumerated()), id: \.offset) { _, photo in
                Button { app.cover = .image(photo.full, name: photo.caption) } label: {
                    Color(palette.onSurface).opacity(0.07).aspectRatio(1, contentMode: .fit).overlay { SiteImage(url: photo.thumbnail, shape: .square(240)) }.clipped().contentShape(Rectangle())
                }
                .buttonStyle(.plain).accessibilityLabel(photo.caption.isEmpty ? tr("page_photo") : photo.caption)
            }
        }
        .padding(.horizontal, 12).padding(.vertical, 8)
    }
}

private struct SwitchesView: View {
    let page: PageModel
    let label: String
    let switches: [Switch]
    @Environment(\.palette) private var palette

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label)
            ForEach(switches, id: \.url) { it in
                Toggle(it.label, isOn: Binding(get: { page.isOn(it) }, set: { _ in Task { await page.toggle(it) } })).foregroundStyle(Color(palette.onSurfaceMuted)).disabled(page.isBusy(it.url)).frame(minHeight: 44)
            }
        }
        .tint(Color(palette.accent)).padding(.horizontal, 16).padding(.vertical, 8)
    }
}

private struct FilterRow: View {
    let label: String
    let options: [Tab]
    let go: (String) -> Void
    @Environment(\.palette) private var palette

    var body: some View {
        let current = options.first(where: \.isSelected) ?? options.first
        Menu {
            Picker(label, selection: Binding(get: { current?.url ?? "" }, set: { go($0) })) { ForEach(options, id: \.url) { Text(name($0)).tag($0.url) } }
        } label: {
            HStack(spacing: 6) { Text(current.map(name) ?? "").lineLimit(1); Image(systemName: "chevron.down").font(.caption.bold()) }
                .font(.subheadline.weight(.medium)).padding(.horizontal, 14).frame(minHeight: 36).foregroundStyle(Color(palette.onSurface)).background(Color(palette.onSurface).opacity(0.08), in: Capsule())
        }
        .padding(.horizontal, 16).padding(.vertical, 8).accessibilityLabel(label)
    }

    private func name(_ tab: Tab) -> String { tab.label.isEmpty ? tr("page_filter_all") : tab.label }
}

private struct SearchRow: View {
    let search: Search
    let go: (String) -> Void
    @State private var text = ""
    @Environment(\.palette) private var palette

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").foregroundStyle(Color(palette.onSurfaceMuted))
            TextField(search.hint.isEmpty ? tr("page_search") : search.hint, text: $text).submitLabel(.search).onSubmit { go(search.address(for: text)) }
        }
        .padding(.horizontal, 12).frame(minHeight: 48).background(Color(palette.onSurface).opacity(0.07), in: RoundedRectangle(cornerRadius: 12)).padding(.horizontal, 16).padding(.vertical, 8)
        .onAppear { text = search.value }
    }
}

// --- Rosters ---

/// How many are in each state, as it changes, and a way to mark everyone.
private struct TallyRow: View {
    let page: PageModel
    @State private var before: RosterState?
    @State private var marked = ""
    @Environment(\.palette) private var palette

    var body: some View {
        if let roster = page.roster, !page.entries.isEmpty {
            let tally = roster.tally(page.entries).filter { $0.count > 0 }
            VStack(alignment: .leading, spacing: 8) {
                Flow(spacing: 6) { ForEach(Array(tally.enumerated()), id: \.offset) { _, it in PillView(pill: Pill("\(it.state.label): \(it.count)", it.state.tone)) } }
                PartsBar(parts: tally.map { Part(label: $0.state.label, amount: Double($0.count), tone: $0.state.tone) })
                Flow {
                    Menu(tr("roster_mark_all")) {
                        ForEach(roster.roster.states, id: \.value) { state in
                            Button(state.label) { withAnimation { (before, marked) = (page.markAll(state), state.label) } }
                        }
                    }
                    .menuStyle(.button).buttonStyle(ChipButton())
                    if let before {
                        Button { withAnimation { (page.roster, self.before) = (before, nil) } } label: { Label("\(tr("roster_marked", marked)) · \(tr("roster_undo"))", systemImage: "arrow.uturn.backward") }.buttonStyle(ChipButton())
                    }
                }
            }
            .padding(16)
            // Undoing would take the changes made since with it.
            .onChange(of: page.isSaving) { before = nil }
        }
    }
}

private extension Tone {
    var symbol: String {
        switch self {
        case .none: "minus"
        case .ok: "checkmark"
        case .warn: "clock"
        case .wrong: "xmark"
        case .info: "doc.text"
        }
    }
}

/// Someone in a roster: how they did, to be changed here.
private struct EntryRow: View {
    let page: PageModel
    let entry: Entry
    let comment: () -> Void
    @State private var isOpen = false
    @Environment(AppModel.self) private var app
    @Environment(\.palette) private var palette

    var body: some View {
        let chosen = entry.state.flatMap { state in page.roster?.roster.states.first { $0.value == page.roster?[.choice(state)] } }
        let words = entry.comment.flatMap { page.roster?[.text($0)] }?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let isWide = entry.grades.count > 1 || (!entry.grades.isEmpty && entry.total != nil)
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 12) {
                AvatarView(person: entry.person)
                Button { if let url = entry.person.url { app.open(url) } } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(entry.person.name).strikethrough(entry.isGone).opacity(entry.isGone ? 0.6 : 1)
                            .accessibilityLabel(entry.isGone ? tr("roster_state", entry.person.name, tr("roster_gone")) : entry.person.name)
                        // What isn't saved yet stands out.
                        let isNew = entry.state.map { page.roster?.isChanged(.choice($0)) == true } ?? false
                        (Text(entry.detail) + Text(entry.detail.isEmpty || chosen == nil ? "" : " · ")
                            + Text(chosen?.label ?? "").foregroundColor(Color(palette.tone(chosen?.tone ?? .none, none: palette.onSurfaceMuted))).fontWeight(isNew ? .bold : .regular))
                            .font(.footnote).foregroundStyle(Color(palette.onSurfaceMuted))
                    }
                    .multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                if entry.comment != nil || !entry.note.isEmpty {
                    Button { if entry.comment != nil { comment() } else { withAnimation(.snappy) { isOpen.toggle() } } } label: {
                        Image(systemName: words.isEmpty && entry.note.isEmpty ? "text.bubble" : "text.bubble.fill")
                            .foregroundStyle(Color(words.isEmpty && entry.note.isEmpty ? palette.onSurfaceMuted : palette.accentText)).tappable()
                    }
                    .buttonStyle(.plain).accessibilityLabel(tr(entry.comment != nil ? "roster_comment" : "roster_note", entry.person.name))
                }
                if let total = entry.total {
                    Text(total.text).font(.title2.bold()).foregroundStyle(Color(palette.tone(total.tone, none: palette.onSurface))).accessibilityLabel("\(total.label) \(total.text)")
                } else if !isWide, let field = entry.grades.first { GradeInput(page: page, entry: entry, field: field).frame(width: 64) }
            }
            if let state = entry.state, let states = page.roster?.roster.states {
                HStack(spacing: 6) { ForEach(states, id: \.value) { option in button(option, state, isOn: option == chosen) } }
            }
            if isWide {
                Flow {
                    ForEach(entry.grades, id: \.name) { field in
                        VStack(spacing: 2) {
                            Text(field.label).font(.caption).foregroundStyle(Color(palette.onSurfaceMuted)).lineLimit(1)
                            GradeInput(page: page, entry: entry, field: field)
                        }
                        .frame(width: 56)
                    }
                }
            }
            if !words.isEmpty { Text(words).font(.subheadline) } else if isOpen { RichTextView(html: entry.note, size: .subheadline) }
        }
        .padding(.horizontal, 16).padding(.vertical, 12)
        .overlay(alignment: .bottom) { Color(palette.divider).frame(height: 0.5).padding(.leading, 16) }
    }

    private func button(_ option: Roster.State, _ field: SiteForm.Choice, isOn: Bool) -> some View {
        let tint = Color(palette.tone(option.tone, none: palette.onSurface))
        return Button { page.roster?[.choice(field)] = option.value } label: {
            Image(systemName: option.tone.symbol).fontWeight(.semibold).foregroundStyle(isOn ? tint : Color(palette.onSurfaceMuted)).frame(maxWidth: .infinity, minHeight: 44)
                .background(tint.opacity(isOn ? 0.18 : 0), in: RoundedRectangle(cornerRadius: 10))
                .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(isOn ? tint : Color(palette.divider), lineWidth: isOn ? 2 : 1)).contentShape(Rectangle())
        }
        .buttonStyle(.plain).sensoryFeedback(.selection, trigger: isOn)
        .accessibilityLabel(tr("roster_state", entry.person.name, option.label)).accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

private struct GradeInput: View {
    let page: PageModel
    let entry: Entry
    let field: SiteForm.Text
    @FocusState private var isFocused: Bool
    @Environment(\.palette) private var palette

    var body: some View {
        let text = page.roster?[.text(field)] ?? ""
        let isChanged = page.roster?.isChanged(.text(field)) == true
        let isWrong = isChanged && !isFocused && page.roster?.roster.scale?.normalize(text) == nil
        TextField("", text: Binding(get: { text }, set: { page.roster?[.text(field)] = String($0.filter { $0.isNumber || $0 == "." || $0 == "," }.prefix(6)) }))
            .keyboardType(.decimalPad).multilineTextAlignment(.center).font(.title3.weight(isChanged ? .bold : .regular)).focused($isFocused)
            .foregroundStyle(Color(isWrong ? palette.wrong : isChanged ? palette.accentText : palette.onSurface))
            .frame(minHeight: 48).background(Color(palette.onSurface).opacity(0.05), in: RoundedRectangle(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Color(isFocused ? palette.accentText : isWrong ? palette.wrong : palette.divider), lineWidth: isFocused || isWrong ? 2 : 1))
            .onChange(of: isFocused) { _, isFocused in
                // As the site would write it: "55" is 5.5.
                if !isFocused, let normal = page.roster?.roster.scale?.normalize(page.roster?[.text(field)] ?? ""), normal != page.roster?[.text(field)] { page.roster?[.text(field)] = normal }
            }
            .accessibilityLabel([entry.person.name, field.label].filter { !$0.isEmpty }.joined(separator: ", "))
    }
}
