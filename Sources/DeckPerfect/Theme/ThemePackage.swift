import Foundation
import CoreText
import CryptoKit

/// A theme as it is saved: a ZIP archive (`.dptheme`) holding the theme JSON as
/// `theme.json`, the pictures it uses under `images/` and the fonts it needs
/// that macOS does not ship under `fonts/`. A theme so packed renders the same
/// on another Mac: nothing it refers to stays behind.
///
/// Deprecated: a plain JSON theme file still reads, for compatibility with
/// other software that writes the JSON theme format. It is a package with no
/// files, its relative paths resolved against its folder. deckperfect never
/// writes one, and the documentation no longer describes it.
public struct ThemePackage {
    /// The name of the theme JSON inside the archive.
    public static let themeEntry = "theme.json"
    public static let imageFolder = "images"
    public static let fontFolder = "fonts"
    static let fontExtensions: Set<String> = ["ttf", "otf", "ttc", "otc", "dfont"]

    public enum Error: Swift.Error, CustomStringConvertible {
        case noThemeJSON
        case unsafePath(String)

        public var description: String {
            switch self {
            case .noThemeJSON: return "the theme archive has no \(ThemePackage.themeEntry)"
            case .unsafePath(let path): return "the theme archive has an unsafe path: \(path)"
            }
        }
    }

    /// The theme JSON text.
    public var source: String
    /// The other files, by path inside the archive (`images/background.png`,
    /// `fonts/Brand-Regular.otf`).
    public var files: [String: Data]

    public init(source: String, files: [String: Data] = [:]) {
        self.source = source
        self.files = files
    }

    // MARK: - Reading

    /// True when the bytes are a ZIP archive rather than JSON text.
    public static func isArchive(_ data: Data) -> Bool {
        data.count >= 4 && data.prefix(4).elementsEqual([0x50, 0x4B, 0x03, 0x04])
    }

    /// Reads a theme file: a package, or plain JSON text.
    public init(contentsOf url: URL) throws {
        guard let data = try? Data(contentsOf: url) else { throw ThemeLoaderError.unreadable(url) }
        try self.init(data: data, url: url)
    }

    public init(data: Data, url: URL? = nil) throws {
        guard ThemePackage.isArchive(data) else {
            guard let text = String(data: data, encoding: .utf8) else {
                throw ThemeLoaderError.unreadable(url ?? URL(fileURLWithPath: "theme"))
            }
            self.init(source: text)
            return
        }
        let archive = try ZipArchive(data: data)
        // `theme.json`; failing that, the only JSON at the top of the archive.
        let topLevelJSON = archive.entries.keys.filter { !$0.contains("/") && $0.lowercased().hasSuffix(".json") }
        guard let jsonPath = archive.entries[ThemePackage.themeEntry] != nil
                ? ThemePackage.themeEntry : (topLevelJSON.count == 1 ? topLevelJSON.first : nil),
              let jsonData = try archive.contents(of: jsonPath),
              let text = String(data: jsonData, encoding: .utf8) else {
            throw Error.noThemeJSON
        }
        var files: [String: Data] = [:]
        for path in archive.entries.keys where path != jsonPath && !path.hasSuffix("/") {
            guard ThemePackage.isSafe(path) else { throw Error.unsafePath(path) }
            // Finder adds these when it zips a folder: they are not the theme's.
            if path.hasPrefix("__MACOSX/") || (path as NSString).lastPathComponent == ".DS_Store" { continue }
            files[path] = try archive.contents(of: path)
        }
        self.init(source: text, files: files)
    }

    /// No absolute paths and no `..`: a file of the archive stays in its folder.
    static func isSafe(_ path: String) -> Bool {
        !path.isEmpty && !path.hasPrefix("/") && !path.contains("\\")
            && !path.split(separator: "/").contains { $0 == ".." || $0 == "." }
    }

    // MARK: - Writing

    /// The archive bytes: `theme.json` first, then the files in path order.
    public func archiveData() throws -> Data {
        var writer = ZipWriter()
        try writer.add(ThemePackage.themeEntry, Data(source.utf8))
        for path in files.keys.sorted() {
            try writer.add(path, files[path]!)
        }
        return writer.finish()
    }

    public func write(to url: URL) throws {
        try archiveData().write(to: url, options: .atomic)
    }

    // MARK: - Extraction

    /// Where packages are unpacked so that their pictures have a file URL and
    /// their fonts can be registered: one folder per archive content.
    static var cacheRoot: URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("deckperfect-theme-packages")
    }

    private static let lock = NSLock()
    private static var registeredFonts: Set<String> = []

    /// Unpacks the files to a cache folder and registers the fonts for this
    /// process. Returns the folder, the base of the theme's relative paths;
    /// `nil` for a package without files.
    @discardableResult
    public func materialize() throws -> URL? {
        guard !files.isEmpty else { return nil }
        var hasher = SHA256()
        for path in files.keys.sorted() {
            hasher.update(data: Data(path.utf8))
            hasher.update(data: files[path]!)
        }
        let digest = hasher.finalize().prefix(12).map { String(format: "%02x", $0) }.joined()
        let folder = ThemePackage.cacheRoot.appendingPathComponent(digest, isDirectory: true)
        let manager = FileManager.default
        let marker = folder.appendingPathComponent(".complete")
        ThemePackage.lock.lock()
        defer { ThemePackage.lock.unlock() }
        if !manager.fileExists(atPath: marker.path) {
            for (path, data) in files {
                guard ThemePackage.isSafe(path) else { throw Error.unsafePath(path) }
                let file = folder.appendingPathComponent(path)
                try manager.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
                try data.write(to: file, options: .atomic)
            }
            try Data().write(to: marker)
        }
        var registered = false
        for path in files.keys.sorted() where ThemePackage.isFont(path) {
            let file = folder.appendingPathComponent(path)
            guard !ThemePackage.registeredFonts.contains(file.path) else { continue }
            ThemePackage.registeredFonts.insert(file.path)
            // A font already installed serves as it is: a second copy would only
            // make CoreText choose between two files with the same faces.
            let faces = ThemePackage.postScriptNames(in: files[path]!)
            guard faces.contains(where: { ThemePackage.matchingFaces($0, attribute: kCTFontNameAttribute).isEmpty })
            else { continue }
            CTFontManagerRegisterFontsForURL(file as CFURL, .process, nil)
            registered = true
        }
        if registered { FontResolver.shared.fontsDidChange() }
        return folder
    }

    static func isFont(_ path: String) -> Bool {
        fontExtensions.contains((path as NSString).pathExtension.lowercased())
    }

    // MARK: - Packing

    /// Builds the package of a theme: every background picture goes under
    /// `images/` and every font the stylesheet names that is not a macOS one
    /// under `fonts/`, and the JSON is rewritten to refer to the copies.
    ///
    /// `existing` are the files of the package the theme came from: a picture
    /// path found there is kept as it is. Any other relative picture path is
    /// resolved against `baseURL`. Fonts already in `existing` are kept when
    /// the stylesheet still names them. Returns what could not be packed.
    public static func packing(source: String, baseURL: URL?,
                               existing: [String: Data] = [:]) throws -> (package: ThemePackage, warnings: [String]) {
        var root = try JSON.parse(ThemeLoader.sanitizeJSON(source))
        var files: [String: Data] = [:]
        var warnings: [String] = []
        var changed = false

        // Pictures.
        if var variants = root["variants"]?.arrayValue {
            for index in variants.indices {
                guard var base = variants[index]["base"],
                      let path = base["backgroundImage"]?.stringValue, !path.isEmpty else { continue }
                if let data = existing[path] {
                    files[path] = data
                    continue
                }
                let url = ThemeLoader.resolve(path, against: baseURL)
                guard let data = try? Data(contentsOf: url) else {
                    warnings.append("the background picture \(path) of variant \(index + 1) was not found:"
                                    + " it is not in the theme")
                    continue
                }
                let inside = uniquePath(in: imageFolder, name: url.lastPathComponent, data: data, taken: files)
                files[inside] = data
                if inside != path {
                    base.set("backgroundImage", .string(inside))
                    var variant = variants[index]
                    variant.set("base", base)
                    variants[index] = variant
                    changed = true
                }
            }
            if changed { root.set("variants", .array(variants)) }
        }

        // Fonts.
        let names = fontNames(in: root)
        for (path, data) in existing where isFont(path) {
            // Kept when one of its faces is still named by the stylesheet.
            if fontFile(data, servesAnyOf: names) { files[path] = data }
        }
        let packedFaces = Set(files.filter { isFont($0.key) }.flatMap { postScriptNames(in: $0.value) })
        for name in names.sorted() where !packedFaces.contains(name) {
            for url in fontFiles(for: name) {
                guard let data = try? Data(contentsOf: url) else { continue }
                if files.values.contains(data) { continue }
                let inside = uniquePath(in: fontFolder, name: url.lastPathComponent, data: data, taken: files)
                files[inside] = data
            }
        }

        let text = changed ? root.pretty + "\n" : source
        return (ThemePackage(source: text, files: files), warnings)
    }

    /// `folder/name`, or `folder/name-2.ext` when another content has the name.
    private static func uniquePath(in folder: String, name: String, data: Data, taken: [String: Data]) -> String {
        let ext = (name as NSString).pathExtension
        let stem = (name as NSString).deletingPathExtension
        var candidate = folder + "/" + name
        var counter = 2
        while let other = taken[candidate], other != data {
            candidate = folder + "/" + stem + "-\(counter)" + (ext.isEmpty ? "" : "." + ext)
            counter += 1
        }
        return candidate
    }

    /// Every `font` of every style and override of every group.
    static func fontNames(in root: JSON) -> Set<String> {
        var names: Set<String> = []
        for (_, group) in root["stylesheet"]?.objectValue ?? [] {
            for key in ["style", "overrides"] {
                for (_, style) in group[key]?.objectValue ?? [] {
                    if let font = style["font"]?.stringValue, !font.isEmpty { names.insert(font) }
                }
            }
        }
        return names
    }

    /// The files of the faces a font name stands for, when they are not part
    /// of macOS: for a PostScript name, every face of its family (the weight
    /// of a style can pick a sibling); for a family name, all of its faces.
    static func fontFiles(for name: String) -> [URL] {
        let faces = matchingFaces(name, attribute: kCTFontNameAttribute)
        let families = Set((faces.isEmpty ? matchingFaces(name, attribute: kCTFontFamilyNameAttribute) : faces)
            .compactMap { CTFontDescriptorCopyAttribute($0, kCTFontFamilyNameAttribute) as? String })
        var urls: [URL] = []
        for family in families.sorted() {
            // A face macOS ships is never packed, even when another copy of it
            // is registered too (from a theme package already loaded).
            var byFace: [String: [URL]] = [:]
            for face in matchingFaces(family, attribute: kCTFontFamilyNameAttribute) {
                guard let url = CTFontDescriptorCopyAttribute(face, kCTFontURLAttribute) as? URL else { continue }
                let name = CTFontDescriptorCopyAttribute(face, kCTFontNameAttribute) as? String ?? url.path
                byFace[name, default: []].append(url)
            }
            for (_, faceURLs) in byFace where !faceURLs.contains(where: isSystemFont) {
                if let url = faceURLs.sorted(by: { $0.path < $1.path }).first, !urls.contains(url) {
                    urls.append(url)
                }
            }
        }
        return urls.sorted { $0.path < $1.path }
    }

    /// Fonts macOS ships, or downloads on demand: those are on every Mac.
    static func isSystemFont(_ url: URL) -> Bool {
        let path = url.standardizedFileURL.path
        return path.hasPrefix("/System/") || path.contains("MobileAsset")
    }

    static func matchingFaces(_ name: String, attribute: CFString) -> [CTFontDescriptor] {
        let descriptor = CTFontDescriptorCreateWithAttributes([attribute: name] as CFDictionary)
        let all = CTFontDescriptorCreateMatchingFontDescriptors(descriptor, Set([attribute]) as CFSet)
            as? [CTFontDescriptor] ?? []
        let wanted = FontResolver.normalized(name)
        return all.filter {
            (CTFontDescriptorCopyAttribute($0, attribute) as? String).map(FontResolver.normalized) == wanted
        }
    }

    /// The PostScript names of the faces in a font file.
    static func postScriptNames(in data: Data) -> [String] {
        let descriptors = CTFontManagerCreateFontDescriptorsFromData(data as CFData) as? [CTFontDescriptor] ?? []
        return descriptors.compactMap { CTFontDescriptorCopyAttribute($0, kCTFontNameAttribute) as? String }
    }

    private static func fontFile(_ data: Data, servesAnyOf names: Set<String>) -> Bool {
        let descriptors = CTFontManagerCreateFontDescriptorsFromData(data as CFData) as? [CTFontDescriptor] ?? []
        let wanted = Set(names.map(FontResolver.normalized))
        return descriptors.contains { descriptor in
            [kCTFontNameAttribute, kCTFontFamilyNameAttribute].contains { attribute in
                (CTFontDescriptorCopyAttribute(descriptor, attribute) as? String)
                    .map { wanted.contains(FontResolver.normalized($0)) } ?? false
            }
        }
    }
}
