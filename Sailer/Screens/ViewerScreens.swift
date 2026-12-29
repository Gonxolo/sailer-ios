import PDFKit
import QuickLook
import SailerKit
import SwiftUI

/// A photo, a poster or a message's image, full screen: pinch or double tap to zoom.
struct ImageScreen: View {
    let url: String
    let name: String
    let small: String?
    @State private var image: UIImage?
    @State private var hasFailed = false
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            // People's photos are 200x300 at best: across the whole screen they'd be a blur.
            if let image { ZoomView(image: image, maxWidth: small == nil ? .infinity : 280).ignoresSafeArea().accessibilityLabel(name) } else if hasFailed { Text(tr("page_error_network")).foregroundStyle(.white) } else { ProgressView().tint(.white) }
        }
        .overlay(alignment: .top) {
            ViewerBar(name: name, subtitle: "", download: SiteRoutes.isSite(url) ? { app.startDownload(url) } : nil) { dismiss() }
        }
        .task {
            image = await ImageStore.shared.load(url, .whole(1500))
            if image == nil, let small { image = await ImageStore.shared.load(small, .whole(1500)) }
            hasFailed = image == nil
        }
    }
}

private struct ViewerBar: View {
    let name: String
    let subtitle: String
    let download: (() -> Void)?
    let close: () -> Void

    var body: some View {
        HStack(spacing: 4) {
            Button(action: close) { Image(systemName: "xmark").tappable() }.accessibilityLabel(tr("scanner_back"))
            VStack(spacing: 0) {
                Text(name).font(.headline).lineLimit(1).truncationMode(.middle)
                if !subtitle.isEmpty { Text(subtitle).font(.caption).monospacedDigit() }
            }
            .frame(maxWidth: .infinity)
            if let download { Button(action: download) { Image(systemName: "arrow.down.to.line").tappable() }.accessibilityLabel(tr("page_download")) } else { Color.clear.frame(width: 44, height: 44) }
        }
        .foregroundStyle(.white).padding(.horizontal, 8).padding(.vertical, 4).background(.black.opacity(0.6))
    }
}

private struct ZoomView: UIViewRepresentable {
    let image: UIImage
    let maxWidth: CGFloat

    func makeUIView(context: Context) -> Scroll { Scroll(image, maxWidth) }
    func updateUIView(_ view: Scroll, context: Context) {}

    final class Scroll: UIScrollView, UIScrollViewDelegate {
        private let picture: UIImageView
        private let maxWidth: CGFloat
        private var fitted = CGSize.zero

        init(_ image: UIImage, _ maxWidth: CGFloat) {
            picture = UIImageView(image: image)
            self.maxWidth = maxWidth
            super.init(frame: .zero)
            delegate = self
            maximumZoomScale = 8
            showsHorizontalScrollIndicator = false
            showsVerticalScrollIndicator = false
            contentInsetAdjustmentBehavior = .never
            addSubview(picture)
            let double = UITapGestureRecognizer(target: self, action: #selector(tapped))
            double.numberOfTapsRequired = 2
            addGestureRecognizer(double)
        }

        required init?(coder: NSCoder) { nil }

        override func layoutSubviews() {
            super.layoutSubviews()
            if bounds.size != fitted, let size = picture.image?.size, size.width > 0, size.height > 0 {
                fitted = bounds.size
                zoomScale = 1
                let fit = min(bounds.width / size.width, bounds.height / size.height, maxWidth / size.width)
                picture.frame = CGRect(x: 0, y: 0, width: size.width * fit, height: size.height * fit)
                contentSize = picture.frame.size
            }
            // Centered when smaller than the screen.
            picture.center = CGPoint(x: max(contentSize.width, bounds.width) / 2, y: max(contentSize.height, bounds.height) / 2)
        }

        func viewForZooming(in scrollView: UIScrollView) -> UIView? { picture }

        @objc private func tapped(_ tap: UITapGestureRecognizer) {
            if zoomScale > 1.5 { return setZoomScale(1, animated: true) }
            let at = tap.location(in: picture), side = CGSize(width: bounds.width / 3, height: bounds.height / 3)
            zoom(to: CGRect(x: at.x - side.width / 2, y: at.y - side.height / 2, width: side.width, height: side.height), animated: true)
        }
    }
}

/// A PDF of the site, without saving it.
struct PDFScreen: View {
    let url: String
    let name: String
    @State private var document: PDFDocument?
    @State private var failure: String?
    @State private var canRetry = true
    @State private var at = 1
    @Environment(AppModel.self) private var app
    @Environment(\.palette) private var palette
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 0) {
            ViewerBar(name: name, subtitle: document.map { tr("pdf_page", at, $0.pageCount) } ?? "", download: { app.startDownload(url) }) { dismiss() }.background(.black)
            ZStack {
                Color(palette.background).ignoresSafeArea()
                if let document { PDFPages(document: document, at: $at).ignoresSafeArea(edges: .bottom) } else if let failure { FailureView(message: failure, retry: canRetry ? { Task { await load() } } : nil) } else { ProgressView().controlSize(.large) }
            }
        }
        .task { await load() }
    }

    private func load() async {
        failure = nil
        do {
            let file = try await app.client.download(url).file
            defer { try? FileManager.default.removeItem(at: file) }
            // Read whole: the file goes away.
            if let data = try? Data(contentsOf: file), let read = PDFDocument(data: data), !read.isLocked, read.pageCount > 0 { document = read } else { (failure, canRetry) = (tr("pdf_unreadable"), false) }
        } catch { failure = tr(error as? SiteError == .notLoggedIn ? "page_error_session" : "page_error_network") }
    }
}

private struct PDFPages: UIViewRepresentable {
    let document: PDFDocument
    @Binding var at: Int

    func makeCoordinator() -> Coordinator { Coordinator($at) }

    func makeUIView(context: Context) -> PDFView {
        let view = PDFView()
        view.document = document
        view.autoScales = true
        view.backgroundColor = .clear
        NotificationCenter.default.addObserver(context.coordinator, selector: #selector(Coordinator.turned), name: .PDFViewPageChanged, object: view)
        return view
    }

    func updateUIView(_ view: PDFView, context: Context) {}

    @MainActor final class Coordinator: NSObject {
        private let at: Binding<Int>
        init(_ at: Binding<Int>) { self.at = at }

        @objc func turned(_ note: Notification) {
            guard let view = note.object as? PDFView, let page = view.currentPage, let index = view.document?.index(for: page) else { return }
            at.wrappedValue = index + 1
        }
    }
}

/// What was downloaded, with the system's own ways to save it or send it somewhere.
struct FilePreview: UIViewControllerRepresentable {
    let url: URL

    func makeCoordinator() -> Coordinator { Coordinator(url) }

    func makeUIViewController(context: Context) -> UINavigationController {
        let preview = QLPreviewController()
        preview.dataSource = context.coordinator
        return UINavigationController(rootViewController: preview)
    }

    func updateUIViewController(_ controller: UINavigationController, context: Context) {}

    final class Coordinator: NSObject, QLPreviewControllerDataSource {
        private let url: URL
        init(_ url: URL) { self.url = url }
        func numberOfPreviewItems(in controller: QLPreviewController) -> Int { 1 }
        func previewController(_ controller: QLPreviewController, previewItemAt index: Int) -> QLPreviewItem { url as NSURL }
    }
}
