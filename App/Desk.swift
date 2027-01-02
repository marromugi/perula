import Assistant
import Foundation
import JavaScriptCore
import Kept

/// What the agent was told to remember, kept on this iPhone.
@Observable final class Memories {
  static let shared = Memories()
  private(set) var kept = Remembered()
  @ObservationIgnored private var isLoaded = false

  init() { load() }
  /// The iPhone may be locked still. Then nothing is written either, so that what is kept is not lost.
  func load() {
    guard !isLoaded else { return }
    switch Safekeeping.shared.read(\.remembered) {
    case .notYet: return
    case .kept(let file): (kept, isLoaded) = (file, true); return
    case .inFile: break
    }
    guard FileManager.default.fileExists(atPath: file("remembered").path) else {
      isLoaded = true; return
    }
    guard let data = try? Data(contentsOf: file("remembered")) else { return }
    do { kept = try JSONDecoder().decode(Remembered.self, from: data) } catch {
      setAside("remembered")
    }
    isLoaded = true
  }
  var isReady: Bool { isLoaded }
  func change(_ change: (inout Remembered) -> Void) {
    guard isLoaded else { return }
    change(&kept); Safekeeping.shared.save(kept, \.remembered, "remembered")
  }
}

/// What the agent reaches on this iPhone while it answers one question.
final class Desk: CardWork {
  let telling: Telling
  private let cards: CardDesk
  private let does: (Doing) -> Void
  private let show: ([Block]) -> Void
  private var doings: Doings
  /// What is to become of the cards, which is done only once the answer is whole.
  private(set) var edits = CardEdits()

  init(
    _ permits: Permits, does: @escaping (Doing) -> Void, show: @escaping ([Block]) -> Void
  ) {
    let telling = Self.telling(permits)
    doings = Doings(Memories.shared.kept)
    (self.telling, self.does, self.show) = (telling, does, show)
    let spots = telling.spots
    cards = CardDesk(script: Self.script, given: telling.given) { spots.distance($0, $1) }
  }

  /// What the person lets be told of what is on this iPhone now.
  /// In a conversation with others, `company` is all of them, and only what each of them sees already is told of.
  static func telling(_ permits: Permits, among company: Set<Companion.ID>? = nil) -> Telling {
    let now = Now.shared
    now.follow()
    let arrivals = now.arrivals.filter { !now.gone.contains($0.id) }
    let known = permits.may(.todos) == true ? Set(arrivals.compactMap(\.event)) : []
    let calendar =
      permits.may(.plans) == true ? Calendars.shared.plansToTell(.now, without: known) : []
    // The places are not told of, so they are not read either.
    let carried = Carried(
      Bag.shared.items, Projects.shared.stored, Notebooks.shared.all, arrivals, [],
      me: "me")
    Memories.shared.load()
    let seen = company.map {
      Sharing.shared.stored.cards(
        seenBy: $0, items: Bag.shared.items, entries: Notebooks.shared.all.entries,
        arrivals: arrivals)
    }
    var telling = Telling(
      carried, Memories.shared.kept.memories, calendar: calendar, permits: permits, among: seen)
    if let contents = Safekeeping.shared.keeper?.contents {
      let homes = Dictionary(
        Bag.shared.items.compactMap { item in
          item.filed.map { (item.id.uuidString, (item.id, $0.project)) }
        }, uniquingKeysWith: { a, _ in a })
      telling.tell(articlesIn: contents, isTheirs: Sharing.shared.isTheirs) { card, memo in
        guard let company else { return true }
        return homes[card].map {
          Sharing.shared.stored.isTold(memo, on: $0.0, in: $0.1, to: company)
        } ?? false
      }
    }
    telling.tell { note, card in
      UUID(uuidString: card).map { Sharing.shared.writer(ofNote: note, on: $0) != nil } ?? false
    }
    // How the person laid their pockets is no one else's.
    if company == nil {
      tellPages(&telling)
      telling.tell(Memories.shared.kept.forms)
    }
    return telling
  }

  private static func tellPages(_ telling: inout Telling) {
    let pockets = Pockets.shared, listed = Safekeeping.shared.keeper?.contents.catalog.reading()
    for project in Projects.shared.all {
      let id = project.id.uuidString, pocket = Pocket(id: id, name: project.name)
      telling.tell(
        [id], shows: pockets.page(pocket), more: pockets.more(pocket),
        tally: pockets.tally(pocket)
      ) {
        listed?.label($0)?.name
      }
    }
    for book in Notebooks.shared.books {
      let id = book.id.uuidString, pocket = Pocket(id: id, name: book.name)
      telling.tell(
        [id], shows: pockets.page(pocket), more: pockets.more(pocket),
        tally: pockets.tally(pocket)
      ) {
        listed?.label($0)?.name
      }
    }
    for group in Bag.shared.groups {
      let pocket = Pocket.shelf(group.name)
      let ids = Bag.shared.loose.filter { $0.group == group.name }.map(\.id.uuidString)
      telling.tell(
        ids, shows: pockets.page(pocket), more: pockets.more(pocket),
        tally: pockets.tally(pocket)
      ) {
        listed?.label($0)?.name
      }
    }
  }

  /// The number at the head of a pocket as of a day. Nothing when it can't be worked out any more.
  static func count(_ tally: String, on day: Date) -> Tally? {
    let js = JSContext()
    js?.evaluateScript(script.counting)
    let given = [
      telling(Sending.shared.permits).given, tally,
      String(KeptItem.moment(day, in: .current).prefix(10)),
    ]
    let told = js?.objectForKeyedSubscript("count")?.call(withArguments: given)
    return told?.toString().flatMap(Tally.init(told:))
  }

  func overview() async -> String? { await cards.overview() }

  func run(_ code: String) async -> (output: String, isFailed: Bool) {
    let ran = await cards.run(code)
    // What was asked is no longer wanted once the person left.
    if !Task.isCancelled {
      doings.take(ran.changes)
      edits.take(ran.edits)
      // Until Claude goes on, the person sees what the script turned out to do.
      if !ran.edits.isEmpty {
        does(Doing(.write))
      } else if ran.changes.contains(where: { [.remember, .forget].contains($0.does) }) {
        does(Doing(.remember))
      }
    }
    return (ran.output, ran.isFailed)
  }
  func show(_ pieces: String) async -> String? {
    switch await cards.show(pieces) {
    case .failure(let unshown): return unshown.why
    case .success(let drawn):
      if !Task.isCancelled {
        doings.take(drawn.changes)
        let shown = doings.show(drawn.blocks)
        keep()
        show(shown)
      }
      return nil
    }
  }

  /// Keeps what was changed. Whoever calls it shows the person what `untold` and `forgotten` tell.
  func keep() { if !doings.isEmpty { Memories.shared.change { $0 = doings.after } } }
  /// What Claude wrote down without showing it.
  func untold() -> [Block.Memory] {
    doings.untold { about in telling.cards.first { $0.id == about }?.name }
  }
  var forgotten: [Remembered.Memory] { doings.forgotten }
  var dropped: [Remembered.Form] { doings.dropped }

  /// The scripts, the same as the server's checks run.
  static let script: DeskScript = {
    func read(_ name: String) -> String {
      guard let file = Bundle.main.url(forResource: name, withExtension: "mjs"),
        let script = try? String(contentsOf: file, encoding: .utf8)
      else { preconditionFailure("The scripts are part of the app") }
      return script
    }
    return DeskScript(
      cards: read("cards"), engine: read("engine"), screens: read("screens"))
  }()
}

/// What the agent reaches when it is called in a conversation with others. It looks, and changes nothing.
final class RoomDesk: CardWork {
  private let cards: CardDesk

  init(_ permits: Permits, among company: Set<Companion.ID>) {
    let telling = Desk.telling(permits, among: company), spots = telling.spots
    cards = CardDesk(script: Desk.script, given: telling.given) { spots.distance($0, $1) }
  }
  func overview() async -> String? { await cards.overview() }
  func run(_ code: String) async -> (output: String, isFailed: Bool) {
    let ran = await cards.run(code)
    guard ran.changes.isEmpty, ran.edits.isEmpty else {
      return ("ほかの人もいる会話では、何も変えられない。覚えることもできない。見て答えるだけにする。", true)
    }
    return (ran.output, ran.isFailed)
  }
  func show(_ pieces: String) async -> String? { "ほかの人もいる会話では、画面を出せない。言葉だけで答える。" }
}
