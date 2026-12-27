import Foundation
import Testing

@testable import Kept

struct SplitToolTests {
  private var tables = SplitTool.Tables(
    shop: "みどりスーパー", day: "12月25日", total: 3130,
    items: [
      .init(id: "a", name: "食パン", price: 280), .init(id: "b", name: "牛乳", price: 248),
      .init(id: "c", name: "シャンプー", price: 798), .init(id: "d", name: "ビール", price: 1180),
      .init(id: "e", name: "鶏もも肉", price: 624),
    ], me: "自分", others: ["ゆき"])

  @Test mutating func numbersThoseItIsSplitAmong() {
    tables.add("あお")
    tables.add("あお")
    #expect(tables.people.map(\.id) == ["me", "p1", "p2"])
    #expect(tables.people.map(\.name) == ["自分", "ゆき", "あお"])
  }
  @Test func readsNoWordsAsSomethingToWorkOut() throws {
    let tool = SplitTool.plain(title: "分けてね", notes: ["{total}にも見える"], decide: "決める")
    #expect(tool.contains("\"totalにも見える\"") && !tool.contains("{total}にも"))
  }
  @Test func readsNoTitleNorButtonAsSomethingToWorkOut() {
    let tool = SplitTool.plain(title: "{zz}", notes: [], decide: "{yy}")
    #expect(!tool.contains("{zz}") && !tool.contains("{yy}"))
  }
  /// The notes name who sees the notebook, and Claude is given the screen without them.
  @Test func asksClaudeWithoutSayingWhoSeesTheNotebook() {
    let shown = SplitTool.plain(title: "分けてね", notes: ["あおとケンにも見える"], decide: "決める")
    let asked = SplitTool.asked(title: "分けてね", decide: "決める")
    #expect(shown.contains("あお") && asked.contains("分けてね") && !asked.contains("見える"))
  }
}

#if canImport(JavaScriptCore)
  import JavaScriptCore

  extension SplitToolTests {
    /// With the engine the iPhone draws it with.
    private func draws(_ tool: String, _ tables: SplitTool.Tables, state: String = "null") throws
      -> [String: String]
    {
      let file = URL(filePath: #filePath).appending(
        path: "../../../../../Server/src/tool/engine.mjs"
      )
      .standardized
      let engine = try String(contentsOf: file, encoding: .utf8).replacing(
        /(?m)^export[ ]/, with: "")
      let context = try #require(JSContext())
      context.evaluateScript("const structuredClone = (x) => JSON.parse(JSON.stringify(x));")
      context.evaluateScript(engine)
      let data = String(decoding: try JSONEncoder().encode(tables), as: UTF8.self)
      let drawn = context.evaluateScript(
        """
        (() => { const tool = \(tool), data = \(data), all = begin(tool.state, data);
          for (const [id, who] of Object.entries(\(state) ?? {})) all.who.all[id] = who;
          return work(tool.view, { data, state: all }).children.at(-1); })()
        """)
      #expect(context.exception == nil, "\(context.exception as Any)")
      let button = try #require(drawn?.toDictionary() as? [String: Any])
      #expect(button["ready"] as? Bool == true)
      return try #require(button["does"] as? [String: String])
    }

    @Test mutating func addsUpToTheTotalWhoeverIsIn() throws {
      let tool = SplitTool.plain(title: "分けてね", notes: ["ゆきにも見える"], decide: "決める")
      let before = try #require(SplitTool.untouched(tables))
      struct State: Decodable {
        struct Who: Decodable { let all: [String: [String]] }; let who: Who
      }
      let who = try JSONDecoder().decode(State.self, from: Data(before.utf8)).who.all
      let state = String(decoding: try JSONEncoder().encode(who), as: UTF8.self)
      #expect(try draws(tool, tables)["parts"] == "me=1565、p1=1565")
      #expect(try draws(tool, tables, state: #"{"d":["me"]}"#)["parts"] == "me=2155、p1=975")
      tables.add("あお")
      #expect(try draws(tool, tables, state: state)["parts"] == "me=1565、p1=1565、p2=0")
      let parts = try draws(tool, tables, state: #"{"d":["me"]}"#)["parts"]
      #expect(parts == "me=1830、p1=650、p2=650")
    }
  }
#endif
