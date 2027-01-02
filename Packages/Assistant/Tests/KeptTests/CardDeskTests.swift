#if canImport(JavaScriptCore)
  import Foundation
  import JavaScriptCore
  import Testing

  @testable import Kept

  /// With the scripts' own side as the app has it, in the engine the iPhone runs it with.
  struct CardDeskTests {
    private static let given =
      #"{"cards":[{"id":"SOBA","kind":"もの","name":"そば処","fields":{"分類":"店"}},{"id":"SHOW","kind":"もの","name":"展","fields":{}}],"memories":[{"id":"m1","about":"me","text":"辛いものは苦手"}]}"#
    private static func script() throws -> DeskScript {
      let read = { (name: String) in
        let file = URL(filePath: #filePath).appending(path: "../../../../../Server/src/\(name).mjs")
        return try String(contentsOf: file.standardized, encoding: .utf8)
      }
      return DeskScript(
        cards: try read("turn/cards"), engine: try read("tool/engine"),
        screens: try read("turn/screens"))
    }
    private func desk(_ longest: Duration = .seconds(5)) throws -> CardDesk {
      return CardDesk(
        script: try Self.script(), given: Self.given, longest: longest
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
    @Test func drawsAScreenAndKeepsWhatIsSetInIt() async throws {
      let shown = try await desk().show(
        #"{"blocks":[{"type":"screen","tables":{"r":{}},"state":{"n":{"start":2}},"groups":[{"title":"店","children":[{"t":"number","value":"{len(r) * $n}"},{"t":"slider","bind":"n","min":0,"max":9}]}]}]}"#
      ).get().blocks
      guard case .screen(let design, nil)? = shown.first else {
        Issue.record("\(shown)")
        return
      }
      let context = try #require(JSContext())
      context.evaluateScript(try Self.script().drawing)
      let call = { (name: String, given: [Any]) in
        context.objectForKeyedSubscript(name)?.call(withArguments: given)?.toString() ?? ""
      }
      #expect(call("open", [Self.given, design]).contains(#""text":"4""#))
      #expect(call("press", ["n", "", 5]).contains(#""text":"10""#))
      let left = call("left", [])
      #expect(call("open", [Self.given, design, left]).contains(#""text":"10""#))
      #expect(Block.screen(design: design, state: left).told == "[見せた画面: 店。本人が決めた値: n=5]")
    }
    @Test func worksOutTheNumberAtTheHeadOfAPocket() throws {
      let context = try #require(JSContext())
      context.evaluateScript(try Self.script().counting)
      let kept =
        #"{"label":"店","tables":{"r":{"take":{"kind":"分類"}}},"value":"count(i in r, i.kind == '店')","how":"店を数える"}"#
      let told = context.objectForKeyedSubscript("count")?
        .call(withArguments: [Self.given, kept, "2027-01-02"])?.toString()
      let tally = try #require(Tally(told: told ?? ""))
      #expect([tally.text, tally.unit] == ["1", ""])
      #expect(tally.counted == ["SOBA"] && tally.lacking == ["SHOW"])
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
          == .success(
            .init(
              blocks: [
                .cards([
                  .init(id: "SOBA", name: "そば処", facts: [.init(name: "分類", value: .words("店"))])
                ])
              ], changes: [])))
      guard case .failure(let why) = await desk.show(#"{"blocks":[]}"#) else {
        Issue.record("shown"); return
      }
      #expect(why.why.contains("blocks"))
      guard case .failure = await desk.show("{") else { Issue.record("shown"); return }
    }
    @Test func keepsTheLookOfAScreenAndFillsItAgain() async throws {
      let drawn = try await desk().show(
        #"{"blocks":[{"type":"screen","keep":{"name":"一覧","when":"並べる時"},"tables":{"p":{"rows":[{"name":"白い皿"}]}},"groups":[{"children":[{"t":"list","of":"p","as":"i","child":{"t":"text","text":"{i.name}"}}]}]}]}"#
      ).get()
      let form = try #require(drawn.changes.first)
      #expect(form.does == .keepForm && form.design?.contains("白い皿") == false)
      #expect(drawn.blocks.last == .forms([.init(id: form.id, name: "一覧", when: "並べる時")]))

      var doings = Doings(Remembered())
      doings.take(drawn.changes)
      let kept = doings.after.forms
      #expect(
        doings.show(drawn.blocks).last
          == .forms([.init(id: kept[0].id, name: "一覧", when: "並べる時")]))
      var telling = Telling(
        Carried([], ProjectsFile(), NotebooksFile(), [], [], me: "a"), [],
        permits: Permits { _ in true })
      telling.tell(kept)
      let next = CardDesk(script: try Self.script(), given: telling.given) { _, _ in nil }
      let again = try await next.show(
        #"{"blocks":[{"type":"form","id":"f1","tables":{"p":{"rows":[{"name":"青い皿"}]}}}]}"#
      ).get()
      guard case .screen(let design, nil)? = again.blocks.first else {
        Issue.record("\(again)")
        return
      }
      #expect(design.contains("青い皿") && again.changes.isEmpty)
      let ran = await next.run(#"perula.dropForm("f1")"#)
      #expect(ran.changes == [.init(does: .dropForm, id: kept[0].id)])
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
