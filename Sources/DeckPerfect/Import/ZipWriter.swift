import Foundation
import Compression

/// Writes a ZIP archive in memory: the counterpart of `ZipArchive`, enough for
/// theme packages. Entries are deflated when that makes them smaller and
/// stored otherwise; names are UTF-8. Every entry carries the same fixed date
/// (1980-01-01), so the same content always gives the same bytes.
public struct ZipWriter {
    private struct Written {
        var path: Data
        var method: UInt16
        var crc: UInt32
        var compressedSize: Int
        var uncompressedSize: Int
        var offset: Int
    }

    public enum Error: Swift.Error, CustomStringConvertible {
        case tooLarge(String)
        case duplicate(String)

        public var description: String {
            switch self {
            case .tooLarge(let path): return "\(path) is too large for a ZIP archive without Zip64"
            case .duplicate(let path): return "the archive already has an entry \(path)"
            }
        }
    }

    private var data = Data()
    private var written: [Written] = []
    private var paths: Set<String> = []

    public init() {}

    /// Adds a file. `path` uses `/` as separator and no leading slash.
    public mutating func add(_ path: String, _ contents: Data) throws {
        guard !paths.contains(path) else { throw Error.duplicate(path) }
        guard contents.count < 0xFFFF_FFFF, data.count < 0xFFFF_FFFF else { throw Error.tooLarge(path) }
        paths.insert(path)
        let name = Data(path.utf8)
        let crc = ZipWriter.crc32(contents)
        var method: UInt16 = 0
        var payload = contents
        if let deflated = ZipWriter.deflate(contents), deflated.count < contents.count {
            method = 8
            payload = deflated
        }
        let entry = Written(path: name, method: method, crc: crc, compressedSize: payload.count,
                            uncompressedSize: contents.count, offset: data.count)
        // Local file header.
        append32(0x0403_4b50)
        append16(20)                       // version needed
        append16(1 << 11)                  // flags: UTF-8 names
        append16(method)
        append16(0)                        // time 00:00
        append16(0x0021)                   // date 1980-01-01
        append32(crc)
        append32(UInt32(payload.count))
        append32(UInt32(contents.count))
        append16(UInt16(name.count))
        append16(0)                        // extra length
        data.append(name)
        data.append(payload)
        written.append(entry)
    }

    /// The finished archive: the entries, the central directory and its end record.
    public func finish() -> Data {
        var out = self
        let directoryOffset = out.data.count
        for entry in written {
            out.append32(0x0201_4b50)
            out.append16(20)               // version made by
            out.append16(20)               // version needed
            out.append16(1 << 11)
            out.append16(entry.method)
            out.append16(0)
            out.append16(0x0021)
            out.append32(entry.crc)
            out.append32(UInt32(entry.compressedSize))
            out.append32(UInt32(entry.uncompressedSize))
            out.append16(UInt16(entry.path.count))
            out.append16(0)                // extra
            out.append16(0)                // comment
            out.append16(0)                // disk
            out.append16(0)                // internal attributes
            out.append32(0)                // external attributes
            out.append32(UInt32(entry.offset))
            out.data.append(entry.path)
        }
        let directorySize = out.data.count - directoryOffset
        out.append32(0x0605_4b50)
        out.append16(0)
        out.append16(0)
        out.append16(UInt16(written.count))
        out.append16(UInt16(written.count))
        out.append32(UInt32(directorySize))
        out.append32(UInt32(directoryOffset))
        out.append16(0)                    // comment length
        return out.data
    }

    // MARK: - Helpers

    private mutating func append16(_ value: UInt16) {
        data.append(UInt8(value & 0xFF))
        data.append(UInt8(value >> 8))
    }

    private mutating func append32(_ value: UInt32) {
        for shift in stride(from: 0, to: 32, by: 8) { data.append(UInt8((value >> UInt32(shift)) & 0xFF)) }
    }

    /// Raw DEFLATE (Apple's `COMPRESSION_ZLIB` has no zlib header); `nil` when
    /// it does not fit in the size of the input, i.e. would not save anything.
    static func deflate(_ input: Data) -> Data? {
        guard !input.isEmpty else { return nil }
        let capacity = input.count
        var output = Data(count: capacity)
        let written = output.withUnsafeMutableBytes { (out: UnsafeMutableRawBufferPointer) -> Int in
            input.withUnsafeBytes { (raw: UnsafeRawBufferPointer) -> Int in
                compression_encode_buffer(out.bindMemory(to: UInt8.self).baseAddress!, capacity,
                                          raw.bindMemory(to: UInt8.self).baseAddress!, input.count,
                                          nil, COMPRESSION_ZLIB)
            }
        }
        guard written > 0 else { return nil }
        return output.prefix(written)
    }

    private static let crcTable: [UInt32] = (0..<256).map { n -> UInt32 in
        var c = UInt32(n)
        for _ in 0..<8 { c = c & 1 != 0 ? 0xEDB8_8320 ^ (c >> 1) : c >> 1 }
        return c
    }

    static func crc32(_ data: Data) -> UInt32 {
        var crc: UInt32 = 0xFFFF_FFFF
        data.withUnsafeBytes { (bytes: UnsafeRawBufferPointer) in
            for byte in bytes {
                crc = crcTable[Int((crc ^ UInt32(byte)) & 0xFF)] ^ (crc >> 8)
            }
        }
        return crc ^ 0xFFFF_FFFF
    }
}
