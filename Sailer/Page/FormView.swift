import PhotosUI
import SailerKit
import SwiftUI
import UniformTypeIdentifiers

/// One of the site's forms, with iOS's own controls.
struct FormView: View {
    let page: PageModel
    @Bindable var form: FormModel
    @State private var picking: SiteForm.File?
    @State private var choosing: SiteForm.Recipients?
    @Environment(\.palette) private var palette

    var body: some View {
        ScrollViewReader { reader in
            VStack(alignment: .leading, spacing: 16) {
                fields(form.state.form.fields.filter { $0.group == nil })
                ForEach(Array(form.state.form.submits.filter { $0.group == nil }.enumerated()), id: \.offset) { i, submit in button(submit, isMain: i == 0, reader) }
                ForEach(form.groups, id: \.id) { group in
                    if form.state.openGroups.contains(group.id) {
                        fields(form.state.form.fields.filter { $0.group == group.id })
                        ForEach(Array(form.state.form.submits.filter { $0.group == group.id }.enumerated()), id: \.offset) { _, submit in button(submit, isMain: true, reader) }
                    } else {
                        Button { withAnimation(.snappy) { _ = form.state.openGroups.insert(group.id) } } label: { Label(group.title.isEmpty ? tr("form_more") : group.title, systemImage: "clock") }
                            .foregroundStyle(Color(palette.accentText)).frame(maxWidth: .infinity, minHeight: 44)
                    }
                }
            }
        }
        .padding(16)
        .disabled(form.isSending)
        .fileImporter(isPresented: Binding(get: { picking != nil }, set: { if !$0 { picking = nil } }), allowedContentTypes: [.item], allowsMultipleSelection: true) { [picking] result in
            guard let picking, case .success(let files) = result else { return }
            form.files[picking, default: []] += files.compactMap(Uploads.keep)
            form.changed(.file(picking))
        }
        .sheet(item: $choosing) { RecipientsSheet(form: form, field: $0) }
    }

    private func button(_ submit: SiteForm.Submit, isMain: Bool, _ reader: ScrollViewProxy) -> some View {
        Button {
            UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
            if form.check(submit) { Task { await page.send(form, submit) } } else if let first = form.firstMissing { withAnimation { reader.scrollTo(first, anchor: .center) } }
        } label: {
            HStack(spacing: 10) {
                if form.isSending && isMain { ProgressView() }
                Text(submit.label)
            }
        }
        .modifier(SubmitStyle(isMain: isMain))
    }

    private struct SubmitStyle: ViewModifier {
        let isMain: Bool
        func body(content: Content) -> some View { if isMain { content.buttonStyle(FilledButton()) } else { content.buttonStyle(ChoiceButton(isChosen: false)) } }
    }

    // --- Fields ---

    /// A titled group of fields goes in a card.
    private func fields(_ all: [SiteForm.Field]) -> some View {
        var cards: [(title: SiteForm.Section?, fields: [SiteForm.Field])] = [(nil, [])]
        for field in all where !field.isHidden {
            if case .section(let section) = field { cards.append((section, [])) } else { cards[cards.count - 1].fields.append(field) }
        }
        return ForEach(Array(cards.enumerated()), id: \.offset) { _, card in
            if let title = card.title {
                VStack(alignment: .leading, spacing: 16) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(title.label).font(.headline).foregroundStyle(Color(palette.accentText)).accessibilityAddTraits(.isHeader)
                        if !title.note.isEmpty && title.note != title.label { note(title.note) }
                    }
                    controls(card.fields)
                }
                .padding(16).frame(maxWidth: .infinity, alignment: .leading)
                .background(Color(palette.surface), in: RoundedRectangle(cornerRadius: 16)).overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(Color(palette.divider)))
            } else { controls(card.fields) }
        }
    }

    private func controls(_ fields: [SiteForm.Field]) -> some View {
        ForEach(fields.filter(form.state.isShown), id: \.self) { field in
            VStack(alignment: .leading, spacing: 6) {
                control(field)
                if form.missing.contains(field) { Label(tr("form_required"), systemImage: "exclamationmark.circle").font(.footnote).foregroundStyle(Color(palette.wrong)) }
            }
            .id(field)
        }
    }

    private func value(_ field: SiteForm.Field) -> Binding<String> {
        Binding(get: { form.state[field] }, set: { form.state[field] = $0; form.changed(field) })
    }

    private func note(_ text: String) -> some View { Text(text).font(.caption).foregroundStyle(Color(palette.onSurfaceMuted)) }

    private func label(_ field: SiteForm.Field) -> String {
        let name: String = switch field {
        case .date where field.label.isEmpty: tr("form_date")
        case .time where field.label.isEmpty: tr("form_time")
        case .file where field.label.isEmpty: tr("form_file")
        default: field.label.isEmpty ? tr("form_text") : field.label
        }
        // Nothing to demand where there's always something picked.
        if case .choice(let choice) = field, choice.selected?.isEmpty == false { return name }
        return field.isRequired ? name + " *" : name
    }

    private func title(_ field: SiteForm.Field) -> some View { Text(label(field)).font(.footnote).foregroundStyle(Color(palette.onSurfaceMuted)) }

    @ViewBuilder private func control(_ field: SiteForm.Field) -> some View {
        switch field {
        case .text(let it):
            title(field)
            input(it, value(field)).accessibilityLabel(label(field))
            // Only once it matters.
            if it.maxLength > 0, form.state[field].count >= it.maxLength * 8 / 10 { note("\(form.state[field].count)/\(it.maxLength)").monospacedDigit() }
            if !it.note.isEmpty { note(it.note) }
        case .choice(let it):
            title(field)
            if it.isOpen && it.options.count <= 8 { options(it, value(field)) } else { menu(it, value(field)) }
            if it.otherName != nil && form.state[field] == SiteForm.other {
                TextField(tr("form_other"), text: Binding(get: { form.state.other(it) }, set: { form.state.setOther(it, $0); form.changed(field) })).modifier(Box())
            }
            if !it.note.isEmpty { note(it.note) }
        case .check(let it):
            Toggle(label(field), isOn: Binding(get: { !form.state[field].isEmpty }, set: { form.state[field] = $0 ? it.value : ""; form.changed(field) })).tint(Color(palette.accent)).frame(minHeight: 44)
        case .date(let it): date(it, field)
        case .time(let it):
            DatePicker(label(field), selection: Binding(
                get: { Self.moment(form.state.time(it) ?? 12 * 60) },
                set: { form.state.setTime(it, Self.calendar.component(.hour, from: $0) * 60 + Self.calendar.component(.minute, from: $0)); form.changed(field) }
            ), displayedComponents: .hourAndMinute)
                .environment(\.timeZone, Self.calendar.timeZone).environment(\.locale, Locale(identifier: "es_CL"))
                .opacity(form.state.time(it) == nil ? 0.5 : 1)
        case .recipients(let it):
            title(field)
            Button { choosing = it } label: {
                let chosen = it.options.filter(form.state.isChecked)
                HStack {
                    Text(chosen.count <= 5 ? chosen.map(\.label).joined(separator: ", ") : tr("form_people", count: chosen.count)).multilineTextAlignment(.leading)
                    Spacer()
                    Image(systemName: "person.crop.circle.badge.plus").foregroundStyle(Color(palette.accentText))
                }
                .modifier(Box())
            }
            .buttonStyle(.plain).accessibilityLabel(label(field))
        case .file(let it):
            title(field)
            FilesInput(form: form, field: it) { picking = it }
        case .info(let it): info(it)
        case .hidden, .section: EmptyView()
        }
    }

    @ViewBuilder private func input(_ field: SiteForm.Text, _ text: Binding<String>) -> some View {
        let limited = Binding(get: { text.wrappedValue }, set: { text.wrappedValue = field.maxLength > 0 ? String($0.prefix(field.maxLength)) : $0 })
        switch field.kind {
        case .line: TextField(field.hint, text: limited).modifier(Box())
        case .email: TextField(field.hint, text: limited).keyboardType(.emailAddress).textInputAutocapitalization(.never).autocorrectionDisabled().modifier(Box())
        case .number: TextField(field.hint, text: limited).keyboardType(.numberPad).modifier(Box())
        case .plain: TextField(field.hint, text: limited, axis: .vertical).lineLimit(5...).modifier(Box())
        case .rich: RichEditor(html: text).frame(minHeight: 160).modifier(Box())
        }
    }

    private func name(_ option: SiteForm.Option) -> String {
        // An empty category is just its count, "(33)".
        option.label.isEmpty || option.label.hasPrefix("(") ? "\(tr("form_none")) \(option.label)".trimmingCharacters(in: .whitespaces) : option.label
    }

    private func menu(_ field: SiteForm.Choice, _ value: Binding<String>) -> some View {
        Menu {
            Picker(field.label, selection: value) { ForEach(field.options, id: \.value) { Text(name($0)).tag($0.value) } }
        } label: {
            HStack {
                Text(field.options.first { $0.value == value.wrappedValue }.map(name) ?? "").multilineTextAlignment(.leading)
                Spacer()
                Image(systemName: "chevron.up.chevron.down").font(.footnote).foregroundStyle(Color(palette.onSurfaceMuted))
            }
            .modifier(Box())
        }
        .accessibilityLabel(field.label)
    }

    /// All the options in sight, each with its second line and its picture.
    private func options(_ field: SiteForm.Choice, _ value: Binding<String>) -> some View {
        ForEach(field.options, id: \.value) { option in
            let isChosen = option.value == value.wrappedValue
            Button { value.wrappedValue = option.value } label: {
                HStack(spacing: 12) {
                    Image(systemName: isChosen ? "largecircle.fill.circle" : "circle").foregroundStyle(Color(isChosen ? palette.accentText : palette.onSurfaceMuted))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(option.label)
                        if !option.detail.isEmpty { note(option.detail) }
                    }
                    Spacer(minLength: 0)
                    if let image = option.image { SiteImage(url: image, shape: .square(40)).clipShape(Circle()) }
                }
                .multilineTextAlignment(.leading).frame(minHeight: 44).contentShape(Rectangle())
            }
            .buttonStyle(.plain).accessibilityAddTraits(isChosen ? .isSelected : [])
        }
    }

    // Dates are days in Chile, wherever the phone is.
    private static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = Day.chile
        return calendar
    }()

    private static func moment(_ minute: Int) -> Foundation.Date { Day.today(in: Day.chile).start(in: Day.chile).addingTimeInterval(Double(minute) * 60) }

    @ViewBuilder private func date(_ it: SiteForm.Date, _ field: SiteForm.Field) -> some View {
        HStack {
            if let day = form.state.date(it) {
                DatePicker(label(field), selection: Binding(
                    // At noon: summer time can take midnight away.
                    get: { day.start(in: Day.chile).addingTimeInterval(12 * 3600) }, set: { form.state.setDate(it, Day($0, in: Day.chile)); form.changed(field) }
                ), displayedComponents: .date)
                    .environment(\.timeZone, Day.chile)
                // "Repetir hasta" and the like can be left empty again.
                if !it.isRequired {
                    Button { form.state.setDate(it, nil) } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(Color(palette.onSurfaceMuted)).tappable() }.buttonStyle(.plain).accessibilityLabel(tr("cancel"))
                }
            } else {
                Text(label(field))
                Spacer()
                Button(tr("form_date")) { form.state.setDate(it, .today(in: Day.chile)); form.changed(field) }.buttonStyle(ChipButton())
            }
        }
        .frame(minHeight: 44)
    }

    @ViewBuilder private func info(_ it: SiteForm.Info) -> some View {
        HStack(spacing: 16) {
            if let image = it.image { AvatarView(person: Person(it.label, avatar: image), size: 72) }
            VStack(alignment: .leading, spacing: 4) {
                Text(it.label).font(.footnote).foregroundStyle(Color(palette.onSurfaceMuted))
                if !it.html.isEmpty { RichTextView(html: it.html.replacingOccurrences(of: "<(/?)h[12]", with: "<$1p", options: .regularExpression)) }
            }
        }
        ForEach(Array(it.links.enumerated()), id: \.offset) { _, link in InfoLink(link: link) }
    }
}

private struct InfoLink: View {
    let link: Link
    @Environment(AppModel.self) private var app

    var body: some View {
        Button { app.open(link) } label: { HStack { Text(link.label); Spacer(); Image(systemName: "chevron.right").font(.footnote) }.frame(minHeight: 44).contentShape(Rectangle()) }.buttonStyle(.plain)
    }
}

/// The look of what's to be filled in.
private struct Box: ViewModifier {
    @Environment(\.palette) private var palette

    func body(content: Content) -> some View {
        content.padding(.horizontal, 12).padding(.vertical, 10).frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
            .background(Color(palette.onSurface).opacity(0.05), in: RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Color(palette.background.mixed(with: palette.onSurface, 0.2)))).contentShape(Rectangle())
    }
}

/// The files to be sent, from Files or from the photos.
private struct FilesInput: View {
    let form: FormModel
    let field: SiteForm.File
    let pick: () -> Void
    @State private var photos: [PhotosPickerItem] = []
    @Environment(\.palette) private var palette

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            ForEach(form.files[field] ?? [], id: \.self) { file in
                HStack {
                    Label(file.name, systemImage: "doc").lineLimit(1).truncationMode(.middle)
                    Spacer()
                    Button { form.files[field]?.removeAll { $0 == file } } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(Color(palette.onSurfaceMuted)).tappable() }.buttonStyle(.plain).accessibilityLabel(tr("cancel"))
                }
            }
            Flow {
                Button(action: pick) { Label(tr("form_pick_file"), systemImage: "folder") }.buttonStyle(ChipButton())
                // The system's own picker: Sailer only gets what's chosen in it.
                PhotosPicker(selection: $photos, matching: .images) { Label(tr("page_photo"), systemImage: "photo") }.buttonStyle(ChipButton())
            }
        }
        .onChange(of: photos) { _, chosen in
            if chosen.isEmpty { return }
            photos = []
            Task {
                for photo in chosen {
                    guard let data = try? await photo.loadTransferable(type: Data.self), let file = Uploads.keep(data, photo.supportedContentTypes.first ?? .jpeg) else { continue }
                    form.files[field, default: []].append(file)
                    form.changed(.file(field))
                }
            }
        }
    }
}

/// Copies of what's going to be sent: the originals can only be read for a moment.
private enum Uploads {
    private static func place() throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("uploads").appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }

    static func keep(_ file: URL) -> SiteClient.Upload? {
        let isOpen = file.startAccessingSecurityScopedResource()
        defer { if isOpen { file.stopAccessingSecurityScopedResource() } }
        guard let copy = try? place().appendingPathComponent(file.lastPathComponent), (try? FileManager.default.copyItem(at: file, to: copy)) != nil else { return nil }
        return SiteClient.Upload(name: file.lastPathComponent, type: UTType(filenameExtension: file.pathExtension)?.preferredMIMEType ?? "application/octet-stream", file: copy)
    }

    static func keep(_ data: Data, _ type: UTType) -> SiteClient.Upload? {
        let name = "foto-\(Int(Date().timeIntervalSince1970 * 1000)).\(type.preferredFilenameExtension ?? "jpg")"
        guard let copy = try? place().appendingPathComponent(name), (try? data.write(to: copy)) != nil else { return nil }
        return SiteClient.Upload(name: name, type: type.preferredMIMEType ?? "image/jpeg", file: copy)
    }
}

/// Who a mail is for: everyone by what they are in the course, or one by one.
private struct RecipientsSheet: View {
    let form: FormModel
    let field: SiteForm.Recipients
    @State private var chosen: Set<SiteForm.Recipient> = []
    @State private var search = ""
    @Environment(\.palette) private var palette
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        var seen: Set<String> = []
        let roles = field.options.map(\.role).filter { seen.insert($0).inserted }
        NavigationStack {
            List {
                ForEach(roles, id: \.self) { role in
                    let all = field.options.filter { $0.role == role }
                    let shown = all.filter { search.isEmpty || $0.label.range(of: search, options: [.caseInsensitive, .diacriticInsensitive]) != nil }
                    if !shown.isEmpty {
                        Section {
                            if search.isEmpty && all.count > 1 {
                                let count = all.filter(chosen.contains).count
                                row(tr("form_role_all", role, count, all.count), isOn: count == all.count) { if count == all.count { chosen.subtract(all) } else { chosen.formUnion(all) } }.fontWeight(.semibold)
                            }
                            ForEach(shown, id: \.self) { it in row(it.label, isOn: chosen.contains(it)) { if chosen.remove(it) == nil { chosen.insert(it) } } }
                        }
                        .listRowBackground(Color(palette.surface))
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .searchable(text: $search, placement: .navigationBarDrawer(displayMode: .always), prompt: tr("page_search"))
            .navigationTitle(field.label.isEmpty ? tr("form_people_title") : field.label)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(tr("cancel")) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(tr("ok")) {
                        for it in field.options { form.state.setChecked(it, chosen.contains(it)) }
                        form.changed(.recipients(field))
                        dismiss()
                    }
                }
            }
            .sailerBar(palette)
        }
        .onAppear { chosen = Set(field.options.filter(form.state.isChecked)) }
    }

    private func row(_ text: String, isOn: Bool, toggle: @escaping () -> Void) -> some View {
        Button(action: toggle) {
            HStack {
                Text(text)
                Spacer()
                Image(systemName: isOn ? "checkmark.circle.fill" : "circle").foregroundStyle(Color(isOn ? palette.accentText : palette.onSurfaceMuted))
            }
            .frame(minHeight: 32).contentShape(Rectangle())
        }
        .buttonStyle(.plain).accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

/// The site's formatted text, to be written: bold, italic and underlined, from the
/// selection's own menu.
private struct RichEditor: UIViewRepresentable {
    @Binding var html: String
    @Environment(\.palette) private var palette

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> UITextView {
        let view = UITextView()
        view.backgroundColor = .clear
        view.allowsEditingTextAttributes = true
        view.adjustsFontForContentSizeCategory = true
        view.isScrollEnabled = false
        view.textContainerInset = .zero
        view.textContainer.lineFragmentPadding = 0
        view.delegate = context.coordinator
        view.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        view.attributedText = text()
        view.typingAttributes = attributes(.init())
        return view
    }

    func updateUIView(_ view: UITextView, context: Context) {
        context.coordinator.parent = self
        view.tintColor = UIColor(Color(palette.accentText))
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: UITextView, context: Context) -> CGSize? {
        guard let width = proposal.width, width.isFinite, width > 0 else { return nil }
        return CGSize(width: width, height: max(uiView.sizeThatFits(CGSize(width: width, height: .greatestFiniteMagnitude)).height, 140))
    }

    private func attributes(_ style: RichText.Style) -> [NSAttributedString.Key: Any] {
        let base = UIFont.preferredFont(forTextStyle: .body)
        var traits: UIFontDescriptor.SymbolicTraits = []
        if style.isBold { traits.insert(.traitBold) }
        if style.isItalic { traits.insert(.traitItalic) }
        var all: [NSAttributedString.Key: Any] = [
            .font: UIFont(descriptor: base.fontDescriptor.withSymbolicTraits(traits) ?? base.fontDescriptor, size: base.pointSize), .foregroundColor: UIColor(Color(palette.onSurface)),
        ]
        if style.isUnderlined { all[.underlineStyle] = NSUnderlineStyle.single.rawValue }
        if let link = style.link.flatMap(SiteURL.url) { all[.link] = link }
        return all
    }

    private func text() -> NSAttributedString {
        let result = NSMutableAttributedString(string: "")
        for piece in RichInput.pieces(html) { result.append(NSAttributedString(string: piece.text, attributes: attributes(piece.style))) }
        return result
    }

    final class Coordinator: NSObject, UITextViewDelegate {
        var parent: RichEditor

        init(_ parent: RichEditor) { self.parent = parent }

        func textViewDidChange(_ view: UITextView) {
            var pieces: [RichInput.Piece] = []
            view.attributedText.enumerateAttributes(in: NSRange(location: 0, length: view.attributedText.length)) { attributes, range, _ in
                let traits = (attributes[.font] as? UIFont)?.fontDescriptor.symbolicTraits ?? []
                let link = (attributes[.link] as? URL)?.absoluteString ?? attributes[.link] as? String
                pieces.append(RichInput.Piece(view.attributedText.attributedSubstring(from: range).string, .init(
                    isBold: traits.contains(.traitBold), isItalic: traits.contains(.traitItalic), isUnderlined: (attributes[.underlineStyle] as? Int ?? 0) != 0, link: link
                )))
            }
            parent.html = view.text.isEmpty ? "" : RichInput.html(pieces)
            view.invalidateIntrinsicContentSize()
        }

        // Pasted text brings its own colours, that may not be seen on this background.
        func textView(_ view: UITextView, shouldChangeTextIn range: NSRange, replacementText text: String) -> Bool {
            if text.count > 1 { DispatchQueue.main.async { view.textColor = UIColor(Color(self.parent.palette.onSurface)) } }
            return true
        }
    }
}
