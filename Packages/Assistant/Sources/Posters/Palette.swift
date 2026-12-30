import Foundation

/// Red, green and blue as a screen takes them, 0…1.
public typealias Paint = SIMD3<Float>

/// Colours by what they do, not in a row. All that overlaps is a tone of `mass`; only `point` may have a hue of its own.
public enum Palette: String, CaseIterable, Sendable {
  case street, lake, nightRoad, deepSea, leaves, mustard, red, violet, ash, desert, mint, cocoa

  struct Tones: Equatable {
    var sky, light, mass, deep, point, ink: Paint
    /// Of `mass`, going back towards how light the sky is.
    var back, far: Paint

    fileprivate init(_ hex: [UInt32], isDark: Bool) {
      let c = hex.map(Paint.init(hex:))
      (sky, light, mass, deep, point, ink) = (c[0], c[1], c[2], c[3], c[4], c[5])
      let (air, own) = (Tone(c[0]), Tone(c[2]))
      let around = (air.hue - own.hue).remainder(dividingBy: 2 * .pi)
      let turn = min(max(around, -Tone.nudge), Tone.nudge)
      func towardsSky(_ part: Double, chroma: Double, turn: Double) -> Paint {
        Tone(
          lightness: own.lightness + (air.lightness - own.lightness) * part,
          chroma: own.chroma * chroma, hue: own.hue + turn
        ).paint
      }
      back = towardsSky(isDark ? 0.25 : 0.27, chroma: 0.88, turn: turn / 2)
      far = towardsSky(isDark ? 0.5 : 0.55, chroma: 0.72, turn: turn)
    }
  }

  func tones(isDark: Bool) -> Tones { Tones(isDark ? hexes.dark : hexes.light, isDark: isDark) }

  /// Sky, light, mass, deep, point, ink.
  private var hexes: (light: [UInt32], dark: [UInt32]) {
    switch self {
    case .street:
      (
        [0xEFA79A, 0xF6D3BD, 0x3F8571, 0x1D4A43, 0xFBF1DD, 0x14312F],
        [0x163732, 0x1F4A43, 0x4F9A83, 0x0C211F, 0xF0A091, 0xFBEEDD]
      )
    case .lake:
      (
        [0xF4C4A8, 0xF8DFC8, 0x4A7D95, 0x1F4557, 0xE0532F, 0x14303B],
        [0x15303F, 0x1E4256, 0x5D93AA, 0x0B1C26, 0xF0805A, 0xFBEEDD]
      )
    case .nightRoad:
      (
        [0xA9CCC6, 0xD3E3D8, 0x1F6F78, 0x103F48, 0xE6A52E, 0x0F3038],
        [0x0C3540, 0x114753, 0x3A8D95, 0x061C22, 0xF4BF5A, 0xFDF0D8]
      )
    case .deepSea:
      (
        [0xB3CFDD, 0xD9E7EC, 0x3B7EA8, 0x173F66, 0xFBFAF3, 0x102C47],
        [0x0F2740, 0x18395A, 0x3F87B5, 0x091A2C, 0xCFEAF0, 0xEEF6F7]
      )
    case .leaves:
      (
        [0xCBD6A6, 0xE6EBCD, 0x6B9150, 0x2C5137, 0xF3DC55, 0x1A3524],
        [0x1B3527, 0x27483A, 0x7FA85C, 0x0D1F16, 0xF0E27A, 0xF4F3DC]
      )
    case .mustard:
      (
        [0xE4B740, 0xF1D584, 0x4A4740, 0x1F1E1C, 0xFDF6E4, 0x1F1C14],
        [0x24221F, 0x37342E, 0xD8A92F, 0x3A2C0C, 0xFBF2DC, 0xFBF2DC]
      )
    case .red:
      (
        [0xEEE0CD, 0xF8F0E4, 0xC5302F, 0x5E1619, 0x1D1A1C, 0x3A1016],
        [0x3F1019, 0x581A24, 0xCF3D3A, 0x22080D, 0xF7E7CF, 0xFBEEE0]
      )
    case .violet:
      (
        [0xCBBDDB, 0xE6DDEE, 0x77599E, 0x37285A, 0xDFE07A, 0x271B45],
        [0x271C42, 0x382A5C, 0x8C6DB8, 0x150E27, 0xE3E283, 0xF3EDF7]
      )
    case .ash:
      (
        [0xD9D5CA, 0xEEEBE2, 0x7A766D, 0x2B2A28, 0xCF2F2A, 0x232220],
        [0x242321, 0x363431, 0x8F8A80, 0x121211, 0xE2483C, 0xF3F0E8]
      )
    case .desert:
      (
        [0xE5C3A0, 0xF3DFC6, 0xB5583A, 0x592A22, 0xFDF3E2, 0x3C1B16],
        [0x3B1D18, 0x522B23, 0xC06A48, 0x200E0C, 0xF5DCB4, 0xFAEADB]
      )
    case .mint:
      (
        [0xB4DCCB, 0xDBEFE2, 0x4D629C, 0x2A3C6E, 0xEE8F9F, 0x1C2A50],
        [0x1A2850, 0x26376A, 0x6A82C4, 0x0E1732, 0x8FDCBD, 0xEFF6EE]
      )
    case .cocoa:
      (
        [0xECC5CA, 0xF8E2E1, 0x8A5449, 0x3A201E, 0x4FA8A0, 0x33191A],
        [0x2F1B1B, 0x452A29, 0xA96A5C, 0x190D0D, 0x7CC9BF, 0xFBEAE8]
      )
    }
  }
}

extension Paint {
  init(hex: UInt32) {
    self.init(
      Float(hex >> 16 & 255) / 255, Float(hex >> 8 & 255) / 255, Float(hex & 255) / 255)
  }
}

/// A colour in OKLCH, where the same step looks the same size whatever the hue.
struct Tone {
  /// How far a tone may lean to the sky's hue, in radians: 8°.
  static let nudge = Double.pi * 8 / 180
  var lightness, chroma, hue: Double

  init(lightness: Double, chroma: Double, hue: Double) {
    (self.lightness, self.chroma, self.hue) = (lightness, chroma, hue)
  }
  init(_ paint: Paint) {
    let c = (0..<3).map { index -> Double in
      let v = Double(paint[index])
      return v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4)
    }
    let l = cbrt(0.4122214708 * c[0] + 0.5363325363 * c[1] + 0.0514459929 * c[2])
    let m = cbrt(0.2119034982 * c[0] + 0.6806995451 * c[1] + 0.1073969566 * c[2])
    let s = cbrt(0.0883024619 * c[0] + 0.2817188376 * c[1] + 0.6299787005 * c[2])
    let a = 1.9779984951 * l - 2.4285922050 * m + 0.4505937099 * s
    let b = 0.0259040371 * l + 0.7827717662 * m - 0.8086757660 * s
    lightness = 0.2104542553 * l + 0.7936177850 * m - 0.0040720468 * s
    (chroma, hue) = (hypot(a, b), atan2(b, a))
  }

  var paint: Paint {
    let (a, b) = (chroma * cos(hue), chroma * sin(hue))
    let l = pow(lightness + 0.3963377774 * a + 0.2158037573 * b, 3)
    let m = pow(lightness - 0.1055613458 * a - 0.0638541728 * b, 3)
    let s = pow(lightness - 0.0894841775 * a - 1.2914855480 * b, 3)
    func screen(_ v: Double) -> Float {
      let v = min(max(v, 0), 1)
      return Float(v <= 0.0031308 ? v * 12.92 : 1.055 * pow(v, 1 / 2.4) - 0.055)
    }
    return Paint(
      screen(4.0767416621 * l - 3.3077115913 * m + 0.2309699292 * s),
      screen(-1.2684380046 * l + 2.6097574011 * m - 0.3413193965 * s),
      screen(-0.0041960863 * l - 0.7034186147 * m + 1.7076147010 * s))
  }
}
