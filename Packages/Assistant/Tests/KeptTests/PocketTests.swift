import Foundation
import Testing

@testable import Kept

struct PocketTests {
  @Test(arguments: [
    ("冬の旅行", PocketLook.Icon.travel), ("レシート", .paper), ("行きたい所", .place), ("本", .book),
    ("Birthday ideas", .gift), ("春の結婚式", .wedding),
    ("泊まりたい宿", .inn), ("Hotels", .inn), ("ホテルと旅館", .inn), ("自転車", .bicycle), ("家計", .wallet),
    ("家具", .furniture), ("夏に行く海外旅行", .travel),
  ]) func looksLikeWhatItsNameSays(name: String, icon: PocketLook.Icon) {
    #expect(PocketLook.usual(name).icon == icon)
  }
  @Test func anyOtherNameAlwaysLooksTheSame() {
    #expect(PocketLook.usual("いろいろ") == PocketLook.usual("いろいろ"))
    #expect(PocketLook.usual("いろいろ").icon == .star)
  }

  @Test(arguments: ["いろいろ", "日本", "毎日", "Carpets", "Winner", "山田さん"])
  func leavesToClaudeWhatANameDoesNotSay(name: String) {
    #expect(PocketLook.named(name) == nil)
    #expect(PocketsFile().isPlain("a", named: name))
    #expect(!PocketsFile(looks: ["a": .usual(name)]).isPlain("a", named: name))
  }
  @Test func laysOutEachIconOnce() {
    #expect(PocketLook.Group.allCases.flatMap(\.icons) == PocketLook.Icon.allCases)
  }
  /// What the server tells Claude to choose from has to be what the app has.
  @Test func hasTheIconsAndColorsTheServerNames() throws {
    let root = (0..<5).reduce(URL(filePath: #filePath)) { url, _ in url.deletingLastPathComponent()
    }
    let script = try String(
      contentsOf: root.appending(path: "Server/src/turn/cards.mjs"), encoding: .utf8)
    func list(_ name: String, _ end: String) throws -> Substring {
      let start = try #require(script.range(of: "export const \(name) = "))
      let rest = script[start.upperBound...]
      return rest[..<(try #require(rest.range(of: end))).lowerBound]
    }
    let icons = try list("POCKET_ICONS", "};").matches(of: /(?m)^ +(\w+):/).map { String($0.1) }
    let colors = try list("POCKET_COLORS", "]").matches(of: /"(\w+)"/).map { String($0.1) }
    #expect(icons == PocketLook.Icon.allCases.map(\.rawValue))
    #expect(colors == PocketLook.colors && colors.count == PocketLook.hues.count)
  }

  private func read(_ json: String) throws -> CardEdits.Edit {
    try JSONDecoder().decode(CardEdits.Edit.self, from: Data(json.utf8))
  }
  @Test func dressesAPocketAsItIsMade() throws {
    var edits = CardEdits()
    edits.take([
      try read(#"{"does":"add","id":"added 1","kind":"ノート","name":"宿"}"#),
      try read(#"{"does":"dress","id":"added 1","icon":"inn","color":"blue"}"#),
      try read(#"{"does":"dress","id":"added 1","color":"sky"}"#),
    ])
    let id = try #require(edits.made["added 1"]).uuidString
    #expect(edits.dressings == [.init(id: id, icon: .inn, hue: 5)])
    #expect(
      PocketLook(hue: 1, icon: .star).taking(.init(id: id, icon: .inn))
        == PocketLook(hue: 1, icon: .inn))
  }
  @Test(arguments: [#""icon":"rocket""#, #""color":"red""#])
  func refusesALookItDoesNotHave(part: String) {
    #expect(throws: DecodingError.self) { try read(#"{"does":"dress","id":"a",\#(part)}"#) }
  }

  @Test func theLastNumberForTheHeadOfAPocketHolds() throws {
    var edits = CardEdits()
    edits.take([
      try read(#"{"does":"tally","id":"A","tally":"{}"}"#),
      try read(#"{"does":"tally","id":"B","tally":"{}"}"#),
      try read(#"{"does":"tally","id":"A","tally":null}"#),
    ])
    #expect(edits.tallyings == [.init(id: "B", tally: "{}"), .init(id: "A", tally: nil)])
    #expect(!edits.isEmpty && !edits.needsWord(seenIn: []) { _ in false })
  }
  @Test func keepsTheNumberAtTheHeadWithThePocket() throws {
    var file = PocketsFile(tallies: ["shelf:本": "{}"])
    #expect(file.pockets == ["shelf:本"])
    #expect(try JSONDecoder().decode(PocketsFile.self, from: JSONEncoder().encode(file)) == file)
    file.follow("shelf:本", to: "shelf:小説")
    #expect(file.tallies == ["shelf:小説": "{}"])
    let before = file.picked("shelf:小説")
    file.tallies["shelf:小説"] = nil
    let wrote = file.picked("shelf:小説")
    let isBack = file.putBack(before, in: "shelf:小説", wrote: wrote)
    #expect(isBack)
    #expect(file.tallies == ["shelf:小説": "{}"])
    file.forget("shelf:小説")
    #expect(file == PocketsFile())
  }
  @Test func movesTheNumberAtTheHeadAndBack() throws {
    let trip = Project(name: "旅行")
    let files = KeptFiles(
      projects: ProjectsFile(projects: [trip]),
      pockets: PocketsFile(tallies: [trip.id.uuidString: "{}"]))
    let contents = try files.moved { _ in "そのほか" }
    #expect(try KeptFiles(contents).pockets == files.pockets)
  }
  @Test func readsANumberOnlyWhenItCouldBeWorkedOut() {
    let told = #"{"label":"a","text":"1","unit":"","how":"b","counted":["A"],"lacking":[]}"#
    #expect(Tally(told: told)?.counted == ["A"])
    #expect(Tally(told: #"{"failed":"x"}"#) == nil)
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
    file.hold("2", of: last, in: "x")
    #expect(file.screens["x"]?.map(\.state) == ["1", "2"])
    let read = try JSONDecoder().decode(PocketsFile.self, from: JSONEncoder().encode(file))
    #expect(read == file)
  }
  @Test func leavesNothingOfAScreenTakenOffOrAPocketThatIsGone() throws {
    var file = PocketsFile(looks: ["y": .usual("本")])
    file.lay("a", nil, in: "x")
    file.lay("a", nil, in: "y")
    file.lay([], in: "x", having: [])
    #expect(file.screens["x"] == nil)
    file.forget("x")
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

  @Test func smallOnesShareARow() {
    let sizes: [LaidPart.Size] = [.small, .medium, .small, .small, .small, .large]
    let parts = sizes.enumerated().map { LaidPart(id: "\($0)", part: "album", size: $1.rawValue) }
    #expect(parts.rows.map { $0.map(\.id) } == [["0"], ["1"], ["2", "3"], ["4"], ["5"]])
  }

  @Test func thePageIsOneListOfPartsAndScreens() throws {
    let having: Set<PocketPart> = [.date, .album, .map]
    var file = PocketsFile(lays: ["x": PocketLay(order: ["album"])])
    file.lay("a", nil, in: "x")
    let screen = try #require(file.screens["x"]?.first?.id.uuidString)
    #expect(file.page("x", having: having).map(\.id) == [screen, "album", "date"])
    #expect(file.more("x", having: having) == [.map])

    let before = file.picked("x")
    let value = LaidPart(id: "v", card: "c", label: "l", part: LaidPart.value, size: "large")
    let wall = LaidPart(id: "w", part: "wall")
    file.lay(
      [LaidPart(.album, .large), value, wall, LaidPart(.album)], in: "x", having: having)
    #expect(file.page("x", having: having).map(\.id) == ["album", "v"])
    #expect(file.page("x", having: having).first?.drawn == .large)
    #expect(file.screens["x"] == nil && file.more("x", having: having) == [.date, .map])
    // What came to be since is seen below, a new screen above, and what was taken off is not.
    #expect(file.page("x", having: having.union([.notes])).map(\.id) == ["album", "v", "notes"])
    let wrote = file.picked("x")
    file.lay("b", nil, in: "x")
    #expect(file.page("x", having: having).first?.part == LaidPart.screen)
    let later = file
    let isBack = file.putBack(before, in: "x", wrote: wrote)
    #expect(!isBack && file == later)
    let now = file.picked("x"), isBackNow = file.putBack(before, in: "x", wrote: now)
    #expect(isBackNow)
    #expect(file.page("x", having: having).map(\.id) == [screen, "album", "date"])
  }
  @Test func whatIsNotThereNowKeepsItsPlace() {
    var file = PocketsFile()
    file.lay([LaidPart(.notes), LaidPart(.album)], in: "x", having: [.notes, .album])
    file.lay([LaidPart(.album, .small)], in: "x", having: [.album])
    #expect(file.page("x", having: [.notes, .album]).map(\.id) == ["album", "notes"])
  }

  @Test func theAlbumFillsTheShorterColumn() {
    #expect(Album.columns([3, 1, 1, 2]) == [[0], [1, 2, 3]] && Album.columns([]) == [[], []])
    #expect(Album.columns([1, 2], 1) == [[0, 1]])
  }
}
