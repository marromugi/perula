import Foundation
import Kept
import Testing

struct PassageTests {
  private func spans(_ words: String, isGrowing: Bool = false) -> [Span] {
    guard case .text(let spans)? = Passage.all(in: words, isGrowing: isGrowing).first else {
      return []
    }
    return spans
  }

  @Test(arguments: [
    ("費用は**2,900,000 円〜**だよ", [Span("費用は"), Span("2,900,000 円〜", [.bold]), Span("だよ")]),
    ("*斜め*と __太い__", [Span("斜め", [.italic]), Span("と "), Span("太い", [.bold])]),
    ("~~前の値段~~ 980円", [Span("前の値段", [.struck]), Span(" 980円")]),
    ("`**a**`を打つ", [Span("**a**", [.code]), Span("を打つ")]),
    ("***両方***", [Span("両方", [.bold, .italic])]),
    ("**太い*斜め***", [Span("太い", [.bold]), Span("斜め", [.bold, .italic])]),
    (#"\*そのまま\*"#, [Span("*そのまま*")]),
  ]) func readsWhatIsMarkedInALine(words: String, right: [Span]) {
    #expect(spans(words) == right)
  }

  @Test(arguments: [
    "2*3*4", "snake_case_name", "10~12時", "a * b * c", "**閉じない", "`閉じない", "[名前](あと)",
    "[押す](tel:110)", "5 ** 2",
  ]) func leavesAsItIsWhatIsNotMarked(words: String) {
    #expect(spans(words).map(\.text).joined() == words)
    #expect(spans(words).allSatisfy { $0.styles.isEmpty && $0.link == nil })
  }

  @Test func readsLinks() throws {
    let page = try #require(URL(string: "https://example.com/a_(b)"))
    let plain = try #require(URL(string: "https://example.com/c_d_e"))
    #expect(
      spans("[**店**の案内](https://example.com/a_(b))へ") == [
        Span("店", [.bold], link: page), Span("の案内", link: page), Span("へ"),
      ])
    #expect(
      spans("見て: https://example.com/c_d_eにある") == [
        Span("見て: "), Span("https://example.com/c_d_e", link: plain), Span("にある"),
      ])
    #expect(
      spans("(https://example.com/c_d_e)。") == [
        Span("("), Span("https://example.com/c_d_e", link: plain), Span(")。"),
      ])
  }

  @Test(arguments: [
    ("**太", [Span("太", [.bold])]), ("**太*", [Span("太", [.bold])]), ("値は**", [Span("値は")]),
    ("`let", [Span("let", [.code])]), ("~~前", [Span("前", [.struck])]),
  ]) func showsNoMarkWhileTheWordsStillCome(words: String, right: [Span]) {
    #expect(spans(words, isGrowing: true) == right)
  }

  @Test func keepsLinesAndParts() {
    #expect(
      Passage.all(in: "一行目\n二行目\n\n次") == [.text([Span("一行目\n二行目")]), .text([Span("次")])])
  }

  @Test func readsLists() {
    let words = "順番:\n1. 予約\n   電話で\n2) 支度\n  - 傘\n    - 青い\n  - 本\n- [x] 済み\n- [ ] まだ"
    #expect(
      Passage.all(in: words) == [
        .text([Span("順番:")]), .item(.number(1), depth: 0, [Span("予約"), Span("\n"), Span("電話で")]),
        .item(.number(2), depth: 0, [Span("支度")]), .item(.dot, depth: 1, [Span("傘")]),
        .item(.dot, depth: 2, [Span("青い")]), .item(.dot, depth: 1, [Span("本")]),
        .item(.box(isTicked: true), depth: 0, [Span("済み")]),
        .item(.box(isTicked: false), depth: 0, [Span("まだ")]),
      ])
  }

  @Test func readsHeadingsRulesAndQuotes() {
    #expect(
      Passage.all(in: "## 題\n本文\n---\n> 一つ目\n> - 中\n\n#札") == [
        .heading(2, [Span("題")]), .text([Span("本文")]), .rule,
        .quote([.text([Span("一つ目")]), .item(.dot, depth: 0, [Span("中")])]), .text([Span("#札")]),
      ])
  }

  @Test func readsCodeAsItIs() {
    #expect(
      Passage.all(in: "前\n```swift\nlet a = \"**\"\n\n  # b\n```\n後") == [
        .text([Span("前")]), .code("let a = \"**\"\n\n  # b"), .text([Span("後")]),
      ])
    #expect(Passage.all(in: "```\nまだ", isGrowing: true) == [.code("まだ")])
  }

  @Test func readsTables() {
    let words = "| 店 | 値段 |\n|:--|--:|\n| **あ** | 980円 |\n| い\\|う |\n後"
    #expect(
      Passage.all(in: words) == [
        .table(
          sides: [.leading, .trailing], head: [[Span("店")], [Span("値段")]],
          rows: [[[Span("あ", [.bold])], [Span("980円")]], [[Span("い|う")], []]]),
        .text([Span("後")]),
      ])
    #expect(Passage.all(in: "a | b") == [.text([Span("a | b")])])
  }

  /// Whatever is cut anywhere, no mark that a later part ends is left to be seen.
  @Test func readsEveryBeginningOfAnAnswer() {
    let words = "# 題\n**太い**と`code`と~~前~~\n\n| a | b |\n|---|---|\n| 1 | 2 |\n\n> 引用\n\n```\nx\n```"
    for count in 0...words.count {
      _ = Passage.all(in: String(words.prefix(count)), isGrowing: true)
      _ = Passage.all(in: String(words.prefix(count)))
    }
    for count in 0..."# 題\n**太い**と`code`と~~前~~".count {
      let shown = Passage.all(in: String(words.prefix(count)), isGrowing: true)
      #expect(!"\(shown)".contains("**") && !"\(shown)".contains("`"), "\(count)")
    }
  }
}
