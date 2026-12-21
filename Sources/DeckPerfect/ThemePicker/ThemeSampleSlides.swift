import Foundation

/// The slides of the deck the theme previews show: the user's own, chosen so
/// that a theme is seen on a title, on body text and on rich content.
public enum ThemeSampleSlides {
    /// 0-based indices, ascending, at most three: the first slide; the first
    /// later one with body text; the first later one with code, a formula, a
    /// diagram, a chart, a QR code or an image. A kind the deck lacks is skipped.
    public static func pick(_ deck: SlideDeck) -> [Int] {
        guard !deck.slides.isEmpty else { return [] }
        var picked = [0]
        let later = deck.slides.indices.dropFirst()
        if let text = later.first(where: { hasBody(deck.slides[$0]) }) { picked.append(text) }
        if let rich = later.first(where: { !picked.contains($0) && hasRichContent(deck.slides[$0]) }) {
            picked.append(rich)
        }
        return picked.sorted()
    }

    private static func hasBody(_ slide: Slide) -> Bool {
        slide.foreground.contains {
            switch $0 {
            case .paragraph, .list, .quote, .table: return true
            default: return false
            }
        }
    }

    private static func hasRichContent(_ slide: Slide) -> Bool {
        if !slide.backgroundImages.isEmpty || !slide.splitImages.isEmpty { return true }
        return slide.foreground.contains {
            switch $0 {
            case .code, .math, .mermaid, .plot, .qr, .image: return true
            default: return false
            }
        }
    }
}
