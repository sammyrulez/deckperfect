import Foundation
import CoreGraphics

/// An RGBA colour independent of AppKit, so the renderer stays pure CoreGraphics.
public struct ColorValue: Equatable {
    public var red: CGFloat
    public var green: CGFloat
    public var blue: CGFloat
    public var alpha: CGFloat

    public init(red: CGFloat, green: CGFloat, blue: CGFloat, alpha: CGFloat = 1) {
        self.red = red; self.green = green; self.blue = blue; self.alpha = alpha
    }

    /// Accepts `#rgb`, `#rrggbb`, `#rrggbbaa` and the most common CSS names.
    public init?(_ string: String) {
        var s = string.trimmingCharacters(in: .whitespaces).lowercased()
        if let named = ColorValue.named[s] { self = named; return }
        guard s.hasPrefix("#") else { return nil }
        s.removeFirst()
        if s.count == 3 {
            s = s.map { "\($0)\($0)" }.joined()
        }
        guard s.count == 6 || s.count == 8, let value = UInt64(s, radix: 16) else { return nil }
        if s.count == 6 {
            self.init(red: CGFloat((value >> 16) & 0xFF) / 255,
                      green: CGFloat((value >> 8) & 0xFF) / 255,
                      blue: CGFloat(value & 0xFF) / 255)
        } else {
            self.init(red: CGFloat((value >> 24) & 0xFF) / 255,
                      green: CGFloat((value >> 16) & 0xFF) / 255,
                      blue: CGFloat((value >> 8) & 0xFF) / 255,
                      alpha: CGFloat(value & 0xFF) / 255)
        }
    }

    /// Like `init(_:)`, but also accepts the CSS `rgb()` and `rgba()` forms.
    public init?(css raw: String) {
        let text = raw.trimmingCharacters(in: .whitespaces).lowercased()
        guard text.hasPrefix("rgb") else {
            self.init(text)
            return
        }
        let inner = text.drop { $0 != "(" }.dropFirst().prefix { $0 != ")" }
        let parts = inner.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
        guard parts.count >= 3 else { return nil }
        func channel(_ value: String) -> CGFloat {
            value.hasSuffix("%")
                ? CGFloat(Double(value.dropLast()) ?? 0) / 100
                : CGFloat(Double(value) ?? 0) / 255
        }
        self.init(red: channel(parts[0]), green: channel(parts[1]), blue: channel(parts[2]),
                  alpha: parts.count > 3 ? CGFloat(Double(parts[3]) ?? 1) : 1)
    }

    /// Mixes towards another colour: `amount` 0 keeps this one, 1 gives the other.
    public func blended(with other: ColorValue, amount: CGFloat) -> ColorValue {
        let t = min(max(amount, 0), 1)
        return ColorValue(red: red + (other.red - red) * t,
                          green: green + (other.green - green) * t,
                          blue: blue + (other.blue - blue) * t,
                          alpha: alpha)
    }

    /// The `#rrggbb` notation, to hand the colour to a JavaScript engine.
    public var hexString: String {
        func channel(_ value: CGFloat) -> Int { Int((min(max(value, 0), 1) * 255).rounded()) }
        return String(format: "#%02X%02X%02X", channel(red), channel(green), channel(blue))
    }

    public var cgColor: CGColor {
        CGColor(srgbRed: red, green: green, blue: blue, alpha: alpha)
    }

    public func withAlpha(_ a: CGFloat) -> ColorValue {
        ColorValue(red: red, green: green, blue: blue, alpha: a)
    }

    /// Perceived luminance, used to pick the automatic contrast colours.
    public var luminance: CGFloat {
        0.2126 * red + 0.7152 * green + 0.0722 * blue
    }

    public var isLight: Bool { luminance > 0.55 }

    /// Relative luminance per WCAG 2.1, for contrast ratios.
    public var relativeLuminance: Double {
        func channel(_ c: CGFloat) -> Double {
            let v = Double(c)
            return v <= 0.03928 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * channel(red) + 0.7152 * channel(green) + 0.0722 * channel(blue)
    }

    public var opaque: ColorValue { withAlpha(1) }

    /// `self` blended with `other`: `self · (1 − fraction) + other · fraction`.
    /// These are the semantics of `NSColor.blended(withFraction:of:)`, used to
    /// derive the filter tints from the colour of the variant.
    public func blended(_ fraction: Double, with other: ColorValue) -> ColorValue {
        let f = CGFloat(max(0, min(1, fraction)))
        return ColorValue(red: red * (1 - f) + other.red * f,
                          green: green * (1 - f) + other.green * f,
                          blue: blue * (1 - f) + other.blue * f,
                          alpha: alpha * (1 - f) + other.alpha * f)
    }

    public static let white = ColorValue(red: 1, green: 1, blue: 1)
    public static let black = ColorValue(red: 0, green: 0, blue: 0)

    static let named: [String: ColorValue] = [
        "white": .white, "black": .black,
        "red": ColorValue(red: 1, green: 0, blue: 0),
        "green": ColorValue(red: 0, green: 0.5, blue: 0),
        "blue": ColorValue(red: 0, green: 0, blue: 1),
        "yellow": ColorValue(red: 1, green: 1, blue: 0),
        "orange": ColorValue(red: 1, green: 0.65, blue: 0),
        "gray": ColorValue(red: 0.5, green: 0.5, blue: 0.5),
        "grey": ColorValue(red: 0.5, green: 0.5, blue: 0.5),
        "clear": ColorValue(red: 0, green: 0, blue: 0, alpha: 0),
    ]
}
