#if canImport(JavaScriptCore)
  import Foundation
  import Testing

  @testable import Kept

  /// With the scripts' own side as the app has it, in the engine the iPhone runs it with.
  struct CardDeskTests {
    private static let given =
      #"{"cards":[{"id":"SOBA","kind":"もの","name":"そば処","fields":{"分類":"店"}},{"id":"SHOW","kind":"もの","name":"展","fields":{}}],"memories":[{"id":"m1","about":"me","text":"辛いものは苦手"}]}"#
    private func desk(_ longest: Duration = .seconds(5)) throws -> CardDesk {
      let file = URL(filePath: #filePath).appending(
        path: "../../../../../Server/src/turn/cards.mjs"
      )
      .standardized
      return CardDesk(
        script: try String(contentsOf: file, encoding: .utf8), given: Self.given, longest: longest
      ) { $0 == "SOBA" && $1 == "SHOW" ? 187 : nil }
    }

    @Test func runsAScriptOverTheCards() async throws {
      let desk = try desk()
      #expect(await desk.overview()?.contains("もの 2 枚") == true)
      let ran = await desk.run(
        #"const [c] = perula.find({分類: "店"}); return [c.name, await perula.distance("c1", "c2")]"#)
      #expect(ran == .init(isFailed: false, output: #"["そば処",187]"#, changes: []))
      let far = await desk.run(#"return perula.distance("c2", "c1")"#)
      #expect(far.isFailed && far.output.contains("場所の分からない"))
    }
    @Test func goesOnFromTheScriptBefore() async throws {
      let desk = try desk()
      let ran = await desk.run(#"perula.remember({about: "c1", text: "静か"})"#)
      #expect(ran.changes == [.init(does: .remember, id: "new1", about: "SOBA", text: "静か")])
      #expect(await desk.run("return perula.memories().length").output == "2")
    }
    @Test func tellsWhatIsRememberedFromWhatIsChanged() async throws {
      let ran = try await desk().run(
        #"perula.remember({about: "me", text: "x"}); perula.change("c1", {fields: {メモ: "m"}}); perula.change("c2", {fields: {メモ: null}})"#
      )
      #expect(ran.changes == [.init(does: .remember, id: "new1", about: "me", text: "x")])
      #expect(
        ran.edits == [
          .change(.init(id: "SOBA", fields: ["メモ": .words("m")])),
          .change(.init(id: "SHOW", fields: ["メモ": .nothing])),
        ])
    }
    @Test func laysOutWhatIsPointedTo() async throws {
      let desk = try desk()
      let shown = await desk.show(#"{"blocks":[{"type":"cards","ids":["c1"],"fields":["分類"]}]}"#)
      #expect(
        shown
          == .success([
            .cards([.init(id: "SOBA", name: "そば処", facts: [.init(name: "分類", value: .words("店"))])])
          ]))
      guard case .failure(let why) = await desk.show(#"{"blocks":[]}"#) else {
        Issue.record("shown"); return
      }
      #expect(why.why.contains("blocks"))
      guard case .failure = await desk.show("{") else { Issue.record("shown"); return }
    }
    @Test func givesAScriptNothingOfTheApp() async throws {
      let names = ["far", "given", "fetch", "XMLHttpRequest", "WebSocket", "process", "webkit"]
      let ran = try await desk().run("return \(names).filter((name) => name in globalThis)")
      #expect(ran.output == "[]")
      #expect(try await desk().run(#"await import("https://example.com/")"#).isFailed)
    }
    @Test(arguments: ["for (;;);", "await new Promise(() => {})"])
    func leavesAScriptWithoutAnEnd(_ code: String) async throws {
      let desk = try desk(.milliseconds(300))
      let ran = await desk.run(code)
      #expect(ran.isFailed && ran.output.contains("止めました") && ran.changes.isEmpty)
      #expect(await desk.run("return 1").isFailed)
      #expect(await desk.overview() == nil)
    }
  }
#endif
