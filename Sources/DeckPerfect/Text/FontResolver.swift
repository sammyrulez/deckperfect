import Foundation
import CoreText
import CoreGraphics

/// Resolves name + weight + italic into a `CTFont`, with a cache and a record
/// of the missing fonts.
public final class FontResolver {
    public static let shared = FontResolver()

    private struct Key: Hashable {
        var name: String
        var size: CGFloat
        var weight: FontWeight
        var italic: Bool
    }

    /// The outcome of resolving a font name, for the final report.
    public struct Resolution: Hashable {
        public var requested: String
        public var resolved: String
        public var origin: FontOrigin?
        /// `true` when neither the font nor a declared substitute was found.
        public var isGenericFallback: Bool
    }

    private var cache: [Key: CTFont] = [:]
    private var available: [String: Bool] = [:]
    public private(set) var missingFonts: Set<String> = []
    /// Every requested name that was served by a different family.
    public private(set) var resolutions: [String: Resolution] = [:]

    /// Explicit user substitutes (`--substitute-font`): they win over everything.
    public var substitutions: [String: String] = [:]
    /// When false, a missing font goes straight to the system font without
    /// consulting `OpenFontCatalog`. Useful to check which fonts are really needed.
    public var usesOpenFontCatalog = true

    public init() {}

    public func reset() {
        cache.removeAll()
        missingFonts.removeAll()
        resolutions.removeAll()
    }

    /// Forgets what it knows of the installed fonts: called after a theme
    /// package registers its own, which may answer names that were missing.
    public func fontsDidChange() {
        cache.removeAll()
        available.removeAll()
    }

    public func font(for style: ResolvedStyle) -> CTFont {
        font(named: style.fontName, size: style.size, weight: style.weight, italic: style.italic)
    }

    public func font(named rawName: String, size: CGFloat,
                     weight: FontWeight, italic: Bool) -> CTFont {
        let key = Key(name: rawName, size: max(size, 1), weight: weight, italic: italic)
        if let cached = cache[key] { return cached }

        let resolved = make(requested: rawName, size: max(size, 1), weight: weight, italic: italic)
        cache[key] = resolved
        return resolved
    }

    private func make(requested: String, size: CGFloat,
                      weight: FontWeight, italic: Bool) -> CTFont {
        // 1. Explicit user substitution.
        if let explicit = substitutions[requested] {
            if let font = build(family: explicit, size: size, weight: weight, italic: italic) {
                record(Resolution(requested: requested, resolved: explicit,
                                  origin: nil, isGenericFallback: false))
                return font
            }
        }

        // 2. Exact name, PostScript or family.
        if exists(requested) {
            let font = CTFontCreateWithName(requested as CFString, size, nil)
            if weight == .regular && !italic { return font }
            if let matched = matchFamily(CTFontCopyFamilyName(font) as String,
                                         size: size, weight: weight, italic: italic) {
                return matched
            }
            return applyTraits(font, size: size, italic: italic, weight: weight)
        }

        // 3. The equivalent free family, then the system fallbacks of the catalogue.
        //    The style lives in the PostScript name (`Inter-SemiBold`): moving to
        //    another family it must be reapplied by hand, or the bold disappears.
        if usesOpenFontCatalog, let entry = OpenFontCatalog.entry(forFontNamed: requested) {
            let style = OpenFontCatalog.style(ofFontNamed: requested)
            let effectiveWeight = weight == .regular ? (style.weight ?? .regular) : weight
            let effectiveItalic = italic || style.italic

            for (position, family) in ([entry.openFamily] + entry.systemFallbacks).enumerated() {
                guard let font = build(family: family, size: size,
                                       weight: effectiveWeight, italic: effectiveItalic) else { continue }
                if family != requested {
                    missingFonts.insert(requested)
                    record(Resolution(requested: requested, resolved: family,
                                      origin: position == 0 ? entry.origin : .systemFallback,
                                      isGenericFallback: false))
                }
                return font
            }
        }

        // 4. No match: the system font.
        missingFonts.insert(requested)
        let system = CTFontCreateUIFontForLanguage(.system, size, nil)
            ?? CTFontCreateWithName("Helvetica" as CFString, size, nil)
        let font = applyTraits(system, size: size, italic: italic, weight: weight)
        record(Resolution(requested: requested,
                          resolved: CTFontCopyFamilyName(font) as String,
                          origin: nil, isGenericFallback: true))
        return font
    }

    /// Builds a font from a family name, or `nil` when the family is not there.
    private func build(family: String, size: CGFloat,
                       weight: FontWeight, italic: Bool) -> CTFont? {
        guard exists(family) else { return nil }
        if let matched = matchFamily(family, size: size, weight: weight, italic: italic) {
            return matched
        }
        let font = CTFontCreateWithName(family as CFString, size, nil)
        return applyTraits(font, size: size, italic: italic, weight: weight)
    }

    private func record(_ resolution: Resolution) {
        resolutions[resolution.requested] = resolution
    }

    /// Looks for the right member of a family given weight and italic.
    private func matchFamily(_ familyName: String, size: CGFloat,
                             weight: FontWeight, italic: Bool) -> CTFont? {
        var traits: [CFString: Any] = [kCTFontWeightTrait: weight.ctWeight]
        if italic { traits[kCTFontSlantTrait] = 0.2 }
        let attributes: [CFString: Any] = [
            kCTFontFamilyNameAttribute: familyName,
            kCTFontTraitsAttribute: traits,
        ]
        let descriptor = CTFontDescriptorCreateWithAttributes(attributes as CFDictionary)
        let mandatory = Set([kCTFontFamilyNameAttribute, kCTFontTraitsAttribute]) as CFSet
        guard var matched = CTFontDescriptorCreateMatchingFontDescriptor(descriptor, mandatory) else {
            return nil
        }
        // The best match may come from another family (see `faces(named:)`):
        // then choose among the faces of the requested one.
        let family = { (d: CTFontDescriptor) in
            (CTFontDescriptorCopyAttribute(d, kCTFontFamilyNameAttribute) as? String).map(Self.normalized)
        }
        if family(matched) != Self.normalized(familyName) {
            let candidates = faces(named: familyName, attribute: kCTFontFamilyNameAttribute)
            let traits = candidates.map { d -> (weight: Double, italic: Bool) in
                let t = CTFontDescriptorCopyAttribute(d, kCTFontTraitsAttribute) as? [CFString: Any] ?? [:]
                let w = (t[kCTFontWeightTrait] as? NSNumber)?.doubleValue ?? 0
                let s = (t[kCTFontSymbolicTrait] as? NSNumber)?.uint32Value ?? 0
                return (w, s & CTFontSymbolicTraits.traitItalic.rawValue != 0)
            }
            guard let best = Self.closestFace(traits, weight: Double(weight.ctWeight), italic: italic) else {
                return nil
            }
            matched = candidates[best]
        }
        let font = CTFontCreateWithFontDescriptor(matched, size, nil)
        // Trait matching is approximate: when the italic is missing, force it.
        if italic, !CTFontGetSymbolicTraits(font).contains(.traitItalic) {
            return applyTraits(font, size: size, italic: true, weight: weight)
        }
        return font
    }

    private func applyTraits(_ font: CTFont, size: CGFloat,
                             italic: Bool, weight: FontWeight?) -> CTFont {
        var symbolic: CTFontSymbolicTraits = []
        if italic { symbolic.insert(.traitItalic) }
        if let weight, weight.ctWeight >= 0.3 { symbolic.insert(.traitBold) }
        guard !symbolic.isEmpty else { return font }
        let mask: CTFontSymbolicTraits = [.traitItalic, .traitBold]
        return CTFontCreateCopyWithSymbolicTraits(font, size, nil, symbolic, mask) ?? font
    }

    public func isInstalled(_ name: String) -> Bool { exists(name) }

    /// True only if the name really exists as a PostScript font or as a family.
    ///
    /// Careful: `CTFontCreateWithName` never fails — given a made-up name it
    /// returns Helvetica — and a `CTFontDescriptor` created from a name merely
    /// hands that same name back when asked for it. The only valid check is to
    /// ask CoreText whether *a font matching* the descriptor exists.
    private func exists(_ name: String) -> Bool {
        if let known = available[name] { return known }
        let result = matches(name, attribute: kCTFontNameAttribute)
            || matches(name, attribute: kCTFontFamilyNameAttribute)
        available[name] = result
        return result
    }

    private func matches(_ name: String, attribute: CFString) -> Bool {
        !faces(named: name, attribute: attribute).isEmpty
    }

    /// Every installed face whose `attribute` really is `name`.
    ///
    /// Not the single best match: CoreText's best match for a family can belong
    /// to another one. Asked for «Anybody ExtraExpanded», it answers with a face
    /// of «Anybody», the typographic family both share, although the
    /// ExtraExpanded faces are installed. All the matches are read, and only
    /// those carrying exactly the requested name are kept.
    private func faces(named name: String, attribute: CFString) -> [CTFontDescriptor] {
        let descriptor = CTFontDescriptorCreateWithAttributes([attribute: name] as CFDictionary)
        let mandatory = Set([attribute]) as CFSet
        let all = CTFontDescriptorCreateMatchingFontDescriptors(descriptor, mandatory) as? [CTFontDescriptor] ?? []
        let wanted = Self.normalized(name)
        return all.filter {
            (CTFontDescriptorCopyAttribute($0, attribute) as? String).map(Self.normalized) == wanted
        }
    }

    static func normalized(_ name: String) -> String {
        name.lowercased().filter { $0.isLetter || $0.isNumber }
    }

    /// The index of the face closest to the wanted weight and slant: italic
    /// first (a face of the wrong slant loses to any of the right one), then
    /// the nearest weight. `nil` for an empty list.
    public static func closestFace(_ faces: [(weight: Double, italic: Bool)],
                                   weight: Double, italic: Bool) -> Int? {
        faces.indices.min { a, b in
            let ka = (faces[a].italic != italic ? 1 : 0, abs(faces[a].weight - weight))
            let kb = (faces[b].italic != italic ? 1 : 0, abs(faces[b].weight - weight))
            return ka < kb
        }
    }

    public func reportMissing() -> [String] { missingFonts.sorted() }

    /// The substitutions that were actually applied, sorted by requested name.
    public func reportResolutions() -> [Resolution] {
        resolutions.values.sorted { $0.requested < $1.requested }
    }
}
