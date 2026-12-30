import Foundation

/// One pixel while the planes are laid over it, far ones first. Lengths are in points.
struct Spot {
  let x, y, scale, speck: Float
  var color: Paint

  /// How much of the pixel is covered, by how far inside an edge it lies.
  private func cover(_ inside: Float) -> Float { min(max(inside * scale + 0.5, 0), 1) }
  private func disc(_ cx: Float, _ cy: Float, _ radius: Float) -> Float {
    radius - hypotf(x - cx, y - cy)
  }
  private mutating func lay(_ paint: Paint, _ part: Float) { color += (paint - color) * part }
  /// Shade made of grains. `share` is how many of them there are here.
  private mutating func shade(_ paint: Paint, _ part: Float, _ share: Float, _ strength: Float) {
    if share > speck { lay(paint, part * strength) }
  }
  private mutating func plane(
    _ paint: Paint, _ part: Float, _ grain: Paint, _ share: Float, _ strength: Float
  ) {
    guard part > 0 else { return }
    lay(paint, part)
    shade(grain, part, share, strength)
  }

  mutating func draw(_ shape: Poster.Shape, _ t: Palette.Tones) {
    shade(t.light, 1, min(max((y - 60) / Golden.s1, 0), 1) * 0.75, 0.8)
    // Everything but the lit wall starts below the words.
    if shape != .wall, y < 260 { return }
    switch shape {
    case .sunrise: sunrise(t)
    case .hills: hills(t)
    case .rings: rings(t)
    case .wall: wall(t)
    case .gate: gate(t)
    }
  }

  private var across: Float { x / Golden.width }

  private mutating func sunrise(_ t: Palette.Tones) {
    let (cx, cy, r) = (Golden.right, Golden.lower - Golden.s7 + 4, Golden.s3 + 4)
    plane(
      t.point, cover(disc(cx, cy, r)), t.deep,
      ((y - cy) * 0.6 - (x - cx) * 0.8) / r * 0.75 + 0.02, 0.55)
    let back = y - (Golden.lower - Golden.s6 + 34 * sinf((across - 0.1) * .pi * 0.9))
    plane(t.mass, cover(back), t.deep, back / Golden.s2 + (Golden.left - x) / 780, 0.85)
    let front = y - (Golden.lower + Golden.s4 * (1 - powf(across, 1.6)))
    plane(t.deep, cover(front), t.mass, 0.34 - front / Golden.s3, 0.8)
  }

  private mutating func hills(_ t: Palette.Tones) {
    let far = y - (Golden.lower - Golden.s5 - powf(across, 1.9) * Golden.s3 * 0.8)
    plane(t.far, cover(far), t.light, 0.62 - far / Golden.s3, 0.6)
    lay(t.point, cover(disc(Golden.left - Golden.s6, Golden.upper + Golden.s6, Golden.s6)))
    let middle = y - (Golden.lower + Golden.s6 - powf(1 - across, 2.1) * Golden.s3)
    plane(t.mass, cover(middle), t.deep, across * 0.9 - 0.15 + middle / Golden.s1 * 0.6, 0.85)
    let near = y - (Golden.lower + Golden.s3 * (1 - powf(across, 1.4) * 1.1))
    plane(t.deep, cover(near), t.mass, 0.4 - near / Golden.s4, 0.8)
  }

  private mutating func rings(_ t: Palette.Tones) {
    let (ox, oy) = (Golden.width, Golden.height - Golden.s5)
    lay(
      t.point, cover(disc(Golden.s5 + Golden.s8 / 2, Golden.upper - Golden.s8 / 3, Golden.s7 + 2)))
    let share = 0.95 - atan2f(oy - y, ox - x) / (.pi / 2) * 1.15
    plane(t.far, cover(disc(ox, oy, Golden.s1 - Golden.s7)), t.back, share, 0.6)
    plane(t.back, cover(disc(ox, oy, Golden.s2 + Golden.s5)), t.mass, share, 0.7)
    plane(t.mass, cover(disc(ox, oy, Golden.s2 - Golden.s6)), t.deep, share, 0.75)
    plane(t.deep, cover(disc(ox, oy, Golden.s3 - Golden.s7)), t.mass, share, 0.4)
    plane(t.deep, cover(y - oy), t.mass, 0.3 - (y - oy) / Golden.s5, 0.6)
  }

  private mutating func wall(_ t: Palette.Tones) {
    let along = x - Golden.left, foot = Golden.lower + Golden.s7
    lay(t.light, cover((y - (Golden.upper + Golden.s6 - along * Golden.ratio * 0.9)) * 0.6))
    let top = y - (Golden.lower - Golden.s6 - along / Golden.ratio * 1.12)
    plane(
      t.mass, cover(top) * cover(along), t.deep, top / Golden.s2 * 0.6 + along / 780, 0.9)
    plane(t.light, cover(y - foot - max(along, 0) * 0.32), t.far, 0.3, 0.5)
    let shadow = y - foot - x * 0.75
    plane(t.deep, cover(shadow * 0.8), t.mass, 0.5 - shadow / Golden.s4, 0.6)
    let (cx, cy) = (Golden.left - Golden.s5, Golden.lower - Golden.s6)
    plane(
      t.point, cover(disc(cx, cy, Golden.s6)), t.deep, (y - cy + x - cx) / Golden.s5 * 0.8, 0.5)
  }

  private mutating func gate(_ t: Palette.Tones) {
    let floor = Golden.lower + Golden.s6, cx = Golden.right + Golden.s8 / 2
    let half = Golden.s4 - 4, top = Golden.upper + Golden.s5
    plane(t.light, cover(y - floor), t.mass, (y - Golden.lower) / Golden.s2, 0.6)
    func arch(_ radius: Float, _ cy: Float) -> Float {
      y < cy ? cover(disc(cx, cy, radius)) : cover(radius - abs(x - cx)) * cover(floor - y)
    }
    let inner = half / Golden.ratio
    plane(t.mass, arch(half, top), t.deep, (x - cx) / half * 0.5 + 0.35, 0.8)
    plane(t.deep, arch(inner, top + Golden.s6 - 8), t.mass, 0.28 - (x - cx) / inner * 0.3, 0.8)
    lay(t.point, cover(disc(cx, Golden.lower - Golden.s8, Golden.s6 - 6)) * cover(floor - y))
    let out = y - floor
    let side = (half - abs(x - cx + out * Golden.ratio * 0.62)) / 6 + 0.5
    let shadow = cover(out) * min(max(side, 0), 1)
    lay(t.deep, shadow * 0.92)
    shade(t.light, shadow, out / Golden.s1, 0.5)
  }
}
