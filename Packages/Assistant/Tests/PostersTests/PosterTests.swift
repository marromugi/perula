import Foundation
import Testing

@testable import Posters

private let every = Poster.Shape.allCases.flatMap { shape in
  Palette.allCases.flatMap { palette in
    [false, true].map { Poster(shape, palette, isFlipped: $0) }
  }
}
private let calm = Palette.allCases.map { palette in
  var poster = Poster(.sunrise, palette)
  poster.isCalm = true
  return poster
}

private func brightness(_ paint: Paint) -> Double {
  let c = (0..<3).map { index -> Double in
    let v = Double(paint[index])
    return v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4)
  }
  return 0.2126 * c[0] + 0.7152 * c[1] + 0.0722 * c[2]
}

struct Posters {
  /// WCAG's 4.5, where the title and the largest number lie, whatever the shape and the colours.
  @Test(arguments: every + calm, [false, true])
  func wordsCanBeReadOnTheSky(_ poster: Poster, isDark: Bool) {
    let (width, height) = (195, 422)
    let bytes = poster.pixels(width: width, height: height, isDark: isDark)
    let ink = brightness(poster.ink(isDark: isDark))
    var least = Double.infinity
    // Two pixels each way: a letter is wider than a grain.
    for y in stride(from: 12, to: 104, by: 2) {
      for x in stride(from: 16, to: 178, by: 2) {
        var sum = Paint.zero
        for (dx, dy) in [(0, 0), (1, 0), (0, 1), (1, 1)] {
          let at = ((y + dy) * width + x + dx) * 4
          sum += Paint(Float(bytes[at]), Float(bytes[at + 1]), Float(bytes[at + 2]))
        }
        let ground = brightness(sum / 4 / 255)
        least = min(least, (max(ground, ink) + 0.05) / (min(ground, ink) + 0.05))
      }
    }
    #expect(least >= 4.5)
  }

  @Test(arguments: Palette.allCases, [false, true])
  func whatOverlapsIsOneFamily(_ palette: Palette, isDark: Bool) {
    let tones = palette.tones(isDark: isDark)
    // Grey has no hue to speak of.
    let family = [tones.far, tones.back, tones.mass, tones.deep].map(Tone.init)
    let hues = family.filter { $0.chroma > 0.035 }.map(\.hue)
    for a in hues {
      for b in hues { #expect(abs((a - b).remainder(dividingBy: 2 * .pi)) < .pi / 6) }
    }
    for (one, next) in zip(family, family.dropFirst()) {
      #expect(abs(one.lightness - next.lightness) > 0.05)
    }
  }

  @Test func aNameAlwaysHasTheSamePoster() {
    #expect(Poster.usual("旅行") == Poster(.steps, .deepSea, isFlipped: true))
  }
  @Test func namesReachEveryShapeAndPalette() {
    let some = (0..<400).map { Poster.usual("箱\($0)") }
    #expect(Set(some.map(\.shape)).count == Poster.Shape.allCases.count)
    #expect(Set(some.map(\.palette)).count == Palette.allCases.count)
  }

  @Test func aPictureFillsWhatWasAskedFor() {
    let poster = Poster(.gate, .ash)
    let bytes = poster.pixels(width: 30, height: 70, isDark: false)
    #expect(bytes.count == 30 * 70 * 4)
    #expect(stride(from: 3, to: bytes.count, by: 4).allSatisfy { bytes[$0] == 255 })
    #expect(poster.pixels(width: 0, height: 70, isDark: false).isEmpty)
  }
  @Test func flippingTurnsThePictureOver() {
    let sun = { (x: Int, flipped: Bool) in
      let bytes = Poster(.hills, .lake, isFlipped: flipped)
        .pixels(width: 390, height: 500, isDark: false)
      return Int(bytes[(309 * 390 + x) * 4 + 2])
    }
    // The lone point is red, and the sky around it is not.
    #expect(sun(102, false) < 80 && sun(288, false) > 120)
    #expect(sun(288, true) < 80 && sun(102, true) > 120)
  }
}
