import SailerKit
import UIKit
import UniformTypeIdentifiers

/// The share sheet's "Abrir en Sailer": hands the link over to the app and goes
/// away. It only has something to say when it can't.
final class OpenViewController: UIViewController {
    private let message = UILabel()
    private let copyButton = UIButton(configuration: .borderedProminent())
    private var stack: UIStackView?
    private var link: String?
    private var hasStarted = false

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground
        message.numberOfLines = 0
        message.textAlignment = .center
        message.font = .preferredFont(forTextStyle: .body)
        message.adjustsFontForContentSizeCategory = true
        copyButton.setTitle(text("open_copy"), for: .normal)
        copyButton.addAction(UIAction { [weak self] _ in
            UIPasteboard.general.string = self?.link
            self?.finish()
        }, for: .touchUpInside)
        let close = UIButton(configuration: .plain())
        close.setTitle(text("open_close"), for: .normal)
        close.addAction(UIAction { [weak self] _ in self?.finish() }, for: .touchUpInside)

        let stack = UIStackView(arrangedSubviews: [message, copyButton, close])
        stack.axis = .vertical
        stack.spacing = 16
        stack.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.centerYAnchor.constraint(equalTo: view.safeAreaLayoutGuide.centerYAnchor),
            stack.leadingAnchor.constraint(equalTo: view.layoutMarginsGuide.leadingAnchor, constant: 16),
            stack.trailingAnchor.constraint(equalTo: view.layoutMarginsGuide.trailingAnchor, constant: -16),
        ])
        stack.isHidden = true
        self.stack = stack
    }

    // Not before: the way to the app goes through what this is shown in.
    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        if hasStarted { return }
        hasStarted = true
        Task {
            guard let shared = await sharedLink(), let link = SiteRoutes.fromOutside(shared) else { return say("open_not_site") }
            self.link = link
            if await openApp(link) { finish() } else { say("open_failed") }
        }
    }

    private func sharedLink() async -> String? {
        let items = extensionContext?.inputItems.compactMap { $0 as? NSExtensionItem } ?? []
        for provider in items.flatMap({ $0.attachments ?? [] }) where provider.hasItemConformingToTypeIdentifier(UTType.url.identifier) {
            let url: URL? = await withCheckedContinuation { done in
                _ = provider.loadObject(ofClass: URL.self) { url, _ in done.resume(returning: url) }
            }
            if let url, !url.isFileURL { return url.absoluteString }
        }
        return nil
    }

    private func openApp(_ link: String) async -> Bool {
        guard let scheme = Bundle.main.object(forInfoDictionaryKey: "SailerScheme") as? String,
              let url = SiteRoutes.handover(link, scheme: scheme) else { return false }
        var responder: UIResponder? = self
        while let current = responder {
            if let application = current as? UIApplication {
                return await withCheckedContinuation { done in
                    application.open(url, options: [:]) { done.resume(returning: $0) }
                }
            }
            responder = current.next
        }
        return false
    }

    private func say(_ key: String) {
        message.text = text(key)
        copyButton.isHidden = link == nil
        stack?.isHidden = false
        UIAccessibility.post(notification: .screenChanged, argument: message)
    }

    private func text(_ key: String) -> String { Bundle.main.localizedString(forKey: key, value: nil, table: nil) }
    private func finish() { extensionContext?.completeRequest(returningItems: nil) }
}
