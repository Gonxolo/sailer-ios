/// The initials of people without a photo are an SVG of 6x6 with text in
/// `font:3px sans-serif`, a shorthand that SVG libraries don't read: they'd fall
/// back to a size far larger than the image. The size and family are spelled out
/// here, written at a normal size and scaled down in place.
public enum SvgText {
    private static let size = 100.0
    private static let shorthand = Pattern("<text x=\"([\\d.]+)\" y=\"([\\d.]+)\" style=\"([^\"]*?)font:([\\d.]+)px [^\";]+")

    public static func spellOut(_ svg: String) -> String {
        shorthand.replace(svg) { found in
            guard let scale = Double(found[4]).map({ $0 / size }) else { return found[0] }
            return "<text transform=\"translate(\(found[1]) \(found[2])) scale(\(scale))\" style=\"\(found[3])font-size:100px;font-family:sans-serif"
        }
    }
}
