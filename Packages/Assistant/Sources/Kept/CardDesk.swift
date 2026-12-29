#if canImport(JavaScriptCore)
  import Foundation
  import JavaScriptCore

  /// Where the scripts Claude writes for one question run. The engine has no network, no files, and nothing of the app
  /// but what it is given here.
  public nonisolated final class CardDesk: @unchecked Sendable {
    public struct Ran: Equatable, Sendable {
      public var isFailed: Bool
      public var output: String
      public var changes: [Remembered.Change]
      public var edits: [CardEdits.Edit] = []
    }
    /// What is remembered and the cards are kept apart here, and told as one by the scripts.
    private enum Did: Decodable {
      case memory(Remembered.Change), card(CardEdits.Edit)
      private enum Key: CodingKey { case does }
      init(from decoder: any Decoder) throws {
        let does = try decoder.container(keyedBy: Key.self).decode(String.self, forKey: .does)
        self =
          Remembered.Change.Does(rawValue: does) == nil
          ? .card(try CardEdits.Edit(from: decoder))
          : .memory(try Remembered.Change(from: decoder))
      }
    }
    private struct Told: Decodable {
      var failed: Bool, output: String, changes: [Did]
    }
    private struct Shown: Decodable { var blocks: [Block]?, failed: String? }

    // Everything of the engine is touched on this queue alone. One whose script has no end is left behind with it.
    private let queue = DispatchQueue(label: "cards", qos: .userInitiated)
    private var context: JSContext?
    private let lock = NSLock()
    private var isStuck = false
    private let longest: Duration

    /// `script` is `cards.mjs`. `distance` is asked with the ids the cards were given with.
    public init(
      script: String, given: String, longest: Duration = .seconds(5),
      distance: @escaping @Sendable (String, String) -> Int?
    ) {
      self.longest = longest
      queue.async { [self] in
        let context = JSContext()
        let far: @convention(block) (String, String) -> Int = { distance($0, $1) ?? -1 }
        context?.setObject(far, forKeyedSubscript: "far" as NSString)
        context?.setObject(given, forKeyedSubscript: "given" as NSString)
        context?.evaluateScript(script.replacing(#/(?m)^export[ ]/#, with: ""))
        context?.evaluateScript(
          """
          const theirs = (() => {
            const ask = far, words = given;
            delete globalThis.far;
            delete globalThis.given;
            const desk = open(JSON.parse(words), (one, other) => {
              const metres = ask(one, other);
              return metres < 0 ? undefined : metres;
            });
            return {
              overview: () => desk.overview(),
              run: (code, done) => void desk.run(code).then((ran) => done(JSON.stringify(ran))),
              show: (input) => JSON.stringify(desk.show(JSON.parse(input))),
            };
          })();
          """)
        self.context = context
      }
    }

    /// Nothing when the cards could not be opened.
    public func overview() async -> String? {
      await ask { theirs, done in
        let told = theirs.invokeMethod("overview", withArguments: [])
        done(told.flatMap { $0.isString ? $0.toString() : nil })
      }
    }
    public func run(_ code: String) async -> Ran {
      let told = await ask { theirs, done in
        let heard: @convention(block) (String) -> Void = { done($0) }
        theirs.invokeMethod("run", withArguments: [code, unsafeBitCast(heard, to: AnyObject.self)])
      }
      let ran = told.flatMap { try? JSONDecoder().decode(Told.self, from: Data($0.utf8)) }
      if told != nil, ran == nil {
        return Ran(isFailed: true, output: "誤り: 変えたことを iPhone が読めず、この回の変更は 1 つも残りません", changes: [])
      }
      guard let ran else {
        return Ran(isFailed: true, output: "誤り: 時間がかかりすぎたので止めました。この問いでは、もう run を使えません", changes: [])
      }
      return Ran(
        isFailed: ran.failed, output: ran.output,
        changes: ran.changes.compactMap { if case .memory(let one) = $0 { one } else { nil } },
        edits: ran.changes.compactMap { if case .card(let one) = $0 { one } else { nil } })
    }
    /// The pieces, or why they can't be shown.
    public func show(_ input: String) async -> Result<[Block], Unshown> {
      let told = await ask { theirs, done in
        let told = theirs.invokeMethod("show", withArguments: [input])
        done(told.flatMap { $0.isString ? $0.toString() : nil })
      }
      guard let told, let shown = try? JSONDecoder().decode(Shown.self, from: Data(told.utf8))
      else { return .failure(Unshown(why: "部品を出せませんでした。言葉で答えてください")) }
      return shown.blocks.map { .success($0) } ?? .failure(Unshown(why: shown.failed ?? ""))
    }
    public struct Unshown: Error, Equatable { public var why: String }

    /// Nothing when it takes too long, and from then on.
    private func ask(
      _ what: @escaping @Sendable (JSValue, @escaping @Sendable (String?) -> Void) -> Void
    ) async -> String? {
      guard !lock.withLock({ isStuck }) else { return nil }
      return await withCheckedContinuation { waiting in
        let answer = Once(waiting)
        queue.async { [self] in
          guard let theirs = context?.evaluateScript("theirs"), theirs.isObject else {
            answer.give(nil)
            return
          }
          what(theirs) { answer.give($0) }
        }
        DispatchQueue.global().asyncAfter(deadline: .now() + longest / .seconds(1)) { [self] in
          if answer.give(nil) { lock.withLock { isStuck = true } }
        }
      }
    }
    private final class Once: @unchecked Sendable {
      private let lock = NSLock()
      private var waiting: CheckedContinuation<String?, Never>?
      init(_ waiting: CheckedContinuation<String?, Never>) { self.waiting = waiting }
      /// Whether it was the first.
      @discardableResult func give(_ words: String?) -> Bool {
        let first = lock.withLock {
          defer { waiting = nil }
          return waiting
        }
        first?.resume(returning: words)
        return first != nil
      }
    }
  }
#endif
