import Foundation
import CoreGraphics
import CoreImage

/// The filters applied to background images.
///
/// Each pipeline implements one of the filters the theme format declares; the
/// default constants can be overridden by the theme's configuration.
public enum ImageFilterIdentifier: String, CaseIterable {
    case overlay
    case blur
    case pixel
    case titillium
    case zurich
    case sketchnote
    case lettersFromSweden
    case contrastSafeDuotone

    /// The identifiers in the theme files are camelCase; the comparison is
    /// case-insensitive.
    public init?(loose raw: String) {
        let needle = raw.lowercased()
        guard let match = Self.allCases.first(where: { $0.rawValue.lowercased() == needle })
        else { return nil }
        self = match
    }
}

/// The filter declared by the theme, with the colours the variant hands it.
public struct ThemeImageFilter {
    public var identifier: ImageFilterIdentifier
    public var configuration: [String: Double]
    /// The background colour of the variant: the base of every tint.
    public var backgroundColor: ColorValue
    /// The explicit tint of the variant (`"filter": "#6200EE"`), when there is one.
    public var tintColor: ColorValue?

    public init(identifier: ImageFilterIdentifier, configuration: [String: Double] = [:],
                backgroundColor: ColorValue, tintColor: ColorValue? = nil) {
        self.identifier = identifier
        self.configuration = configuration
        self.backgroundColor = backgroundColor
        self.tintColor = tintColor
    }

    private var tint: ColorValue { tintColor ?? backgroundColor }
    private func value(_ key: String, _ fallback: Double) -> CGFloat {
        CGFloat(configuration[key] ?? fallback)
    }

    /// `effectScaleFactor` = height of the image / height it is drawn at.
    ///
    /// It is computed as `CIImage.extent.height / targetSize.height` because the
    /// filters work in image space: without this factor a 4000 px photo and an
    /// 800 px one, scaled down to the same slide, would end up with blurs and
    /// pixels of different visual size.
    public static func effectScaleFactor(imageHeight: CGFloat, targetHeight: CGFloat) -> CGFloat {
        guard targetHeight > 0, imageHeight > 0 else { return 1 }
        return imageHeight / targetHeight
    }

    public func apply(to input: CIImage, effectScaleFactor f: CGFloat) -> CIImage {
        switch identifier {
        case .overlay:
            return composite(tint, over: input)

        case .blur:
            // CIAffineClamp → CIGaussianBlur(radius × effectScaleFactor)
            // → CIConstantColorGenerator on top. The base radius comes from the theme.
            let radius = value("blurRadius", 10) * f
            let blurred = input.clampedToExtent()
                .applyingFilter("CIGaussianBlur", parameters: [kCIInputRadiusKey: radius])
                .cropped(to: input.extent)
            return composite(tint, over: blurred)

        case .pixel:
            // scale = effectScaleFactor × 20; α = 0.85 − 0.35 · mean(r,g,b),
            // that is maximumOpacity − (maximumOpacity − minimumOpacity) · brightness.
            let scale = value("pixelScale", 20) * f
            let pixellated = input.applyingFilter("CIPixellate", parameters: [
                kCIInputScaleKey: scale,
                kCIInputCenterKey: CIVector(x: input.extent.midX, y: input.extent.midY),
            ]).cropped(to: input.extent)
            let maximum = value("maximumOpacity", 0.85)
            let minimum = value("minimumOpacity", 0.5)
            let mean = (tint.red + tint.green + tint.blue) / 3
            let alpha = maximum - (maximum - minimum) * mean
            return composite(tint.withAlpha(Double(alpha)), over: pixellated)

        case .titillium:
            // black·0.65 + tint·0.35 and white·0.85 + tint·0.15,
            // handed to CIFalseColor as inputColor0 / inputColor1.
            let dark = ColorValue.black.blended(0.35, with: tint)
            let light = ColorValue.white.blended(0.15, with: tint)
            let duotone = falseColor(input, dark, light)
            return applyOpacityRange(duotone, over: input)

        case .zurich:
            // CIDotScreen(angle 19.1, width 4.6 × scale, sharpness 0.54)
            // followed by the duotone background·0.65 + black·0.35 → background.
            let screened = input.applyingFilter("CIDotScreen", parameters: [
                kCIInputCenterKey: CIVector(x: input.extent.midX, y: input.extent.midY),
                kCIInputAngleKey: value("angle", 19.1),
                kCIInputWidthKey: value("dotWidth", 4.6) * f,
                kCIInputSharpnessKey: value("sharpness", 0.54),
            ]).cropped(to: input.extent)
            let dark = backgroundColor.blended(0.35, with: .black)
            return falseColor(screened, dark, backgroundColor)

        case .sketchnote:
            // A duotone followed by CIVignette(radius 2, intensity 0.64).
            let dark = tintColor ?? backgroundColor.blended(0.35, with: .black)
            let light = ColorValue.white.blended(0.1, with: backgroundColor)
            return falseColor(input, dark, light).applyingFilter("CIVignette", parameters: [
                kCIInputRadiusKey: value("vignetteRadius", 2),
                kCIInputIntensityKey: value("vignetteIntensity", 0.64),
            ]).cropped(to: input.extent)

        case .lettersFromSweden:
            // A flat duotone between the text colour and the background: the
            // first is picked from the brightness of the background.
            let accent = tintColor ?? (backgroundColor.isLight ? .black : .white)
            return falseColor(input, backgroundColor, accent)

        case .contrastSafeDuotone:
            return contrastSafeDuotone(input)
        }
    }

    // MARK: - Pieces

    private func falseColor(_ image: CIImage, _ c0: ColorValue, _ c1: ColorValue) -> CIImage {
        image.applyingFilter("CIFalseColor", parameters: [
            "inputColor0": CIColor(cgColor: c0.opaque.cgColor),
            "inputColor1": CIColor(cgColor: c1.opaque.cgColor),
        ]).cropped(to: image.extent)
    }

    private func composite(_ color: ColorValue, over image: CIImage) -> CIImage {
        CIImage(color: CIColor(cgColor: color.cgColor))
            .cropped(to: image.extent)
            .composited(over: image)
    }

    /// `minimumOpacity` / `maximumOpacity` appear in the `titillium`
    /// configuration of the Inter and Plex themes. The interpolation over the
    /// brightness of the tint is the same one the pixel filter applies.
    private func applyOpacityRange(_ filtered: CIImage, over original: CIImage) -> CIImage {
        guard configuration["minimumOpacity"] != nil || configuration["maximumOpacity"] != nil
        else { return filtered }
        let maximum = value("maximumOpacity", 1)
        let minimum = value("minimumOpacity", 1)
        let mean = (tint.red + tint.green + tint.blue) / 3
        let alpha = max(0, min(1, maximum - (maximum - minimum) * mean))
        guard alpha < 1 else { return filtered }
        let faded = filtered.applyingFilter("CIColorMatrix", parameters: [
            "inputAVector": CIVector(x: 0, y: 0, z: 0, w: alpha),
        ])
        return faded.composited(over: original)
    }

    /// A duotone that raises the blend until the contrast ratio between the two
    /// tints reaches `minimumContrastRatio` (WCAG). `blendFraction` is the
    /// starting point. The parameters come from the Broadside theme.
    private func contrastSafeDuotone(_ input: CIImage) -> CIImage {
        let target = value("minimumContrastRatio", 4.5)
        var fraction = value("blendFraction", 0.35)
        let light = ColorValue.white.blended(0.15, with: tint)
        var dark = ColorValue.black.blended(Double(fraction), with: tint)
        var guard_ = 0
        while contrastRatio(dark, light) < Double(target), fraction > 0.02, guard_ < 40 {
            fraction *= 0.85
            dark = ColorValue.black.blended(Double(fraction), with: tint)
            guard_ += 1
        }
        return falseColor(input, dark, light)
    }

    private func contrastRatio(_ a: ColorValue, _ b: ColorValue) -> Double {
        let la = a.relativeLuminance, lb = b.relativeLuminance
        let hi = max(la, lb), lo = min(la, lb)
        return (hi + 0.05) / (lo + 0.05)
    }
}

/// The modifiers written in the alternative text of an image:
/// `![left vivid saturation(0.9) vignette(-0.4)](photo.jpg)`.
///
/// They are applied in this order: blur → colour controls → exposure →
/// photographic preset → sepia → vignette → sharpen.
public struct ImageModifiers: Equatable, Hashable {
    public enum Preset: String, Equatable, Hashable {
        case blackAndWhite, vivid, noir, chrome, fade
    }

    public var preset: Preset?
    public var saturation: Double?
    public var blur: Double?
    public var contrast: Double?
    public var brightness: Double?
    public var exposure: Double?
    public var vignette: Double?
    public var sepia: Double?
    public var sharpen: Double?
    public var alpha: Double?

    public init() {}

    public var isEmpty: Bool {
        preset == nil && saturation == nil && blur == nil && contrast == nil
            && brightness == nil && exposure == nil && vignette == nil
            && sepia == nil && sharpen == nil
    }

    /// A preset or an explicit control replaces the theme filter.
    public var replacesThemeFilter: Bool { !isEmpty }

    private static func clamp(_ v: Double, _ lo: Double, _ hi: Double) -> CGFloat {
        CGFloat(Swift.max(lo, Swift.min(hi, v)))
    }

    public func apply(to input: CIImage, effectScaleFactor f: CGFloat) -> CIImage {
        var image = input
        let extent = input.extent

        // 1. Blur — radius = value × 40, then cropped to the extent.
        if let blur, blur > 0 {
            image = image.clampedToExtent()
                .applyingFilter("CIGaussianBlur", parameters: [
                    kCIInputRadiusKey: Self.clamp(blur, 0, 1) * 40 * f,
                ])
                .cropped(to: extent)
        }

        // 2. Saturation, contrast, brightness — the `bn` and `vivid` presets are
        //    shortcuts for these three; an explicit value beats the preset.
        var saturationValue: CGFloat? = saturation.map { Self.clamp($0, 0, 2) }
        var contrastValue: CGFloat? = contrast.map { Self.clamp($0, 0, 2) }
        var brightnessValue: CGFloat? = brightness.map { Self.clamp($0, -1, 1) }
        switch preset {
        case .blackAndWhite:
            saturationValue = saturationValue ?? 0
        case .vivid:
            saturationValue = saturationValue ?? 1.35
            contrastValue = contrastValue ?? 1.1
            brightnessValue = brightnessValue ?? 0.02
        default:
            break
        }
        if saturationValue != nil || contrastValue != nil || brightnessValue != nil {
            image = image.applyingFilter("CIColorControls", parameters: [
                kCIInputSaturationKey: saturationValue ?? 1,
                kCIInputContrastKey: contrastValue ?? 1,
                kCIInputBrightnessKey: brightnessValue ?? 0,
            ])
        }

        // 3. Exposure
        if let exposure {
            image = image.applyingFilter("CIExposureAdjust", parameters: [
                kCIInputEVKey: Self.clamp(exposure, -2, 2),
            ])
        }

        // 4. CoreImage photographic presets
        switch preset {
        case .noir: image = image.applyingFilter("CIPhotoEffectNoir")
        case .chrome: image = image.applyingFilter("CIPhotoEffectChrome")
        case .fade: image = image.applyingFilter("CIPhotoEffectFade")
        default: break
        }

        // 5. Sepia
        if let sepia, sepia > 0 {
            image = image.applyingFilter("CISepiaTone", parameters: [
                kCIInputIntensityKey: Self.clamp(sepia, 0, 1),
            ])
        }

        // 6. Vignette. A negative value brightens the edges: the image is
        //    inverted, the vignette applied, and then inverted back.
        if let vignette, vignette != 0 {
            let magnitude = Self.clamp(abs(vignette), 0, 1)
            let parameters: [String: Any] = [
                kCIInputIntensityKey: magnitude * 0.5,
                kCIInputRadiusKey: 0.85 + magnitude * 0.45,
            ]
            if vignette > 0 {
                image = image.applyingFilter("CIVignette", parameters: parameters)
            } else {
                image = image.applyingFilter("CIColorInvert")
                    .applyingFilter("CIVignette", parameters: parameters)
                    .applyingFilter("CIColorInvert")
            }
            image = image.cropped(to: extent)
        }

        // 7. Sharpen
        if let sharpen, sharpen > 0 {
            image = image.applyingFilter("CISharpenLuminance", parameters: [
                kCIInputSharpnessKey: Self.clamp(sharpen, 0, 1) * 1.35,
            ]).cropped(to: extent)
        }

        return image.cropped(to: extent)
    }
}
