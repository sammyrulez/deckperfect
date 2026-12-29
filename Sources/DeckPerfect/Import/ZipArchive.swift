import Foundation
import Compression

/// A read-only ZIP archive held in memory: enough for Office Open XML files
/// (`.pptx`, `.potx`), which are ZIPs of XML parts. Stored and deflated entries
/// only; Zip64 and encryption are refused with an error.
public struct ZipArchive {
    public struct Entry {
        public var path: String
        var method: UInt16
        var compressedSize: Int
        var uncompressedSize: Int
        var localHeaderOffset: Int
        var flags: UInt16
    }

    public enum Error: Swift.Error, CustomStringConvertible {
        case notAZip
        case unsupported(String)
        case corrupt(String)

        public var description: String {
            switch self {
            case .notAZip: return "not a ZIP archive (an Office file is a ZIP of XML parts)"
            case .unsupported(let what): return "unsupported ZIP feature: \(what)"
            case .corrupt(let what): return "damaged ZIP archive: \(what)"
            }
        }
    }

    private let data: Data
    public private(set) var entries: [String: Entry] = [:]

    public init(url: URL) throws {
        try self.init(data: Data(contentsOf: url))
    }

    public init(data: Data) throws {
        self.data = data
        try readCentralDirectory()
    }

    // MARK: - Reading

    private func u16(_ offset: Int) throws -> UInt16 {
        guard offset >= 0, offset + 2 <= data.count else { throw Error.corrupt("read past the end") }
        let base = data.startIndex + offset
        return UInt16(data[base]) | UInt16(data[base + 1]) << 8
    }

    private func u32(_ offset: Int) throws -> UInt32 {
        guard offset >= 0, offset + 4 <= data.count else { throw Error.corrupt("read past the end") }
        let base = data.startIndex + offset
        return UInt32(data[base]) | UInt32(data[base + 1]) << 8
            | UInt32(data[base + 2]) << 16 | UInt32(data[base + 3]) << 24
    }

    private mutating func readCentralDirectory() throws {
        // The end-of-central-directory record is in the last 22 + 65535 bytes.
        guard data.count >= 22 else { throw Error.notAZip }
        var eocd: Int?
        var offset = data.count - 22
        let floor = max(0, data.count - 22 - 65_535)
        while offset >= floor {
            if try u32(offset) == 0x0605_4b50 { eocd = offset; break }
            offset -= 1
        }
        guard let eocd else { throw Error.notAZip }
        let count = Int(try u16(eocd + 10))
        let directorySize = Int(try u32(eocd + 12))
        let directoryOffset = Int(try u32(eocd + 16))
        if count == 0xFFFF || directoryOffset == 0xFFFF_FFFF {
            throw Error.unsupported("Zip64")
        }
        guard directoryOffset + directorySize <= data.count else {
            throw Error.corrupt("the central directory lies outside the file")
        }
        var cursor = directoryOffset
        for _ in 0..<count {
            guard try u32(cursor) == 0x0201_4b50 else { throw Error.corrupt("bad central directory entry") }
            let flags = try u16(cursor + 8)
            let method = try u16(cursor + 10)
            let compressed = Int(try u32(cursor + 20))
            let uncompressed = Int(try u32(cursor + 24))
            let nameLength = Int(try u16(cursor + 28))
            let extraLength = Int(try u16(cursor + 30))
            let commentLength = Int(try u16(cursor + 32))
            let localOffset = Int(try u32(cursor + 42))
            let nameStart = data.startIndex + cursor + 46
            guard cursor + 46 + nameLength <= data.count else { throw Error.corrupt("truncated entry name") }
            let name = String(decoding: data[nameStart..<nameStart + nameLength], as: UTF8.self)
            entries[name] = Entry(path: name, method: method, compressedSize: compressed,
                                  uncompressedSize: uncompressed, localHeaderOffset: localOffset,
                                  flags: flags)
            cursor += 46 + nameLength + extraLength + commentLength
        }
    }

    /// The uncompressed bytes of an entry; `nil` when the archive has no such path.
    public func contents(of path: String) throws -> Data? {
        guard let entry = entries[path] else { return nil }
        if entry.flags & 1 != 0 { throw Error.unsupported("encrypted entry \(path)") }
        let local = entry.localHeaderOffset
        guard try u32(local) == 0x0403_4b50 else { throw Error.corrupt("bad local header for \(path)") }
        let start = local + 30 + Int(try u16(local + 26)) + Int(try u16(local + 28))
        guard start + entry.compressedSize <= data.count else { throw Error.corrupt("truncated entry \(path)") }
        let payload = data.subdata(in: data.startIndex + start ..< data.startIndex + start + entry.compressedSize)
        switch entry.method {
        case 0:
            return payload
        case 8:
            return try inflate(payload, expected: entry.uncompressedSize, path: path)
        default:
            throw Error.unsupported("compression method \(entry.method) in \(path)")
        }
    }

    /// Raw DEFLATE: Apple's `COMPRESSION_ZLIB` is exactly that, without the
    /// zlib header.
    private func inflate(_ payload: Data, expected: Int, path: String) throws -> Data {
        if expected == 0 { return Data() }
        var output = Data(count: expected)
        let written = output.withUnsafeMutableBytes { (out: UnsafeMutableRawBufferPointer) -> Int in
            payload.withUnsafeBytes { (input: UnsafeRawBufferPointer) -> Int in
                compression_decode_buffer(out.bindMemory(to: UInt8.self).baseAddress!, expected,
                                          input.bindMemory(to: UInt8.self).baseAddress!, payload.count,
                                          nil, COMPRESSION_ZLIB)
            }
        }
        guard written == expected else { throw Error.corrupt("could not inflate \(path)") }
        return output
    }
}
