import Assistant
import Cards
import Kept
import MapKit
import SwiftUI

/// An ordinary talk with the companion. Where it was begun decides what it is about; each place keeps its own, on this iPhone.
@Observable final class Chat {
  typealias Bit = KeptTalk.Bit
  typealias Tool = KeptTalk.Tool
  typealias Message = KeptTalk.Message
  /// What a note still offers. Gone once the app is closed.
  struct Offer {
    var undo: (() -> Void)?; var place: Still.Place?;
    var choices: [(words: String, act: () -> Void)] = []
    /// Puts the cards back, and tells whether all of it was.
    var giveBack: (() -> Bool)?
    /// What is done to the cards once the person says so.
    var changing: Changing?
    /// The person said so, and it is on its way.
    var isTaken = false
  }
  private(set) var isOpen = false
  private(set) var isThinking = false {
    didSet { if isThinking { tell(Doing(.think)) } else { hush() } }
  }
  /// What goes on while no words come, as the person is told of it.
  private(set) var pace: Pace?
  @ObservationIgnored private var pacing: Task<Void, Never>?
  private(set) var place = Still.Place.all
  /// The person took the place away, and talks about everything.
  private(set) var isWide = false
  /// The receipt that is being split, which has a talk of its own.
  private(set) var receipt: Entry.ID?
  private var offered: [String: [Int: Offer]] = [:]
  /// What the notes of this talk offer. Another talk counts its notes from one as well.
  private(set) var offers: [Int: Offer] {
    get { offered[key] ?? [:] }
    set { offered[key] = newValue }
  }
  private(set) var isAsking = false
  /// What an answer in one's own words will be about.
  var about: String?
  /// Where that stands, when the answer begins the talk.
  var from: Still.Place?
  /// Where on the screen each picture stands, for the colour to go to.
  var spots: [Int: UnitPoint] = [:]

  private var talks: [String: KeptTalk] = [:]
  private var deeds: [String] = []
  @ObservationIgnored private var isLoaded = false
  /// What the last words found here, to be shown when Claude can't be asked.
  private var found: [Found] = []
  private var waiting: (words: String, key: String)?
  private var work: Task<Void, Never>?
  /// What the question that is being answered reaches here.
  private var desk: Desk?
  @ObservationIgnored private var colors: [Int: [UInt32]] = [:]

  let bag = Bag.shared, projects = Projects.shared, now = Now.shared, sharing = Sharing.shared,
    books = Notebooks.shared
  init() { load() }

  // MARK: What it is about

  private static func key(_ place: Still.Place, _ projects: Projects) -> String {
    switch place {
    case .project(let id), .deeds(let id): "project \(id)"
    case .kind(let id, let kind): "kind \(id) \(kind)"
    case .item(let id): "item \(id)"
    case .shelf(let name): "shelf \(name)"
    case .notebook(let id): "notebook \(id)"
    default: "all"
    }
  }
  private var key: String {
    receipt.map { "receipt \($0)" } ?? Self.key(isWide ? .all : place, projects)
  }
  private var talk: KeptTalk {
    get { talks[key] ?? KeptTalk() }
    set { talks[key] = newValue }
  }
  var messages: [Message] { talk.messages }
  /// What was said and answered here, in words alone.
  var told: [(said: String, answer: String)] { talk.answered(fill) }
  func hasTalk(at place: Still.Place) -> Bool {
    talks[Self.key(place, projects)].map { !$0.messages.isEmpty } ?? false
  }

  private var project: Project? { isWide ? nil : project(of: place) }
  private func project(of place: Still.Place) -> Project? {
    switch place {
    case .project(let id), .kind(let id, _), .deeds(let id): projects.project(id)
    case .item(let id):
      bag.items.first { $0.id == id }?.filed.flatMap { projects.project($0.project) }
    default: nil
    }
  }
  private func items(at place: Still.Place) -> [KeptItem] {
    switch place {
    case .project(let id), .deeds(let id): projects.items(id)
    case .kind(let id, let kind): projects.items(id).filter { $0.filed?.kind == kind }
    case .item(let id): bag.items.filter { $0.id == id }
    case .shelf(let name):
      // Sorted into other groups while talking, they are still what the talk is about.
      if bag.loose.contains(where: { $0.group == name }) {
        bag.loose.filter { $0.group == name }
      } else {
        bag.loose.filter { talks[Self.key(place, projects)]?.numbers[$0.id] != nil }
      }
    default: []
    }
  }
  /// What the place is called on the tag by the field. Nothing for the whole.
  func tag(_ place: Still.Place) -> String? {
    let name: String? =
      switch place {
      case .project(let id), .deeds(let id): projects.project(id)?.name
      case .kind(let id, let kind):
        projects.project(id).map { String(localized: .chatOf($0.name, Filed.title(kind))) }
      case .item(let id): bag.items.first { $0.id == id }?.title
      case .shelf(let name): name
      case .notebook(let id): books.book(id)?.name
      default: nil
      }
    guard let name else { return nil }
    if case .item = place { return name }
    if case .notebook(let id) = place, let book = books.book(id) {
      return String(localized: .chatTag(name, n: books.entries(book).count))
    }
    return String(localized: .chatTag(name, n: items(at: place).count))
  }
  /// The same for the talk that is open.
  var openTag: String? {
    if let entry = receipt.flatMap(books.entry), let book = books.book(entry.notebook) {
      return String(localized: .chatReceipt(entry.title(book)))
    }
    return isWide || receipt != nil ? nil : tag(place)
  }
  var title: String {
    receipt != nil
      ? openTag ?? String(localized: .chatReceiptGone)
      : isWide ? String(localized: .chatAll) : tag(place) ?? String(localized: .chatAll)
  }

  func item(_ number: Int) -> KeptItem? {
    talk.numbers.first { $0.value == number }.flatMap { found in
      bag.items.first { $0.id == found.key }
    }
  }
  /// Where the person stands, for the agent, by what it calls the cards there.
  private func surroundings(_ telling: Telling) -> String {
    func called(_ id: UUID) -> String { telling.shortID(of: id.uuidString).map { "(\($0))" } ?? "" }
    let words =
      switch isWide ? .all : place {
      case .project(let id), .deeds(let id):
        "ノート「\(projects.project(id)?.name ?? "")」\(called(id))を開いている"
      case .notebook(let id):
        "ノート「\(books.book(id)?.name ?? "")」\(called(id))を開いている"
      case .kind(let id, let kind):
        "ノート「\(projects.project(id)?.name ?? "")」\(called(id))の中の、分類が「\(kind)」のものを開いている"
      case .item(let id): "カード「\(tag(.item(id)) ?? "")」\(called(id))を開いている"
      case .shelf(let name):
        "ノートに入っていないもののうち、「\(name)」のまとまりを開いている。その中のカード: "
          + items(at: place).prefix(40).compactMap { telling.shortID(of: $0.id.uuidString) }
          .joined(separator: " ")
      default: "最初の画面"
      }
    return
      "\(Telling.unseen(Sending.shared.permits, isCalendarOpen: Calendars.shared.isOpen))\n\(words)"
  }

  // MARK: Talking

  /// Shows the talk that belongs to the place.
  func open(at place: Still.Place) {
    guard !isOpen else { return }
    load()
    (self.place, isWide, isOpen) = (place, false, true)
    (spots, colors) = ([:], [:])
  }
  func widen() {
    turn {
      receipt = nil; isWide = true; (spots, colors) = ([:], [:])
    }
  }
  func startAnew() {
    turn {
      talks[key] = nil; (offers, spots, colors) = ([:], [:], [:]); greet()
    }
  }
  /// Turns to another talk. What the last question changed is told of there, where the person looks from then on.
  private func turn(_ change: () -> Void) {
    let last = desk
    desk = nil
    stop()
    withAnimation(.smooth) {
      change()
      desk = last
      confess(isElsewhere: true)
    }
    write()
  }

  // MARK: Splitting a receipt

  func split(_ id: Entry.ID) {
    if isOpen { close() }
    load()
    withAnimation(.spring(duration: 0.7, bounce: 0.14)) {
      (place, isWide, isOpen, receipt) = (.all, false, true, id); (spots, colors) = ([:], [:]);
      greet()
    }
  }
  private func greet() {
    guard let entry = receipt.flatMap(books.entry), let book = books.book(entry.notebook),
      let total = entry.splittable(book), messages.isEmpty
    else { return }
    let sum = (entry.items ?? []).reduce(0) { $0 + $1.price }
    let gap = sum == total ? nil : String(localized: .splitGap(yen(sum), yen(total)))
    // Whoever uses the notebook too is there from the start, and nothing is sent to anyone for it.
    if let person = sharing.person(of: book.id) {
      let notes = [
        sharing.seers(of: entry.id, in: book.id).map { String(localized: .splitSeen($0)) }, gap,
      ].compactMap(\.self)
      let made = SplitTool.plain(
        title: String(localized: .splitTap), notes: notes, decide: String(localized: .splitDecide))
      if let data = Self.write(tables(entry, book, total, [person.name])) {
        add(.answer([.tool(Tool(made: made, data: data))]))
        return
      }
    }
    add(
      .note(
        String(localized: .splitHow),
        [String(localized: .splitExample), gap].compactMap(\.self).joined(separator: "\n")))
  }
  private func tables(_ entry: Entry, _ book: Notebook, _ total: Decimal, _ others: [String])
    -> SplitTool.Tables
  {
    .init(
      shop: entry.title(book), day: KeptItem.say(entry.day(book), false), total: total,
      items: entry.items ?? [], me: String(localized: .splitMe), others: others)
  }
  private static func write(_ tables: SplitTool.Tables) -> String? {
    (try? JSONEncoder().encode(tables)).map { String(decoding: $0, as: UTF8.self) }
  }
  private static func read(_ data: String) -> SplitTool.Tables? {
    try? JSONDecoder().decode(SplitTool.Tables.self, from: Data(data.utf8))
  }
  /// The iPhone's own screen, before anything was said about it.
  private var plain: Tool? { receipt != nil && talk.earlier.isEmpty ? tool : nil }
  /// Those who can only see the notebook, and are not among those the receipt is split among.
  func addable(to tool: Tool) -> [String] {
    guard tool == plain, let entry = receipt.flatMap(books.entry),
      let there = Self.read(tool.data)
    else { return [] }
    return sharing.viewers(of: entry.notebook).filter { name in
      !there.people.contains { $0.name == name }
    }
  }
  /// What was pressed so far stays as it is.
  func add(_ name: String) {
    guard let tool = plain, var tables = Self.read(tool.data) else { return }
    let state = tool.state ?? SplitTool.untouched(tables)
    tables.add(name)
    guard let data = Self.write(tables) else { return }
    alter { ($0.data, $0.state) = (data, state) }
  }
  /// Written as the tools write it.
  private func yen(_ amount: Decimal) -> String { String(localized: .splitYen(amount.formatted())) }
  /// The others it is split among so far.
  private var those: [String] {
    if let tool, let there = Self.read(tool.data) { return there.people.dropFirst().map(\.name) }
    return receipt.flatMap(books.entry).flatMap { sharing.person(of: $0.notebook) }.map {
      [$0.name]
    } ?? []
  }
  private func makeTool(_ words: String, _ key: String, _ reader: SharedReader) {
    guard let entry = receipt.flatMap(books.entry), let book = books.book(entry.notebook),
      let total = entry.splittable(book),
      let tables = Self.write(tables(entry, book, total, those))
    else { return fail(String(localized: .splitCannot), String(localized: .splitCannotNote)) }
    // The iPhone's own screen is what the words are about, as one of Claude's would be.
    let
      before =
        plain.map { _ in
          [
            (
              "品物ごとに、だれの分か選べるようにして",
              SplitTool.asked(
                title: String(localized: .splitTap), decide: String(localized: .splitDecide))
            )
          ]
        }
        ?? talk.earlier.map { ($0.said, $0.answer) }, pressed = tool?.pressed
    work = Task {
      do throws(SharedRefusal) {
        let made = try await reader.makeTool(
          words, about: "買い物のレシート 1 枚。これを人で分ける。合計は、税や全体の値引きの後の額", data: tables, earlier: before,
          pressed: pressed)
        guard !Task.isCancelled, key == self.key else { return }
        talk.earlier = Array((talk.earlier + [.init(said: words, answer: made)]).suffix(6))
        withAnimation(.spring(duration: 0.55, bounce: 0.12)) {
          isThinking = false; add(.answer([.tool(Tool(made: made, data: tables))]))
        }
        write()
      } catch {
        guard !Task.isCancelled, key == self.key else { return }
        refused(error)
      }
    }
  }
  /// The tool that can still be pressed.
  private var tool: Tool? {
    guard let id = pressable, case .answer(let bits)? = messages.first(where: { $0.id == id })?.kind
    else { return nil }
    return bits.lazy.compactMap { if case .tool(let tool) = $0 { tool } else { nil } }.first
  }
  func press(_ state: String?, _ pressed: String?) {
    alter { ($0.state, $0.pressed) = (state, pressed) }
  }
  private func alter(_ change: (inout Tool) -> Void) {
    guard let id = pressable, let index = talk.messages.firstIndex(where: { $0.id == id }),
      case .answer(var bits) = talk.messages[index].kind,
      let at = bits.firstIndex(where: { if case .tool = $0 { true } else { false } }),
      case .tool(var tool) = bits[at]
    else { return }
    change(&tool)
    bits[at] = .tool(tool)
    talk.messages[index].kind = .answer(bits)
  }
  /// What the tool's button does. An amount is only written down when all of them add up to the total.
  func settle(_ does: [String: String], people: [String: String]) {
    if let words = does["say"] { say(words, at: place); return }
    guard does["save"] == "split", var entry = receipt.flatMap(books.entry),
      let book = books.book(entry.notebook), let total = entry.splittable(book)
    else { return }
    let shares = (does["parts"] ?? "").split(separator: "、").compactMap { part -> Entry.Share? in
      let pair = part.split(separator: "=")
      guard pair.count == 2, let name = people[String(pair[0])],
        let amount = Decimal(string: String(pair[1]))
      else { return nil }
      return .init(name: name, amount: amount)
    }
    guard !shares.isEmpty, shares.reduce(0, { $0 + $1.amount }) == total else {
      fail(String(localized: .splitMismatch), String(localized: .splitMismatchNote)); return
    }
    let before = entry.split
    entry.split = shares
    books.put(entry)
    did(
      String(localized: .entrySplit),
      note: shares.map { "\($0.name) \(yen($0.amount))" }.formatted(.list(type: .and))
    ) {
      [books] in
      if var entry = books.entry(entry.id) { entry.split = before; books.put(entry) }
    }
  }

  func say(_ said: String, at place: Still.Place) {
    stop()
    withAnimation(.spring(duration: 0.7, bounce: 0.14)) {
      open(at: from ?? place)
      add(.said(said, about: about))
      isThinking = true
    }
    var words = KeptTalk.asked(said, about: about)
    if !deeds.isEmpty { words = "[App: \(deeds.joined(separator: "。"))]\n\(words)" }
    (deeds, about, from) = ([], nil, nil)
    found = receipt == nil && (isWide || self.place == .all) ? Finder.find(said) : []
    // What the agent isn't told of, the iPhone shows by itself.
    let own = Array(found.filter { !isTold($0) }.prefix(6))
    if !own.isEmpty, Finder.isAsking(said) { withAnimation(.smooth) { add(.found(own)) } }
    waiting = (words, key)
    guard unasked.isEmpty else { isAsking = true; return }
    send()
  }
  private func isTold(_ found: Found) -> Bool {
    switch found {
    case .kept: true
    case .arrival: Sending.shared.may(.todos) == true
    case .entry: Sending.shared.may(.records) == true
    case .event: false
    }
  }
  /// The kinds still to be asked about.
  var unasked: [Sending.Kind] { Sending.shared.permits.unasked(ofTalk: receipt != nil) }
  private var needed: [Sending.Kind] { Permits.ofTalk(isReceipt: receipt != nil) }
  func allowed() {
    guard unasked.isEmpty else { return }
    isAsking = false
    guard Sending.shared.may(.plans) == true, receipt == nil else { return send() }
    Task {
      await Calendars.shared.askOnce(); send()
    }
  }

  private func send() {
    guard let (words, key) = waiting else { return }
    waiting = nil
    guard Sending.shared.permits.allows(needed) else {
      return fail(
        String(localized: .chatOff),
        String(localized: .chatOffNote(needed.map(\.title).formatted(.list(type: .and)))))
    }
    guard let reader = bag.reader() else {
      return fail(String(localized: .chatNeedsSignIn), String(localized: .chatNeedsSignInNote))
    }
    if receipt != nil { return makeTool(words, key, reader) }
    let desk = Desk(Sending.shared.permits) { [weak self] doing in
      if self?.key == key { self?.tell(doing) }
    } show: { [weak self] in
      self?.show($0, key)
    }
    self.desk = desk
    let about = surroundings(desk.telling), earlier = talk.answered(fill)
    work = Task {
      do throws(SharedRefusal) {
        guard let overview = await desk.overview() else { throw .failed }
        let question = Question(
          said: words, about: about, overview: overview, earlier: earlier,
          voice: Speaking.shared.choice.voice,
          name: Agent.shared.name == .usual ? nil : Agent.shared.name.words,
          mayKeep: Sending.shared.mayKeep)
        try await reader.answer(
          question, with: desk,
          doing: { doing in if !Task.isCancelled, key == self.key { self.tell(doing) } }
        ) { more in
          // A talk left while it was being answered hears no more of it.
          guard !Task.isCancelled, key == self.key else { return }
          hear(more)
        }
        guard !Task.isCancelled, key == self.key else { return }
        withAnimation(.smooth) {
          isThinking = false; confess(isWhole: true)
          // A change that came to nothing may have been left without a word.
          if case .said? = talk.messages.last?.kind {
            add(.note(String(localized: .changeGone), nil))
          }
        }
        write()
      } catch {
        guard !Task.isCancelled, key == self.key else { return }
        refused(error)
      }
    }
  }
  private func refused(_ error: SharedRefusal) {
    switch error {
    case .signedOut:
      fail(String(localized: .chatNeedsSignIn), String(localized: .chatNeedsSignInNote))
    case .dailyLimit: fail(String(localized: .chatUsedUp), String(localized: .chatUsedUpNote))
    case .failed: fail(String(localized: .chatFailed), String(localized: .chatFailedNote))
    }
  }
  private func tell(_ doing: Doing) {
    if pace == nil { pace = Pace(doing, at: .now) } else { pace?.take(doing) }
    pacing?.cancel()
    pacing = Task {
      while let due = pace?.due {
        try? await Task.sleep(for: .seconds(max(0, due.timeIntervalSinceNow)))
        guard !Task.isCancelled else { return }
        withAnimation(.smooth(duration: 0.5)) { pace?.pass(to: .now) }
      }
    }
  }
  private func hush() {
    pacing?.cancel()
    (pace, pacing) = (nil, nil)
  }
  private func hear(_ more: String) {
    withAnimation(.spring(duration: 0.55, bounce: 0.12)) {
      hush()
      answer { bits in
        if case .words(let words)? = bits.last {
          bits[bits.count - 1] = .words(words + more)
        } else {
          bits.append(.words(more))
        }
      }
    }
  }
  private func show(_ blocks: [Block], _ key: String) {
    guard key == self.key else { return }
    withAnimation(.spring(duration: 0.55, bounce: 0.12)) {
      answer { $0 += blocks.map(Bit.block) }
    }
  }
  /// Goes on with the answer, or begins it.
  private func answer(anew: Bool = false, _ change: (inout [Bit]) -> Void) {
    var bits: [Bit] = []
    if !anew, case .answer(let already)? = talk.messages.last?.kind {
      bits = already
    } else {
      add(.answer([]))
    }
    change(&bits)
    talk.messages[talk.messages.count - 1].kind = .answer(bits)
  }
  /// Says what was remembered and forgotten where Claude did not, however the answer ended, and does what it would have
  /// of the cards when it is whole. `isElsewhere` is in another talk than the one it was asked in.
  private func confess(isWhole: Bool = false, isElsewhere: Bool = false) {
    guard let desk else { return }
    self.desk = nil
    desk.keep()
    let untold = desk.untold(), gone = desk.forgotten, dropped = desk.dropped
    let changing = Changing(desk.edits)
    if !untold.isEmpty {
      answer(anew: isElsewhere) { $0.append(.block(.memories(untold))) }
    }
    if isWhole {
      propose(changing)
    } else if !isElsewhere, !changing.rows.isEmpty {
      answer { $0.append(.block(.changes(.init(rows: changing.rows, state: .dropped)))) }
    }
    if !gone.isEmpty { didForget(gone) }
    if !dropped.isEmpty { didDrop(dropped) }
  }

  // MARK: Changing the cards

  /// Does it at once, or asks first where the person's word is needed.
  private func propose(_ changing: Changing) {
    let rows = changing.rows
    guard !rows.isEmpty else { return }
    let isAsked = changing.needsWord
    let offer = isAsked ? Offer(changing: changing) : Offer(giveBack: changing.apply(planned: []))
    let state: Block.Changes.State =
      isAsked ? .asked : offer.giveBack == nil ? .failed : .done
    answer {
      $0.append(
        .block(
          .changes(
            .init(rows: rows, state: state, seers: changing.seers))))
    }
    if let id = talk.messages.last?.id { offers[id] = offer }
  }
  /// The answer whose changes wait for the person's word. It stands in place of the field until it has that.
  var asked: (id: Int, offer: Offer)? {
    guard isOpen, !isThinking else { return nil }
    return offers.filter { $0.value.changing != nil }.max { $0.key < $1.key }
      .map { ($0.key, $0.value) }
  }
  /// Does what was asked about, all but what the person said no to.
  func decide(_ id: Int, without refused: Set<Card.ID> = [], withOthers: Bool = false) {
    guard let all = offers[id]?.changing, offers[id]?.isTaken == false else { return }
    let key = self.key
    var changing = all.without(refused)
    guard isAsShown(all, id, key) else { return }
    let rows = changing.rows, seers = changing.seers
    let left = all.rows.filter { !rows.contains($0) }
    guard !rows.isEmpty else {
      offers[id] = nil
      mark(id, key) { $0.state = .dropped }
      return
    }
    changing.withOthers = withOthers
    offers[id]?.isTaken = true
    Task { [changing] in
      guard let planned = await changing.plan() else {
        offered[key]?[id] = nil
        mark(id, key) { $0.state = .failed }
        return
      }
      // Asking for the calendar may have taken a while.
      guard isAsShown(all, id, key) else {
        planned.forEach { now.remove($0, withPlan: true) }
        offered[key]?[id]?.isTaken = false
        return
      }
      guard let giveBack = changing.apply(planned: planned) else {
        planned.forEach { now.remove($0, withPlan: true) }
        offered[key]?[id] = nil
        mark(id, key) { $0.state = .failed }
        return
      }
      offered[key]?[id] = Offer(giveBack: giveBack)
      mark(id, key, leaving: left) { $0 = .init(rows: rows, state: .done, seers: seers) }
    }
  }
  /// Leaves all of it as it is.
  func refuse(_ id: Int) {
    guard offers[id]?.changing != nil, offers[id]?.isTaken == false else { return }
    offers[id] = nil
    mark(id, key) { $0.state = .dropped }
  }
  /// What the person says yes to is what they see. Where something of it was changed since, or the talk is gone, it is
  /// shown anew instead.
  private func isAsShown(_ changing: Changing, _ id: Int, _ key: String) -> Bool {
    let rows = changing.rows, seers = changing.seers
    var isSame = false
    mark(id, key) { shown in
      isSame = shown.rows == rows && shown.seers == seers
      if rows.isEmpty { shown.state = .gone } else { (shown.rows, shown.seers) = (rows, seers) }
    }
    if rows.isEmpty { offered[key]?[id] = nil }
    return isSame && !rows.isEmpty
  }
  func undoChanges(_ id: Int) {
    guard let giveBack = offers[id]?.giveBack, giveBack() else { return }
    offers[id] = nil
    mark(id, key) { $0.state = .undone }
  }
  /// Whether it is there still. What is left out is told of by itself, before what is done.
  @discardableResult private func mark(
    _ id: Int, _ key: String, leaving left: [Block.Changes.Row] = [],
    _ change: (inout Block.Changes) -> Void
  ) -> Bool {
    guard let index = talks[key]?.messages.firstIndex(where: { $0.id == id }),
      case .answer(var bits)? = talks[key]?.messages[index].kind,
      let at = bits.lastIndex(where: {
        if case .block(.changes) = $0 { true } else { false }
      }), case .block(.changes(var changes)) = bits[at]
    else { return false }
    change(&changes)
    bits[at] = .block(.changes(changes))
    if !left.isEmpty { bits.insert(.block(.changes(.init(rows: left, state: .dropped))), at: at) }
    withAnimation(.smooth) { talks[key]?.messages[index].kind = .answer(bits) }
    write()
    return true
  }

  /// Adds what was found on the web, as a script of Claude's would have. A plan still waits for the person's word.
  func take(_ does: [String: String]) {
    guard !isThinking, let kind = does["add"], let name = does["name"] else { return }
    let desk = Desk(Sending.shared.permits, does: { _ in }, show: { _ in }), key = self.key
    var card: [String: Any] = ["kind": kind, "name": name]
    for field in ["link", "at"] {
      if let value = does[field], !value.isEmpty { card[field] = value }
    }
    let home = kind == "もの" ? project.flatMap { desk.telling.shortID(of: $0.id.uuidString) } : nil
    if let home { card["in"] = home }
    if let place = does["place"], !place.isEmpty {
      card["fields"] = [home == nil ? "メモ" : "場所": place]
    }
    guard let written = try? JSONSerialization.data(withJSONObject: card) else { return }
    Task {
      let ran = await desk.run("return perula.add(\(String(decoding: written, as: UTF8.self)))")
      guard key == self.key, !isThinking else { return }
      let changing = Changing(desk.edits)
      if ran.isFailed || changing.rows.isEmpty {
        // Another plan may be near, which takes a word with Claude.
        if let words = does["say"] { return say(words, at: place) }
        withAnimation(.smooth) { add(.note(String(localized: .changeFailed), nil)) }
      } else {
        withAnimation(.spring(duration: 0.55, bounce: 0.12)) {
          answer(anew: true) { _ in }
          propose(changing)
        }
      }
      write()
    }
  }

  private func didForget(_ gone: [Remembered.Memory]) {
    did(String(localized: .memoryForgot), note: gone.map(\.text).joined(separator: "\n")) {
      Memories.shared.change { $0.restore(gone) }
    }
  }
  /// The person's own word on a memory they are shown.
  func forget(_ id: String) {
    let gone = Memories.shared.kept.memories.filter { $0.id == id }
    guard !gone.isEmpty else { return }
    Memories.shared.change { $0.memories.removeAll { $0.id == id } }
    didForget(gone)
  }
  private func didDrop(_ gone: [Remembered.Form]) {
    did(String(localized: .formDropped), note: gone.map(\.name).joined(separator: "\n")) {
      Memories.shared.change { $0.restore(gone) }
    }
  }
  /// The person's own word on a look that is kept.
  func drop(form id: String) {
    let gone = Memories.shared.kept.forms.filter { $0.id == id }
    guard !gone.isEmpty else { return }
    Memories.shared.change { $0.forms.removeAll { $0.id == id } }
    didDrop(gone)
  }
  /// Puts back what a memory said before it was written over.
  func putBack(_ memory: Block.Memory) {
    guard let was = memory.was else { return }
    Memories.shared.change { $0.rewrite(memory.id, was) }
  }
  func tick(_ message: Int, _ bit: Int, _ item: Int) {
    guard let index = talk.messages.firstIndex(where: { $0.id == message }),
      case .answer(var bits) = talk.messages[index].kind, bits.indices.contains(bit),
      case .block(.check(let items, var ticked)) = bits[bit]
    else { return }
    if ticked.remove(item) == nil { ticked.insert(item) }
    bits[bit] = .block(.check(items, ticked: ticked))
    talk.messages[index].kind = .answer(bits)
    write()
  }
  func hold(_ message: Int, _ bit: Int, _ state: String) {
    guard let index = talk.messages.firstIndex(where: { $0.id == message }),
      case .answer(var bits) = talk.messages[index].kind, bits.indices.contains(bit),
      case .block(.screen(let design, _)) = bits[bit]
    else { return }
    bits[bit] = .block(.screen(design: design, state: state))
    talk.messages[index].kind = .answer(bits)
    write()
  }
  private func add(_ kind: Message.Kind) {
    talk.messages.append(Message(id: (talk.messages.last?.id ?? 0) + 1, kind: kind))
    talk.messages = talk.messages.suffix(60)
    talk.at = .now
  }
  private func fail(_ words: String, _ note: String) {
    withAnimation(.spring(duration: 0.6)) {
      settle(); isThinking = false; confess(); add(.note(words, note));
      let left = found.filter(isTold).prefix(6)
      if !left.isEmpty { add(.found(Array(left))) }
    }
    write()
  }
  /// What was on its way will not come any more.
  private func settle() {
    guard case .answer(var bits)? = talk.messages.last?.kind, case .drawing? = bits.last else {
      return
    }
    bits[bits.count - 1] = .lost
    talk.messages[talk.messages.count - 1].kind = .answer(bits)
  }
  func stop() {
    work?.cancel()
    settle()
    confess()
    (work, isThinking, isAsking, waiting) = (nil, false, false, nil)
  }
  func close() {
    stop()
    write()
    (isOpen, isWide, about, from, receipt) = (false, false, nil, nil, nil)
  }

  // MARK: Keeping

  private static var file: URL { .applicationSupportDirectory.appending(path: "talks.json") }
  /// The iPhone may be locked still. Then nothing is written either, so that what is kept is not lost.
  private func load() {
    guard !isLoaded else { return }
    guard FileManager.default.fileExists(atPath: Self.file.path) else { isLoaded = true; return }
    guard let data = try? Data(contentsOf: Self.file) else { return }
    if let kept = try? JSONDecoder().decode([String: KeptTalk].self, from: data) {
      talks = kept.mapValues { talk in
        var talk = talk
        talk.dropAsked()
        return talk
      }.merging(talks) { $1 }
    } else {
      // Set aside, or the next talk would be written over all that were there.
      try? FileManager.default.moveItem(
        at: Self.file,
        to: .applicationSupportDirectory.appending(
          path: "talks-unread-\(Int(Date.now.timeIntervalSince1970)).json"))
    }
    isLoaded = true
  }
  private func write() {
    load()
    guard isLoaded else { return }
    if talks.count > 40 {
      for old in talks.sorted(by: { $0.value.at < $1.value.at }).prefix(talks.count - 40) {
        talks[old.key] = nil
      }
    }
    do {
      try FileManager.default.createDirectory(
        at: .applicationSupportDirectory, withIntermediateDirectories: true)
      try JSONEncoder().encode(talks).write(
        to: Self.file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    } catch { bag.trouble = String(localized: .chatNotSaved) }
  }

  // MARK: Showing

  /// Puts names and facts where the companion only pointed at them.
  func fill(_ words: String) -> String {
    words.replacing(/\{#(\d+)\.([^{}]+)\}/) { found in
      guard let number = Int(found.1), let item = item(number) else {
        return String(localized: .chatGone)
      }
      return found.2 == "name"
        ? item.title
        : item.told.first { $0.name == found.2 }?.text ?? String(localized: .chatUnknown)
    }
  }
  func colors(_ number: Int?) -> [UInt32] {
    guard let number, let item = item(number) else { return Pool.warm }
    if let known = colors[number] { return known }
    let found = bag.picture(item)?.colors ?? item.tint
    colors[number] = found.isEmpty ? item.tint : found
    return colors[number] ?? Pool.warm
  }
  /// The message whose piece can still be pressed: the last one that has any.
  var pressable: Int? {
    messages.last {
      if case .answer(let bits) = $0.kind {
        bits.contains {
          switch $0 {
          case .piece, .tool: true;
          default: false
          }
        }
      } else {
        false
      }
    }?.id
  }
  /// The last answer, whose choices still stand.
  var latest: Int? {
    for message in messages.reversed() {
      switch message.kind {
      case .said: return nil
      // What a button of an answer added comes after it, and leaves the rest of it to be pressed.
      case .answer where !message.isOnlyChanges: return message.id
      default: continue
      }
    }
    return nil
  }
  private var piece: TalkPiece? {
    guard
      case .answer(let bits)? = messages.last(where: {
        if case .answer = $0.kind { true } else { false }
      })?.kind
    else { return nil }
    return bits.reversed().lazy.compactMap { if case .piece(let piece) = $0 { piece } else { nil } }
      .first
  }
  /// The thing the last piece is most about: the picked one, or the only one.
  var focus: Int? {
    guard let view = piece?.view else { return nil }
    var picked: Int?, all: Set<Int> = []
    func walk(_ part: ComposedScreen.Part, _ isPicked: Bool) {
      switch part {
      case .photo(let number, _): all.insert(number); if isPicked, picked == nil { picked = number }
      case .column(_, let parts), .row(_, _, _, let parts), .grid(_, _, let parts),
        .scroll(let parts):
        parts.forEach { walk($0, isPicked) }
      case .card(_, let look, _, _, let parts):
        parts.forEach { walk($0, isPicked || look == .picked) }
      default: break
      }
    }
    walk(view, false)
    return picked ?? (all.count == 1 ? all.first : nil)
  }
  /// The thing an answer in one's own words is most likely about.
  var subject: String? { focus.flatMap(item)?.title }

  // MARK: Doing

  func did(_ words: String, note: String? = nil, at place: Still.Place? = nil, undo: (() -> Void)?)
  {
    deeds.append(words)
    withAnimation(.spring(duration: 0.7, bounce: 0.16)) {
      add(.note(words, note));
      if let id = talk.messages.last?.id { offers[id] = Offer(undo: undo, place: place) }
    }
    write()
  }
  func undo(_ id: Int) {
    offers[id]?.undo?()
    offers[id] = nil
    _ = deeds.popLast()
    withAnimation(.spring(duration: 0.6, bounce: 0.16)) {
      talk.messages.removeAll { $0.id == id }
    }
    write()
  }
  /// Told when a place gets another name, for whoever stands there.
  @ObservationIgnored var followed: (Still.Place, Still.Place) -> Void = { _, _ in }
  /// The talk goes along when a place gets another name.
  func follow(_ old: Still.Place, to new: Still.Place) {
    let (from, to) = (Self.key(old, projects), Self.key(new, projects))
    load()
    if let talk = talks[from] { (talks[to], talks[from]) = (talk, nil) }
    if let offers = offered[from] { (offered[to], offered[from]) = (offers, nil) }
    if place == old { place = new }
    followed(old, new)
    write()
  }
  /// Giving all of a group one new name is what renaming it comes to.
  private func renamed(_ groups: [(to: String, items: [KeptItem])]) -> Bool {
    guard groups.count == 1, let first = groups[0].items.first, project == nil, first.filed == nil
    else { return false }
    let new = groups[0].to, old = first.group, ids = Set(groups[0].items.map(\.id))
    guard new != old, ids == Set(bag.loose.filter { $0.group == old }.map(\.id)),
      !bag.groups.contains(where: { $0.name == new }),
      !projects.all.contains(where: { $0.name == new })
    else { return false }
    let before = bag.items, called = bag.called
    bag.rename(old, to: new)
    follow(.shelf(old), to: .shelf(new))
    did(String(localized: .chatRenamed(old, new)), at: .shelf(new)) {
      self.bag.called = called
      self.bag.restore(Array(ids), from: before)
      self.follow(.shelf(new), to: .shelf(old))
    }
    return true
  }
  func move(_ groups: [(to: String, things: [Int])]) {
    let sorted = groups.map { group in (to: group.to, items: group.things.compactMap(item)) }.filter
    { !$0.items.isEmpty }
    var sure: [(goal: Bag.Goal, items: [KeptItem])] = []
    for (to, items) in sorted {
      switch bag.goal(to, for: items, within: project) {
      case .unsure(let near):
        ask(
          String(localized: .chatWhich(to)), nil,
          near.map { each in
            (
              seen(each, items).map { String(localized: .chatSeenToo(each.name, $0)) } ?? each.name,
              { self.carry([(.project(each), items)]) }
            )
          } + [
            (
              items.contains { $0.filed != nil } || !bag.groups.contains { $0.name == to }
                ? String(localized: .chatMakeNew(to)) : String(localized: .chatPutInGroup(to)),
              { self.carry([(.group(to), items)]) }
            )
          ])
      case let goal: sure.append((goal, items))
      }
    }
    let shown = sure.compactMap {
      if case .project(let project) = $0.goal, seen(project, $0.items) != nil {
        project
      } else {
        nil
      }
    }
    guard let first = shown.first else { return carry(sure) }
    let names = Set(shown.compactMap { sharing.partner(of: $0.id) }).sorted().formatted(
      .list(type: .and))
    ask(
      String(localized: .chatPutInAsk(first.name)), String(localized: .chatPutInSeen(names)),
      [
        (String(localized: .chatPutInDo), { self.carry(sure) }),
        (String(localized: .actionCancel), {}),
      ])
  }
  /// Who else would see the things there and does not yet.
  private func seen(_ project: Project, _ items: [KeptItem]) -> String? {
    items.contains {
      $0.filed?.project != project.id && !sharing.isHidden($0.id, in: $0.filed?.project)
    } ? sharing.partner(of: project.id) : nil
  }
  private func ask(_ words: String, _ note: String?, _ choices: [(words: String, act: () -> Void)])
  {
    withAnimation(.spring(duration: 0.7, bounce: 0.16)) {
      add(.note(words, note));
      if let id = talk.messages.last?.id { offers[id] = Offer(choices: choices) }
    }
    write()
  }
  func choose(_ id: Int, _ index: Int) {
    guard let choice = offers[id]?.choices[index] else { return }
    offers[id] = nil
    choice.act()
  }
  private func carry(_ sorted: [(goal: Bag.Goal, items: [KeptItem])]) {
    guard !sorted.isEmpty else { return }
    let named = sorted.map { (to: $0.goal.name, items: $0.items) }
    if sorted.allSatisfy({ if case .group = $0.goal { true } else { false } }), renamed(named) {
      return
    }
    let ids = sorted.flatMap { $0.items.map(\.id) }, before = bag.items
    for (goal, items) in sorted { bag.carry(items.map(\.id), to: goal) }
    let one = sorted.count == 1 ? sorted[0] : nil,
      what =
        one.map {
          $0.items.count == 1 ? $0.items[0].title : String(localized: .countThings($0.items.count))
        } ?? ""
    let words: String, there: Still.Place?
    switch one?.goal {
    case .outside?:
      (words, there) = (
        project.map { String(localized: .chatTookOut(what, $0.name)) }
          ?? String(localized: .chatTookOutProject(what)), .all
      )
    case .project(let project)?:
      (words, there) = (
        String(localized: .chatPutInProject(what, project.name)), .project(project.id)
      )
    case let goal?:
      (words, there) = (
        String(localized: .chatPutInKind(what, Filed.title(goal.name))),
        project.map { .project($0.id) }
          ?? (one?.items.allSatisfy { $0.filed == nil } == true ? .shelf(goal.name) : .all)
      )
    case nil:
      (words, there) = (
        String(localized: .chatSorted(sorted.count)), project.map { .project($0.id) } ?? .all
      )
    }
    did(
      words,
      note: one == nil
        ? named.map {
          "\($0.to == Bag.outside ? String(localized: .chatTakenOut) : $0.to) \($0.items.count)"
        }.dotted : nil,
      at: there
    ) { self.bag.restore(ids, from: before) }
  }
  func remove(_ things: [Int]) {
    let gone = things.compactMap(item)
    gone.forEach(bag.remove)
    did(String(localized: .chatDeleted(gone.count)), undo: nil)
  }
  func todo(_ title: String, _ thing: Int?) {
    var arrival = Arrival(title: title, cue: .undecided)
    (arrival.project, arrival.kept) = (project?.id, thing.flatMap(item)?.id)
    Task { await now.put(arrival) }
    did(String(localized: .chatTodo), note: title, at: project.map { .project($0.id) } ?? .todos) {
      self.now.remove(arrival, withPlan: false)
    }
  }
  func plan(_ title: String, at date: Date, _ thing: Int?) async {
    guard
      let arrival = await now.book(
        title, at: date, in: project?.id, about: thing.flatMap(item)?.id, link: nil)
    else {
      return fail(
        String(localized: .chatCalendarFailed), String(localized: .chatCalendarFailedNote))
    }
    now.tell(arrival)
    did(
      String(localized: .planAdded), note: "\(KeptItem.say(date, true)) \(title)",
      at: project.map { .project($0.id) } ?? .plans
    ) { self.now.remove(arrival, withPlan: true) }
  }
}

extension KeptItem {
  /// What it is called among the things kept: by the person's word, or else by what it was read to be.
  static let groups: [SharedFinding.Kind: String] = [
    .place: "行きたい所", .event: "行きたい所", .product: "欲しいもの", .article: "読みたいもの",
  ]
  var group: String { group(called: Bag.shared.called) }
  func group(called: [String: String]) -> String { shelf ?? called[usual] ?? Self.title(usual) }
  static let others = "気になったもの"
  /// Where it goes as long as the person has said nothing. The name is a key of what is kept, and never changes with the language.
  var usual: String { finding.flatMap { Self.groups[$0.kind] } ?? Self.others }
  static func title(_ usual: String) -> String {
    switch usual {
    case groups[.place]: String(localized: .groupPlaces)
    case groups[.product]: String(localized: .groupProducts)
    case groups[.article]: String(localized: .groupArticles)
    case others: String(localized: .groupOthers)
    default: usual
    }
  }
  var sort: String? {
    switch finding?.kind {
    case .place: "店や場所";
    case .event: "催し";
    case .product: "もの";
    case .article: "記事や本";
    default: nil
    }
  }
  /// What may be told of it to Claude. Where the person has been is not among it.
  var told: [(name: String, text: String)] {
    var all: [(name: String, text: String)] = []
    func add(_ name: String, _ text: String?) {
      if let text = text?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty,
        !all.contains(where: { $0.name == name })
      {
        all.append((name, String(text.prefix(300))))
      }
    }
    for fact in filed?.facts ?? [] { add(fact.name, fact.shown) }
    if filed == nil { add("どんなもの", finding?.summary == title ? nil : finding?.summary) }
    add("日時", days)
    add("時間", finding?.hours)
    add("場所", shops.first.flatMap { $0.station ?? $0.area })
    add("自分のメモ", note)
    return all
  }
  var tint: [UInt32] {
    switch finding?.kind {
    case .place: [0xFF9A6B, 0xF7B7C9, 0xFFD27A]
    case .event: [0xA58BEA, 0xF39AC0, 0x7FB4F5]
    case .product: [0x6FC3B2, 0x9BD8A8, 0xF5D58A]
    case .article: [0x7FA8F0, 0xA9C8F5, 0xC9B6F0]
    default: Pool.warm
    }
  }
}

extension Bag {
  /// The things in no project, under the names they go by, the fullest first.
  var groups: [(name: String, items: [KeptItem])] {
    Dictionary(grouping: loose, by: \.group).map { ($0.key, $0.value) }.sorted {
      ($0.1.count, $1.0) > ($1.1.count, $0.0)
    }
  }
  /// What stands for no project, where the name of a group is asked for.
  static let outside = "外に出す"
  enum Goal {
    case project(Project), group(String), outside, unsure([Project])
    var name: String {
      switch self {
      case .project(let project): project.name;
      case .group(let name): name;
      case .outside: Bag.outside;
      case .unsure: ""
      }
    }
  }
  /// Where a name leads. One that only resembles a project's is not decided here, so that no second group of nearly the same name comes to be.
  func goal(_ name: String, for items: [KeptItem], within project: Project?) -> Goal {
    let all = Projects.shared.all, exact = all.filter { $0.name == name }
    if exact.count == 1 { return .project(exact[0]) }
    if exact.count > 1 { return .unsure(exact) }
    if name == Self.outside { return .outside }
    // Within a project, a kind of that name that is there already is what was meant.
    if Set(items.compactMap { $0.filed?.project }).contains(where: {
      Projects.shared.kinds($0).contains { $0.name == name }
    }) {
      return .group(name)
    }
    let plain = Self.plain(name)
    let near = all.filter {
      let other = Self.plain($0.name);
      return plain.count > 1 && other.count > 1 && (other.contains(plain) || plain.contains(other))
    }
    return near.isEmpty ? .group(name) : .unsure(near)
  }
  private static func plain(_ name: String) -> String {
    (name.applyingTransform(.fullwidthToHalfwidth, reverse: false) ?? name).lowercased().replacing(
      /(?:の準備|のこと|のプロジェクト|プロジェクト)$/, with: ""
    ).filter { $0.isLetter || $0.isNumber }
  }
  func carry(_ ids: [UUID], to goal: Goal) {
    for id in ids {
      guard let item = items.first(where: { $0.id == id }) else { continue }
      switch goal {
      case .project(let project): if item.filed?.project != project.id { move(id, to: project.id) }
      case .outside: if let filed = item.filed { take(id, outOf: filed.project) }
      case .group(let name):
        if item.filed == nil {
          alter(id) { $0.shelf = name }
        } else {
          alter(id) { $0.filed?.kind = name }
        }
      case .unsure: break
      }
    }
  }
  /// Moves them, and says how to take it back.
  func moving(_ ids: [UUID], to project: Project.ID) -> () -> Void {
    let before = items
    ids.forEach { move($0, to: project) }
    return { self.restore(ids, from: before) }
  }
  /// Everything under the name goes by the new one, and so does what is still to come.
  func rename(_ old: String, to new: String) {
    for name in Set(KeptItem.groups.values).union([KeptItem.others])
    where (called[name] ?? KeptItem.title(name)) == old {
      called[name] = new == KeptItem.title(name) ? nil : new
    }
    for item in loose where item.shelf == old { alter(item.id) { $0.shelf = new } }
  }
  /// Puts them back as they stood, with what was read of them then. The person's own words since stay.
  func restore(_ ids: [UUID], from before: [KeptItem]) {
    for id in ids {
      guard let old = before.first(where: { $0.id == id }),
        let now = items.first(where: { $0.id == id })
      else { continue }
      let isElsewhere = now.filed?.project != old.filed?.project
      if isElsewhere, let project = now.filed?.project { Projects.shared.forget(id, in: project) }
      alter(id) {
        ($0.filed, $0.shelf, $0.state) = (old.filed, old.shelf, old.state)
        if isElsewhere {
          ($0.finding, $0.shops, $0.tries, $0.next) = (old.finding, old.shops, old.tries, old.next)
        }
      }
    }
    Task { await lookUp() }
  }
}
extension KeptTalk.Message {
  /// Whether it is what a button of an answer added, and no answer itself.
  var isOnlyChanges: Bool {
    guard case .answer(let bits) = kind, !bits.isEmpty else { return false }
    return bits.allSatisfy { if case .block(.changes) = $0 { true } else { false } }
  }
}
