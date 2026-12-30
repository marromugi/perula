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

  @Test func laysAScreenOnceAndTheNewestFirst() throws {
    var file = PocketsFile()
    file.lay("a", nil, in: "x")
    file.lay("b", nil, in: "x")
    file.lay("a", "1", in: "x")
    #expect(file.screens["x"]?.map(\.design) == ["a", "b"])
    #expect(file.screens["x"]?.map(\.state) == ["1", nil])
    let last = try #require(file.screens["x"]?.last?.id)
    file.raise(last, in: "x")
    file.hold("2", of: last, in: "x")
    #expect(file.screens["x"]?.map(\.design) == ["b", "a"])
    #expect(file.screens["x"]?.first?.state == "2")
    let read = try JSONDecoder().decode(PocketsFile.self, from: JSONEncoder().encode(file))
    #expect(read == file)
  }
  @Test func leavesNothingOfAScreenTakenOffOrAPocketThatIsGone() throws {
    var file = PocketsFile(looks: ["y": .usual("本")])
    file.lay("a", nil, in: "x")
    file.lay("a", nil, in: "y")
    file.takeOff(try #require(file.screens["x"]?.first?.id), in: "x")
    file.forget("y")
    #expect(file == PocketsFile())
  }
  @Test func bringsItsScreensUnderTheNewName() {
    var file = PocketsFile()
    file.lay("a", nil, in: "shelf:本")
    file.follow("shelf:本", to: "shelf:小説")
    #expect(file.screens["shelf:小説"]?.map(\.design) == ["a"])
    #expect(file.screens["shelf:本"] == nil)
  }

  @Test func showsTheFourOpenedLastInTheOrderTheyStandIn() {
    let ids = ["a", "b", "c", "d", "e", "f"]
    var file = PocketsFile()
    #expect(file.split(ids) == (["a", "b", "c", "d"], ["e", "f"]))
    file.opened = ["f": Date(timeIntervalSince1970: 2), "c": Date(timeIntervalSince1970: 1)]
    #expect(file.split(ids) == (["a", "b", "c", "f"], ["d", "e"]))
  }
  @Test func hidesNothingWhenOnlyOneWouldBeHidden() {
    let ids = ["a", "b", "c", "d", "e"]
    #expect(PocketsFile().split(ids) == (ids, []))
    #expect(PocketsFile().split([]) == ([], []))
  }
  @Test func keepsWhenAPocketWasOpenedUntilItIsGone() throws {
    let day = Date(timeIntervalSince1970: 1)
    var file = PocketsFile(opened: ["shelf:本": day])
    #expect(try JSONDecoder().decode(PocketsFile.self, from: JSONEncoder().encode(file)) == file)
    file.follow("shelf:本", to: "shelf:小説")
    #expect(file.opened == ["shelf:小説": day])
    file.forget("shelf:小説")
    #expect(file == PocketsFile())
  }

  @Test func thePartsStandAsThePersonLaidThem() {
    var lay = PocketLay()
    let some: Set<PocketPart> = [.date, .album, .map]
    #expect(lay.parts(having: some) == [.date, .album])
    lay.raise(.album, having: some)
    #expect(lay.parts(having: some) == [.album, .date])
    // What came to be since is seen, and what was taken off is not.
    lay.takeOff(.date)
    #expect(lay.parts(having: some.union([.notes])) == [.album, .notes])
    lay.add(.map, having: some)
    lay.add(.date, having: some)
    #expect(lay.parts(having: some) == [.album, .map, .date])
  }

  @Test func aPartOfANewerVersionStays() {
    var lay = PocketLay(order: ["wall", "album"])
    lay.raise(.album, having: [.album, .date])
    #expect(lay.order.contains("wall") && lay.parts(having: [.album]) == [.album])
  }

  @Test func theAlbumFillsTheShorterColumn() {
    #expect(Album.columns([3, 1, 1, 2]) == [[0], [1, 2, 3]] && Album.columns([]) == [[], []])
  }
}
