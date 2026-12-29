import CryptoKit
import ImageIO
import SailerKit
import SwiftDraw
import SwiftUI

/// The site's pictures. Their addresses have their version, so each is asked for
/// once and kept on disk.
@MainActor
final class ImageStore {
    static let shared = ImageStore()

    enum Shape: Hashable {
        /// Cropped to a square of so many points.
        case square(CGFloat)
        /// Whole, at most so many points a side.
        case whole(CGFloat)
        /// A formula in a text of `size` points, in `color`, no wider than `width`.
        case formula(size: CGFloat, color: String, width: CGFloat)
    }

    private let memory = NSCache<NSString, UIImage>()
    private let folder = AppModel.caches.appendingPathComponent("site_icons")
    weak var session: SiteWeb?
    private let connection: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.httpShouldSetCookies = false
        configuration.httpCookieAcceptPolicy = .never
        configuration.timeoutIntervalForRequest = 10
        return URLSession(configuration: configuration, delegate: StayingPut(), delegateQueue: nil)
    }()

    private init() { memory.totalCostLimit = 64 << 20 }

    func kept(_ url: String, _ shape: Shape) -> UIImage? { memory.object(forKey: key(url, shape)) }

    private func key(_ url: String, _ shape: Shape) -> NSString { "\(shape) \(url)" as NSString }

    func load(_ url: String, _ shape: Shape) async -> UIImage? {
        if let kept = kept(url, shape) { return kept }
        guard let data = await data(url) else { return nil }
        let scale = UIScreen.main.scale
        guard let image = await Task.detached(priority: .userInitiated, operation: { Self.draw(data, shape, scale) }).value else { return nil }
        memory.setObject(image, forKey: key(url, shape), cost: Int(image.size.width * image.size.height * scale * scale * 4))
        return image
    }

    /// The picture as the site has it.
    func data(_ url: String) async -> Data? {
        if url.hasPrefix("data:") { return url.firstIndex(of: ",").flatMap { Data(base64Encoded: String(url[url.index(after: $0)...]), options: .ignoreUnknownCharacters) } }
        guard let address = SiteURL.url(url), address.scheme == "https" else { return nil }
        let name = SHA256.hash(data: Data(url.utf8)).map { String(format: "%02x", $0) }.joined()
        let file = folder.appendingPathComponent(name)
        if let kept = try? Data(contentsOf: file) { return kept }
        var request = URLRequest(url: address)
        // The session goes to nobody else.
        if address.host == "www.u-cursos.cl" { request.setValue(await session?.cookies(for: address), forHTTPHeaderField: "Cookie") }
        guard let (data, response) = try? await connection.data(for: request), (response as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try? data.write(to: file, options: [.atomic, .completeFileProtection])
        return data
    }

    func clear() {
        memory.removeAllObjects()
        try? FileManager.default.removeItem(at: folder)
    }

    // --- Drawing ---

    private nonisolated static func draw(_ data: Data, _ shape: Shape, _ scale: CGFloat) -> UIImage? {
        if data.prefix(1024).range(of: Data("<svg".utf8)) != nil { return String(data: data, encoding: .utf8).flatMap { drawing($0, shape, scale) } }
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        // Only as large as it's going to be shown: a phone's photos take 50 MB each.
        let side: CGFloat = switch shape {
        case .square(let side): side * 2
        case .whole(let side): side
        case .formula: 400
        }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceThumbnailMaxPixelSize: side * scale,
        ]
        guard let picture = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
        let image = UIImage(cgImage: picture, scale: scale, orientation: .up)
        guard case .square(let side) = shape else { return image }
        let size = CGSize(width: side, height: side)
        return renderer(size, scale).image { _ in
            let fill = max(side / image.size.width, side / image.size.height)
            let drawn = CGSize(width: image.size.width * fill, height: image.size.height * fill)
            image.draw(in: CGRect(x: (side - drawn.width) / 2, y: (side - drawn.height) / 2, width: drawn.width, height: drawn.height))
        }
    }

    private nonisolated static func drawing(_ text: String, _ shape: Shape, _ scale: CGFloat) -> UIImage? {
        if case .formula(let size, let color, let width) = shape {
            guard let svg = SVG(xml: Formula.recolor(text, color)), svg.size.width > 0 else { return nil }
            let fit = min(size / Formula.textSize, width / svg.size.width)
            return svg.rasterize(size: CGSize(width: svg.size.width * fit, height: svg.size.height * fit), scale: scale)
        }
        guard let svg = SVG(xml: SvgText.spellOut(text)), svg.size.width > 0, svg.size.height > 0 else { return nil }
        let side: CGFloat = switch shape {
        case .square(let side), .whole(let side): side
        case .formula: 0
        }
        let fit = min(side / svg.size.width, side / svg.size.height)
        let picture = svg.rasterize(size: CGSize(width: svg.size.width * fit, height: svg.size.height * fit), scale: scale)
        guard case .square = shape, picture.size.width != picture.size.height else { return picture }
        return renderer(CGSize(width: side, height: side), scale).image { _ in
            picture.draw(at: CGPoint(x: (side - picture.size.width) / 2, y: (side - picture.size.height) / 2))
        }
    }

    private nonisolated static func renderer(_ size: CGSize, _ scale: CGFloat) -> UIGraphicsImageRenderer {
        let format = UIGraphicsImageRendererFormat()
        format.scale = scale
        return UIGraphicsImageRenderer(size: size, format: format)
    }

    private final class StayingPut: NSObject, URLSessionTaskDelegate {
        // A session's cookie must not follow a redirect to another site.
        func urlSession(
            _ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
            completionHandler: @escaping (URLRequest?) -> Void
        ) { completionHandler(nil) }
    }
}

/// One of the site's pictures. Takes its room before it comes, so that nothing moves.
struct SiteImage: View {
    let url: String?
    let shape: ImageStore.Shape
    /// A white glyph, to be drawn in this colour.
    var tint: Color?
    @State private var image: UIImage?

    var body: some View {
        ZStack {
            if let image = image ?? url.flatMap({ ImageStore.shared.kept($0, shape) }) {
                if let tint { Image(uiImage: image).renderingMode(.template).foregroundStyle(tint) } else { Image(uiImage: image) }
            } else { Color.clear }
        }
        .frame(width: side, height: side)
        .task(id: url) {
            image = nil
            guard let url else { return }
            image = await ImageStore.shared.load(url, shape)
        }
    }

    private var side: CGFloat? { if case .square(let side) = shape { side } else { nil } }
}
