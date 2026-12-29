import CoreLocation
import Kept
import SwiftUI
import Together

/// Where the person is among the tiles, and what they asked. Everything shown comes from what is kept on this iPhone.
@Observable final class Still {
  enum Place: Hashable {
    case all, project(UUID), kind(UUID, String), item(UUID), deeds(UUID), shops, shelf(String),
      plans, todos, away, seen(String), seenThing(String, UUID)
  }
  enum Sheet: Identifiable {
    case project(Project), item(UUID), notebook(Notebook), entry(Entry), ask(Arrival, String), hand(
      String), handed(HandedPicture.Wish), sorting(UUID), share(Sharing.Thing), meet, agent(
        AgentCode)
    var id: String {
      switch self {
      case .project(let p): "p\(p.id)"
      case .item(let id): "i\(id)"
      case .notebook(let b): "n\(b.id)"
      case .entry(let e): "e\(e.id)"
      case .ask(let a, _): "a\(a.id)"
      case .hand: "hand"
      case .handed(let wish): "h\(wish.id)"
      case .sorting(let id): "s\(id)"
      case .share(let p): "w\(p.id)"
      case .meet: "meet"
      case .agent(let code): "g\(code.door)"
      }
    }
  }
  /// What is told of on the first screen, and only once it is asked for: what came of the things handed over, or everything.
  enum Telling { case handed, all }
  /// One thing worth saying.
  enum Moment: Identifiable {
    case kept([Entry]), handed(HandedPicture), stopped(HandedPictures.Hold)
    case news([Deed]), due(Arrival), plan(String, Date, String?), near(KeptItem, Double)
    var id: String {
      switch self {
      case .kept(let entries): "k\(entries.map(\.id))"
      case .handed(let picture): "h\(picture.id)\(picture.state)"
      case .stopped: "stopped"
      case .news(let deeds): "n\(deeds.map(\.id))"
      case .due(let a): "d\(a.id)"
      case .plan(let title, let at, _): "p\(title)\(at)"
      case .near(let item, _): "s\(item.id)"
      }
    }
  }
  /// What was just done with what was said, and how to take it back.
  struct Done {
    let id = UUID()
    var words: String
    var more: (title: String, act: () -> Void)?
    var undo: (() -> Void)?
    var asMemo: (() -> Void)?
    /// The picture it is about, which it says will be read.
    var picture: UUID?
  }

  private(set) var path: [Place] = []
  var place: Place { path.last ?? .all }
  private(set) var shown: [UUID]?
  private(set) var answer: String?
  private(set) var asked: String?
  private(set) var done: Done?
  var sheet: Sheet?
  /// A word that passes, on the quiet screen.
  var passing: String?
  /// How many of the moments were put behind the others.
  var turned = 0
  private(set) var here: CLLocation?
  private var declined: [String: Date] = [:]

  let chat = Chat()
  init() {
    chat.followed = { [weak self] old, new in
      if let self { path = path.map { $0 == old ? new : $0 } }
    }
  }
  let projects = Projects.shared, bag = Bag.shared, now = Now.shared, books = Notebooks.shared,
    sharing = Sharing.shared, handing = Handing.shared

  /// The project that is open, whichever part of it.
  var project: Project? {
    switch place {
    case .project(let id), .kind(let id, _), .deeds(let id): projects.project(id)
    case .item(let id): item(id)?.filed.flatMap { projects.project($0.project) }
    default: nil
    }
  }
  func item(_ id: UUID) -> KeptItem? { bag.items.first { $0.id == id } }

  /// Nothing was handed over yet, so nobody could tell what this is for.
  var isEmpty: Bool {
    projects.all.isEmpty && bag.items.isEmpty && books.books.isEmpty && now.arrivals.isEmpty
      && handing.pictures.all.isEmpty
  }

  // MARK: The quiet screen

  /// What waits for the person among the things they handed over.
  private var handed: [Moment] {
    var all: [Moment] = []
    let kept = handing.kept.compactMap(books.entry)
    if !kept.isEmpty { all.append(.kept(kept)) }
    all += handing.asking.map(Moment.handed)
    switch handing.hold {
    case .signedOut: all.append(.stopped(.signedOut))
    case .usedUp(let until) where !handing.isResting: all.append(.stopped(.usedUp(until: until)))
    case .usedUp, .notAsked, .refused, .offline, nil: break
    }
    return all
  }
  /// The same in one line. Nothing when nothing waits.
  var handedLine: String? {
    let asking = handing.asking.count
    if asking > 0 { return String(localized: .topAsking(asking)) }
    switch handed.first {
    case .kept(let entries):
      return entries.count == 1
        ? String(localized: .handedKeptIn(books.book(entries[0].notebook)?.name ?? ""))
        : String(localized: .handedSeveralKept(n: entries.count))
    case .stopped(let hold):
      return hold == .signedOut
        ? String(localized: .handedSignIn) : String(localized: .handedRest)
    default: return nil
    }
  }
  func moments(_ date: Date, _ telling: Telling = .all) -> [Moment] {
    var all = handed
    if telling == .handed { return turn(all) }
    if !projects.news.isEmpty { all.append(.news(projects.news)) }
    all += now.waiting(date).map(Moment.due)
    if let plan = now.today(date).first(where: { $0.at.timeIntervalSince(date) < 3 * 3600 }) {
      all.append(.plan(plan.title, plan.at, plan.place))
    }
    if let here {
      let near = bag.loose.compactMap { item in
        item.shops.compactMap(\.center).map {
          here.distance(from: CLLocation(latitude: $0.latitude, longitude: $0.longitude))
        }.min().map { (item, $0) }
      }
      if let first = near.filter({ $0.1 < 800 && $0.0.wasThere != true && !isDeclined($0.0) }).min(
        by: { $0.1 < $1.1 })
      {
        all.append(.near(first.0, first.1))
      }
    }
    return turn(all)
  }
  private func turn(_ all: [Moment]) -> [Moment] {
    guard !all.isEmpty else { return [] }
    let by = turned % all.count
    return Array(all[by...] + all[..<by])
  }
  private func isDeclined(_ item: KeptItem) -> Bool {
    declined[item.id.uuidString].map(Calendar.current.isDateInToday) ?? false
  }
  func decline(_ item: KeptItem) { declined[item.id.uuidString] = .now }

  /// Only where the person has let it be known already.
  func look() {
    let manager = CLLocationManager()
    guard [.authorizedWhenInUse, .authorizedAlways].contains(manager.authorizationStatus) else {
      here = nil; return
    }
    here = manager.location.flatMap { $0.timestamp.timeIntervalSinceNow > -900 ? $0 : nil }
  }

  // MARK: Going about

  func go(_ place: Place) {
    if place == .all { path = [] } else if self.place != place { path.append(place) }
    clear()
  }
  /// One step back: first what was asked, then the place.
  func back() { if asked == nil { _ = path.popLast() }; clear() }
  private func clear() { (shown, answer, asked, done) = (nil, nil, nil, nil) }
  /// The place that has a name the person can change, and that name.
  func name(of place: Place) -> String? {
    switch place {
    case .project(let id): projects.project(id)?.name
    case .kind(_, let name), .shelf(let name): name
    default: nil
    }
  }
  enum Naming { case free, taken, joins }
  /// What giving the place this name would come to.
  func naming(_ place: Place, _ new: String) -> Naming {
    switch place {
    case .project(let id): projects.all.contains { $0.id != id && $0.name == new } ? .taken : .free
    case .kind(let id, let old):
      new == Filed.memo
        ? .taken : new != old && projects.kinds(id).contains { $0.name == new } ? .joins : .free
    case .shelf(let old):
      projects.all.contains { $0.name == new }
        ? .taken : new != old && bag.groups.contains { $0.name == new } ? .joins : .free
    default: .taken
    }
  }
  func rename(_ place: Place, to new: String) {
    guard let old = name(of: place), new != old, !new.isEmpty, naming(place, new) != .taken else {
      return
    }
    let isJoining = naming(place, new) == .joins, before = bag.items, called = bag.called,
      been = path
    let there: Place
    switch place {
    case .project(let id):
      guard var project = projects.project(id) else { return }
      project.name = new
      projects.put(project)
      there = place
    case .kind(let id, _):
      for item in projects.items(id) where item.filed?.kind == old {
        bag.alter(item.id) { $0.filed?.kind = new }
      }
      there = .kind(id, new)
    default:
      bag.rename(old, to: new)
      if !isJoining {
        Pockets.shared.follow(Pocket.shelf(old).id, to: Pocket.shelf(new).id)
      }
      there = .shelf(new)
    }
    // Two groups made one keep the talk of the one that was there.
    if there != place, !isJoining { chat.follow(place, to: there) }
    path = path.map { $0 == place ? there : $0 }
    done = Done(
      words: isJoining
        ? String(localized: .groupJoined(new)) : String(localized: .groupRenamed(new)),
      undo: { [self] in
        if case .project(let id) = place {
          if var project = projects.project(id) { project.name = old; projects.put(project) }
        } else {
          bag.called = called
          bag.restore(before.map(\.id), from: before)
          if !isJoining {
            chat.follow(there, to: place)
            Pockets.shared.follow(Pocket.shelf(new).id, to: Pocket.shelf(old).id)
          }
        }
        if path.contains(there) { path = been }
      })
  }
  /// Leaves a place that is no longer there.
  func settle() {
    path.removeAll { place in
      switch place {
      case .project(let id), .kind(let id, _), .deeds(let id): projects.project(id) == nil
      case .item(let id): item(id) == nil
      case .shelf(let name): !bag.groups.contains { $0.name == name }
      case .seen(let id), .seenThing(let id, _): seen(id) == nil
      default: false
      }
    }
  }

  var suggestions: [String] {
    guard asked == nil, done == nil else { return [] }
    switch place {
    case .all:
      return bag.loose.count < 2
        ? []
        : (bag.groups.count > 1 || bag.loose.count > 5 ? [String(localized: .suggestSort)] : []) + [
          String(localized: .suggestDayOff)
        ]
    case .project(let id), .kind(let id, _):
      var items = projects.items(id)
      if case .kind(_, let kind) = place { items = items.filter { $0.filed?.kind == kind } }
      func has(_ name: String) -> Bool { items.filter { $0.filed?.text(name) != nil }.count > 1 }
      return (items.count > 1 ? [String(localized: .suggestCompare)] : [])
        + (has(Filed.cost) ? [String(localized: .measureCheapest)] : [])
        + (has(Filed.place) ? [String(localized: .measureNearest)] : [])
        + (has(Filed.people) ? [String(localized: .suggestSeats)] : [])
    default: return []
    }
  }

  // MARK: What is said in the bar

  /// What is typed is talked over with Claude, wherever it is typed. Only what is handed over, and what waits for going out or coming home, stays with the iPhone.
  func talk(_ words: String) {
    let said = words.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !said.isEmpty else { return }
    // The first screen says that a wedding or a trip can be gathered by saying so.
    if place == .all, !chat.isOpen,
      let m = said.wholeMatch(of: /(.{1,20}?)(?:の準備|のこと)?を(?:まとめたい|集めたい|集め始めたい)[。！!]?/)
    {
      sheet = .project(Project(name: String(m.1))); return
    }
    let isHanded =
      Self.link(in: said) != nil
      || !chat.isOpen && chat.about == nil && place == .all
        && (Handed.isToKeep(said)
          || [.leaving, .home].contains(Ask.read(said, places: Watch.shared.places.map(\.name)).cue))
    if isHanded { say(said) } else { clear(); chat.say(said, at: place) }
  }
  func say(_ words: String) {
    let said = words.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !said.isEmpty else { return }
    // Once they talk, whatever is said belongs to the talk, but for something handed over.
    if chat.isOpen || chat.about != nil, Self.link(in: said) == nil {
      chat.say(said, at: place); return
    }
    if chat.isOpen { chat.close() }
    clear()
    if let project { tell(said, project); return }
    if let project = projects.all.filter({ said.contains($0.name) }).max(by: {
      $0.name.count < $1.name.count
    }) {
      let rest = said.replacing(project.name, with: "", maxReplacements: 1).replacing(
        /^(?:に|の|で|は|って|を)?[、,\s]*/, with: "")
      go(.project(project.id))
      if rest.isEmpty || rest.contains(/^(?:今)?(?:どう|は|を?見せて|[?？])/) { asked = said; return }
      // 「結婚式で着る服を買う」 is one thing; 「結婚式に、…」 only says where.
      tell(
        said.hasPrefix(project.name) && said.dropFirst(project.name.count).first == "に"
          ? rest : said, project, asking: rest)
      return
    }
    if let link = Self.link(in: said) { keep(link, said, nil); return }
    if let m = said.firstMatch(
      of: /^(.{1,20}?)(?:の準備|のこと|のプロジェクト)?(?:を|で)?(?:まとめたい|集めたい|集め始め|まとめて|まとめ始め)/)
    {
      sheet = .project(Project(name: String(m.1))); return
    }
    if Handed.isToKeep(said) { sheet = .hand(said); return }
    if let sought = KeptItem.sought(in: said)
      ?? (said.contains(/(?:見せて|探して)[。]?$/)
        ? said.replacing(/行きたい店|行きたい|(?:を|は)?(?:見せて|探して)|[はを。]/, with: "") : nil)
    {
      let found = bag.items.matching(sought)
      go(.shops)
      (shown, asked) = (found.map(\.id), said)
      answer =
        found.isEmpty
        ? String(localized: .measureHoldingNone(sought))
        : sought.isEmpty ? nil : String(localized: .measureHolding(sought, found.count))
      return
    }
    if said.contains(/予定.*(?:は|見せて|[?？])$|^予定$/) { go(.plans); asked = said; return }
    if Ask.read(said, places: Watch.shared.places.map(\.name)).cue != .undecided {
      sheet = .ask(Arrival(), said); return
    }
    chat.say(said, at: place)
  }

  /// Something said inside a project: a question, a link, a day, or something to do.
  private func tell(_ said: String, _ project: Project, asking: String? = nil) {
    if let link = Self.link(in: said) { keep(link, said, project); return }
    let ask = Ask.read(said, places: Watch.shared.places.map(\.name))
    if ask.cue == .undecided {
      // Asked among the venues, it is about the venues.
      let kind: String? = if case .kind(_, let kind) = place { kind } else { nil }
      // Weighing things against one another is for the companion; sorting by one number is not.
      if !said.contains(/比べ|どこがい|どれがい|どっち|分け|分かれ|すすめ|迷/),
        let found = Measure.answer(
          asking ?? said,
          among: projects.items(project.id).filter { kind == nil || $0.filed?.kind == kind })
      {
        if kind == nil, place != .project(project.id) { go(.project(project.id)) }
        (shown, answer, asked) = (found.items.map(\.id), found.words, said)
        return
      }
      chat.say(said, at: place)
      return
    }
    guard ask.cue == .time, let date = ask.date else {
      var draft = Arrival()
      draft.project = project.id
      sheet = .ask(draft, said)
      return
    }
    Task {
      await book(
        ask.title, at: date,
        isPlan: ask.isPlan || ask.title.contains(/下見|見学|試着|内見|フェア|相談|契約|チェックイン|出発/), project)
    }
  }

  /// A day that was decided is written down first and told after.
  private func book(_ title: String, at date: Date, isPlan: Bool, _ project: Project) async {
    var kept = Arrival(title: title, at: date)
    kept.project = project.id
    if case .item(let id) = place, let item = item(id) {
      (kept.kept, kept.title) = (
        id, title.count <= 4 ? String(localized: .chatOf(item.title, title)) : title
      )
    }
    if isPlan {
      guard let event = await now.plan(kept.title, at: date, changing: nil) else {
        done = Done(words: String(localized: .stillCalendarFailed))
        return
      }
      (kept.event, kept.starts, kept.at) = (event, date, date.addingTimeInterval(-3600))
    }
    await now.put(kept)
    let words =
      isPlan
      ? String(localized: .planAddedWhat(KeptItem.say(date, true), kept.title))
      : String(localized: .stillWillTell(KeptItem.say(date, true), kept.title))
    if isPlan {
      projects.did(Deed(project: project.id, item: kept.kept, words: words, isSeen: true))
    }
    withAnimation(.smooth) {
      done = Done(words: words, undo: { self.now.remove(kept, withPlan: isPlan) })
    }
  }

  private func keep(_ link: URL, _ said: String, _ project: Project?) {
    let rest = said.replacing(link.absoluteString, with: "").trimmingCharacters(
      in: .whitespacesAndNewlines)
    guard let id = bag.put(link: link, in: project?.id) else { return }
    if !rest.isEmpty, let item = item(id) { bag.note(rest, on: item) }
    done = Done(
      words: seen(String(localized: .stillWillRead), project),
      undo: { if let item = self.item(id) { self.bag.remove(item) } })
  }
  func keep(_ picture: Data) {
    guard let project else { Task { await handing.hand(picture) }; return }
    guard let id = bag.put(pictures: [picture], in: project.id) else { return }
    done = Done(
      words: seen(String(localized: .stillWillReadPicture), project),
      undo: { if let item = self.item(id) { self.bag.remove(item) } })
  }
  /// Said each time something goes where the other sees it.
  private func seen(_ words: String, _ project: Project?) -> String {
    sharing.partner(of: project?.id).map { String(localized: .stillSeenToo(words, $0)) } ?? words
  }
  func like(_ item: UUID, _ project: UUID) { sharing.like(item, in: project) }
  /// Tells what was done about who sees something, and what of it has to wait.
  func shared(_ id: UUID, _ words: String, _ back: @escaping () -> Void) {
    withAnimation(.smooth) { done = Done(words: words, undo: back) }
    Task {
      await sharing.reach()
      guard !sharing.late(id).isEmpty else { return }
      withAnimation(.smooth) {
        done = Done(words: String(localized: .audienceOffline), undo: back)
      }
    }
  }
  func hide(_ item: UUID, _ project: UUID) {
    let isHidden = sharing.isHidden(item, in: project), name = sharing.partner(of: project) ?? ""
    let back = sharing.hide(item, !isHidden, in: project)
    let words =
      isHidden ? String(localized: .stillShown(name)) : String(localized: .stillHidden)
    done = Done(words: words, undo: back)
    Task {
      await sharing.reach()
      guard let late = sharing.late(item, in: project), done?.words == words else { return }
      withAnimation(.smooth) { done = Done(words: late, undo: back) }
    }
  }
  /// Something loose goes into a project, from its own screen.
  func put(_ item: UUID, in project: Project) {
    let back = bag.moving([item], to: project.id)
    settle()
    if chat.isOpen {
      chat.did(String(localized: .stillPutIn(project.name)), at: .project(project.id), undo: back)
    } else {
      withAnimation(.smooth) {
        done = Done(words: seen(String(localized: .stillPutIn(project.name)), project), undo: back)
      }
    }
  }
  /// Says what becomes of the picture just handed over, with a way to take it back.
  func tell(_ word: Handing.Word, turnOn: @escaping () -> Void) {
    var said = Done(
      words: word.words,
      undo: { Task { await Handing.shared.undo(word.picture) } })
    said.picture = word.picture
    if word.kind == .silent { said.more = (String(localized: .handedTurnOn), turnOn) }
    done = said
  }
  func forget() { done = nil }
  /// The picture has been read or taken back, so nothing is left to promise.
  func untell() { if done?.picture != nil { done = nil } }
  /// It may be on its way out already when its button is pressed.
  func undo(_ said: Done) {
    said.undo?()
    if done?.id == said.id { done = nil }
  }
  func asMemo(_ said: Done) { said.asMemo?(); done = Done(words: String(localized: .stillAsMemo)) }

  static func link(in words: String) -> URL? {
    guard
      let found = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue)
        .firstMatch(in: words, range: NSRange(words.startIndex..., in: words))?.url,
      found.scheme?.hasPrefix("http") == true
    else { return nil }
    return found
  }
}

// MARK: Tiles

extension Still {
  struct Tile: Identifiable {
    enum Tint { case paper, navy, amber, sage, clay }
    enum Look {
      case picture(KeptItem), seen(PictureKey), tint(Tint), map
      /// A picture that is still on its way.
      case coming
    }
    enum Act {
      case go(Place), open(Sheet), read(Deed), toggle(UUID), link(URL), map(KeptItem.Shop), like(
        UUID, UUID), hide(UUID, UUID), write
    }
    let id: String
    var wide = false
    var rows = 2
    var look = Look.tint(.paper)
    var big: String?
    var title: String
    var note = ""
    var badge: String?
    var isDone = false
    /// What has not reached the others yet.
    var late: [String] = []
    var isFramed = false
    var act: Act?
    /// What it stands for on the first screen, where it shows its own colour and sign.
    var pocket: Pocket?
    /// Those it is shared with.
    var people: [String] = []
  }

  /// The pocket that is open, whichever part of it.
  var pocket: Pocket? {
    if case .shelf(let name) = place { return .shelf(name) }
    return project.map { Pocket(id: $0.id.uuidString, name: $0.name) }
  }

  var title: String {
    switch place {
    case .all: String(localized: .pocketTitle)
    case .project(let id): projects.project(id)?.name ?? ""
    case .kind(_, let kind): Filed.title(kind)
    case .item(let id): item(id)?.filed?.kind.map(Filed.title) ?? ""
    case .deeds: String(localized: .tileDeeds)
    case .shops: String(localized: .tileKept)
    case .shelf(let name): name
    case .plans: String(localized: .sendingPlans)
    case .todos: String(localized: .todoTitle)
    case .away: String(localized: .tileAway)
    case .seen(let id): seen(id)?.project.name ?? ""
    case .seenThing(let id, _): seen(id)?.project.name ?? ""
    }
  }

  /// Whose it is, under the name of the place.
  var whose: String? {
    switch place {
    case .seen(let id): return seen(id).map { String(localized: .seenBy(owner($0))) }
    case .project(let id):
      guard sharing.isTheirs(id), let name = sharing.person(of: id)?.name else { return nil }
      return sharing.audience(id).isEmpty
        ? String(localized: .seenWith(name)) : String(localized: .seenWithAudience(name))
    default: return nil
    }
  }
  /// Nothing can be said or put in where one only sees.
  var isSeenOnly: Bool {
    switch place {
    case .seen, .seenThing: true
    default: false
    }
  }

  func tiles(_ date: Date) -> [Tile] {
    switch place {
    case .all: return everything(date)
    case .project(let id):
      if let shown { return shown.compactMap(item).map { face($0, wide: true) } }
      return inside(id, date)
    case .kind(let id, let kind):
      return (shown?.compactMap(item) ?? projects.items(id).filter { $0.filed?.kind == kind }).map {
        face($0, wide: true)
      }
    case .item(let id): return item(id).map(details) ?? []
    case .deeds(let id):
      return projects.deeds(id).map { deed in
        Tile(
          id: deed.id.uuidString, wide: true, rows: 1, title: deed.words.replacing("\n", with: ""),
          note: Self.day(deed.at), act: deed.item.flatMap(item).map { .go(.item($0.id)) })
      }
    case .shops: return kept(shown?.compactMap(item) ?? bag.loose)
    case .shelf(let name): return kept(bag.loose.filter { $0.group == name })
    case .plans: return plans(date)
    case .todos: return now.ahead(date).filter { $0.event == nil }.map(todo)
    case .away:
      return projects.away.map {
        Tile(
          id: $0.id.uuidString, wide: true, rows: 1, title: $0.name,
          note: String(localized: .countItems(projects.items($0.id).count)),
          act: .go(.project($0.id)))
      }
    case .seen(let id): return seen(id).map { shown($0, date) } ?? []
    case .seenThing(let id, let thing): return seen(id).map { shown($0, thing) } ?? []
    }
  }

  private func everything(_ date: Date) -> [Tile] {
    var all: [Tile] = projects.all.enumerated().map { index, project in
      let items = projects.items(project.id), kinds = projects.kinds(project.id)
      let next = next(project.id, date).map { "\(Self.day($0.starts ?? date)) \($0.title)" }
      let note =
        next
        ?? (items.isEmpty
          ? String(localized: .tileEmpty)
          : kinds.prefix(3).map { "\(Filed.title($0.name)) \($0.items.count)" }.dotted)
      return Tile(
        id: project.id.uuidString, wide: index == 0 || projects.all.count == 2,
        look: items.first { !$0.pictures.isEmpty }.map(look)
          ?? .tint(index.isMultiple(of: 2) ? .navy : .sage), title: project.name,
        note: [
          sharing.isTheirs(project.id)
            ? sharing.person(of: project.id).map { String(localized: .tileWith($0.name)) }
            : !sharing.isFree(project.id)
              ? sharing.said(project.id).title
              : sharing.partner(of: project.id).map { String(localized: .tileShownTo($0)) },
          note,
        ].compactMap(\.self).joined(separator: "\n"), badge: project.day.flatMap { left($0, date) },
        act: .go(.project(project.id)),
        pocket: Pocket(id: project.id.uuidString, name: project.name),
        people: sharing.faces(of: project.id))
    }
    all += sharing.fromOthers.map { one in
      Tile(
        id: one.id, look: .tint(.sage), title: one.project.name,
        note: String(localized: .seenBy(owner(one))), act: .go(.seen(one.id)),
        pocket: Pocket(id: one.id, name: one.project.name), people: [owner(one)])
    }
    for group in bag.groups {
      all.append(
        Tile(
          id: "shelf\(group.name)",
          look: group.items.first { !$0.pictures.isEmpty }.map(look)
            ?? (group.items.contains { $0.shops.contains { $0.center != nil } }
              ? .map : .tint(.paper)),
          title: group.name, note: String(localized: .countItems(group.items.count)),
          act: .go(.shelf(group.name)), pocket: .shelf(group.name)))
    }
    for book in books.books {
      let month = books.entries(book, in: date),
        sum = Money.total(month.compactMap { $0.money(book) }).first
      all.append(
        Tile(
          id: book.id.uuidString, look: .tint(book.isMoney ? .amber : .clay),
          big: sum?.said ?? String(localized: .countItems(books.entries(book).count)),
          title: book.name,
          note: [
            sum == nil ? nil : String(localized: .tileMonth(month.count)),
            sharing.isTheirs(book.id)
              ? sharing.person(of: book.id).map { String(localized: .tileWith($0.name)) }
              : sharing.isFree(book.id) ? nil : sharing.said(book.id).title,
          ].compactMap(\.self).joined(separator: "\n"),
          act: .open(.notebook(book)), pocket: Pocket(id: book.id.uuidString, name: book.name),
          people: sharing.faces(of: book.id)))
    }
    let hasPockets = !all.isEmpty
    let coming = now.coming(date)
    if let first = coming.first {
      all.append(
        Tile(
          id: "plans", rows: 1, look: .tint(.navy), title: Self.day(first.at), note: first.title,
          act: .go(.plans)))
    }
    let todos = now.ahead(date).filter { $0.event == nil }
    if !todos.isEmpty {
      all.append(
        Tile(
          id: "todos", rows: todos.count > 1 ? 2 : 1,
          title: String(localized: .tileTodos(todos.count)),
          note: todos.prefix(3).map(\.title).joined(separator: "\n"), act: .go(.todos)))
    }
    // With pockets, a button above them makes another.
    if !hasPockets {
      all.append(
        Tile(
          id: "new", wide: true, rows: 1, title: String(localized: .tileNew),
          note: String(localized: .tileNewNote), act: .open(.project(Project(name: "")))))
    }
    if !hasPockets, all.count == 1 {
      all.append(
        Tile(
          id: "hint", wide: true, rows: 1, title: String(localized: .tileHint),
          note: String(localized: .tileHintNote)))
    }
    if !projects.away.isEmpty {
      all.append(
        Tile(
          id: "away", wide: true, rows: 1, title: String(localized: .tileAway),
          note: String(localized: .countItems(projects.away.count)),
          act: .go(.away)))
    }
    return all
  }

  private func kept(_ items: [KeptItem]) -> [Tile] {
    items.enumerated().map { index, item in
      Tile(
        id: item.id.uuidString, wide: index == 0 || !hasPicture(item),
        rows: hasPicture(item) ? 2 : 1, look: look(item), title: item.title, note: item.line,
        act: .open(.item(item.id)))
    }
  }
  private func inside(_ id: UUID, _ date: Date) -> [Tile] {
    guard let project = projects.project(id) else { return [] }
    var all: [Tile] = []
    let coming = coming(id, date), kinds = projects.kinds(id), items = projects.items(id)
    for deed in projects.deeds(id) where !deed.isSeen {
      all.append(
        Tile(
          id: deed.id.uuidString, wide: true, rows: 1, look: .tint(.amber),
          title: deed.words.replacing("\n", with: ""),
          note: deed.by != nil
            ? Self.day(deed.at)
            : deed.missing.isEmpty
              ? String(localized: .tileDeedTap)
              : String(
                localized: .deedMissing(deed.missing.map(Filed.title).formatted(.list(type: .and)))),
          act: .read(deed)))
    }
    for (index, next) in coming.enumerated() {
      guard let starts = next.starts else { continue }
      let isFirst = index == 0
      all.append(
        Tile(
          id: next.id.uuidString, wide: true, rows: isFirst ? 2 : 1, look: .tint(.navy),
          big: isFirst ? Self.day(starts) : nil, title: next.title,
          note: [
            isFirst ? nil : Self.day(starts),
            next.event == nil
              ? sharing.giver(of: next.id, in: id).map { String(localized: .tileDecided($0)) }
              : nil,
            next.event == nil
              ? String(localized: .tileNotInCalendar) : String(localized: .tileInCalendar),
          ].dotted,
          act: next.kept.flatMap(item).map { .go(.item($0.id)) } ?? .open(.ask(next, ""))))
    }
    for item in items where item.filed?.kind == nil {
      all.append(
        Tile(
          id: item.id.uuidString, wide: true, rows: 1, title: item.title,
          note: bag.looking == item.id
            ? String(localized: .tileReading) : String(localized: .tileWillRead),
          act: .open(.sorting(item.id))))
    }
    for kind in kinds where kind.name != Filed.memo {
      if kind.items.count == 1 { all.append(face(kind.items[0], wide: kinds.count == 1)); continue }
      let costs = kind.items.compactMap { Measure.yen($0.filed?.text(Filed.cost)) }
      let range =
        costs.count > 1
        ? costs.min().flatMap { low in
          costs.max().map { String(localized: .range(Self.yen(low), Self.yen($0))) }
        }
        : nil
      all.append(
        Tile(
          id: "\(id)\(kind.name)", wide: true,
          look: kind.items.first { !$0.pictures.isEmpty }.map(look) ?? .tint(.sage),
          title: Filed.title(kind.name),
          note: [
            [String(localized: .countItems(kind.items.count)), range].dotted,
            kind.items.prefix(3).map(\.title).formatted(.list(type: .and, width: .narrow)),
          ].joined(separator: "\n"),
          act: .go(.kind(id, kind.name))))
    }
    all.append(audience(.init(project)))
    all.append(
      project.day.map {
        Tile(
          id: "day", look: .tint(.amber), big: left($0, date) ?? "",
          title: String(localized: .tileUntil(project.name)),
          note: KeptItem.say($0, false), act: .open(.project(project)))
      }
        ?? Tile(
          id: "day", rows: 1, look: .tint(.amber), title: String(localized: .projectDay),
          note: String(localized: .tileDayNone),
          act: .open(.project(project))))
    for memo in kinds.first(where: { $0.name == Filed.memo })?.items ?? [] {
      all.append(
        Tile(
          id: memo.id.uuidString, rows: memo.title.count > 24 ? 2 : 1, look: .tint(.clay),
          title: memo.title, note: String(localized: .kindMemo), act: .open(.sorting(memo.id))))
    }
    all += now.arrivals.filter { $0.project == id && $0.event == nil && $0.starts == nil }.sorted {
      ($0.answer == nil ? 0 : 1, $0.title) < ($1.answer == nil ? 0 : 1, $1.title)
    }.map(todo)
    for (entry, book) in books.entries(of: id) {
      all.append(
        Tile(
          id: entry.id.uuidString, look: .tint(book.isMoney ? .amber : .clay),
          big: entry.money(book)?.said, title: entry.title(book),
          note: [
            [book.name, KeptItem.say(entry.day(book), false)].dotted,
            // Who sees an entry is up to its notebook, whatever project it is for.
            sharing.partner(of: id) != nil || sharing.partner(of: book.id) != nil
              ? sharing.seers(of: entry.id, in: book.id).map {
                String(localized: .tileSeenToo($0))
              } ?? String(localized: .entryOnlyYou) : nil,
          ].compactMap(\.self).joined(separator: "\n"), act: .open(.entry(entry))))
    }
    if sharing.isTheirs(id), let who = sharing.partner(of: id) {
      all.append(
        Tile(
          id: "add", wide: true, rows: 1, title: String(localized: .seenAdd),
          note: String(localized: .tileSeenToo(who)), act: .write))
    }
    if items.isEmpty {
      all.append(
        Tile(
          id: "hint", wide: true, title: String(localized: .tileProjectHint),
          note: String(localized: .tileProjectHintNote(project.name))))
    }
    let deeds = projects.deeds(id)
    if !deeds.isEmpty {
      all.append(
        Tile(
          id: "deeds", rows: 1, title: String(localized: .tileDeeds),
          note: String(localized: .countItems(deeds.count)), act: .go(.deeds(id))))
    }
    return all
  }

  private func details(_ item: KeptItem) -> [Tile] {
    guard let filed = item.filed else { return [] }
    let edit = Tile.Act.open(.sorting(item.id))
    var all = [
      Tile(
        id: item.id.uuidString, wide: true, rows: hasPicture(item) ? 4 : 2, look: look(item),
        title: item.title, note: item.note ?? "")
    ]
    if let plan = now.arrivals.first(where: {
      $0.kept == item.id && $0.answer == nil && ($0.starts ?? .distantPast) > .now
    }), let starts = plan.starts {
      all.append(
        Tile(
          id: "plan", wide: true, rows: 1, look: .tint(.navy), title: Self.day(starts),
          note: plan.title, act: .open(.ask(plan, ""))))
    }
    all += filed.facts.map { fact in
      let text = fact.shown
      return Tile(
        id: "f\(fact.name)", wide: text.count > 14, rows: text.count > 40 ? 2 : 1, title: text,
        note: [Filed.title(fact.name), fact.source.words].dotted, act: edit)
    }
    if let name = sharing.partner(of: filed.project) {
      let likes = sharing.likes(item.id, in: filed.project),
        isHidden = sharing.isHidden(item.id, in: filed.project)
      // What a person put in stays with both. What an agent put in is this person's own to keep.
      let giver = sharing.giver(of: item.id, in: filed.project),
        isMine = giver == nil || sharing.person(of: filed.project) == nil,
        who = sharing.seers(of: item.id, in: filed.project) ?? name
      if !isHidden, let name = sharing.person(of: filed.project)?.name {
        all.append(
          Tile(
            id: "like", rows: 1, look: .tint(.amber),
            title: likes.mine ? String(localized: .tileLiked) : String(localized: .tileLike),
            note: likes.theirs
              ? String(localized: .tileLikeTheirs(name))
              : likes.mine
                ? String(localized: .tileLikeTold(name)) : String(localized: .tileLikeWill(name)),
            act: .like(item.id, filed.project)))
      }
      let title =
        isHidden
        ? String(localized: .tileOnlyYou)
        : giver.map { String(localized: .deedBy($0)) } ?? String(localized: .tileSeenToo(who))
      let note =
        isHidden
        ? sharing.late(item.id, in: filed.project) ?? String(localized: .tileShow(name))
        : isMine ? String(localized: .tileHide) : String(localized: .tileSeenToo(who))
      // Half the width holds a title of eleven Japanese letters and a note of fourteen, or twice as many Latin ones.
      func width(_ text: String) -> Int { text.reduce(0) { $0 + ($1.isASCII ? 1 : 2) } }
      all.append(
        Tile(
          id: "hide", wide: width(title) > 22 || width(note) > 28, rows: 1, title: title,
          note: note,
          act: isHidden || isMine ? .hide(item.id, filed.project) : nil))
    }
    let missing = projects.missing(item)
    if !missing.isEmpty {
      all.append(
        Tile(
          id: "missing", wide: true, rows: 1, look: .tint(.clay),
          title: String(
            localized: .deedMissing(missing.map(Filed.title).formatted(.list(type: .and)))),
          note: String(localized: .tileMissingNote), act: edit))
    }
    if item.state == .unread {
      all.append(
        Tile(
          id: "unread", wide: true, rows: 1, look: .tint(.clay),
          title: String(localized: .tileUnread),
          note: String(localized: .tileUnreadNote)))
    }
    if let shop = item.shops.first, shop.center != nil {
      all.append(
        Tile(
          id: "map", look: .map, title: String(localized: .tileMap), note: shop.station ?? "",
          act: .map(shop)))
    }
    if let link = item.link {
      all.append(
        Tile(
          id: "link", rows: 1, title: String(localized: .tileOrigin), note: link.host() ?? "",
          act: .link(link)))
    }
    all.append(
      Tile(
        id: "edit", rows: 1, title: String(localized: .actionEdit),
        note: String(localized: .tileEditNote), act: edit))
    return all
  }

  private func plans(_ date: Date) -> [Tile] {
    now.coming(date).enumerated().map { index, plan in
      let item = now.shop(of: plan.title, at: plan.place)
      return Tile(
        id: "\(plan.title)\(plan.at)", wide: index == 0, rows: index == 0 ? 2 : 1,
        look: index == 0 ? .tint(.navy) : .tint(.paper), big: index == 0 ? Self.day(plan.at) : nil,
        title: plan.title, note: index == 0 ? plan.place ?? "" : Self.day(plan.at),
        act: item.map { $0.filed == nil ? .open(.item($0.id)) : .go(.item($0.id)) })
    }
  }
  private func todo(_ arrival: Arrival) -> Tile {
    let isDone = arrival.answer != nil
    return Tile(
      id: arrival.id.uuidString, wide: arrival.title.count > 11, rows: 1, title: arrival.title,
      note: isDone
        ? String(localized: .todoDone)
        : arrival.cue == .undecided ? String(localized: .tileTodoTap) : arrival.note,
      isDone: isDone,
      act: arrival.cue == .undecided || isDone ? .toggle(arrival.id) : .open(.ask(arrival, "")))
  }
  private func face(_ item: KeptItem, wide: Bool) -> Tile {
    let isAmongItsKind: Bool = if case .kind = place { true } else { false }
    let filed = item.filed,
      facts = [Filed.cost, Filed.people, Filed.place].compactMap { filed?.text($0) }
    return Tile(
      id: item.id.uuidString, wide: wide, rows: wide && hasPicture(item) ? 3 : 2,
      look: look(item), title: item.title,
      note: [
        wide ? facts.joined(separator: "\n") : facts.first ?? filed?.text(Filed.remark),
        sharing.isTheirs(filed?.project)
          ? sharing.giver(of: item.id, in: filed?.project).map { String(localized: .deedBy($0)) }
            ?? String(localized: .seenByMe) : nil,
      ].compactMap(\.self).joined(separator: "\n"),
      badge: isAmongItsKind ? nil : filed?.kind.map(Filed.title), act: .go(.item(item.id)))
  }
  private func look(_ item: KeptItem) -> Tile.Look {
    !item.pictures.isEmpty
      ? .picture(item)
      : sharing.isComing(item.id, in: item.filed?.project) ? .coming : .tint(.paper)
  }
  /// Here or on its way, so that nothing moves once it comes.
  private func hasPicture(_ item: KeptItem) -> Bool {
    !item.pictures.isEmpty || sharing.isComing(item.id, in: item.filed?.project)
  }
  private func next(_ project: UUID, _ date: Date) -> Arrival? { coming(project, date).first }
  private func coming(_ project: UUID, _ date: Date) -> [Arrival] {
    now.arrivals.filter {
      $0.project == project && $0.answer == nil && ($0.starts ?? .distantPast) > date
    }.sorted { ($0.starts ?? date) < ($1.starts ?? date) }
  }
  private func left(_ day: Date, _ date: Date) -> String? {
    let days =
      Calendar.current.dateComponents(
        [.day], from: Calendar.current.startOfDay(for: date),
        to: Calendar.current.startOfDay(for: day)
      ).day ?? 0
    return days < 0
      ? nil : days == 0 ? String(localized: .dayToday) : String(localized: .tileDaysLeft(days))
  }
  static func day(_ date: Date) -> String { Arrival.say(date) }
  static func yen(_ amount: Double, places: Int = 1) -> String {
    amount.formatted(
      .currency(code: "JPY").notation(.compactName).precision(.fractionLength(0...places))
        .presentation(
          Locale.current.isJapanese ? .fullName : .standard))
  }
}
