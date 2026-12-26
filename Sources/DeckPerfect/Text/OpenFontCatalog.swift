import Foundation

/// Where the free font that stands in for a proprietary theme font comes from.
public enum FontOrigin: String {
    /// The very same font, published on `github.com/google/fonts`.
    case googleFonts
    /// The very same font, published by the foundry in its own repository.
    case upstream
    /// No free equivalent: a stand-in picked for its likeness.
    case lookalike
    /// The free substitute is not installed: a family that ships with macOS is used.
    case systemFallback

    public var label: String {
        switch self {
        case .googleFonts: return "Google Fonts"
        case .upstream: return "foundry"
        case .lookalike: return "look-alike"
        case .systemFallback: return "system fallback"
        }
    }
}

/// One row of the catalogue: theme family → free family → system fallbacks.
public struct OpenFontEntry {
    /// The canonical name of the family, as the themes call it.
    public var family: String
    /// The PostScript name prefixes that fall under this row (e.g. `AnybodyUltraCondensed`).
    public var prefixes: [String]
    /// The free family to install.
    public var openFamily: String
    public var origin: FontOrigin
    /// The licence identifier of the free family.
    public var license: String
    /// The URL it can be downloaded from.
    public var source: String
    /// Families that ship with macOS, tried in order when the free one is missing.
    public var systemFallbacks: [String]
    public var note: String?

    public init(_ family: String, prefixes: [String] = [], open: String,
                origin: FontOrigin, license: String, source: String,
                fallbacks: [String], note: String? = nil) {
        self.family = family
        self.prefixes = prefixes.isEmpty ? [family] : prefixes
        self.openFamily = open
        self.origin = origin
        self.license = license
        self.source = source
        self.systemFallbacks = fallbacks
        self.note = note
    }
}

/// The catalogue of free substitutes for the 45 proprietary families the
/// commercial themes ask for, plus the free families the bundled signature
/// themes use (Barlow, IBM Plex Sans, Space Grotesk; see `BuiltInThemes`).
///
/// The licences and the sources are not guesswork: they come from the font
/// manifest published with those themes, which states which families may be
/// embedded and which may not. Of all the families, only **Trim Mono** and
/// **Trim Poster** are marked as blocked (a commercial licence): for those two,
/// and only those two, the catalogue proposes a look-alike.
public enum OpenFontCatalog {

    private static let gf = "https://github.com/google/fonts/tree/main/ofl/"

    public static let entries: [OpenFontEntry] = [
        // — Sans —
        .init("Alegreya Sans", prefixes: ["AlegreyaSans"], open: "Alegreya Sans",
              origin: .googleFonts, license: "OFL-1.1", source: gf + "alegreyasans",
              fallbacks: ["Optima", "Avenir Next", "Helvetica Neue"]),
        .init("Anybody", prefixes: ["AnybodyUltraCondensed"], open: "Anybody UltraCondensed",
              origin: .upstream, license: "OFL-1.1",
              source: "https://github.com/Etcetera-Type-Co/Anybody",
              fallbacks: ["DIN Condensed", "Impact", "Arial Narrow"],
              note: "A variable-width grotesque: the condensed variant is an axis of its own."),
        .init("Anybody", prefixes: ["AnybodyExtraExpanded"], open: "Anybody ExtraExpanded",
              origin: .upstream, license: "OFL-1.1",
              source: "https://github.com/Etcetera-Type-Co/Anybody",
              fallbacks: ["DIN Alternate", "Helvetica Neue", "Arial"]),
        .init("Anybody", open: "Anybody",
              origin: .upstream, license: "OFL-1.1",
              source: "https://github.com/Etcetera-Type-Co/Anybody",
              fallbacks: ["Helvetica Neue", "Arial"]),
        .init("Barlow", open: "Barlow",
              origin: .googleFonts, license: "OFL-1.1", source: gf + "barlow",
              fallbacks: ["Avenir Next Condensed", "Avenir Next", "Helvetica Neue"],
              note: "Used by the bundled Rally theme."),
        .init("DM Sans", prefixes: ["DMSans"], open: "DM Sans",
              origin: .googleFonts, license: "OFL-1.1", source: gf + "dmsans",
              fallbacks: ["Helvetica Neue", "Arial"],
              note: "The themes use the 40pt optical instance."),
        .init("Fira Sans", prefixes: ["FiraSans"], open: "Fira Sans",
              origin: .googleFonts, license: "OFL-1.1", source: gf + "firasans",
              fallbacks: ["Helvetica Neue", "Arial"]),
        .init("IBM Plex Sans", prefixes: ["IBMPlexSans"], open: "IBM Plex Sans",
              origin: .googleFonts, license: "OFL-1.1", source: gf + "ibmplexsans",
              fallbacks: ["Helvetica Neue", "Arial"],
              note: "Used by the bundled Signal theme."),
        .init("Inter", open: "Inter",
              origin: .googleFonts, license: "OFL-1.1", source: gf + "inter",
              fallbacks: ["Helvetica Neue", "Arial"]),
        .init("Lato", open: "Lato",
              origin: .googleFonts, license: "OFL-1.1", source: gf + "lato",
              fallbacks: ["Helvetica Neue", "Arial"]),
        .init("League Gothic", prefixes: ["LeagueGothic"], open: "League Gothic",
              origin: .googleFonts, license: "OFL-1.1", source: gf + "leaguegothic",
              fallbacks: ["DIN Condensed", "Impact", "Arial Narrow"]),
        .init("Libre Franklin", prefixes: ["LibreFranklin"], open: "Libre Franklin",
              origin: .googleFonts, license: "OFL-1.1", source: gf + "librefranklin",
              fallbacks: ["Helvetica Neue", "Arial"]),
        .init("Ostrich Sans Inline", prefixes: ["OstrichSansInline"], open: "Ostrich Sans Inline",
              origin: .upstream, license: "OFL-1.1",
              source: "https://github.com/theleagueof/ostrich-sans",
              fallbacks: ["Phosphate", "Impact"]),
        .init("Ostrich Sans", prefixes: ["OstrichSans"], open: "Ostrich Sans",
              origin: .upstream, license: "OFL-1.1",
              source: "https://github.com/theleagueof/ostrich-sans",
              fallbacks: ["DIN Condensed", "Impact", "Arial Narrow"]),
        .init("Plus Jakarta Sans", prefixes: ["PlusJakartaSans"], open: "Plus Jakarta Sans",
              origin: .googleFonts, license: "OFL-1.1", source: gf + "plusjakartasans",
              fallbacks: ["Avenir Next", "Helvetica Neue"]),
        .init("PT Sans", prefixes: ["PTSans"], open: "PT Sans",
              origin: .googleFonts, license: "OFL-1.1", source: gf + "ptsans",
              fallbacks: ["Helvetica Neue", "Arial"]),
        .init("Roboto", open: "Roboto",
              origin: .googleFonts, license: "Apache-2.0",
              source: "https://github.com/google/fonts/tree/main/apache/roboto",
              fallbacks: ["Helvetica Neue", "Arial"]),
        .init("Source Sans 3", prefixes: ["SourceSans3"], open: "Source Sans 3",
              origin: .upstream, license: "OFL-1.1",
              source: "https://github.com/adobe-fonts/source-sans/tree/release/TTF",
              fallbacks: ["Helvetica Neue", "Arial"]),
        .init("Source Sans Pro", prefixes: ["SourceSansPro"], open: "Source Sans Pro",
              origin: .upstream, license: "OFL-1.1",
              source: "https://github.com/adobe-fonts/source-sans",
              fallbacks: ["Helvetica Neue", "Arial"],
              note: "Do not alias to Source Sans 3: the metrics change."),
        .init("Space Grotesk", prefixes: ["SpaceGrotesk"], open: "Space Grotesk",
              origin: .googleFonts, license: "OFL-1.1", source: gf + "spacegrotesk",
              fallbacks: ["Avenir Next", "Helvetica Neue"],
              note: "Used by the bundled Signal theme."),
        .init("Syncopate", open: "Syncopate",
              origin: .googleFonts, license: "OFL-1.1", source: gf + "syncopate",
              fallbacks: ["Copperplate", "Futura", "Helvetica Neue"]),
        .init("Titillium", open: "Titillium Web",
              origin: .googleFonts, license: "OFL-1.1", source: gf + "titilliumweb",
              fallbacks: ["Helvetica Neue", "Arial"],
              note: "Titillium Web is the Google release of the original Titillium."),
        .init("Work Sans", prefixes: ["WorkSans"], open: "Work Sans",
              origin: .googleFonts, license: "OFL-1.1", source: gf + "worksans",
              fallbacks: ["Helvetica Neue", "Arial"]),

        // — Serif —
        .init("Alegreya", open: "Alegreya",
              origin: .googleFonts, license: "OFL-1.1", source: gf + "alegreya",
              fallbacks: ["Palatino", "Georgia"]),
        .init("Cyrulik", open: "Cyrulik",
              origin: .upstream, license: "OFL-1.1",
              source: "https://github.com/warszawskie-kroje/cyrulik",
              fallbacks: ["Didot", "Bodoni 72", "Georgia"]),
        .init("Fraunces", prefixes: ["Fraunces144pt", "Fraunces72ptSuperSoft", "Fraunces"],
              open: "Fraunces",
              origin: .googleFonts, license: "OFL-1.1", source: gf + "fraunces",
              fallbacks: ["Hoefler Text", "Georgia"],
              note: "The themes use the 144pt and 72pt SuperSoft optical instances."),
        .init("IBM Plex Serif", prefixes: ["IBMPlexSerif"], open: "IBM Plex Serif",
              origin: .googleFonts, license: "OFL-1.1", source: gf + "ibmplexserif",
              fallbacks: ["Charter", "Georgia"]),
        .init("Libre Baskerville", prefixes: ["LibreBaskerville"], open: "Libre Baskerville",
              origin: .googleFonts, license: "OFL-1.1", source: gf + "librebaskerville",
              fallbacks: ["Baskerville", "Georgia"]),
        .init("Merriweather", open: "Merriweather",
              origin: .googleFonts, license: "OFL-1.1", source: gf + "merriweather",
              fallbacks: ["Charter", "Georgia"]),
        .init("Newsreader", open: "Newsreader",
              origin: .googleFonts, license: "OFL-1.1", source: gf + "newsreader",
              fallbacks: ["Charter", "Hoefler Text", "Georgia"],
              note: "The themes use the 72pt optical instance."),
        .init("Nocturne Serif", prefixes: ["NocturneSerif"], open: "Nocturne Serif",
              origin: .upstream, license: "OFL-1.1",
              source: "https://github.com/warszawskie-kroje/nocturne",
              fallbacks: ["Hoefler Text", "Palatino", "Georgia"]),
        .init("PT Serif", prefixes: ["PTSerif"], open: "PT Serif",
              origin: .googleFonts, license: "OFL-1.1", source: gf + "ptserif",
              fallbacks: ["Charter", "Georgia"]),
        .init("Rakkas", open: "Rakkas",
              origin: .googleFonts, license: "OFL-1.1", source: gf + "rakkas",
              fallbacks: ["Baskerville", "Georgia"]),
        .init("Vollkorn", open: "Vollkorn",
              origin: .googleFonts, license: "OFL-1.1", source: gf + "vollkorn",
              fallbacks: ["Palatino", "Georgia"]),
        .init("Zodiak", open: "Zodiak",
              origin: .upstream, license: "ITF-FFL-1.0",
              source: "https://www.fontshare.com/fonts/zodiak",
              fallbacks: ["Didot", "Bodoni 72", "Georgia"]),

        // — Monospaced —
        .init("Anonymous Pro", prefixes: ["AnonymousPro", "Anonymous Pro"], open: "Anonymous Pro",
              origin: .googleFonts, license: "OFL-1.1", source: gf + "anonymouspro",
              fallbacks: ["Menlo", "Courier New"]),
        .init("Droid Sans Mono", prefixes: ["DroidSansMono"], open: "Droid Sans Mono",
              origin: .upstream, license: "Apache-2.0",
              source: "https://android.googlesource.com/platform/frameworks/base/+/refs/tags/android-15.0.0_r1/data/fonts/DroidSansMono.ttf",
              fallbacks: ["Menlo", "Monaco", "Courier New"]),
        .init("Fira Code", prefixes: ["FiraCode"], open: "Fira Code",
              origin: .googleFonts, license: "OFL-1.1", source: gf + "firacode",
              fallbacks: ["Menlo", "Monaco", "Courier New"]),
        .init("Fira Mono", prefixes: ["FiraMono"], open: "Fira Mono",
              origin: .googleFonts, license: "OFL-1.1", source: gf + "firamono",
              fallbacks: ["Menlo", "Monaco", "Courier New"]),
        .init("IBM Plex Mono", prefixes: ["IBMPlexMono"], open: "IBM Plex Mono",
              origin: .googleFonts, license: "OFL-1.1", source: gf + "ibmplexmono",
              fallbacks: ["Menlo", "Monaco", "Courier New"]),
        .init("Inconsolata", open: "Inconsolata",
              origin: .googleFonts, license: "OFL-1.1", source: gf + "inconsolata",
              fallbacks: ["Menlo", "Monaco", "Courier New"]),
        .init("PT Mono", prefixes: ["PTMono"], open: "PT Mono",
              origin: .googleFonts, license: "OFL-1.1", source: gf + "ptmono",
              fallbacks: ["Menlo", "Courier New"]),
        .init("Source Code Pro", prefixes: ["SourceCodePro"], open: "Source Code Pro",
              origin: .googleFonts, license: "OFL-1.1", source: gf + "sourcecodepro",
              fallbacks: ["Menlo", "Monaco", "Courier New"]),
        .init("Space Mono", prefixes: ["SpaceMono"], open: "Space Mono",
              origin: .googleFonts, license: "OFL-1.1", source: gf + "spacemono",
              fallbacks: ["Menlo", "Courier New"]),

        // — Display and handwritten —
        .init("Amatic SC", prefixes: ["Amatic"], open: "Amatic SC",
              origin: .googleFonts, license: "OFL-1.1", source: gf + "amaticsc",
              fallbacks: ["Chalkboard SE", "Bradley Hand"]),
        .init("Cookie", open: "Cookie",
              origin: .googleFonts, license: "OFL-1.1", source: gf + "cookie",
              fallbacks: ["Snell Roundhand", "Apple Chancery"]),
        .init("Delicious Handrawn", prefixes: ["DeliciousHandrawn"], open: "Delicious Handrawn",
              origin: .googleFonts, license: "OFL-1.1", source: gf + "delicioushandrawn",
              fallbacks: ["Bradley Hand", "Marker Felt", "Chalkboard SE"]),
        .init("Pixelify Sans", prefixes: ["PixelifySans"], open: "Pixelify Sans",
              origin: .googleFonts, license: "OFL-1.1", source: gf + "pixelifysans",
              fallbacks: ["Silom", "Monaco", "Menlo"]),
        .init("Playpen Sans", prefixes: ["PlaypenSans"], open: "Playpen Sans",
              origin: .googleFonts, license: "OFL-1.1", source: gf + "playpensans",
              fallbacks: ["Bradley Hand", "Chalkboard SE", "Marker Felt"]),

        // — The only two that are not free: look-alikes —
        .init("Trim Poster", prefixes: ["TrimPoster-ExtraCompressed"], open: "Anybody UltraCondensed",
              origin: .lookalike, license: "OFL-1.1 (look-alike)",
              source: "https://github.com/Etcetera-Type-Co/Anybody",
              fallbacks: ["DIN Condensed", "Impact", "Arial Narrow"],
              note: "Trim Poster is commercial (Letters from Sweden). Anybody imitates its width axis."),
        .init("Trim Poster", prefixes: ["TrimPoster-SemiCondensed"], open: "Anybody Condensed",
              origin: .lookalike, license: "OFL-1.1 (look-alike)",
              source: "https://github.com/Etcetera-Type-Co/Anybody",
              fallbacks: ["DIN Condensed", "Arial Narrow", "Helvetica Neue"]),
        .init("Trim Poster", prefixes: ["TrimPoster"], open: "Anybody ExtraExpanded",
              origin: .lookalike, license: "OFL-1.1 (look-alike)",
              source: "https://github.com/Etcetera-Type-Co/Anybody",
              fallbacks: ["DIN Alternate", "Helvetica Neue"]),
        .init("Trim Mono", prefixes: ["TrimMono"], open: "IBM Plex Mono",
              origin: .lookalike, license: "OFL-1.1 (look-alike)",
              source: gf + "ibmplexmono",
              fallbacks: ["Menlo", "Monaco", "Courier New"],
              note: "Trim Mono is commercial (Letters from Sweden)."),
    ]

    // MARK: - Lookup

    /// Keys sorted by decreasing length: `AnybodyUltraCondensed` before `Anybody`.
    private static let index: [(key: String, entry: OpenFontEntry)] = {
        var pairs: [(String, OpenFontEntry)] = []
        for entry in entries {
            for prefix in entry.prefixes { pairs.append((normalize(prefix), entry)) }
        }
        return pairs.sorted { $0.0.count > $1.0.count }
    }()

    public static func normalize(_ string: String) -> String {
        string.lowercased().filter { $0.isLetter || $0.isNumber }
    }

    /// The catalogue row for a PostScript or family name.
    public static func entry(forFontNamed name: String) -> OpenFontEntry? {
        let needle = normalize(name)
        return index.first { needle.hasPrefix($0.key) }?.entry
    }

    /// The weight and italic encoded in the suffix of a PostScript name.
    ///
    /// `Inter-SemiBold` → (.semibold, false); `Vollkorn-ExtraBoldItalic` → (.heavy, true).
    /// It is needed because, when falling back to another family, the name no
    /// longer carries the style with it.
    public static func style(ofFontNamed name: String) -> (weight: FontWeight?, italic: Bool) {
        let tail: String
        if let entry = entry(forFontNamed: name) {
            let matched = entry.prefixes
                .map(normalize)
                .filter { normalize(name).hasPrefix($0) }
                .max(by: { $0.count < $1.count }) ?? ""
            tail = String(normalize(name).dropFirst(matched.count))
        } else {
            tail = normalize(name)
        }
        let italic = tail.contains("italic") || tail.contains("oblique")
        // From the most specific to the most generic: "extrabold" before "bold".
        let weights: [(String, FontWeight)] = [
            ("ultralight", .ultralight), ("extralight", .ultralight), ("thin", .thin),
            ("light", .light), ("medium", .medium),
            ("semibold", .semibold), ("demibold", .semibold),
            ("extrabold", .heavy), ("ultrabold", .heavy), ("heavy", .heavy),
            ("black", .black), ("bold", .bold), ("regular", .regular), ("roman", .regular),
        ]
        for (token, weight) in weights where tail.contains(token) {
            return (weight, italic)
        }
        return (nil, italic)
    }
}
