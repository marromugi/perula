import Foundation

/// The picture behind a pocket: a few large planes and one lone point, drawn from numbers.
public struct Poster: Equatable, Sendable {
  public enum Shape: String, CaseIterable, Sendable {
    case sunrise, hills, rings, wall, gate, steps, sail, water, bridge
  }
  public var shape: Shape
  public var palette: Palette
  public var isFlipped: Bool
  /// Behind one card there is only the sky, and the edge of a sun.
  public var isCalm = false

  public init(_ shape: Shape, _ palette: Palette, isFlipped: Bool = false) {
    (self.shape, self.palette, self.isFlipped) = (shape, palette, isFlipped)
  }

  /// What a pocket of this name has until the person picks another. It is the same each time.
  public static func usual(_ name: String) -> Poster {
    // Swift's own hash changes each time the app starts. This is FNV-1a, with its bits stirred once more.
    var sum = name.utf8.reduce(UInt64(0xCBF2_9CE4_8422_2325)) {
      ($0 ^ UInt64($1)) &* 0x100_0000_01B3
    }
    sum = (sum ^ sum >> 33) &* 0xFF51_AFD7_ED55_8CCD
    sum ^= sum >> 33
    func pick(_ count: Int) -> Int {
      defer { sum /= UInt64(count) }
      return Int(sum % UInt64(count))
    }
    return Poster(
      Shape.allCases[pick(Shape.allCases.count)], Palette.allCases[pick(Palette.allCases.count)],
      isFlipped: pick(2) == 1)
  }

  /// The same sky for one card of the pocket.
  public static func calm(_ name: String) -> Poster {
    var poster = usual(name)
    poster.isCalm = true
    return poster
  }

  /// The plain colour the picture melts into, behind the title and at the end of a scroll.
  public func sky(isDark: Bool) -> Paint { palette.tones(isDark: isDark).sky }
  /// For words laid straight on the sky.
  public func ink(isDark: Bool) -> Paint { palette.tones(isDark: isDark).ink }

  /// Where the figure of every shape ends and its ground begins, from the top of the screen. It goes by the width, as the
  /// picture does.
  public static func ground(width: Double) -> Double { width * 1.226 }

  /// Red, green, blue and a full alpha for each pixel, row by row from the top.
  /// The picture is laid out for a width of 390 points and a taller screen has more ground.
  public func pixels(width: Int, height: Int, isDark: Bool) -> [UInt8] {
    guard width > 0, height > 0 else { return [] }
    let scale = Float(width) / Golden.width
    let tones = palette.tones(isDark: isDark)
    return [UInt8](unsafeUninitializedCapacity: width * height * 4) { bytes, count in
      var at = 0
      for row in 0..<height {
        for column in 0..<width {
          let x = Float(column) / scale
          var spot = Spot(
            x: isFlipped ? Golden.width - x : x, y: Float(row) / scale + Golden.lift,
            scale: scale,
            speck: Self.speck(column, row, 0), color: tones.sky)
          if isCalm { spot.calm(tones) } else { spot.draw(shape, tones) }
          let paper = (Self.speck(column, row, 1) - 0.5) * 16
          let color = (spot.color * 255 + paper).clamped(
            lowerBound: .zero, upperBound: Paint(repeating: 255))
          (bytes[at], bytes[at + 1], bytes[at + 2], bytes[at + 3]) =
            (UInt8(color.x), UInt8(color.y), UInt8(color.z), 255)
          at += 4
        }
      }
      count = at
    }
  }

  /// 0..<1, and the same for the same pixel each time.
  private static func speck(_ x: Int, _ y: Int, _ layer: UInt32) -> Float {
    var h = UInt32(truncatingIfNeeded: x) &* 0x9E37_79B1
    h ^= UInt32(truncatingIfNeeded: y) &* 0x85EB_CA77 &+ layer &* 0xC2B2_AE3D
    h = (h ^ h >> 15) &* 0x2C1B_3C6D
    h = (h ^ h >> 12) &* 0x297A_2D39
    return Float((h ^ h >> 15) >> 8) / 16_777_216
  }
}

/// Every size and place is the height of the screen divided by the golden ratio again and again.
enum Golden {
  static let ratio: Float = 1.618034
  static let width: Float = 390
  static let height: Float = 844
  /// How far the picture is moved up, so that its figure stands between the title and what lies in the pocket.
  static let lift: Float = 60
  static let (s1, s2, s3, s4, s5, s6, s7, s8):
    (
      Float, Float, Float, Float, Float, Float, Float, Float
    ) = (521.6, 322.4, 199.2, 123.1, 76.1, 47.0, 29.1, 18.0)
  static let (left, right) = (width / (ratio * ratio), width / ratio)
  static let (upper, lower) = (s2, s1)
}
