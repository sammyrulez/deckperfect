import Foundation
import CoreText

/// The font faces CoreText can see, for `list_fonts` and `inspect_font`.
///
/// Font IDs are exact PostScript names, as in Deckset: they are what a theme
/// file can name without ambiguity. Nothing is substituted here — a name that
/// is not installed is reported as absent, the substitutions are the
/// renderer's business (`list_font_substitutes` shows them).
enum FontCatalogue {
    struct Face {
        var postScriptName: String
        var family: String
        var style: String
        var displayName: String
        /// CoreText's normalised weight, -1…1 (0 is regular), not a CSS weight.
        var weight: Double?
        var isBold: Bool
        var isItalic: Bool
        var isMonospaced: Bool

        var json: JSON {
            .compact([
                "fontID": .string(postScriptName),
                "family": .string(family),
                "style": .string(style),
                "displayName": .string(displayName),
                "weight": weight.map { .number(($0 * 1000).rounded() / 1000) },
                "bold": .bool(isBold),
                "italic": .bool(isItalic),
                "monospaced": .bool(isMonospaced),
            ])
        }
    }

    /// Every installed face, sorted by PostScript name. Read fresh at every
    /// call: a font installed while the server runs shows up at once.
    static func allFaces() -> [Face] {
        let collection = CTFontCollectionCreateFromAvailableFonts(nil)
        let descriptors = (CTFontCollectionCreateMatchingFontDescriptors(collection) as? [CTFontDescriptor]) ?? []
        var seen: Set<String> = []
        var faces: [Face] = []
        for descriptor in descriptors {
            guard let face = face(from: descriptor), !face.postScriptName.hasPrefix("."),
                  seen.insert(face.postScriptName).inserted else { continue }
            faces.append(face)
        }
        return faces.sorted { $0.postScriptName < $1.postScriptName }
    }

    /// The face with exactly this PostScript name, or `nil`.
    static func face(postScriptName name: String) -> Face? {
        let descriptor = CTFontDescriptorCreateWithAttributes([kCTFontNameAttribute: name] as CFDictionary)
        let mandatory = Set([kCTFontNameAttribute]) as CFSet
        guard let matched = CTFontDescriptorCreateMatchingFontDescriptor(descriptor, mandatory),
              let face = face(from: matched), face.postScriptName == name else { return nil }
        return face
    }

    private static func face(from descriptor: CTFontDescriptor) -> Face? {
        func string(_ attribute: CFString) -> String? {
            CTFontDescriptorCopyAttribute(descriptor, attribute) as? String
        }
        guard let name = string(kCTFontNameAttribute) else { return nil }
        let traits = CTFontDescriptorCopyAttribute(descriptor, kCTFontTraitsAttribute) as? [CFString: Any]
        let symbolic = (traits?[kCTFontSymbolicTrait] as? NSNumber)?.uint32Value ?? 0
        let weight = (traits?[kCTFontWeightTrait] as? NSNumber)?.doubleValue
        return Face(postScriptName: name,
                    family: string(kCTFontFamilyNameAttribute) ?? name,
                    style: string(kCTFontStyleNameAttribute) ?? "",
                    displayName: string(kCTFontDisplayNameAttribute) ?? name,
                    weight: weight,
                    isBold: symbolic & CTFontSymbolicTraits.traitBold.rawValue != 0,
                    isItalic: symbolic & CTFontSymbolicTraits.traitItalic.rawValue != 0,
                    isMonospaced: symbolic & CTFontSymbolicTraits.traitMonoSpace.rawValue != 0)
    }

    /// Faces whose family, style or PostScript name contains the query
    /// (without case), optionally only the monospaced ones or only the others.
    static func search(_ query: String?, monospaced: Bool?) -> [Face] {
        let needle = query?.lowercased().trimmingCharacters(in: .whitespaces) ?? ""
        return allFaces().filter { face in
            if let monospaced, face.isMonospaced != monospaced { return false }
            guard !needle.isEmpty else { return true }
            return face.postScriptName.lowercased().contains(needle)
                || face.family.lowercased().contains(needle)
                || face.style.lowercased().contains(needle)
                || "\(face.family) \(face.style)".lowercased().contains(needle)
        }
    }
}
