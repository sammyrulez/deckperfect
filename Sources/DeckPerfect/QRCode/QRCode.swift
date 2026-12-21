import Foundation

/// Why a ```` ```qr ```` fence could not become a code. The description is the
/// reason shown on the error tile and in the warning, written for the author.
public enum QRCodeError: Error, Equatable, CustomStringConvertible {
    /// Nothing to encode: the fence is empty, or holds only blank lines.
    case empty
    /// The first character outside ASCII: accents, other scripts, emoji.
    case nonASCII(Character)
    /// An ASCII control character other than tab and newline.
    case unsupportedCharacter(UInt8)
    /// More bytes than a version 40 symbol holds at level M.
    case tooLong(bytes: Int)

    public var description: String {
        switch self {
        case .empty:
            return "the QR code is empty"
        case .nonASCII(let character):
            return "«\(character)» is not ASCII: QR codes accept ASCII text only"
                + " (percent-encode a URL with non-ASCII characters)"
        case .unsupportedCharacter(let byte):
            return String(format: "the control character U+%04X is not supported", byte)
        case .tooLong(let bytes):
            return "\(bytes) bytes, over the limit of \(QRCode.maximumBytes)"
        }
    }
}

/// A QR code symbol (ISO/IEC 18004), encoded from scratch: no CoreImage, no
/// network. It is a square grid of modules, `true` for dark.
///
/// What Deckset documents fixes the parameters. The text is ASCII and at most
/// 2,331 bytes, which is exactly the byte-mode capacity of a version 40 symbol
/// at error correction level M: so the level is M, the mode is byte (every
/// ASCII string fits it, every reader decodes it), and the version is the
/// smallest of 1–40 that holds the text. The mask is the one of the eight with
/// the lowest penalty under the four rules of the standard (§7.8.3), unless the
/// caller forces one — the tests do, to compare module by module against
/// another encoder that may weigh ties differently.
///
/// The structure follows the order of the standard: data codewords (mode,
/// count, bytes, terminator, padding), split into blocks with their
/// Reed–Solomon error correction, interleaved, placed in the zigzag around the
/// function patterns, masked, then sealed with the format and version
/// information.
public struct QRCode: Equatable {
    /// Byte-mode capacity of version 40 at level M.
    public static let maximumBytes = 2331

    /// 1…40.
    public let version: Int
    /// 0…7, the mask actually applied.
    public let mask: Int
    /// Modules per side, quiet zone excluded: `17 + 4 × version`.
    public let size: Int
    /// Row-major, `true` for a dark module.
    public let modules: [Bool]

    /// Whether the module in column `x`, row `y` (from the top left) is dark.
    public subscript(x: Int, y: Int) -> Bool { modules[y * size + x] }

    // MARK: - Entry points

    /// Checks that `text` can be encoded and returns its bytes. The order of the
    /// checks is the order an author fixes things in: nothing at all, then a
    /// wrong character, then too much text.
    public static func validate(_ text: String) throws -> [UInt8] {
        guard !text.isEmpty else { throw QRCodeError.empty }
        for character in text where !character.isASCII {
            throw QRCodeError.nonASCII(character)
        }
        let bytes = Array(text.utf8)
        // `\r\n` is a single Character in Swift but two bytes, both allowed.
        for byte in bytes where byte < 0x20 || byte == 0x7F {
            guard byte == 0x09 || byte == 0x0A || byte == 0x0D else {
                throw QRCodeError.unsupportedCharacter(byte)
            }
        }
        guard bytes.count <= maximumBytes else { throw QRCodeError.tooLong(bytes: bytes.count) }
        return bytes
    }

    /// Encodes `text` at level M, in byte mode, in the smallest version that
    /// holds it. `mask` forces a mask instead of the one with the lowest penalty.
    public static func encode(_ text: String, mask forcedMask: Int? = nil) throws -> QRCode {
        let bytes = try validate(text)
        guard let version = (1...40).first(where: { byteCapacity(version: $0) >= bytes.count })
        else { throw QRCodeError.tooLong(bytes: bytes.count) }

        let codewords = interleaved(dataCodewords(bytes, version: version), version: version)
        var grid = Grid(version: version)
        grid.drawFunctionPatterns()
        grid.placeData(codewords)

        let mask: Int
        if let forcedMask, (0..<8).contains(forcedMask) {
            mask = forcedMask
        } else {
            mask = (0..<8).min { a, b in
                grid.masked(a).penalty < grid.masked(b).penalty
            } ?? 0
        }
        let final = grid.masked(mask)
        return QRCode(version: version, mask: mask, size: final.size, modules: final.modules)
    }

    /// The codes already encoded, by text. Autoscale lays a slide out up to
    /// forty times and the projector once per build step: a version 40 code
    /// is worth encoding once.
    private static var cache: [String: QRCode] = [:]
    private static let cacheLock = NSLock()

    /// `encode(_:)` through the cache. Errors are not cached: they are cheap.
    static func cachedEncode(_ text: String) throws -> QRCode {
        cacheLock.lock()
        let hit = cache[text]
        cacheLock.unlock()
        if let hit { return hit }
        let code = try encode(text)
        cacheLock.lock()
        if cache.count > 256 { cache.removeAll() }
        cache[text] = code
        cacheLock.unlock()
        return code
    }

    // MARK: - Capacity (level M)

    /// Error correction codewords per block, level M, versions 1…40 (table 9).
    static let eccPerBlock: [Int] = [
        10, 16, 26, 18, 24, 16, 18, 22, 22, 26, 30, 22, 22, 24, 24, 28, 28, 26, 26, 26,
        26, 28, 28, 28, 28, 28, 28, 28, 28, 28, 28, 28, 28, 28, 28, 28, 28, 28, 28, 28,
    ]
    /// Number of error correction blocks, level M, versions 1…40 (table 9).
    static let blockCount: [Int] = [
        1, 1, 1, 2, 2, 4, 4, 4, 5, 5, 5, 8, 9, 9, 10, 10, 11, 13, 14, 16,
        17, 17, 18, 20, 21, 23, 25, 26, 28, 29, 31, 33, 35, 37, 38, 40, 43, 45, 47, 49,
    ]

    /// All the codewords of a version: the modules left after the function
    /// patterns, format and version information, divided by eight. Computed
    /// rather than tabulated: finders, separators and format (`64 + …`), timing,
    /// alignment patterns net of their overlap with timing, version blocks.
    static func totalCodewords(version v: Int) -> Int {
        var modules = (16 * v + 128) * v + 64
        if v >= 2 {
            let alignments = v / 7 + 2
            modules -= (25 * alignments - 10) * alignments - 55
            if v >= 7 { modules -= 36 }
        }
        return modules / 8
    }

    /// Data codewords of a version at level M.
    static func dataCodewords(version v: Int) -> Int {
        totalCodewords(version: v) - eccPerBlock[v - 1] * blockCount[v - 1]
    }

    /// Bits of the character count in byte mode.
    static func countBits(version v: Int) -> Int { v <= 9 ? 8 : 16 }

    /// How many bytes a version holds in byte mode at level M: 14 for version 1,
    /// 2,331 for version 40.
    public static func byteCapacity(version v: Int) -> Int {
        (dataCodewords(version: v) * 8 - 4 - countBits(version: v)) / 8
    }

    // MARK: - Codewords

    /// Mode indicator, count, bytes, terminator, then the alternating pad
    /// bytes 0xEC 0x11 up to the data capacity of the version.
    static func dataCodewords(_ bytes: [UInt8], version: Int) -> [UInt8] {
        var bits = BitBuffer()
        bits.append(0b0100, count: 4)
        bits.append(bytes.count, count: countBits(version: version))
        for byte in bytes { bits.append(Int(byte), count: 8) }
        let capacity = dataCodewords(version: version) * 8
        bits.append(0, count: min(4, capacity - bits.count))
        bits.append(0, count: (8 - bits.count % 8) % 8)
        var out = bits.bytes
        var pad: UInt8 = 0xEC
        while out.count < capacity / 8 {
            out.append(pad)
            pad = pad == 0xEC ? 0x11 : 0xEC
        }
        return out
    }

    /// Splits the data into blocks, appends to each its error correction, and
    /// interleaves them: the first byte of every block, then the second, …; the
    /// longer blocks (one byte more) come last and contribute their extra byte at
    /// the end of the data; then the error correction the same way.
    static func interleaved(_ data: [UInt8], version: Int) -> [UInt8] {
        let blocks = blockCount[version - 1]
        let ecc = eccPerBlock[version - 1]
        let total = totalCodewords(version: version)
        let shortBlocks = blocks - total % blocks
        let shortData = total / blocks - ecc

        var dataBlocks: [[UInt8]] = []
        var eccBlocks: [[UInt8]] = []
        var cursor = 0
        for index in 0..<blocks {
            let length = shortData + (index < shortBlocks ? 0 : 1)
            let block = Array(data[cursor..<cursor + length])
            cursor += length
            dataBlocks.append(block)
            eccBlocks.append(QRReedSolomon.remainder(of: block, degree: ecc))
        }

        var out: [UInt8] = []
        out.reserveCapacity(total)
        for i in 0...shortData {
            for block in dataBlocks where i < block.count { out.append(block[i]) }
        }
        for i in 0..<ecc {
            for block in eccBlocks { out.append(block[i]) }
        }
        return out
    }

    // MARK: - Format and version information

    /// The 15 bits of format information for level M and `mask`: five data bits
    /// (level M is `00`), ten of BCH(15,5) with generator 0x537, XOR 0x5412.
    public static func formatBits(mask: Int) -> Int {
        let data = (0b00 << 3) | mask
        var remainder = data
        for _ in 0..<10 { remainder = (remainder << 1) ^ ((remainder >> 9) * 0x537) }
        return ((data << 10) | remainder) ^ 0x5412
    }

    /// The 18 bits of version information (versions 7 and up): six of version,
    /// twelve of BCH(18,6) with generator 0x1F25.
    public static func versionBits(version: Int) -> Int {
        var remainder = version
        for _ in 0..<12 { remainder = (remainder << 1) ^ ((remainder >> 11) * 0x1F25) }
        return (version << 12) | remainder
    }

    /// The centres of the alignment patterns on one axis (annex E): always 6
    /// and `size − 7`, the others evenly spaced in between, with an even step.
    static func alignmentPositions(version: Int) -> [Int] {
        guard version > 1 else { return [] }
        let count = version / 7 + 2
        let size = 17 + 4 * version
        let step = version == 32 ? 26
            : (version * 4 + count * 2 + 1) / (count * 2 - 2) * 2
        var out = [6]
        var position = size - 7
        while out.count < count {
            out.insert(position, at: 1)
            position -= step
        }
        return out
    }
}

// MARK: - Reed–Solomon

/// Reed–Solomon over GF(256) with the QR polynomial x⁸+x⁴+x³+x²+1 (0x11D), and
/// a generator whose roots are α⁰…αⁿ⁻¹.
public enum QRReedSolomon {
    /// The product of two field elements: shift-and-add, reduced by 0x11D.
    static func multiply(_ a: UInt8, _ b: UInt8) -> UInt8 {
        var result = 0
        let x = Int(a)
        for bit in stride(from: 7, through: 0, by: -1) {
            result = (result << 1) ^ ((result >> 7) * 0x11D)
            result ^= ((Int(b) >> bit) & 1) * x
        }
        return UInt8(result)
    }

    /// The generator polynomial of degree `degree`, without its leading 1, from
    /// the highest power down.
    static func generator(degree: Int) -> [UInt8] {
        var result = [UInt8](repeating: 0, count: degree)
        result[degree - 1] = 1
        var root: UInt8 = 1
        for _ in 0..<degree {
            for j in 0..<degree {
                result[j] = multiply(result[j], root)
                if j + 1 < degree { result[j] ^= result[j + 1] }
            }
            root = multiply(root, 0x02)
        }
        return result
    }

    /// The `degree` error correction codewords of `data`: the remainder of the
    /// division of data·xⁿ by the generator.
    public static func remainder(of data: [UInt8], degree: Int) -> [UInt8] {
        let divisor = generator(degree: degree)
        var result = [UInt8](repeating: 0, count: degree)
        for byte in data {
            let factor = byte ^ result.removeFirst()
            result.append(0)
            for i in 0..<degree { result[i] ^= multiply(divisor[i], factor) }
        }
        return result
    }
}

// MARK: - Bits

private struct BitBuffer {
    private(set) var bits: [Bool] = []
    var count: Int { bits.count }

    mutating func append(_ value: Int, count: Int) {
        guard count > 0 else { return }
        for i in stride(from: count - 1, through: 0, by: -1) {
            bits.append((value >> i) & 1 == 1)
        }
    }

    var bytes: [UInt8] {
        stride(from: 0, to: bits.count, by: 8).map { start in
            var byte: UInt8 = 0
            for i in 0..<8 where start + i < bits.count && bits[start + i] {
                byte |= 0x80 >> UInt8(i)
            }
            return byte
        }
    }
}

// MARK: - The grid

/// The matrix under construction: the modules, and which of them belong to a
/// function pattern (never masked, never carrying data).
private struct Grid {
    let version: Int
    let size: Int
    var modules: [Bool]
    var isFunction: [Bool]

    init(version: Int) {
        self.version = version
        size = 17 + 4 * version
        modules = Array(repeating: false, count: size * size)
        isFunction = Array(repeating: false, count: size * size)
    }

    func dark(_ x: Int, _ y: Int) -> Bool { modules[y * size + x] }

    mutating func setFunction(_ x: Int, _ y: Int, _ dark: Bool) {
        modules[y * size + x] = dark
        isFunction[y * size + x] = true
    }

    mutating func drawFunctionPatterns() {
        // Timing patterns, overwritten later where finders cross them.
        for i in 0..<size {
            setFunction(6, i, i % 2 == 0)
            setFunction(i, 6, i % 2 == 0)
        }
        drawFinder(3, 3)
        drawFinder(size - 4, 3)
        drawFinder(3, size - 4)

        let positions = QRCode.alignmentPositions(version: version)
        let last = positions.count - 1
        for (i, x) in positions.enumerated() {
            for (j, y) in positions.enumerated() {
                // The three corners taken by the finders.
                if (i == 0 && j == 0) || (i == 0 && j == last) || (i == last && j == 0) { continue }
                drawAlignment(x, y)
            }
        }
        // Reserved now with a dummy mask; the real one is written after masking.
        drawFormat(mask: 0)
        drawVersion()
    }

    /// A finder with its separator: concentric squares, by Chebyshev distance.
    private mutating func drawFinder(_ cx: Int, _ cy: Int) {
        for dy in -4...4 {
            for dx in -4...4 {
                let x = cx + dx, y = cy + dy
                guard (0..<size).contains(x), (0..<size).contains(y) else { continue }
                let distance = max(abs(dx), abs(dy))
                setFunction(x, y, distance != 2 && distance != 4)
            }
        }
    }

    private mutating func drawAlignment(_ cx: Int, _ cy: Int) {
        for dy in -2...2 {
            for dx in -2...2 {
                setFunction(cx + dx, cy + dy, max(abs(dx), abs(dy)) != 1)
            }
        }
    }

    /// The two copies of the format information, and the dark module.
    mutating func drawFormat(mask: Int) {
        let bits = QRCode.formatBits(mask: mask)
        func bit(_ i: Int) -> Bool { (bits >> i) & 1 == 1 }
        // Around the top-left finder.
        for i in 0...5 { setFunction(8, i, bit(i)) }
        setFunction(8, 7, bit(6))
        setFunction(8, 8, bit(7))
        setFunction(7, 8, bit(8))
        for i in 9..<15 { setFunction(14 - i, 8, bit(i)) }
        // Split between the other two finders.
        for i in 0..<8 { setFunction(size - 1 - i, 8, bit(i)) }
        for i in 8..<15 { setFunction(8, size - 15 + i, bit(i)) }
        setFunction(8, size - 8, true)
    }

    private mutating func drawVersion() {
        guard version >= 7 else { return }
        let bits = QRCode.versionBits(version: version)
        for i in 0..<18 {
            let dark = (bits >> i) & 1 == 1
            let a = size - 11 + i % 3, b = i / 3
            setFunction(a, b, dark)
            setFunction(b, a, dark)
        }
    }

    /// The zigzag: two-column strips from the right, alternately upwards and
    /// downwards, skipping the vertical timing column. Leftover modules (the
    /// remainder bits) stay light.
    mutating func placeData(_ codewords: [UInt8]) {
        let totalBits = codewords.count * 8
        var i = 0
        var right = size - 1
        while right >= 1 {
            if right == 6 { right = 5 }
            for vertical in 0..<size {
                for j in 0..<2 {
                    let x = right - j
                    let upward = (right + 1) & 2 == 0
                    let y = upward ? size - 1 - vertical : vertical
                    guard !isFunction[y * size + x], i < totalBits else { continue }
                    modules[y * size + x] = (codewords[i >> 3] >> (7 - UInt8(i & 7))) & 1 == 1
                    i += 1
                }
            }
            right -= 2
        }
    }

    static func maskCondition(_ mask: Int, _ x: Int, _ y: Int) -> Bool {
        switch mask {
        case 0: return (x + y) % 2 == 0
        case 1: return y % 2 == 0
        case 2: return x % 3 == 0
        case 3: return (x + y) % 3 == 0
        case 4: return (x / 3 + y / 2) % 2 == 0
        case 5: return x * y % 2 + x * y % 3 == 0
        case 6: return (x * y % 2 + x * y % 3) % 2 == 0
        default: return ((x + y) % 2 + x * y % 3) % 2 == 0
        }
    }

    /// A copy with `mask` applied to the data modules and its format written.
    func masked(_ mask: Int) -> Grid {
        var copy = self
        for y in 0..<size {
            for x in 0..<size where !isFunction[y * size + x] && Grid.maskCondition(mask, x, y) {
                copy.modules[y * size + x].toggle()
            }
        }
        copy.drawFormat(mask: mask)
        return copy
    }

    // MARK: Penalty (§7.8.3)

    /// The four rules: runs of five or more of a colour (N1 = 3, plus one per
    /// extra module), 2×2 blocks of a colour (N2 = 3), finder-like patterns
    /// 1:1:3:1:1 with four light modules on a side (N3 = 40), and the distance
    /// of the dark proportion from 50 % in steps of 5 % (N4 = 10). The finder
    /// pattern rule counts the area outside the symbol as light, as the
    /// standard's quiet zone makes it.
    var penalty: Int {
        var result = 0
        for line in 0..<size {
            result += linePenalty { dark($0, line) }
            result += linePenalty { dark(line, $0) }
        }
        for y in 0..<size - 1 {
            for x in 0..<size - 1 {
                let color = dark(x, y)
                if color == dark(x + 1, y), color == dark(x, y + 1), color == dark(x + 1, y + 1) {
                    result += 3
                }
            }
        }
        let darkCount = modules.lazy.filter { $0 }.count
        let total = size * size
        let k = (abs(darkCount * 20 - total * 10) + total - 1) / total - 1
        result += k * 10
        return result
    }

    /// Rules 1 and 3 along one row or column.
    private func linePenalty(_ module: (Int) -> Bool) -> Int {
        var result = 0
        var runColor = false
        var runLength = 0
        var history = [Int](repeating: 0, count: 7)

        func addHistory(_ length: Int) {
            var length = length
            if history[0] == 0 { length += size }  // the light border before the first run
            history.removeLast()
            history.insert(length, at: 0)
        }
        func countPatterns() -> Int {
            let n = history[1]
            let core = n > 0 && history[2] == n && history[3] == n * 3
                && history[4] == n && history[5] == n
            return (core && history[0] >= n * 4 && history[6] >= n ? 1 : 0)
                + (core && history[6] >= n * 4 && history[0] >= n ? 1 : 0)
        }

        for i in 0..<size {
            if module(i) == runColor {
                runLength += 1
                if runLength == 5 { result += 3 } else if runLength > 5 { result += 1 }
            } else {
                addHistory(runLength)
                if !runColor { result += countPatterns() * 40 }
                runColor = module(i)
                runLength = 1
            }
        }
        // Close the line as if light modules followed: the quiet zone.
        if runColor {
            addHistory(runLength)
            runLength = 0
        }
        runLength += size
        addHistory(runLength)
        result += countPatterns() * 40
        return result
    }
}
