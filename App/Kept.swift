import Assistant
import Kept
import MapKit
import SwiftUI
import Vision

@Observable final class Bag {
  static let shared = Bag()
  private(set) var items: [KeptItem] = []
  /// What the person calls the groups that things are put into by themselves.
  var called: [String: String] = [:] {
    didSet { if isLoaded { Safekeeping.shared.save(called, \.called, "shelves") } }
  }
  /// The one being looked up now.
  private(set) var looking: UUID?
  private(set) var isSignedOut = false
  private(set) var isUsedUp = false
  var trouble: String?
  /// Opened from anywhere, such as the bag or a request in words.
  var opened: KeptItem.ID?
  @ObservationIgnored var reader: () -> SharedReader? = { nil }
  @ObservationIgnored private var isLoaded = false
  @ObservationIgnored private var isRunning = false
  @ObservationIgnored private var usedUpOn: Date?
  @ObservationIgnored private let thumbs = NSCache<NSString, UIImage>()

  init() { load() }

  /// Whether what the item holds may be sent. Nothing until the person has said.
  private func may(_ item: KeptItem) -> [Sending.Kind: Bool?] {
    Sending.shared.permits.answers(for: item)
  }
  func isAllowed(_ item: KeptItem) -> Bool { Sending.shared.permits.mayRead(item) }
  /// The kinds that something kept is waiting for a word on.
  var unasked: [Sending.Kind] {
    let kinds = Set(
      items.filter { $0.state == .waiting }.flatMap { item in
        may(item).filter { $0.value == nil }.keys
      })
    return Sending.Kind.allCases.filter(kinds.contains)
  }
  /// Why something is not read yet.
  var notice: String? {
    let waiting = items.filter { $0.state == .waiting && $0.filed?.kind != Filed.memo }
    guard !waiting.isEmpty else { return nil }
    if !waiting.contains(where: isAllowed), unasked.isEmpty { return String(localized: .bagOff) }
    if isSignedOut { return String(localized: .bagNeedsSignIn) }
    if isUsedUp { return String(localized: .bagUsedUp) }
    return looking == nil && unasked.isEmpty ? String(localized: .bagLater) : nil
  }

  /// Something only the person can say, for the companion to bring up.
  var question: KeptItem? { loose.first { $0.state == .unread || $0.doubtful != nil } }

  /// Those in no project.
  var loose: [KeptItem] { items.filter { $0.filed == nil } }

  /// Puts something handed over into a project, or among the rest.
  @discardableResult func put(
    link: URL? = nil, text: String? = nil, pictures: [Data] = [], in project: Project.ID?,
    isMemo: Bool = false
  ) -> KeptItem.ID? {
    load()
    guard isLoaded else { trouble = String(localized: .bagNotSaved); return nil }
    var item = KeptItem(link: link, text: text)
    item.filed = project.map { Filed(project: $0, kind: isMemo ? Filed.memo : nil) }
    if isMemo { item.state = .settled }
    do {
      for picture in pictures { try keep(picture, in: &item) }; item.isPictured = !pictures.isEmpty
    } catch { trouble = String(localized: .bagPictureNotSaved); return nil }
    items.insert(item, at: 0)
    store()
    if !isMemo { Task { await lookUp() } }
    return item.id
  }
  var isReady: Bool { isLoaded }
  /// Something the other put into a shared project.
  func receive(_ item: KeptItem) { items.insert(item, at: 0); store() }
  /// Puts it in only if that can be written.
  func keep(_ item: KeptItem) throws {
    let new = [item] + items.filter { $0.id != item.id }
    try Safekeeping.shared.put(new, \.items, "kept")
    items = new
  }
  /// Read anew for the project it goes into. Only the person's where it was, it is so there too.
  func move(_ id: UUID, to project: Project.ID, isOnlyMine: Bool? = nil) {
    let from = items.first { $0.id == id }?.filed?.project
    if isOnlyMine ?? Sharing.shared.isHidden(id, in: from) {
      Sharing.shared.hide(id, true, in: project)
    }
    // A memo is the person's own words. They are not read, so they are not sent.
    if items.first(where: { $0.id == id })?.filed?.kind == Filed.memo {
      change(id) { $0.filed = Filed(project: project, kind: Filed.memo) }; return
    }
    change(id) {
      $0.filed = Filed(project: project);
      ($0.state, $0.tries, $0.next) = (
        $0.link == nil && $0.text == nil && $0.pictures.isEmpty ? .settled : .waiting, 0, nil
      )
    }
    Task { await lookUp() }
  }
  func take(_ id: UUID, outOf project: Project.ID) {
    Projects.shared.forget(id)
    change(id) {
      $0.filed = nil; if $0.finding == nil { $0.state = .settled }
    }
  }
  /// The person's word on what it is and what is known of it.
  func set(_ id: UUID, name: String, _ filed: Filed) {
    change(id) { $0.sort(name: name == $0.title ? nil : name, filed) }
  }

  private static func folder() -> URL { .applicationSupportDirectory.appending(path: "kept") }
  func load() {
    guard !isLoaded else { return }
    switch Safekeeping.shared.read(\.self) {
    case .notYet: return
    case .kept(let files):
      (items, called) = (files.items, files.called)
      if Safekeeping.shared.isLost { trouble = String(localized: .bagNotLoaded) }
      isLoaded = true
      Safekeeping.clear(
        .things, in: Self.folder(),
        but: Set(items.flatMap(\.pictures) + Articles.shared.pictures(on: items.map(\.id))))
      return
    case .inFile: break
    }
    let url = file("kept")
    guard FileManager.default.fileExists(atPath: url.path) else { isLoaded = true; return }
    guard let data = try? Data(contentsOf: url) else { return }
    do { items = try JSONDecoder().decode([KeptItem].self, from: data) } catch {
      setAside("kept")
      trouble = String(localized: .bagNotLoaded)
    }
    called = stored("shelves") ?? [:]
    isLoaded = true
  }
  /// Takes in what was done to the cards themselves.
  func reread() {
    guard isLoaded, case .kept(let now) = Safekeeping.shared.read(\.items) else { return }
    items = now
  }
  private func store() { if isLoaded { Safekeeping.shared.save(items, \.items, "kept") } }
  func alter(_ id: UUID, _ make: (inout KeptItem) -> Void) { change(id, make) }
  private func change(_ id: UUID, _ make: (inout KeptItem) -> Void) {
    guard let index = items.firstIndex(where: { $0.id == id }) else { return }
    make(&items[index])
    store()
  }

  /// Takes what the share sheet left, then looks up whatever has not been.
  func check() async {
    load()
    guard isLoaded else { return }
    for drop in Drop.waiting() {
      if !items.contains(where: { $0.id == drop.id }) {
        var item = KeptItem(
          id: drop.id, at: drop.at, link: drop.link, text: drop.text, note: drop.note,
          preview: drop.preview)
        item.filed = drop.project.flatMap(Projects.shared.project).map { Filed(project: $0.id) }
        do {
          for name in drop.pictures {
            try keep(Data(contentsOf: drop.folder().appending(path: name)), in: &item)
          }; item.isPictured = !drop.pictures.isEmpty && drop.preview == nil
        } catch { trouble = String(localized: .bagSharedPictureFailed); continue }
        items.insert(item, at: 0)
        store()
      }
      drop.remove()
    }
    await lookUp()
  }

  private func lay(_ picture: Data, as name: String) throws {
    try FileManager.default.createDirectory(at: Self.folder(), withIntermediateDirectories: true)
    var url = Self.folder().appending(path: name)
    try picture.write(
      to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    var values = URLResourceValues()
    values.isExcludedFromBackup = true
    try? url.setResourceValues(values)
  }
  /// Puts a picture beside the others, and gives its name.
  func lay(_ picture: Data) throws -> String {
    let name = "\(UUID()).jpg"
    try lay(picture, as: name)
    return name
  }
  private func keep(_ picture: Data, in item: inout KeptItem) throws {
    let name = try lay(picture)
    if item.pictures.isEmpty, let size = UIImage(data: picture)?.size, size.width > 0 {
      item.shape = size.height / size.width
    }
    item.pictures.append(name)
  }

  func picture(_ item: KeptItem, wide: Bool = false) -> UIImage? {
    item.pictures.first.flatMap { picture(named: $0, wide: wide) }
  }
  func picture(named name: String, wide: Bool) -> UIImage? {
    let key = "\(name) \(wide)" as NSString
    if let known = thumbs.object(forKey: key) { return known }
    guard let data = try? Data(contentsOf: Self.folder().appending(path: name)),
      let small = PagePreview.shrink(data, to: wide ? 1400 : 600), let image = UIImage(data: small)
    else { return nil }
    thumbs.setObject(image, forKey: key)
    return image
  }

  /// Takes in the picture the other sent for something, before the person's own. One that came before it goes.
  func receive(_ picture: Data, as name: String, for id: UUID, inPlaceOf old: Set<String>) throws {
    guard let item = items.first(where: { $0.id == id }), !item.pictures.contains(name) else {
      return
    }
    try lay(picture, as: name)
    change(id) {
      $0.take(name, inPlaceOf: old)
      if let size = UIImage(data: picture)?.size, size.width > 0 {
        $0.shape = size.height / size.width
      }
    }
    for name in old where item.pictures.contains(name) {
      try? FileManager.default.removeItem(at: Self.folder().appending(path: name))
    }
  }
  /// Where a picture of something lies, when it is here.
  func place(of name: String) -> URL? {
    let url = Self.folder().appending(path: name)
    return FileManager.default.fileExists(atPath: url.path) ? url : nil
  }

  /// The person's first picture as it was given.
  func whole(_ item: KeptItem) -> Data? {
    item.ownPictures(Sharing.shared.pictureFiles).first.flatMap {
      try? Data(contentsOf: Self.folder().appending(path: $0))
    }
  }

  func lookUp() async {
    guard !isRunning else { return }
    isRunning = true
    defer { isRunning = false; looking = nil }
    while let item = items.last(where: {
      isAllowed($0) && ($0.next ?? .distantPast) <= .now
    }) {
      if let usedUpOn, Calendar.current.isDateInToday(usedUpOn) { return }
      guard let reader = reader() else { isSignedOut = true; return }
      isSignedOut = false
      looking = item.id
      guard await look(at: item, with: reader) else { return }
    }
  }

  /// False when going on with the others would fail the same way.
  private func look(at item: KeptItem, with reader: SharedReader) async -> Bool {
    if let link = item.link, item.preview == nil {
      let found = await PagePreview.fetch(link), post = await Self.post(link)
      change(item.id) {
        if let (preview, picture) = found {
          $0.preview = preview; if $0.pictures.isEmpty, let picture { try? keep(picture, in: &$0) }
        }
        if let post, $0.filed?.kind != Filed.memo, $0.text?.contains(post) != true {
          $0.text = [$0.text, post].compactMap(\.self).joined(separator: "\n")
        }
      }
    }
    if item.wordsInPicture == nil {
      var lines: [String] = []
      let now = items.first { $0.id == item.id }
      for name in now?.ownPictures(Sharing.shared.pictureFiles) ?? [] {
        if let data = try? Data(contentsOf: Self.folder().appending(path: name)) {
          lines += await Self.words(in: data)
        }
      }
      change(item.id) { $0.wordsInPicture = lines.joined(separator: "\n") }
    }
    // Looking takes a while. In it, the person may have made a memo of it, or said no.
    guard let now = items.first(where: { $0.id == item.id }), isAllowed(now) else { return true }
    do {
      if let filed = now.filed { try await sort(now, filed, with: reader); return true }
      let finding = try await reader.read(
        .init(
          link: now.link, title: now.preview?.title,
          text: [now.text, now.preview?.words].compactMap(\.self).joined(separator: "\n"),
          wordsInPicture: now.wordsInPicture, note: now.note))
      // With nothing but a link or a picture, nobody can tell whether it was about a shop.
      let hasWords = [now.text, now.preview?.words, now.wordsInPicture].contains {
        !($0 ?? "").isEmpty
      }
      var shops: [KeptItem.Shop] = []
      for place in finding.places.prefix(10) { shops.append(await Self.find(place)) }
      change(item.id) { $0.learn(finding, shops, hadWords: hasWords) }
      return true
    } catch {
      switch error {
      case .signedOut: isSignedOut = true
      case .dailyLimit: usedUpOn = .now; isUsedUp = true
      case .failed:
        change(item.id) {
          $0.tries += 1;
          $0.next = .now.addingTimeInterval(min(60 * pow(4, Double($0.tries - 1)), 86400))
        }; return true
      }
      return false
    }
  }

  /// Sorts it into its project and leaves word of what was done.
  private func sort(_ item: KeptItem, _ filed: Filed, with reader: SharedReader)
    async throws(SharedRefusal)
  {
    let projects = Projects.shared
    guard let project = projects.project(filed.project) else {
      change(item.id) { $0.filed = nil }; return
    }
    let page = if let link = item.link { await Page.words(link) } else { String?.none }
    guard let item = items.first(where: { $0.id == item.id }), item.filed?.project == project.id,
      isAllowed(item)
    else { return }
    let words = String(
      [item.text, item.preview?.title, item.preview?.words, item.wordsInPicture, page].compactMap(
        \.self
      ).filter { !$0.isEmpty }.joined(separator: "\n").prefix(8000))
    var values: [HandedReading.Value] = []
    if !words.isEmpty {
      let kinds = projects.kinds(project.id).map(\.name)
      if case .write(_, let found, _) = try await reader.read(
        HandedThing(
          request: project.request(kinds: kinds, note: item.note),
          wordsInPicture: Handed.hidden(words), picture: nil, notebooks: [project.shape],
          declined: []))
      {
        values = found
      }
    }
    var new = Filed(project.id, values, page: [words, item.note ?? ""].joined(separator: "\n"))
    let name = values.first { $0.field == "名前" }?.value
    var shops: [KeptItem.Shop] = []
    // Only what the map surely has under that name: a maker's or a mover's office is no place to go.
    if let name, item.link != nil {
      let shop = await Self.find(
        .named(
          name, new.text("場所").flatMap { $0.firstMatch(of: /([^\s、。]+駅)/).map { String($0.1) } }))
      if shop.isSure, shop.center != nil, new.text("場所") != nil { shops = [shop] }
      if let station = shops.first?.station, Measure.walk(new.text("場所")) == nil {
        new.set("場所", station, .looked)
      }
    }
    // Moved, taken out, named by the person, or made a memo while it was read and looked for on the map.
    guard let there = items.first(where: { $0.id == item.id }), there.state == .waiting,
      let filed = there.filed, filed.project == project.id, filed.kind != Filed.memo
    else { return }
    if new.kind == nil { new.kind = Filed.other }
    new = new.keeping(filed)
    change(item.id) {
      $0.filed = new
      $0.shops = shops
      if let name {
        $0.finding = .init(
          kind: shops.isEmpty ? .other : .place, name: name, summary: new.text("ひとこと"), places: [],
          starts: nil, ends: nil, hours: nil)
      }
      $0.state = name == nil ? .unread : .found
    }
    guard let now = items.first(where: { $0.id == item.id }) else { return }
    let said =
      name.map { String(localized: .deedPutIn($0, Filed.title(new.kind ?? Filed.other))) }
      ?? String(localized: .deedUnread(now.title))
    projects.did(
      Deed(
        project: project.id, item: item.id, words: said, facts: new.facts,
        missing: name == nil ? [] : projects.missing(now)))
  }

  /// All of a post's words, from X's own way to show a post elsewhere.
  private static func post(_ link: URL) async -> String? {
    guard let host = link.host(),
      ["x.com", "www.x.com", "twitter.com", "mobile.twitter.com"].contains(host),
      link.path().contains("/status/")
    else { return nil }
    var way = URLComponents(string: "https://publish.twitter.com/oembed")
    way?.queryItems = [
      .init(name: "url", value: link.absoluteString), .init(name: "omit_script", value: "1"),
    ]
    struct Post: Decodable { let html: String }
    guard let url = way?.url, let (data, _) = try? await URLSession.shared.data(from: url),
      let post = try? JSONDecoder().decode(Post.self, from: data)
    else { return nil }
    let words = post.html.replacing(/<br\s*\/?>/, with: "\n").replacing(/<[^>]+>/, with: " ")
    return ["&amp;": "&", "&lt;": "<", "&gt;": ">", "&quot;": "\"", "&#39;": "'", "&mdash;": "—"]
      .reduce(words) { $0.replacing($1.key, with: $1.value) }.trimmingCharacters(
        in: .whitespacesAndNewlines)
  }

  @concurrent static func words(in picture: Data) async -> [String] {
    var request = RecognizeTextRequest()
    request.recognitionLanguages = [.init(identifier: "ja-JP"), .init(identifier: "en-US")]
    request.recognitionLevel = .accurate
    return ((try? await request.perform(on: picture)) ?? []).compactMap {
      $0.topCandidates(1).first?.string
    }
  }

  // MARK: The map

  static func search(_ words: String) async throws -> [MKMapItem] {
    let request = MKLocalSearch.Request()
    request.naturalLanguageQuery = words
    // All of Japan: the search is not told where the person is.
    request.region = .init(
      center: .init(latitude: 36.5, longitude: 138),
      span: .init(latitudeDelta: 20, longitudeDelta: 20))
    do { return try await MKLocalSearch(request: request).start().mapItems } catch let error
      as MKError where error.code == .placemarkNotFound
    { return [] }
  }

  private static func find(_ place: SharedFinding.Place) async -> KeptItem.Shop {
    var shop = KeptItem.Shop(name: place.name, area: place.area)
    let asked = [[place.name, place.area].compactMap(\.self).joined(separator: " "), place.name]
    var same: [MKMapItem] = [], near: MKMapItem?
    for words in asked {
      let found = (try? await search(words)) ?? []
      same += found.filter { Names.isSame($0.name, place.name) }
      near = near ?? found.first { Names.isAlike($0.name, place.name) }
    }
    // The same name also stands in other towns.
    for item in same.prefix(4) {
      var here = shop
      await put(item, in: &here)
      if let area = place.area, Names.isAt(area, here) { here.isSure = true; return here }
      if shop.center == nil { shop = here }
    }
    if shop.center == nil, let near { await put(near, in: &shop) }
    shop.isSure = place.area == nil && same.count == 1
    return shop
  }
  static func put(_ item: MKMapItem, in shop: inout KeptItem.Shop) async {
    (shop.latitude, shop.longitude) = (
      item.location.coordinate.latitude, item.location.coordinate.longitude
    )
    shop.address = item.address?.fullAddress.replacing("\n", with: " ")
    shop.station = await station(near: item.location)
    if !Names.isSame(item.name, shop.name), let name = item.name {
      shop.area = KeptItem.Shop.onMap + "「\(name)」"
    }
  }
  private static func station(near place: CLLocation) async -> String? {
    let request = MKLocalPointsOfInterestRequest(center: place.coordinate, radius: 1500)
    request.pointOfInterestFilter = .init(including: [.publicTransport])
    guard let found = try? await MKLocalSearch(request: request).start().mapItems else {
      return nil
    }
    let near = found.filter {
      $0.name?.hasSuffix("駅") == true || $0.name?.hasSuffix("Station") == true
    }.map {
      ($0.name ?? "", $0.location.distance(from: place))
    }.min { $0.1 < $1.1 }
    return near.map { String(localized: .shopNear($0.0, max(Int(($0.1 / 50).rounded()) * 50, 50))) }
  }

  // MARK: The person's word

  func settle(_ item: KeptItem) { change(item.id) { $0.state = .settled } }
  func confirm(_ item: KeptItem) {
    change(item.id) {
      if !$0.shops.isEmpty {
        $0.shops[0].isSure = true;
        if $0.shops[0].area?.hasPrefix(KeptItem.Shop.onMap) == true { $0.shops[0].area = nil }
      }
    }
  }
  /// Another shop, or none of those on the map.
  func set(_ found: MKMapItem?, for item: KeptItem, instead shop: KeptItem.Shop? = nil) async {
    var new = shop ?? KeptItem.Shop(name: "")
    guard let found else {
      change(item.id) { item in
        if let index = item.shops.firstIndex(where: { $0.id == new.id }) {
          item.shops[index] = .init(id: new.id, name: new.name, isSure: true)
        }
      }; return
    }
    new.name = found.name ?? new.name
    new.area = nil
    await Self.put(found, in: &new)
    new.isSure = true
    change(item.id) { item in
      if let index = item.shops.firstIndex(where: { $0.id == new.id }) {
        item.shops[index] = new
      } else {
        item.shops.append(new)
      }
      if item.shops.count == 1 {
        item.finding = .init(
          kind: item.finding?.kind == .event ? .event : .place,
          name: item.finding?.kind == .event ? item.finding?.name : new.name,
          summary: item.finding?.summary, places: [], starts: item.finding?.starts,
          ends: item.finding?.ends, hours: nil)
      }
      item.state = .found
    }
  }
  /// Whether the person was there, on the day of the guess if there is one.
  func say(_ wasThere: Bool?, of item: KeptItem) {
    let day = StayLog.shared.been(item)?.day
    change(item.id) {
      ($0.wasThere, $0.said, $0.went) = (wasThere, .now, wasThere == true ? day : nil)
    }
  }

  func note(_ words: String, on item: KeptItem) {
    change(item.id) { $0.note = words.isEmpty ? nil : words }
  }
  /// Reads it again with a picture of the post.
  func add(_ picture: Data, to item: KeptItem) async {
    guard let small = PagePreview.shrink(picture) else {
      trouble = String(localized: .askPictureFailed); return
    }
    change(item.id) {
      try? keep(small, in: &$0); $0.isPictured = true; $0.wordsInPicture = nil;
      ($0.state, $0.tries, $0.next) = (.waiting, 0, nil)
      // Nothing was found of what it is, and now there may be.
      if $0.filed?.kind == Filed.other { $0.filed?.kind = nil }
    }
    await lookUp()
  }
  /// What the thing points to, which goes along only when the person says so.
  func others(of item: KeptItem) -> Others? {
    Safekeeping.shared.keeper?.others(of: [item.id], \.title)
  }
  /// As the person said. The cards it points to stay unless they go along.
  func remove(_ item: KeptItem, withOthers: Bool) {
    guard let keeper = Safekeeping.shared.keeper,
      others(of: item).map({ $0.said != nil }) == true
    else { return remove(item) }
    let before = items, drawn = Articles.shared.pictures(on: before.map(\.id))
    let edits = keeper.removal(of: [item.id], withOthers: withOthers)
    // It stays, all of it, where it can't be written.
    guard (try? keeper.apply(edits)) != nil else { return }
    Safekeeping.reread()
    let left = Set(items.map(\.id)), gone = before.filter { !left.contains($0.id) }
    let still = Set(Articles.shared.pictures(on: items.map(\.id)))
    Safekeeping.leave(
      gone.flatMap(\.pictures) + drawn.filter { !still.contains($0) }, of: .things)
    gone.forEach { Projects.shared.forget($0.id) }
  }
  func remove(_ item: KeptItem) {
    Safekeeping.leave(Articles.shared.pictures(on: [item.id]), of: .things)
    Projects.shared.forget(item.id)
    for name in item.pictures {
      try? FileManager.default.removeItem(at: Self.folder().appending(path: name))
    }
    items.removeAll { $0.id == item.id }
    store()
  }

}
