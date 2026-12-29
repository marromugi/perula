import Foundation
import Testing

@testable import Kept

struct PocketTests {
  @Test(arguments: [
    ("冬の旅行", PocketLook.Icon.travel), ("レシート", .paper), ("行きたい所", .place), ("本", .book),
    ("Birthday ideas", .gift), ("春の結婚式", .gift),
  ]) func looksLikeWhatItsNameSays(name: String, icon: PocketLook.Icon) {
    #expect(PocketLook.usual(name).icon == icon)
  }
  @Test func anyOtherNameAlwaysLooksTheSame() {
    #expect(PocketLook.usual("いろいろ") == PocketLook.usual("いろいろ"))
    #expect(PocketLook.usual("いろいろ").icon == .star)
  }

  @Test func keepsWhatWasPickedWhenTheNameChanges() {
    let picked = PocketLook(hue: 6, icon: .music)
    var file = PocketsFile(looks: ["shelf:本": picked])
    #expect(file.look("shelf:本", named: "本") == picked)
    file.follow("shelf:本", to: "shelf:小説")
    #expect(file.look("shelf:小説", named: "小説") == picked)
    #expect(file.look("shelf:本", named: "本") == .usual("本"))
  }

  @Test func readsALookFromALaterBuild() throws {
    let file = try JSONDecoder().decode(
      PocketsFile.self, from: Data(#"{"looks":{"a":{"hue":99,"icon":"rocket"}}}"#.utf8))
    #expect(file.looks["a"] == PocketLook(hue: 0, icon: .star))
  }

  @Test func fillsEveryRowButTheLast() {
    let rows = PocketRows.widths(
      [(100, 1), (100, 3), (150, 1), (500, 1), (90, 1)], in: 300, gap: 10)
    #expect(rows == [[122.5, 167.5], [300], [300], [90]])
  }
  @Test func hasNoRowsForNoCells() {
    #expect(PocketRows.widths([], in: 300, gap: 10).isEmpty)
  }
}
