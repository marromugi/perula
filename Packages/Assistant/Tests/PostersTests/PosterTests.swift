import Foundation
import Testing

@testable import Posters

struct Posters {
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
