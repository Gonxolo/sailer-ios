import MessageUI
import SailerKit
import SwiftUI

/// "Reportar un problema", for the menus of the screens.
struct ReportButton: View {
    var page: @MainActor () async -> (url: String?, html: String?) = { (nil, nil) }
    @Environment(AppModel.self) private var app

    var body: some View {
        Button { app.startReport(page) } label: { Label(tr("report_title"), systemImage: "ladybug") }
    }
}

/// Reviews a report and leaves it written in a mail, for the user to send.
struct ReportView: View {
    let report: BugReport
    @State private var comment = ""
    @State private var withPage = true
    @State private var withScreen = true
    @State private var mail: Mail?
    @Environment(\.palette) private var palette
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField(tr("report_comment"), text: $comment, axis: .vertical).lineLimit(4...10)
                } header: { Text(tr(report.crash == nil ? "report_intro" : "crash_intro")).textCase(nil) }
                    .listRowBackground(Color(palette.surface))
                Section {
                    if report.html != nil { Toggle(tr("report_page"), isOn: $withPage) }
                    if let image = report.screen.flatMap(UIImage.init) {
                        Toggle(tr("report_screen"), isOn: $withScreen)
                        Image(uiImage: image).resizable().scaledToFit().frame(maxHeight: 280).opacity(withScreen ? 1 : 0.3).accessibilityLabel(tr("report_screen"))
                    }
                } footer: { Text(tr("report_notice", BugReport.address)) }
                    .listRowBackground(Color(palette.surface))
                Button(tr("report_send")) { mail = Mail(report, comment: comment, withPage: withPage, withScreen: withScreen) }
                    .buttonStyle(FilledButton()).listRowBackground(Color.clear).listRowInsets(EdgeInsets())
            }
            .scrollContentBackground(.hidden)
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle(tr("report_title"))
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button(tr("cancel")) { dismiss() } } }
            .sailerBar(palette)
        }
        .interactiveDismissDisabled(!comment.isEmpty)
        .sheet(item: $mail) { mail in
            // Without an account in Mail, another app can take it.
            Group { if MFMailComposeViewController.canSendMail() { MailComposer(mail: mail) { done() } } else { MailSharer(mail: mail) { done() } } }.ignoresSafeArea()
        }
    }

    private func done() {
        mail = nil
        dismiss()
    }
}

private struct Mail: Identifiable {
    let id = UUID()
    let subject: String
    let body: String
    let attachments: [BugReport.Attachment]

    @MainActor init(_ report: BugReport, comment: String, withPage: Bool, withScreen: Bool) {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? ""
        let device = UIDevice.current
        subject = report.subject(version)
        body = report.body(comment, device: "Sailer iOS \(version) (\(build))\n\(device.systemName) \(device.systemVersion)\n\(device.model)")
        attachments = report.attachments(page: withPage, screen: withScreen)
    }
}

private struct MailComposer: UIViewControllerRepresentable {
    let mail: Mail
    let done: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator(done) }

    func makeUIViewController(context: Context) -> MFMailComposeViewController {
        let composer = MFMailComposeViewController()
        composer.mailComposeDelegate = context.coordinator
        composer.setToRecipients([BugReport.address])
        composer.setSubject(mail.subject)
        composer.setMessageBody(mail.body, isHTML: false)
        for it in mail.attachments { composer.addAttachmentData(it.data, mimeType: it.type, fileName: it.name) }
        return composer
    }

    func updateUIViewController(_ controller: MFMailComposeViewController, context: Context) {}

    final class Coordinator: NSObject, MFMailComposeViewControllerDelegate {
        private let done: () -> Void
        init(_ done: @escaping () -> Void) { self.done = done }
        func mailComposeController(_ controller: MFMailComposeViewController, didFinishWith result: MFMailComposeResult, error: Error?) { done() }
    }
}

private struct MailSharer: UIViewControllerRepresentable {
    let mail: Mail
    let done: () -> Void

    func makeUIViewController(context: Context) -> UIActivityViewController {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("report-" + mail.id.uuidString)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let files = mail.attachments.compactMap { it -> URL? in
            let file = folder.appendingPathComponent(it.name)
            return (try? it.data.write(to: file)) == nil ? nil : file
        }
        // The other apps aren't told whom it's for.
        let sharer = UIActivityViewController(activityItems: ["\(BugReport.address)\n\n\(mail.body)"] + files, applicationActivities: nil)
        sharer.setValue(mail.subject, forKey: "subject")
        sharer.completionWithItemsHandler = { _, isDone, _, _ in
            try? FileManager.default.removeItem(at: folder)
            if isDone { done() }
        }
        return sharer
    }

    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}
