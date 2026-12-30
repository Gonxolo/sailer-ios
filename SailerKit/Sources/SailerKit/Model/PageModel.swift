import Foundation
import Observation

/// One of the site's pages: fetched with the app's session, read by `PageParser`,
/// and what's done in it.
@MainActor @Observable
public final class PageModel {
    /// A `block` on screen. `id` stays the same when the page is loaded again.
    public struct Row: Identifiable, Hashable, Sendable {
        public let id: String
        public let block: Block
        public var thread: Thread?
    }

    /// Where a message is in its conversation, to draw the lines that join them.
    public struct Thread: Hashable, Sendable {
        /// As it's drawn: the deepest ones are kept from getting too narrow.
        public var depth: Int
        /// The levels that go on below it.
        public var open: Set<Int>
        /// Whether the next message is a reply to it.
        public var leadsDown: Bool
        public var replies: Int
        public var isFolded: Bool

        public static let deepest = 5
    }

    public struct People: Identifiable, Sendable {
        public let id = UUID()
        public let label: String
        public let people: [Person]
    }

    public private(set) var url: String
    public private(set) var page: SitePage?
    /// The page as the site sent it, for a bug report.
    @ObservationIgnored public private(set) var source: SiteClient.Page?
    public private(set) var rows: [Row] = []
    public private(set) var isLoading = false
    /// Whether there's more of a long list to be asked for.
    public private(set) var hasMore = false
    /// Why there's nothing on screen.
    public private(set) var failure: String?

    /// Only the rows with these words.
    public var filter = "" { didSet { if filter != oldValue { arrange() } } }
    /// The row at the top of the screen.
    public var position: String?

    public private(set) var form: FormModel?
    public var reply: FormModel?
    public var roster: RosterState?
    public var people: People?
    public var alert: String?
    /// The changes to a roster about to be saved, to be confirmed.
    public var rosterSummary: String?
    public private(set) var isSaving = false

    private var post: [FormValue]?
    private var blocks: [Block] = []
    private var next: String?
    private var pagesLoaded = 1
    /// Posters come from a list of their own; -1 once it's over.
    private var posterPage = 0
    private var foldedPosts: Set<String> = []
    // The state of stars and switches changed here since the page was loaded.
    private var stars: [String: Star] = [:]
    private var switches: [String: Bool] = [:]
    private var busy: Set<String> = []

    private var isWaitingForSession = false
    private var openingsSeen = 0
    private var changesSeen = 0
    /// Something is about to be changed in another screen that won't say so.
    @ObservationIgnored public var leavesToScanner = false

    @ObservationIgnored private var loading: Task<Void, Never>?
    @ObservationIgnored private var loadingMore: Task<Void, Never>?

    private let client: SiteRequests
    private let activity: SiteActivity
    private weak var host: PageHost?

    public init(_ url: String, post: [FormValue]? = nil, client: SiteRequests, activity: SiteActivity, host: PageHost) {
        self.url = url
        self.post = post
        self.client = client
        self.activity = activity
        self.host = host
    }

    /// Whether leaving it would lose something.
    public var hasChanges: Bool { form?.isChanged == true || roster?.isChanged == true }
    /// Whether there's enough of it for searching to be worth it.
    public var isLong: Bool { PageList.isLong(blocks) }

    /// The page's main button; the rest of `actions` go in its menu.
    public var mainAction: Link? { page?.blocks.contains { $0.form != nil } == true ? nil : page?.actions.first { !$0.needsConfirmation } }
    public var otherActions: [Link] {
        let main = mainAction
        return page?.actions.filter { $0 != main } ?? []
    }

    // --- Loading ---

    /// Loads it the first time, and again if something was saved in a screen opened from it.
    public func appear() async {
        if page == nil && (failure == nil || isWaitingForSession) { return await load(url, post: post) }
        let isOld = changesSeen != activity.changes || leavesToScanner
        leavesToScanner = false
        changesSeen = activity.changes
        if isOld && form == nil && roster?.isChanged != true { await reload() }
    }

    public func reload() async { await load(url, post: post) }

    /// Shows `url` here, in the place of what's on screen.
    public func load(_ url: String, post: [FormValue]? = nil) async {
        let isSame = url == self.url && page != nil
        self.url = url
        self.post = post
        loading?.cancel()
        loadingMore?.cancel()
        loadingMore = nil
        (failure, isWaitingForSession) = (nil, false)
        isLoading = true
        if !isSame {
            source = nil
            (page, form, roster, blocks, next, posterPage) = (nil, nil, nil, [], nil, -1)
            filter = ""
            position = nil
            arrange()
        }
        // Apart from who asked: pulling down the list again would otherwise cancel it.
        let work = Task { await read(url, post, isSame: isSame) }
        loading = work
        await work.value
        if loading == work { isLoading = false }
    }

    private func fetch(_ url: String, _ post: [FormValue]? = nil) async throws -> SitePage {
        try await Self.parse(client.page(url, post: post, isMultipart: false))
    }

    // Off the main thread.
    private nonisolated static func parse(_ loaded: SiteClient.Page) async throws -> SitePage { try PageParser.parse(loaded.html, loaded.url) }

    private func read(_ url: String, _ post: [FormValue]?, isSame: Bool) async {
        do {
            let loaded = try await client.page(url, post: post, isMultipart: false)
            try Task.checkCancellation()
            source = loaded
            activity.loaded(loaded)
            if CalendarAddress(loaded.url) != nil || !SiteRoutes.isNative(loaded.url) { host?.page(self, isNotNative: loaded.url); return }
            let parsed = try await Self.parse(loaded)
            let forms = parsed.blocks.compactMap(\.form)
            if forms.count > 1 || !forms.allSatisfy(RichInput.canFill) || (!forms.isEmpty && Self.answered.contains(parsed.module))
                || (parsed.blocks.isEmpty && parsed.actions.isEmpty) { host?.page(self, isNotNative: loaded.url); return }

            var complete = try await withNews(onlyGrade(url, parsed))
            // As many of the pages after it as it takes to get back to where the reader was.
            let wanted = isSame ? pagesLoaded : 1
            var count = 1
            while count < wanted, let target = complete.next, !PageList.rows(complete.blocks).contains(where: { $0.id == position }) {
                guard let (more, following) = try? await nextPage(target, after: complete.blocks) else { break }
                complete.blocks += more
                complete.next = following
                count += 1
            }
            try Task.checkCancellation()
            pagesLoaded = count
            show(complete, isSame: isSame)
            await showContents(complete)
        } catch is CancellationError {
        } catch SiteError.outside(let address) {
            host?.page(self, leadsOutside: address)
        } catch {
            if Task.isCancelled { return }
            if isExpired(error) {
                // Asked for again once there's a session, see `appear`.
                if page == nil { (failure, isWaitingForSession) = (host?.tr("page_error_session"), true) }
                host?.sessionExpired()
                return
            }
            let message = host?.tr("page_error_network") ?? ""
            if page == nil { failure = message } else { host?.say(message) }
        }
    }

    private func isExpired(_ error: Error) -> Bool { error as? SiteError == .notLoggedIn || error is PageParser.LoggedOut }

    private func show(_ page: SitePage, isSame: Bool) {
        self.page = page
        // What was opened stays so when the page is loaded again.
        blocks = isSame ? PageList.keepingFolds(page.blocks, from: blocks) : page.blocks
        next = page.next
        posterPage = 0
        (stars, switches) = ([:], [:])
        if !isSame { foldedPosts = [] }
        openingsSeen = activity.openings.count
        changesSeen = activity.changes
        form = page.blocks.lazy.compactMap(\.form).first.map { FormModel($0) }
        roster = page.roster.map(RosterState.init)
        arrange()
        if !isSame {
            // A link to one message of a conversation starts there; one to someone's attendance, at their row.
            let message = Self.openMessage.find(page.url)?[1]
            let row = url.after("#", missing: "").orNil
            position = rows.first { ($0.block.post != nil && $0.block.post?.id == message) || ($0.block.entry != nil && $0.block.entry?.id == row) }?.id
        }
        markRead(page)
    }

    /// Adds what's inside a compressed file to its page.
    private func showContents(_ page: SitePage) async {
        guard let address = page.contents else { return }
        let files = try? await client.page(address)
        guard self.page == page, !Task.isCancelled else { return }
        guard let files else {
            blocks.append(.text(html: (host?.tr("archive_failed") ?? "").asHTML))
            return arrange()
        }
        let found = Archive.parse(files.html, files.url)
        if found.isEmpty { return }
        blocks.append(.heading(host?.tr(found.count == 1 ? "archive_contents_one" : "archive_contents_other", found.count) ?? ""))
        blocks += found.map(Block.item)
        arrange()
    }

    /// If `url` is about one of the grades in `page`: that one, and how the class did.
    private func onlyGrade(_ url: String, _ page: SitePage) async throws -> SitePage {
        guard let item = Grades.find(url, in: page), let info = item.grade else { return page }
        var statistics: [Block]
        do { statistics = try await fetch(info.statistics).blocks } catch {
            if isExpired(error) { throw error }
            statistics = [.text(html: (host?.tr("page_error_network") ?? "").asHTML)]
        }
        var result = page
        result.tabs = []
        result.blocks = Grades.page(item, statistics: statistics, statisticsLabel: host?.tr("page_statistics") ?? "", detailLabel: host?.tr("page_detail") ?? "")
        return result
    }

    /// An institution's front page with its news in full, if they come in time.
    private func withNews(_ page: SitePage) async -> SitePage {
        guard let section = News.section(page) else { return page }
        var result = page
        var target: String? = section
        let end = Date().addingTimeInterval(5)
        for _ in 0..<2 {
            guard let from = target, News.isIncomplete(result.blocks) else { break }
            let client = client
            guard let news = await within(end.timeIntervalSinceNow, { () -> SitePage? in
                guard let loaded = try? await client.page(from) else { return nil }
                return try? await Self.parse(loaded)
            }) ?? nil else { break }
            result.blocks = News.complete(result.blocks, from: news.blocks)
            target = news.next
        }
        result.blocks.append(.text(html: "<a href=\"\(section.asHTML)\">\((host?.tr("page_all_news") ?? "").asHTML)</a>"))
        return result
    }

    // What the site does when a conversation with news is opened.
    private func markRead(_ page: SitePage) {
        guard let root = page.blocks.first?.post, root.isUnread, Self.openMessage.isIn(page.url) else { return }
        Task { _ = try? await client.call(page.url.before("?") + "leido?id_mensaje=\(root.id)") }
    }

    // --- Long lists ---

    /// To be called when the end of the list is near.
    public func loadMore() {
        guard hasMore, loadingMore == nil, !isLoading, let page else { return }
        loadingMore = Task {
            defer { loadingMore = nil }
            do {
                let fresh: [Block]
                if let target = next {
                    let (more, following) = try await nextPage(target, after: blocks)
                    try Task.checkCancellation()
                    (fresh, next) = (more, following)
                    pagesLoaded += 1
                } else {
                    let json = try await client.call(page.url.before("?") + "?p=\(posterPage + 1)")
                    try Task.checkCancellation()
                    fresh = PageParser.posters(json, page.url)
                    posterPage = fresh.isEmpty ? -1 : posterPage + 1
                }
                blocks += fresh
            } catch {
                if Task.isCancelled { return }
                (next, posterPage) = (nil, -1)
                if isExpired(error) { host?.sessionExpired() } else { host?.say(host?.tr("page_error_network") ?? "") }
            }
            arrange()
        }
    }

    private func nextPage(_ target: String, after before: [Block]) async throws -> ([Block], String?) {
        let page = try await fetch(target)
        return (PageList.fresh(page.blocks, after: before), page.next == target ? nil : page.next)
    }

    // --- What's on screen ---

    private func arrange() {
        let list: [Block]
        if filter.trimmed.isEmpty { list = blocks } else {
            let found = PageList.filtered(blocks, by: filter)
            list = found.isEmpty ? [.empty(host?.tr("page_filter_empty") ?? "")] : found
        }
        rows = threaded(PageList.rows(PageList.unfolded(list)))
        let hasPosters = page?.module == Self.posters && posterPage >= 0 && !blocks.isEmpty && page?.url.contains("detalle") == false
        hasMore = filter.trimmed.isEmpty && (next != nil || hasPosters)
    }

    private func threaded(_ rows: [(id: String, block: Block)]) -> [Row] {
        let depths = rows.map { $0.block.post?.depth ?? 0 }
        guard depths.contains(where: { $0 > 0 }) else { return rows.map { Row(id: $0.id, block: $0.block) } }
        var shown: [(row: (id: String, block: Block), replies: Int, isFolded: Bool)] = []
        var at = 0
        while at < rows.count {
            let post = rows[at].block.post
            let replies = (post?.depth ?? 0) > 0 ? Conversation.replies(depths, at) : 0
            let isFolded = replies > 0 && post.map { foldedPosts.contains($0.id) } == true
            shown.append((rows[at], replies, isFolded))
            at += isFolded ? replies + 1 : 1
        }
        let drawn = shown.map { min($0.row.block.post?.depth ?? 0, Thread.deepest) }
        let open = Conversation.openLevels(drawn)
        return shown.enumerated().map { i, it in
            let leadsDown = drawn[i] >= 1 && i + 1 < drawn.count && drawn[i + 1] > drawn[i]
            return Row(id: it.row.id, block: it.row.block, thread: it.row.block.post == nil ? nil
                : Thread(depth: drawn[i], open: open[i], leadsDown: leadsDown, replies: it.replies, isFolded: it.isFolded))
        }
    }

    /// Hides the replies to `post`, or brings them back.
    public func toggleReplies(to post: Post) {
        if foldedPosts.remove(post.id) == nil { foldedPosts.insert(post.id) }
        arrange()
    }

    /// What's unread stops being so once opened, before the site is asked again.
    public func isUnread(_ isUnread: Bool, _ url: String?) -> Bool { isUnread && !(url.map { activity.openings.isAfter($0, openingsSeen) } ?? false) }

    /// Opens or closes `fold`, asking for what's in it the first time.
    public func toggle(_ fold: Fold) async {
        if fold.isLoading { return }
        if fold.rows != nil { return change(fold.url) { $0.isOpen.toggle() } }
        change(fold.url) { $0.isLoading = true }
        var rows: [Block]?
        do {
            let page = try await fetch(fold.url)
            rows = page.blocks.lazy.compactMap(\.fold).first { $0.url == fold.url }?.rows ?? []
        } catch {
            if isExpired(error) { host?.sessionExpired() } else { host?.say(host?.tr("page_error_network") ?? "") }
        }
        change(fold.url) { ($0.rows, $0.isOpen, $0.isLoading) = (rows, rows != nil, false) }
    }

    private func change(_ url: String, _ with: (inout Fold) -> Void) {
        blocks = blocks.map { block in
            guard var fold = block.fold, fold.url == url else { return block }
            with(&fold)
            return .fold(fold)
        }
        arrange()
    }

    // --- Small actions ---

    public func star(_ original: Star) -> Star { stars[original.url] ?? original }
    public func isOn(_ original: Switch) -> Bool { switches[original.url] ?? original.isOn }
    public func isBusy(_ url: String) -> Bool { busy.contains(url) }

    public func toggle(_ original: Star) async {
        guard busy.insert(original.url).inserted else { return }
        defer { busy.remove(original.url) }
        let star = star(original)
        stars[original.url] = Star(isOn: !star.isOn, url: star.url)
        // The site answers with the star's new link.
        if let answer = try? await client.call(star.url), let changed = PageParser.star(answer, page?.url ?? "") { stars[original.url] = changed } else {
            stars[original.url] = star
            host?.say(host?.tr("page_save_failed") ?? "")
        }
    }

    public func toggle(_ original: Switch) async {
        guard busy.insert(original.url).inserted else { return }
        defer { busy.remove(original.url) }
        let before = isOn(original)
        switches[original.url] = !before
        if let answer = try? await client.call(original.url, post: true), !answer.trimmed.isEmpty { return }
        switches[original.url] = before
        host?.say(host?.tr("page_save_failed") ?? "")
    }

    /// Shows everyone in the list `url` answers with.
    public func showPeople(_ label: String, _ url: String) async {
        guard busy.insert(url).inserted else { return }
        defer { busy.remove(url) }
        do {
            let loaded = try await client.page(url)
            let found = PageParser.people(loaded.html, loaded.url)
            if found.isEmpty { throw SiteError.network }
            people = People(label: label, people: found)
        } catch { host?.say(host?.tr(isExpired(error) ? "page_error_session" : "page_error_network") ?? "") }
    }

    /// Deletes something, closes a session: done here, without a page of its own. To be confirmed first.
    public func run(_ link: Link) async {
        isLoading = true
        defer { isLoading = false }
        do {
            let result = try await client.page(link.url, post: link.post, isMultipart: false)
            activity.saved()
            form = nil
            // Still about the same list, or gone with what was on screen.
            if result.url.before("?") == page?.url.before("?"), page?.blocks.contains(where: { $0.form != nil }) == false {
                await reload()
            } else { host?.page(self, saved: result.url) }
        } catch { host?.say(host?.tr(isExpired(error) ? "page_error_session" : "page_save_failed") ?? "") }
    }

    // --- Forms ---

    /// Starts an answer to `message`; false if only the site can.
    public func startReply(to message: Post) -> Bool {
        guard var form = page?.replyForm, RichInput.canFill(form) else { return false }
        form.fields = form.fields.map { field in
            guard case .hidden(var it) = field, it.name == "id_mensaje" else { return field }
            it.value = message.id
            return .hidden(it)
        }
        reply = FormModel(form, title: host?.tr("form_reply_to", message.person?.name ?? "") ?? "")
        return true
    }

    /// Uploads its files and sends it; if something isn't accepted, `alert` says what.
    public func send(_ model: FormModel, _ submit: SiteForm.Submit) async {
        if model.isSending || !model.check(submit) { return }
        model.isSending = true
        defer { model.isSending = false }
        let form = model.state.form
        do {
            var answers: [SiteForm.File: [String]] = [:]
            for (field, files) in model.files where model.state.isShown(.file(field)) {
                for file in files {
                    let sent = try? await client.upload((page?.url ?? form.action).before("?") + "?", file)
                    guard let answer = sent.flatMap(FormState.uploadAnswer) else {
                        alert = host?.tr("form_upload_failed", file.name)
                        return
                    }
                    answers[field, default: []].append(answer)
                }
            }
            let result = try await client.page(form.action, post: model.state.encode(submit, files: answers), isMultipart: form.isMultipart)
            let parsed = try await Self.parse(result)
            // Sent back to the same form: something in it wasn't accepted.
            if parsed.blocks.contains(where: { $0.form?.action.before("?") == form.action.before("?") && $0.form != nil }) {
                let reasons = parsed.blocks.compactMap { if case .text(let html, let tone) = $0, tone == .wrong || tone == .warn { RichText(html).plainText } else { nil } }
                alert = reasons.joinedFilled("\n").orNil ?? host?.tr("form_failed")
                return
            }
            activity.saved()
            host?.say(host?.tr("form_saved") ?? "")
            if reply === model {
                reply = nil
                await reload()
            } else {
                self.form = nil
                host?.page(self, saved: result.url)
            }
        } catch SiteError.outside(let address) {
            // Sent, and then on to somewhere else.
            activity.saved()
            if reply === model { reply = nil } else { self.form = nil }
            host?.page(self, leadsOutside: address)
        } catch { alert = host?.tr(isExpired(error) ? "page_error_session" : "form_network") }
    }

    // --- Attendance and grades ---

    public var entries: [Entry] { blocks.compactMap(\.entry) }

    /// Marks everyone with `state`, and returns the roster as it was, to undo it.
    public func markAll(_ state: Roster.State) -> RosterState? {
        guard let before = roster else { return nil }
        for entry in entries where !entry.isGone { if let field = entry.state { roster?[.choice(field)] = state.value } }
        return before
    }

    private func names(_ fields: [SiteForm.Field]) -> [String] { entries.filter { $0.fields.contains(where: fields.contains) }.map(\.person.name) }

    /// Looks over the changes; `rosterSummary` then has them, unless there's something wrong with them.
    /// They're other people's grades: what's about to change is said first.
    public func reviewRoster() {
        roster?.normalize()
        guard let roster, roster.isChanged else { return }
        let invalid = roster.invalid()
        if !invalid.isEmpty, let scale = roster.roster.scale {
            position = rows.first { $0.block.entry?.fields.contains(where: invalid.contains) == true }?.id
            alert = host?.tr("roster_invalid", names(invalid).first ?? "", Self.plain(scale.min), Self.plain(scale.max))
            return
        }
        rosterSummary = entries.filter { $0.fields.contains(where: roster.isChanged) }.map { entry in
            var seen: Set<String> = []
            let changes = entry.fields.filter(roster.isChanged).map { field -> String in
                guard let change = roster.change(field) else { return host?.tr("roster_comment_changed") ?? "" }
                var label = ""
                if case .text(let text) = field, entry.grades.count > 1 { label = text.label + " " }
                return "\(label)\(change.before) → \(change.now)"
            }.filter { seen.insert($0).inserted }
            return entry.person.name + ": " + changes.joined(separator: ", ")
        }.joined(separator: "\n")
    }

    private static func plain(_ value: Double) -> String { String(format: "%.1f", value) }

    /// Sends the changes over the roster as it is on the site by now, so that what
    /// someone else saved meanwhile isn't undone, and checks they stayed.
    public func saveRoster() async {
        guard let roster, let url = page?.url, !isSaving else { return }
        rosterSummary = nil
        isSaving = true
        defer { isSaving = false }
        do {
            guard let now = try await fetch(url).roster, let merged = roster.onto(now) else {
                alert = host?.tr("roster_changed_there")
                return
            }
            _ = try await client.page(merged.roster.form.action, post: merged.encode(), isMultipart: merged.roster.form.isMultipart)
            activity.saved()
            changesSeen = activity.changes
            let saved = try await fetch(url)
            let missing = saved.roster.map { roster.missing(in: $0) } ?? roster.changed
            if !missing.isEmpty {
                alert = host?.tr("roster_not_saved", names(missing).joined(separator: "; "))
                return
            }
            show(saved, isSame: true)
            host?.say(host?.tr("form_saved") ?? "")
        } catch { alert = host?.tr(isExpired(error) ? "page_error_session" : "form_network") }
    }

    // --- Constants ---

    // Answered on the site: there is only one chance, and often a clock.
    private static let answered: Set = ["tests", "coevaluaciones"]
    private static let posters = "afiches"
    private static let openMessage = Pattern("[?&]id_mensaje=(\\d+)")
}
