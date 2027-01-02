import Foundation
import Testing

@testable import Kept

struct BlockTests {
  @Test func tellsWhatWasFoundOnTheWebWithItsAddress() {
    let design =
      #"{"tables":{"found":{"rows":[{"name":"みなと食堂","why":"席が多い","best":0,"url":"https://a.example.com"}]}},"groups":[]}"#
    #expect(Block.isFound(design))
    #expect(!Block.isFound(#"{"tables":{"r":{"find":{}}},"groups":[]}"#))
    #expect(
      Block.screen(design: design, state: nil).told
        == "[見せた画面: みなと食堂 席が多い https://a.example.com]")
  }

  /// As `cards.mjs` writes them.
  private nonisolated static let written: [(String, Block)] = [
    (#"{"type":"words","text":"ここ"}"#, .words("ここ")),
    (
      #"{"type":"cards","cards":[{"id":"A","name":"麺屋","facts":[{"name":"費用","value":{"額":1200.5,"通貨":"JPY"}},{"name":"人","value":["ケン",null]},{"name":"席","value":8},{"name":"行った","value":true}]}]}"#,
      .cards([
        .init(
          id: "A", name: "麺屋",
          facts: [
            .init(name: "費用", value: .money(1200.5, "JPY")),
            .init(name: "人", value: .list([.words("ケン"), .nothing])),
            .init(name: "席", value: .number(8)), .init(name: "行った", value: .flag(true)),
          ])
      ])
    ),
    (
      #"{"type":"times","items":[{"at":"9:05","label":"出発","note":"駅"},{"at":"10:00","label":"着く"}]}"#,
      .times([.init(at: "9:05", label: "出発", note: "駅"), .init(at: "10:00", label: "着く")])
    ),
    (
      #"{"type":"bars","items":[{"label":"宿","value":12.5}],"unit":"円"}"#,
      .bars([.init(label: "宿", value: 12.5)], unit: "円")
    ),
    (
      #"{"type":"bars","items":[{"label":"宿","value":0}]}"#,
      .bars([.init(label: "宿", value: 0)], unit: nil)
    ),
    (
      #"{"type":"map","stops":[{"id":"A","name":"駅"}],"by":"walk"}"#,
      .map([.init(id: "A", name: "駅")], by: .walk)
    ),
    (#"{"type":"map","stops":[]}"#, .map([], by: nil)),
    (#"{"type":"screen","design":"{}"}"#, .screen(design: "{}", state: nil)),
    (#"{"type":"screen","design":"{}","state":"[]"}"#, .screen(design: "{}", state: "[]")),
    (#"{"type":"pockets"}"#, .pockets(nil)),
    (
      #"{"type":"pockets","pockets":[{"id":"A","name":"旅行","facts":[]}]}"#,
      .pockets([.init(id: "A", name: "旅行", facts: [])])
    ),
    (#"{"type":"check","items":["傘"]}"#, .check(["傘"], ticked: [])),
    (#"{"type":"check","items":["傘","本"],"ticked":[1]}"#, .check(["傘", "本"], ticked: [1])),
    (#"{"type":"choice","options":["a","b"]}"#, .choice(["a", "b"])),
    (
      #"{"type":"forms","forms":[{"id":"f","name":"x","when":"y"}]}"#,
      .forms([.init(id: "f", name: "x", when: "y")])
    ),
    (
      #"{"type":"memories","memories":[{"id":"m","text":"x","of":null},{"id":"n","text":"y","of":"麺屋"}]}"#,
      .memories([.init(id: "m", text: "x"), .init(id: "n", text: "y", of: "麺屋")])
    ),
  ]
  @Test(arguments: written.indices) func isReadAsTheScriptsWriteItAndKept(_ index: Int) throws {
    let (text, block) = Self.written[index]
    #expect(try JSONDecoder().decode(Block.self, from: Data(text.utf8)) == block)
    #expect(try JSONDecoder().decode(Block.self, from: JSONEncoder().encode(block)) == block)
  }

  /// A talk with a piece this version doesn't know can still be opened.
  @Test func readsANewerPieceAsOneItDoesNotKnow() throws {
    let block = try JSONDecoder().decode(
      Block.self, from: Data(#"{"type":"hologram","at":1}"#.utf8))
    #expect(block == .unknown && block.told.isEmpty)
    #expect(try JSONDecoder().decode(Block.self, from: JSONEncoder().encode(block)) == .unknown)
  }

  @Test func staysInATalk() throws {
    var talk = KeptTalk()
    talk.messages = [.init(id: 1, kind: .answer([.block(.words("ここ")), .words("x")]))]
    let back = try JSONDecoder().decode(KeptTalk.self, from: JSONEncoder().encode(talk))
    guard case .answer(let bits) = back.messages[0].kind, case .block(let block) = bits[0] else {
      Issue.record("no block"); return
    }
    #expect(block == .words("ここ"))
  }

  /// As the first version with pieces wrote it.
  @Test func readsAPieceInATalkThatWasKept() throws {
    let kept =
      #"{"numbers":[],"earlier":[],"at":788000000,"messages":[{"id":0,"kind":{"answer":{"_0":[{"block":{"_0":{"type":"memories","memories":[{"id":"a","text":"y","was":"x"}]}}}]}}}]}"#
    let talk = try JSONDecoder().decode(KeptTalk.self, from: Data(kept.utf8))
    guard case .answer(let bits) = talk.messages[0].kind, case .block(let block) = bits[0] else {
      Issue.record("no block"); return
    }
    #expect(block == .memories([.init(id: "a", text: "y", was: "x")]))
  }

  @Test func tellsALargeAmountWithoutMarksInIt() {
    #expect(Block.bars([.init(label: "宿", value: 1200)], unit: "円").told == "[見せた量: 宿 1200円]")
  }

  @Test func tellsClaudeWhatWasSeen() {
    let told = Self.written.map(\.1.told)
    #expect(
      told == [
        "ここ", "[見せたカード: 麺屋]", "[見せた流れ: 9:05 出発、10:00 着く]", "[見せた量: 宿 12.5円]", "[見せた量: 宿 0]",
        "[見せた地図(歩きで回る順): 駅]", "[見せた地図: ]", "[見せた画面: ]", "[見せた画面: ]", "[見せたポケット: 全部]",
        "[見せたポケット: 旅行]", "[見せた一覧: 傘]",
        "[見せた一覧: 傘、本(済み)]", "[選んでもらうもの: a、b]", "[見せた、残してある見せ方: x]",
        "[見せた、覚えていること: x、y]",
      ])
  }

  /// A piece that is not known leaves no line of its own.
  @Test func tellsNothingOfAPieceItDoesNotKnow() {
    var talk = KeptTalk()
    talk.messages = [
      .init(id: 0, kind: .said("どこ", about: nil)),
      .init(id: 1, kind: .answer([.words("ここ"), .block(.unknown), .words("だよ")])),
      .init(id: 2, kind: .said("いま", about: nil)),
    ]
    #expect(talk.answered { $0 }.map(\.answer) == ["ここ\nだよ"])
  }

  /// Only what was answered goes along, and an older answer in its words alone.
  @Test func tellsWhatWasAnsweredBefore() {
    var talk = KeptTalk()
    let kinds: [KeptTalk.Message.Kind] = [
      .answer([.words("はじめに")]), .said("どこ？", about: "旅行"), .note("だめ", nil),
      .said("どこ", about: nil),
      .found([]), .answer([.words("{#1.name}"), .lost, .block(.choice(["a", "b"]))]),
      .answer([.words("続き")]), .said("それで", about: nil), .answer([.drawing]),
      .said("旅行は？", about: "春"), .answer([.words("いいね")]), .said("いま", about: nil),
    ]
    talk.messages = kinds.enumerated().map { .init(id: $0, kind: $1) }
    let told = talk.answered { $0.replacing("{#1.name}", with: "川辺") }
    #expect(told.map(\.said) == ["どこ", "「春」について: 旅行は？"])
    #expect(told.map(\.answer) == ["川辺\n[選んでもらうもの: a、b]", "いいね"])
  }

  @Test func aPartWithAnAmountAloneIsNoMoney() throws {
    let text = #"[{"名前":"ラーメン","額":980},{"カード":"A"},{"カード":null}]"#
    #expect(
      try JSONDecoder().decode([Worth].self, from: Data(text.utf8)) == [
        .parts(["名前": .words("ラーメン"), "額": .number(980)]), .card("A"),
        .parts(["カード": .nothing]),
      ])
  }

  @Test func tellsWhichPlacesWereOnTheMap() throws {
    let stops = [Block.Stop(id: "A", name: "駅"), .init(id: "B", name: "ホール", at: "10:05")]
    #expect(Block.map(stops, by: nil).told == "[見せた地図: 駅、10:05 ホール]")
    #expect(Block.map(stops, by: .transit).told == "[見せた地図(電車やバスで回る順): 駅、10:05 ホール]")
    // A way from a newer version is no reason to lose the map.
    let newer = #"{"type":"map","stops":[{"id":"A","name":"駅"}],"by":"boat"}"#
    #expect(
      try JSONDecoder().decode(Block.self, from: Data(newer.utf8)) == .map([stops[0]], by: nil))
  }
  @Test func goesThroughAllOfThemInOrder() {
    let all = [1.5, 2, 3].map { Position(latitude: 35, longitude: $0) }
    #expect(
      Block.Way.car.page(through: all)?.absoluteString
        == "https://maps.apple.com/directions?source=35.0,1.5&waypoint=35.0,2.0&destination=35.0,3.0&mode=driving"
    )
    #expect(Block.Way.walk.page(through: [all[0]]) == nil)
  }
}
