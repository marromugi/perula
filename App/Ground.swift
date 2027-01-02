import SwiftUI

/// One pool of pigment: where it lies (0…1 of the screen), how far it reaches, its colour, and how much there is.
struct Pool: Equatable {
  var x, y, size: Double
  var hex: UInt32
  var amount = 1.0
  fileprivate var numbers: [Double] {
    [
      x, y, size, Double(hex >> 16 & 255) / 255, Double(hex >> 8 & 255) / 255,
      Double(hex & 255) / 255, amount,
    ]
  }

  static let warm: [UInt32] = [0xF7B7C9, 0xFFB37A, 0xFFD98A]
  /// Three pools about a point, in the colours of what is there.
  static func about(_ point: UnitPoint, _ colors: [UInt32], _ amount: Double = 1) -> [Pool] {
    let c = colors.count > 2 ? colors : warm
    return [
      Pool(x: point.x - 0.12, y: point.y, size: 0.46, hex: c[0], amount: 1.1 * amount),
      Pool(x: point.x + 0.18, y: point.y + 0.1, size: 0.4, hex: c[1], amount: amount),
      Pool(x: point.x + 0.04, y: point.y - 0.12, size: 0.48, hex: c[2], amount: 0.75 * amount),
    ]
  }
  static let quiet = [
    Pool(x: 0.14, y: 0.16, size: 0.62, hex: warm[0]),
    Pool(x: 0.9, y: 0.06, size: 0.6, hex: warm[1]),
    Pool(x: 0.6, y: 0.36, size: 0.4, hex: warm[2], amount: 0.7),
  ]
  static let bento = [
    Pool(x: 0.1, y: 0, size: 0.4, hex: warm[0], amount: 0.55),
    Pool(x: 0.95, y: 0, size: 0.4, hex: warm[1], amount: 0.55),
    Pool(x: 0.5, y: 0, size: 0.3, hex: warm[2], amount: 0.4),
  ]
  /// Everything draws together where it is thinking.
  static let thinking = [
    Pool(x: 0.12, y: 0.235, size: 0.3, hex: 0xFFB04A, amount: 1.6),
    Pool(x: 0.32, y: 0.2, size: 0.26, hex: 0xF58FA8),
    Pool(x: 0.2, y: 0.31, size: 0.24, hex: 0xFFD98A),
  ]
  /// While someone writes, the colour waits by the words, above the keyboard.
  static func writing(_ colors: [UInt32]) -> [Pool] {
    let c = colors.count > 2 ? colors : warm
    return [
      Pool(x: 0.18, y: 0.62, size: 0.42, hex: c[0], amount: 1.1),
      Pool(x: 0.86, y: 0.6, size: 0.42, hex: c[1]),
      Pool(x: 0.5, y: 0.12, size: 0.3, hex: c[2], amount: 0.5),
    ]
  }
}

nonisolated struct Numbers: VectorArithmetic {
  var values: [Double]
  static let zero = Numbers(values: [])
  private static func join(_ a: Numbers, _ b: Numbers, _ make: (Double, Double) -> Double)
    -> Numbers
  {
    Numbers(
      values: (0..<max(a.values.count, b.values.count)).map {
        make($0 < a.values.count ? a.values[$0] : 0, $0 < b.values.count ? b.values[$0] : 0)
      })
  }
  static func + (a: Numbers, b: Numbers) -> Numbers { join(a, b, +) }
  static func - (a: Numbers, b: Numbers) -> Numbers { join(a, b, -) }
  mutating func scale(by factor: Double) { values = values.map { $0 * factor } }
  var magnitudeSquared: Double { values.reduce(0) { $0 + $1 * $1 } }
}

extension ShapeStyle where Self == Color {
  /// What the living ground thins out into, and so what fades over it.
  static var behind: Color { LivingGround.isGrainy ? .ground : .page }
}

/// Grainy colour that lies where the eye should go, or a plain ground while that is off.
struct LivingGround: View, Animatable {
  static let isGrainy = false
  var numbers: Numbers
  let isResting: Bool
  var animatableData: Numbers {
    get { numbers }
    set { numbers = newValue }
  }
  @Environment(\.accessibilityReduceMotion) private var isStill
  @Environment(\.displayScale) private var scale
  @Environment(\.colorScheme) private var scheme

  init(_ pools: [Pool], isResting: Bool) {
    (numbers, self.isResting) = (Numbers(values: pools.flatMap(\.numbers)), isResting)
  }

  var body: some View {
    Group {
      if Self.isGrainy { grain } else { Color.behind }
    }.ignoresSafeArea().accessibilityHidden(true)
  }
  private var grain: some View {
    TimelineView(.animation(minimumInterval: 1 / 30, paused: isStill || isResting)) { time in
      GeometryReader { screen in
        Rectangle().colorEffect(
          ShaderLibrary.default.grain(
            .float2(screen.size), .float(scale), .float(scheme == .dark ? 1 : 0),
            .float(time.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 1000)),
            .floatArray(numbers.values.map(Float.init))))
      }
    }
  }
}

extension UIImage {
  /// Its three most telling colours, apart from one another.
  var colors: [UInt32] {
    let side = 12
    var pixels = [UInt8](repeating: 0, count: side * side * 4)
    guard let image = cgImage, let space = CGColorSpace(name: CGColorSpace.sRGB),
      let context = CGContext(
        data: &pixels, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4,
        space: space, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
    else { return [] }
    context.interpolationQuality = .medium
    context.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side))
    let all = stride(from: 0, to: pixels.count, by: 4).map {
      [Double(pixels[$0]), Double(pixels[$0 + 1]), Double(pixels[$0 + 2])]
    }
    /// Grey and black make mud of the ground, so what has colour comes first.
    func telling(_ c: [Double]) -> Double {
      let high = c.max() ?? 0, low = c.min() ?? 0; return (high - low) * (0.4 + high / 255)
    }
    func apart(_ a: [Double], _ b: [Double]) -> Double {
      zip(a, b).map { ($0 - $1) * ($0 - $1) }.reduce(0, +).squareRoot()
    }
    var found: [[Double]] = []
    for color in all.sorted(by: { telling($0) > telling($1) })
    where found.count < 3 && telling(color) > 24 && found.allSatisfy({ apart($0, color) > 70 }) {
      found.append(color)
    }
    guard let first = found.first else { return [] }
    while found.count < 3 {
      found.append(first.map { min(255, $0 * (found.count == 1 ? 1.12 : 0.92) + 14) })
    }
    return found.map { c in
      let lift = max(1, 170 / max(c.max() ?? 1, 1))
      return c.reduce(0) { $0 << 8 | UInt32(min(255, $1 * lift)) }
    }
  }
}
