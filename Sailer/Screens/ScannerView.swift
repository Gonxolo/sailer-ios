@preconcurrency import AVFoundation
import SailerKit
import SwiftUI
import WebKit

/// Takes attendance by scanning the students' codes, in place of the site's own
/// page for it. That page is still there, unseen, and does all the talking to the
/// server.
struct ScannerView: View {
    let url: String
    @State private var scanner = ScannerModel()
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var phase

    private static let ok = Color(Tint(0x2BB673)), wrong = Color(Tint(0xE5484D)), pending = Color(Tint(0xF2A63A))

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            HiddenWebView(webView: scanner.webView).frame(width: 390, height: 700).opacity(0.01).allowsHitTesting(false).accessibilityHidden(true)
            if scanner.camera == .running { CameraPreview(session: scanner.eye.session).ignoresSafeArea() }
            tint(scanner.result?.result).opacity(scanner.isFlashing ? 0.35 : 0).ignoresSafeArea().allowsHitTesting(false)
            if let problem { permission(problem) }
            VStack(spacing: 16) {
                HStack {
                    round("xmark", "scanner_back") { leave() }
                    Spacer()
                    if scanner.camera == .running && scanner.eye.canSwitch { round("arrow.triangle.2.circlepath.camera", "scanner_switch_camera") { scanner.eye.turn() } }
                }
                .padding(16)
                Spacer()
                if let shown = scanner.result {
                    Label { Text(text(shown.result)) } icon: { Image(systemName: shown.result == .unknown ? "exclamationmark.circle.fill" : "checkmark.circle.fill").foregroundStyle(tint(shown.result)) }
                        .font(.headline).padding(.horizontal, 20).padding(.vertical, 12).background(.black.opacity(0.8), in: Capsule()).padding(.horizontal, 16).transition(.opacity.combined(with: .offset(y: 8))).id(shown.id)
                }
                sheet
            }
        }
        .foregroundStyle(.white).environment(\.colorScheme, .dark)
        .animation(.easeOut(duration: 0.2), value: scanner.result?.id)
        .task { await scanner.run(url) }
        .onChange(of: phase) { _, now in if now == .active { Task { await scanner.look() } } else { scanner.eye.stop() } }
        .onAppear { UIApplication.shared.isIdleTimerDisabled = true }
        .onDisappear {
            UIApplication.shared.isIdleTimerDisabled = false
            scanner.eye.stop()
        }
    }

    private func leave() {
        Task {
            await scanner.finish()
            dismiss()
        }
    }

    private var problem: String? {
        switch scanner.camera {
        case .denied: "scanner_no_permission"
        case .missing: "scanner_no_camera"
        case .waiting, .running: nil
        }
    }

    private func permission(_ key: String) -> some View {
        VStack(spacing: 16) {
            Text(tr(key)).multilineTextAlignment(.center)
            // Asked once by the system; after that, only its settings can allow it.
            if key == "scanner_no_permission" { Button(tr("scanner_grant")) { if let settings = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(settings) } }.buttonStyle(FilledButton()) }
        }
        .padding(32).frame(maxWidth: 420)
    }

    private func round(_ icon: String, _ key: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: icon).font(.title3).frame(width: 48, height: 48).background(.black.opacity(0.5), in: Circle()) }.accessibilityLabel(tr(key))
    }

    private func tint(_ result: Attendance.Result?) -> Color {
        switch result {
        case .new: Self.ok
        case .again: Self.pending
        case .unknown: Self.wrong
        case nil: .clear
        }
    }

    private func text(_ result: Attendance.Result) -> String {
        switch result {
        case .new(let name): name.isEmpty ? tr("scanner_saved") : name
        case .again(let name): tr("scanner_again", name)
        case .unknown: tr("scanner_unknown")
        }
    }

    private var sheet: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(tr("scanner_present")).font(.headline)
                Spacer()
                Text("\(scanner.students.count)").font(.headline).monospacedDigit().padding(.horizontal, 12).padding(.vertical, 4).background(.white.opacity(0.15), in: Capsule())
            }
            if scanner.students.isEmpty {
                Text(tr(scanner.page == .failed ? "scanner_load_failed" : scanner.page == .loading ? "scanner_loading" : "scanner_hint")).font(.subheadline).opacity(0.7).padding(.vertical, 12)
            } else {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(scanner.students) { student in
                            HStack(spacing: 12) {
                                SiteImage(url: student.photo, shape: .square(44)).background(.white.opacity(0.15)).clipShape(Circle())
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(student.name).lineLimit(1)
                                    Text(tr(student.isSent ? "scanner_saved" : "scanner_sending")).font(.footnote).opacity(0.7)
                                }
                                Spacer()
                                Image(systemName: student.isSent ? "checkmark.circle.fill" : "clock").foregroundStyle(student.isSent ? Self.ok : Self.pending).accessibilityHidden(true)
                            }
                            .frame(height: 64).accessibilityElement(children: .combine)
                        }
                    }
                }
                // The camera needs the rest.
                .frame(height: min(CGFloat(scanner.students.count) * 64, UIScreen.main.bounds.height * 0.34))
            }
        }
        .padding(16).frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(Tint(0x101416, alpha: 0.9)), in: UnevenRoundedRectangle(topLeadingRadius: 28, topTrailingRadius: 28)).background(alignment: .bottom) { Color(Tint(0x101416)).frame(height: 60).offset(y: 60) }
    }
}

@MainActor @Observable
final class ScannerModel: NSObject {
    enum Page { case loading, ready, failed }
    enum CameraState { case waiting, running, denied, missing }
    struct Shown {
        let id = UUID()
        let result: Attendance.Result
    }

    // The site counts who's online there: nobody could check whether taking attendance needs it.
    let webView = WKWebView(frame: CGRect(x: 0, y: 0, width: 390, height: 700), configuration: SiteWeb.configuration(allowsPresence: true))
    let eye = CodeCamera()
    private(set) var students: [Attendance.Student] = []
    private(set) var page = Page.loading
    private(set) var camera = CameraState.waiting
    private(set) var result: Shown?
    private(set) var isFlashing = false
    @ObservationIgnored private var reader = Attendance.Reader()
    @ObservationIgnored private var isChecking = false
    @ObservationIgnored private var isLeaving = false

    /// Goes on for as long as the screen is there.
    func run(_ url: String) async {
        eye.onCode = { [weak self] code in self?.read(code) }
        webView.navigationDelegate = self
        await SiteWeb.keepTrackersOut(of: webView, allowsPresence: true)
        guard let address = SiteURL.url(url) else { return page = .failed }
        webView.load(URLRequest(url: address, timeoutInterval: 20))
        await look()
        while !Task.isCancelled && page != .failed {
            await refresh()
            try? await Task.sleep(for: .seconds(1))
        }
    }

    /// Reads the page's list; false while it isn't usable yet.
    @discardableResult
    private func refresh() async -> Bool {
        guard let json = await SiteWeb.evaluate(SiteScripts.scannedStudents, in: webView), let found = Attendance.students(json) else { return false }
        page = .ready
        if found != students { withAnimation(.snappy) { students = found } }
        return true
    }

    func look() async {
        guard !isLeaving else { return }
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized: break
        case .notDetermined: guard await AVCaptureDevice.requestAccess(for: .video) else { return camera = .denied }
        default: return camera = .denied
        }
        camera = eye.start() ? .running : .missing
    }

    private func read(_ raw: String) {
        guard let reading = reader.read(raw, now: ProcessInfo.processInfo.systemUptime, isBusy: isChecking || page != .ready || isLeaving) else { return }
        guard case .code(let code) = reading else { return show(.unknown) }
        isChecking = true
        Task {
            let answer = await SiteWeb.evaluate(SiteScripts.check(code), in: webView)
            isChecking = false
            guard let result = answer.flatMap(Attendance.Result.init) else { return }
            show(result)
            await refresh()
        }
    }

    private func show(_ result: Attendance.Result) {
        let shown = Shown(result: result)
        self.result = shown
        isFlashing = true
        withAnimation(.easeOut(duration: 0.45)) { isFlashing = false }
        let feedback: (UINotificationFeedbackGenerator.FeedbackType, SystemSoundID) = switch result {
        case .new: (.success, 1057)
        case .again: (.warning, 1057)
        case .unknown: (.error, 1053)
        }
        UINotificationFeedbackGenerator().notificationOccurred(feedback.0)
        AudioServicesPlaySystemSound(feedback.1)
        Task {
            try? await Task.sleep(for: .seconds(1.8))
            if self.result?.id == shown.id { self.result = nil }
        }
    }

    /// Waits a little for what was scanned to reach the server. The rest stays in the
    /// page's own storage, and is sent the next time the scanner is opened.
    func finish() async {
        if isLeaving { return }
        isLeaving = true
        eye.stop()
        if page != .ready { return }
        _ = await SiteWeb.evaluate("attendance.send();", in: webView)
        for _ in 0..<10 {
            if (await SiteWeb.evaluate(SiteScripts.pendingScans, in: webView)).flatMap(Int.init) ?? 0 == 0 { return }
            try? await Task.sleep(for: .milliseconds(400))
        }
    }
}

extension ScannerModel: WKNavigationDelegate {
    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        Task {
            // The page gets ready on its own time.
            for _ in 0..<10 {
                if await refresh() { return }
                try? await Task.sleep(for: .milliseconds(500))
            }
            if page == .loading { page = .failed }
        }
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) { if page == .loading { page = .failed } }
    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) { if page == .loading { page = .failed } }
}

/// The phone's camera, looking for QR codes.
final class CodeCamera: NSObject, AVCaptureMetadataOutputObjectsDelegate, @unchecked Sendable {
    let session = AVCaptureSession()
    var onCode: (@MainActor (String) -> Void)?
    private let output = AVCaptureMetadataOutput()
    // Starting it takes a while, and must not stop the screen.
    private let queue = DispatchQueue(label: "cl.erz.sailer.camera")
    private static let key = "camera_is_front"

    private func device(isFront: Bool) -> AVCaptureDevice? { AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: isFront ? .front : .back) }
    var canSwitch: Bool { device(isFront: true) != nil && device(isFront: false) != nil }

    /// False if there's no camera.
    func start() -> Bool {
        let isFront = UserDefaults.standard.bool(forKey: Self.key)
        guard let camera = device(isFront: isFront) ?? device(isFront: !isFront) else { return false }
        queue.async { [self] in
            use(camera)
            if !session.isRunning { session.startRunning() }
        }
        return true
    }

    func stop() { queue.async { [self] in if session.isRunning { session.stopRunning() } } }

    func turn() {
        let isFront = !UserDefaults.standard.bool(forKey: Self.key)
        UserDefaults.standard.set(isFront, forKey: Self.key)
        guard let camera = device(isFront: isFront) else { return }
        queue.async { [self] in use(camera) }
    }

    private func use(_ camera: AVCaptureDevice) {
        guard let input = try? AVCaptureDeviceInput(device: camera) else { return }
        session.beginConfiguration()
        defer { session.commitConfiguration() }
        session.inputs.forEach(session.removeInput)
        if session.canAddInput(input) { session.addInput(input) }
        if session.outputs.isEmpty, session.canAddOutput(output) {
            session.addOutput(output)
            output.setMetadataObjectsDelegate(self, queue: .main)
        }
        if output.availableMetadataObjectTypes.contains(.qr) { output.metadataObjectTypes = [.qr] }
    }

    func metadataOutput(_ output: AVCaptureMetadataOutput, didOutput objects: [AVMetadataObject], from connection: AVCaptureConnection) {
        guard let code = objects.lazy.compactMap({ ($0 as? AVMetadataMachineReadableCodeObject)?.stringValue }).first else { return }
        MainActor.assumeIsolated { onCode?(code) }
    }
}

private struct CameraPreview: UIViewRepresentable {
    let session: AVCaptureSession

    func makeUIView(context: Context) -> Preview {
        let view = Preview()
        view.preview.session = session
        view.preview.videoGravity = .resizeAspectFill
        return view
    }

    func updateUIView(_ view: Preview, context: Context) {}

    final class Preview: UIView {
        override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
        var preview: AVCaptureVideoPreviewLayer { layer as! AVCaptureVideoPreviewLayer }
    }
}
