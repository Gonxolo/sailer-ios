import SailerKit
import SwiftUI

/// One of the site's pages, drawn natively.
struct PageScreen: View {
    @Bindable var page: PageModel
    @Environment(AppModel.self) private var app
    @Environment(\.palette) private var palette
    @Environment(\.dismiss) private var dismiss
    @Environment(\.isPresented) private var isPresented
    @State private var confirming: Link?
    @State private var commenting: Entry?
    @State private var isDiscarding = false
    @FocusState private var isSearching: Bool

    var body: some View {
        VStack(spacing: 0) {
            if let page = page.page, page.tabs.count > 1 { TabsBar(tabs: page.tabs) { url in Task { await self.page.load(url) } } }
            ZStack {
                if let failure = page.failure, !app.isEntering { FailureView(message: failure) { Task { await page.reload() } } } else if page.page == nil { ProgressView().controlSize(.large).frame(maxWidth: .infinity, maxHeight: .infinity) } else { list }
            }
            if page.roster?.isChanged == true { saveBar }
        }
        .overlay(alignment: .top) { if page.isLoading && page.page != nil { ProgressView().progressViewStyle(.linear).tint(Color(palette.accentText)) } }
        .overlay(alignment: .bottomTrailing) { mainButton }
        .toolbar { toolbar }
        .sailerBar(palette)
        .navigationBarBackButtonHidden(isPresented && page.hasChanges)
        .task(id: app.sessions) { await page.appear() }
        .onAppear { app.pageShown() }
        .alert(page.alert ?? "", isPresented: Binding(get: { page.alert != nil && page.reply == nil }, set: { if !$0 { page.alert = nil } })) { Button(tr("ok")) {} }
        .confirmationDialog(tr("page_confirm", confirming?.label ?? ""), isPresented: Binding(get: { confirming != nil }, set: { if !$0 { confirming = nil } }), titleVisibility: .visible, presenting: confirming) { link in
            Button(link.label, role: .destructive) { Task { await page.run(link) } }
            Button(tr("cancel"), role: .cancel) {}
        }
        .alert(tr("roster_confirm"), isPresented: Binding(get: { page.rosterSummary != nil }, set: { if !$0 { page.rosterSummary = nil } }), presenting: page.rosterSummary) { _ in
            Button(tr("roster_confirm_yes")) { Task { await page.saveRoster() } }
            Button(tr("cancel"), role: .cancel) {}
        } message: { Text($0) }
        .alert(tr(page.roster?.isChanged == true ? "roster_discard" : "form_discard"), isPresented: $isDiscarding) {
            Button(tr("form_discard_yes"), role: .destructive) { dismiss() }
            Button(tr("form_keep"), role: .cancel) {}
        }
        .sheet(item: $page.people) { PeopleSheet(people: $0) }
        .sheet(item: $page.reply) { ReplySheet(page: page, form: $0) }
        .sheet(item: $commenting) { CommentSheet(page: page, entry: $0) }
    }

    // --- The bar ---

    @ToolbarContentBuilder private var toolbar: some ToolbarContent {
        if isPresented && page.hasChanges {
            ToolbarItem(placement: .topBarLeading) { Button { isDiscarding = true } label: { Image(systemName: "chevron.left") }.accessibilityLabel(tr("scanner_back")) }
        }
        ToolbarItem(placement: .principal) {
            if let place = page.page?.place { PlaceTitle(place: place) { app.show($0) } }
        }
        ToolbarItem(placement: .topBarTrailing) {
            if let loaded = page.page {
                Menu {
                    ForEach(Array(page.otherActions.enumerated()), id: \.offset) { _, link in
                        Button(link.label, role: link.needsConfirmation ? .destructive : nil) { open(link) }
                    }
                    ForEach(Array(loaded.place.actions.enumerated()), id: \.offset) { _, it in Button(it.label) { app.open(it.url) } }
                    Section {
                        Button { Task { await page.reload() } } label: { Label(tr("calendar_reload"), systemImage: "arrow.clockwise") }.disabled(page.hasChanges)
                        Button { app.openWeb(loaded.url) } label: { Label(tr("calendar_open_web"), systemImage: "safari") }
                        reportButton
                    }
                } label: { Image(systemName: "ellipsis.circle") }
            } else if page.failure != nil {
                Menu { reportButton } label: { Image(systemName: "ellipsis.circle") }
            }
        }
    }

    private var reportButton: some View { ReportButton { (page.source?.url ?? page.url, page.source?.html) } }

    @ViewBuilder private var mainButton: some View {
        if let link = page.mainAction, page.roster?.isChanged != true {
            Button { open(link) } label: {
                Label(link.label, systemImage: link.isDownload || SiteRoutes.isDownload(link.url) ? "arrow.down.to.line" : "plus").font(.subheadline.weight(.semibold)).padding(.horizontal, 20).frame(minHeight: 52)
                    .foregroundStyle(Color(palette.onAccent)).background(Color(palette.accent), in: Capsule()).shadow(color: .black.opacity(0.25), radius: 8, y: 3)
            }
            .padding(16)
        }
    }

    private var saveBar: some View {
        Button { page.reviewRoster() } label: {
            HStack(spacing: 10) {
                if page.isSaving { ProgressView() }
                Text(page.isSaving ? tr("roster_saving") : tr("roster_save", page.roster?.count(page.entries) ?? 0))
            }
        }
        .buttonStyle(FilledButton()).disabled(page.isSaving).padding(16).background(Color(palette.surface))
        .overlay(alignment: .top) { Color(palette.divider).frame(height: 1) }
    }

    private func open(_ link: Link) {
        if link.needsConfirmation { confirming = link } else {
            if SiteRoutes.isScanner(link.url) { page.leavesToScanner = true }
            app.open(link)
        }
    }

    // --- The list ---

    private var list: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                if page.isLong { searchBox }
                ForEach(page.rows) { row in
                    BlockView(page: page, row: row, open: open, comment: { commenting = $0 }).id(row.id)
                }
                if page.hasMore { ProgressView().frame(maxWidth: .infinity).padding(24).onAppear { page.loadMore() }.id(page.rows.count) }
            }
            .scrollTargetLayout()
            .frame(maxWidth: 760)
            .frame(maxWidth: .infinity)
            .padding(.bottom, page.mainAction == nil ? 24 : 88)
        }
        .scrollPosition(id: $page.position, anchor: .top)
        .scrollDismissesKeyboard(.interactively)
        .refreshable { if !page.hasChanges { await page.reload() } }
    }

    private var searchBox: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").foregroundStyle(Color(palette.onSurfaceMuted))
            TextField(tr("page_filter"), text: $page.filter).focused($isSearching).autocorrectionDisabled().submitLabel(.done)
            if !page.filter.isEmpty {
                Button { page.filter = "" } label: { Image(systemName: "xmark.circle.fill") }.foregroundStyle(Color(palette.onSurfaceMuted)).tappable().accessibilityLabel(tr("cancel"))
            }
        }
        .padding(.horizontal, 12).frame(minHeight: 44).background(Color(palette.onSurface).opacity(0.07), in: RoundedRectangle(cornerRadius: 12)).padding(.horizontal, 16).padding(.vertical, 8)
    }
}

/// The open section over the course it belongs to; tapping it lists the course's sections.
struct PlaceTitle: View {
    let place: SitePlace
    let go: (String) -> Void
    @State private var icons: [String: UIImage] = [:]

    var body: some View {
        let selected = place.sections.first(where: \.isSelected)
        if place.sections.isEmpty { BarTitle(title: place.title) } else {
            Menu {
                Picker(tr("section_selector"), selection: Binding(get: { selected?.url ?? "" }, set: { go($0) })) {
                    ForEach(place.withHistory(tr("section_history")).sections, id: \.url) { section in
                        Label { Text(section.label) } icon: { if let icon = section.icon.flatMap({ icons[$0] }) { Image(uiImage: icon) } }.tag(section.url)
                    }
                }
            } label: { BarTitle(title: selected?.label ?? place.title, subtitle: selected == nil ? "" : place.title, opens: true) }
                .accessibilityHint(tr("section_selector"))
                .task(id: place) { for icon in place.withHistory("").sections.compactMap(\.icon) { icons[icon] = await ImageStore.shared.load(icon, .square(24)) } }
        }
    }
}

private struct TabsBar: View {
    let tabs: [Tab]
    let go: (String) -> Void
    @Environment(\.palette) private var palette

    var body: some View {
        ScrollViewReader { reader in
            ScrollView(.horizontal) {
                HStack(spacing: 0) {
                    ForEach(tabs, id: \.url) { tab in
                        Button { go(tab.url) } label: {
                            Text(tab.label).font(.subheadline.weight(.semibold)).padding(.horizontal, 16).frame(minHeight: 44)
                                .foregroundStyle(Color(tab.isSelected ? palette.accentText : palette.onSurfaceMuted))
                                .overlay(alignment: .bottom) { if tab.isSelected { Capsule().fill(Color(palette.accentText)).frame(height: 3).padding(.horizontal, 12) } }
                        }
                        .buttonStyle(.plain).accessibilityAddTraits(tab.isSelected ? .isSelected : []).id(tab.url)
                    }
                }
            }
            .scrollIndicators(.hidden)
            .onAppear { reader.scrollTo(tabs.first(where: \.isSelected)?.url) }
        }
        .background(Color(palette.background))
        .overlay(alignment: .bottom) { Color(palette.divider).frame(height: 1) }
    }
}

/// Everyone in a list: who read a message, a course's teachers.
private struct PeopleSheet: View {
    let people: PageModel.People
    @Environment(AppModel.self) private var app
    @Environment(\.palette) private var palette
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List(Array(people.people.enumerated()), id: \.offset) { _, person in
                Button {
                    guard let url = person.url else { return }
                    dismiss()
                    app.open(url)
                } label: { PersonRow(person: person) }
                    .buttonStyle(.plain).listRowBackground(Color(palette.background))
            }
            .listStyle(.plain)
            .navigationTitle(tr("page_people", people.label, people.people.count))
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button(tr("ok")) { dismiss() } } }
            .sailerBar(palette)
        }
        .presentationDetents([.medium, .large])
    }
}

private struct ReplySheet: View {
    let page: PageModel
    let form: FormModel
    @State private var isDiscarding = false
    @Environment(\.palette) private var palette

    var body: some View {
        NavigationStack {
            ScrollView { FormView(page: page, form: form) }
                .scrollDismissesKeyboard(.interactively)
                .navigationTitle(form.title)
                .toolbar { ToolbarItem(placement: .cancellationAction) { Button(tr("cancel")) { if form.isChanged { isDiscarding = true } else { page.reply = nil } } } }
                .sailerBar(palette)
        }
        .interactiveDismissDisabled(form.isChanged || form.isSending)
        .alert(tr("form_discard"), isPresented: $isDiscarding) {
            Button(tr("form_discard_yes"), role: .destructive) { page.reply = nil }
            Button(tr("form_keep"), role: .cancel) {}
        }
        // The page's own alert would be behind this.
        .alert(page.alert ?? "", isPresented: Binding(get: { page.alert != nil }, set: { if !$0 { page.alert = nil } })) { Button(tr("ok")) {} }
    }
}

/// The comment to someone's attendance.
private struct CommentSheet: View {
    let page: PageModel
    let entry: Entry
    @State private var text = ""
    @State private var isVisible = false
    @FocusState private var isFocused: Bool
    @Environment(\.palette) private var palette
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                TextField(entry.comment?.hint ?? "", text: $text, axis: .vertical).lineLimit(3...8).focused($isFocused)
                if let check = entry.isCommentVisible { Toggle(check.label, isOn: $isVisible) }
            }
            .scrollContentBackground(.hidden)
            .navigationTitle(tr("roster_comment", entry.person.name))
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(tr("cancel")) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(tr("roster_comment_done")) {
                        if let comment = entry.comment { page.roster?[.text(comment)] = text.trimmingCharacters(in: .whitespacesAndNewlines) }
                        if let check = entry.isCommentVisible { page.roster?[.check(check)] = isVisible ? check.value : "" }
                        dismiss()
                    }
                }
            }
            .sailerBar(palette)
        }
        .presentationDetents([.medium])
        .onAppear {
            if let comment = entry.comment { text = page.roster?[.text(comment)] ?? "" }
            if let check = entry.isCommentVisible { isVisible = page.roster?[.check(check)].isEmpty == false }
            isFocused = true
        }
    }
}
