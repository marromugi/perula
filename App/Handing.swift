import Assistant
import Kept
import Network
import SwiftUI
import UserNotifications

/// The pictures handed over: kept first, read while the person does something else, and asked about one at a time.
@Observable final class Handing {
  static let shared = Handing()
  /// Said once at the bottom of the screen, about the picture just handed over.
  struct Word: Equatable {
    enum Kind { case taken, offline, silent, usedUp, signedOut }
    let picture: UUID
    var kind: Kind
  }

  private(set) var pictures = HandedPictures()
  private(set) var hold: HandedPictures.Hold?
  private(set) var word: Word?
  /// Kept while the person was not looking, or by their answer, and not told on the screen yet.
  private(set) var kept: [Entry.ID] = []
  /// Handed over since the app was opened.
  private(set) var fresh: Set<UUID> = []
  /// The one a notification was about goes before the others.
  private(set) var chosen: UUID?
  /// Counts the times something brought the person to the first screen, where the pictures are asked about.
  private(set) var calls = 0
  /// What the person said on a notification they want to do on the screen.
  var wish: HandedPicture.Wish?
  /// The day the person has read that no more can be read on.
  private var restedOn: Date?
  var trouble: String?

  @ObservationIgnored private var isLoaded = false
  @ObservationIgnored private var isGoing = false
  @ObservationIgnored private var sending: Set<UUID>?
  /// Those whose reply has come and is not taken in yet.
  @ObservationIgnored private var arriving: Set<UUID> = []
  @ObservationIgnored private var waking: Task<Void, Never>?
  /// What came while the app was closed, one after another.
  @ObservationIgnored private var settling: Task<Void, Never>?
  @ObservationIgnored private var isThrough: (() -> Void)?
  @ObservationIgnored private var isOnline = true
  @ObservationIgnored private let monitor = NWPathMonitor()
  @ObservationIgnored private let thumbs = NSCache<NSString, UIImage>()
  private var center: UNUserNotificationCenter { .current() }
  private var reader: SharedReader? { Account.shared.reader }

  @ObservationIgnored private lazy var courier = Courier(
    came: { [unowned self] in line($0, $1, $2) }, isThrough: { [unowned self] in through() })

  init() {
    monitor.pathUpdateHandler = { path in
      let isOnline = path.status == .satisfied
      Task { @MainActor in Handing.shared.isOnline = isOnline }
    }
    monitor.start(queue: .main)
  }

  // MARK: What is kept

  private static let folder = URL.applicationSupportDirectory.appending(path: "handed")

  /// False while a file can't be read, as before the first unlock after a restart: what seems missing would be taken for lost.
  private func load() -> Bool {
    if isLoaded { return true }
    Notebooks.shared.load()
    Bag.shared.load()
    guard Notebooks.shared.isReady, Bag.shared.isReady, isOpen("handed") else { return false }
    pictures = stored("handed") ?? HandedPictures()
    isLoaded = true
    tidy()
    return true
  }
  /// False when it could not be written, and then the person is told.
  @discardableResult private func store() -> Bool {
    do { try write(pictures, "handed") } catch {
      trouble = String(localized: .bagNotSaved); return false
    }
    return true
  }
  /// Deletes the pictures that are done with, and takes in those the list has lost.
  private func tidy() {
    let files = FileManager.default
    var found: [String: Date] = [:]
    if files.fileExists(atPath: Self.folder.path) {
      guard
        let all = try? files.contentsOfDirectory(
          at: Self.folder, includingPropertiesForKeys: [.creationDateKey])
      else { return }
      for url in all {
        found[url.lastPathComponent] =
          (try? url.resourceValues(forKeys: [.creationDateKey]).creationDate) ?? .now
      }
    }
    let spare = pictures.resume(
      files: found, books: Notebooks.shared.all, items: Bag.shared.items)
    // The list as it was written last may still ask about them.
    guard store() else { return }
    for name in spare { try? files.removeItem(at: Self.folder.appending(path: name)) }
  }

  /// Changes the pictures and what they are kept in. The notebooks and what `keep` writes go first, and the pictures
  /// last, and `done` is called once those are written too. Nil when what goes first could not be written, and then
  /// nothing has changed.
  private func change<T>(
    keep: (T) throws -> Void = { _ in }, done: () -> Void = {},
    _ make: (inout HandedPictures, inout NotebooksFile) -> T
  ) -> T? {
    guard load() else { return nil }
    var new = pictures
    do {
      let made = try Notebooks.shared.change(picturesFrom: Self.folder) { make(&new, &$0) }
      try keep(made)
      pictures = new
      if store() { done() }
      return made
    } catch {
      trouble = String(localized: .bagNotSaved)
      return nil
    }
  }

  /// The notebooks others see. Nothing goes into one before the person has seen it and who else will.
  private var seen: Set<Notebook.ID> {
    Set(Notebooks.shared.books.map(\.id).filter(Sharing.shared.isSeen))
  }
  func picture(_ id: UUID) -> HandedPicture? { pictures.all.first { $0.id == id } }
  private func data(_ id: UUID) -> Data? {
    try? Data(contentsOf: Self.folder.appending(path: HandedPicture.file(id)))
  }
  func image(_ id: UUID, size: Int = 600) -> UIImage? {
    let key = "\(id) \(size)" as NSString
    if let known = thumbs.object(forKey: key) { return known }
    guard let image = data(id).flatMap({ PagePreview.shrink($0, to: size) }).flatMap(UIImage.init)
    else { return nil }
    thumbs.setObject(image, forKey: key)
    return image
  }

  // MARK: Handing over

  /// Keeps it and goes back at once. Reading goes on by itself. `old` is the one it stands in for, which stays when
  /// this one can't be kept.
  func hand(_ picture: Data, request: String? = nil, insteadOf old: UUID? = nil) async {
    // Held until sending has asked for time of its own, so that iOS doesn't stop the app in between.
    let allowance = Allowance()
    defer { allowance.end() }
    guard let small = await Self.shrink(picture) else {
      trouble = String(localized: .askPictureFailed); return
    }
    guard load() else { trouble = String(localized: .bagNotSaved); return }
    let id = UUID()
    do {
      try FileManager.default.createDirectory(at: Self.folder, withIntermediateDirectories: true)
      var file = Self.folder.appending(path: HandedPicture.file(id)), values = URLResourceValues()
      try small.write(
        to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
      values.isExcludedFromBackup = true
      try file.setResourceValues(values)
    } catch { trouble = String(localized: .bagPictureNotSaved); return }
    let request = request ?? old.flatMap { self.picture($0)?.request }
    pictures.hand(id, request: request?.isEmpty == false ? request : nil)
    fresh.insert(id)
    store()
    if let old { await answer(.no, about: old) }
    switch self.picture(id).flatMap(Sending.shared.permits.mayRead) {
    case true?: await took(id)
    // The screen says at once that it was not sent.
    case false?: await go()
    case nil: break
    }
  }

  /// The kinds the person has to be asked about before anything is sent.
  var unasked: [Sending.Kind] { Sending.shared.permits.unasked(for: pictures) }
  /// The person has answered whether pictures may be sent.
  func permitted() async {
    if let last = pictures.all.last(where: {
      $0.state == .waiting && Sending.shared.permits.mayRead($0) == true
    }) {
      await took(last.id)
    } else {
      await go()
    }
  }

  private func took(_ id: UUID) async {
    word = Word(picture: id, kind: .taken)
    // Reading begins before iOS asks about notifications.
    async let reading: Void = go()
    let isTold = (try? await center.requestAuthorization(options: [.alert, .sound])) ?? false
    await reading
    guard word?.picture == id else { return }
    switch next() {
    case .held(.usedUp): word?.kind = .usedUp
    case .held(.signedOut): word?.kind = .signedOut
    case .read, .later, .held, .nothing:
      if !isOnline { word?.kind = .offline } else if !isTold { word?.kind = .silent }
    }
  }

  // MARK: Reading

  /// The person has changed what may be sent. What iOS still holds of what no longer may is called off.
  func permitsChanged() async {
    for label in await courier.labels() {
      guard let picture = picture(label.picture), Sending.shared.permits.mayRead(picture) != true
      else { continue }
      await courier.callOff(picture.id)
    }
    if let id = word?.picture, let picture = picture(id),
      Sending.shared.permits.mayRead(picture) != true
    {
      word = nil
    }
    await go()
  }
  /// Sends whatever may be read now, and comes back when the next one may.
  func go() async {
    // A task of its own: whoever asks may be cancelled, as when the app leaves the screen, and words that were not
    // read to the end would be taken for none.
    await Task { await sendAll() }.value
  }
  private func sendAll() async {
    guard load(), !isGoing else { return }
    isGoing = true
    let allowance = Allowance()
    defer { allowance.end() }
    if sending == nil { sending = Set(await courier.carried().map(\.picture)) }
    waking?.cancel()
    while true {
      let next = next()
      if case .read(let id) = next {
        sending?.insert(id)
        if await !send(id) { sending?.remove(id) }
        continue
      }
      isGoing = false
      hold = if case .held(let hold) = next { hold } else { nil }
      switch next {
      case .later(let date), .held(.usedUp(let date)): wake(at: date)
      case .read, .held, .nothing: break
      }
      return
    }
  }
  private func next() -> HandedPictures.Next {
    // iOS waits for a connection by itself, also while the app is closed.
    pictures.next(
      with: .init(
        mayRead: Sending.shared.permits.mayRead, isSignedIn: reader != nil, isOnline: true),
      sending: (sending ?? []).union(arriving))
  }
  private func wake(at date: Date) {
    waking = Task {
      try? await Task.sleep(for: .seconds(max(date.timeIntervalSinceNow, 0) + 1))
      if !Task.isCancelled { await go() }
    }
  }

  /// False when nothing was sent.
  private func send(_ id: UUID) async -> Bool {
    guard let round = picture(id)?.round else { return false }
    func stop(_ why: HandedPictures.Stop) -> Bool {
      pictures.stopped(id, round: round, by: why); store()
      if picture(id)?.state == .unread { Task { await tell() } }
      return false
    }
    guard let data = data(id) else { return stop(.broken) }
    if picture(id)?.words == nil {
      let words = await Bag.words(in: data).joined(separator: "\n")
      pictures.found(words, in: id)
      store()
    }
    var small: Data?
    if picture(id)?.needsPicture == true {
      small = await Self.small(data)
      if small == nil { return stop(.broken) }
    }
    // The person may have taken it back meanwhile, or no longer lets it go.
    guard let now = picture(id), now.state == .waiting, now.round == round,
      Sending.shared.permits.mayRead(now) == true, let reader
    else { return false }
    let books = Notebooks.shared
    do {
      let letter = try await reader.letter(
        now.thing(picture: small, books: books.books, declined: books.declined))
      guard let now = picture(id), now.state == .waiting, now.round == round,
        Sending.shared.permits.mayRead(now) == true
      else { return false }
      try courier.carry(
        letter.request, letter.body, as: .init(picture: id, round: round, sent: .now))
      #if TESTFLIGHT
        Account.log.carried(isRetry: now.hasFailed)
      #endif
      return true
    } catch { return stop(.failed) }
  }

  private func came(
    _ label: Courier.Label, _ result: Result<Courier.Reply, URLError>, _ request: URLRequest?
  ) async {
    #if TESTFLIGHT
      Account.log.came(
        result.map(\.status).mapError { $0 as any Error },
        after: Date.now.timeIntervalSince(label.sent))
    #endif
    let id = label.picture
    defer { arriving.remove(id) }
    guard load() else { return }
    var stop: HandedPictures.Stop?
    switch result {
    case .failure(let error):
      stop = .init(error)
      // What the person ended, by closing the app or by no longer letting it go, goes again as soon as it may. iOS
      // would call the rest off again.
      if stop == nil, error.backgroundTaskCancelledReason != .userForceQuitApplication,
        picture(id).flatMap(Sending.shared.permits.mayRead) == true
      {
        stop = .offline
      }
    case .success(let reply):
      do {
        let reading = try await SharedReader.reading(
          status: reply.status, type: reply.type, body: reply.body)
        // An answer that was on its way when the person no longer let it go is not kept.
        if picture(id).flatMap(Sending.shared.permits.mayRead) == true {
          let taken: Void? = change {
            $0.take(reading, for: id, round: label.round, into: &$1, seen: seen)
          }
          if taken == nil { stop = .failed }
        }
      } catch {
        if error == .signedOut { reader?.refused(request) }
        stop = .init(error, sent: label.sent)
      }
    }
    if let stop { pictures.stopped(id, round: label.round, by: stop); store() }
    if word?.picture == id, picture(id)?.state != .waiting { word = nil }
    // One that was read again meanwhile is on its way under a later round.
    if picture(id)?.round == label.round || picture(id) == nil { sending?.remove(id) }
    arriving.remove(id)
    await tell()
    await go()
  }

  // MARK: Telling and answering

  /// Tells what is new: on the screen while the app is open, and by one notification otherwise.
  private func tell() async {
    guard load() else { return }
    if UIApplication.shared.applicationState == .background {
      let status = await center.notificationSettings().authorizationStatus
      // Unless it can be notified of, it stays new until the app is open.
      guard ![.denied, .notDetermined].contains(status),
        UIApplication.shared.applicationState == .background,
        let notice = pictures.notice(isOpen: false)
      else { return }
      store()
      do { try await center.add(request(for: notice)) } catch {
        // It stays new, to be told of again.
        pictures.untold()
        store()
      }
    } else {
      withAnimation(.spring(duration: 0.5)) {
        kept += pictures.all.filter { $0.state == .done(.entry) && $0.news == .fresh }.map(\.id)
          .filter { !kept.contains($0) }
        _ = pictures.notice(isOpen: true)
      }
      tidy()
    }
  }

  func opened() async {
    guard load() else { return }
    await tell()
    center.removeDeliveredNotifications(withIdentifiers: [Self.notice])
    await go()
  }

  /// Does what the person said about one, and tells the next there is to ask. `done` is called once it is written.
  func answer(
    _ answer: HandedPicture.Answer, about id: UUID, isUndo: Bool = false, done: () -> Void = {}
  ) async {
    guard let before = picture(id) else { return }
    guard
      let rest = change(
        keep: { if case .words(let item)? = $0 { try Bag.shared.keep(item) } }, done: done,
        { pictures, books in pictures.answer(answer, about: id, in: &books, seen: seen) })
    else { return }
    switch rest {
    // Who takes a picture back has not said no to the notebook.
    case .declined(let name): if !isUndo { Notebooks.shared.decline(name) }
    case .wanted(let name): Notebooks.shared.want(name)
    case .words, nil: break
    }
    let after = picture(id)
    if answer == .no {
      if word?.picture == id { word = nil }
      if before.state == .waiting { await courier.callOff(id) }
    }
    let isOpen = UIApplication.shared.applicationState != .background
    if isOpen, after?.state == .done(.entry), before.state != .done(.entry) { kept.append(id) }
    if after?.state == .waiting, before.state != .waiting {
      sending?.remove(id)
      if isOpen { word = Word(picture: id, kind: .taken) }
    }
    await tell()
    await go()
  }

  func seeKept() { kept = [] }
  func takeBack(_ entry: Entry) {
    kept.removeAll { $0 == entry.id }
    Notebooks.shared.remove(entry)
  }
  /// It may have been kept just before.
  func undo(_ id: UUID) async {
    if let entry = Notebooks.shared.entry(id) {
      takeBack(entry)
    } else {
      await answer(.no, about: id, isUndo: true)
    }
  }
  func rest() { restedOn = .now }
  var isResting: Bool { restedOn.map(Calendar.current.isDateInToday) ?? false }

  /// What to bring up on the first screen, the one a notification was about first.
  var asking: [HandedPicture] {
    let permits = Sending.shared.permits
    let refused = pictures.all.filter { $0.state == .waiting && permits.mayRead($0) == false }
    let all = pictures.asking + refused
    return all.filter { $0.id == chosen } + all.filter { $0.id != chosen }
  }

  func responded(_ response: UNNotificationResponse) async {
    let content = response.notification.request.content
    guard load() else { return }
    chosen = (content.userInfo["picture"] as? String).flatMap(UUID.init)
    calls += 1
    // One about several stands for no single picture.
    guard let id = chosen else { return }
    let question = (content.userInfo["question"] as? Data).flatMap {
      try? JSONDecoder().decode(HandedPicture.Question.self, from: $0)
    }
    if response.actionIdentifier == UNNotificationDefaultActionIdentifier {
      if Notebooks.shared.entry(id) != nil, !kept.contains(id) { kept.insert(id, at: 0) }
      return
    }
    switch HandedPicture.Choice(rawValue: response.actionIdentifier) {
    // It was said for what others got then. The first screen asks again, with what they get now.
    case .yes
    where question == .isSeen && content.userInfo["reach"] as? String != picture(id)?.reach:
      break
    case .yes: if let question { await answer(.yes(question), about: id) }
    case .no: await answer(.no, about: id)
    case .words: await answer(.keepWords, about: id)
    case .reply:
      let said = (response as? UNTextInputNotificationResponse)?.userText ?? ""
      if !said.isEmpty { await answer(.reply(said), about: id) }
    // An older question may have been answered since.
    case .fix, .fields:
      if case .asking(let now)? = picture(id)?.state, now == question {
        wish = .init(picture: id, does: .change)
      }
    case .retake: wish = .init(picture: id, does: .retake)
    case .write: wish = .init(picture: id, does: .write)
    case .notebook, nil: break
    }
  }

  /// Goes to the first screen, for a picture handed over on another.
  func show() { calls += 1 }
  private func line(
    _ label: Courier.Label, _ result: Result<Courier.Reply, URLError>, _ request: URLRequest?
  ) {
    arriving.insert(label.picture)
    let before = settling
    settling = Task {
      await before?.value
      await came(label, result, request)
    }
  }
  private func through() {
    let before = settling, handler = isThrough
    isThrough = nil
    Task {
      await before?.value
      handler?()
    }
  }
  func handle(_ through: @escaping () -> Void) { isThrough = through }

  // MARK: Sizes

  @concurrent private static func shrink(_ picture: Data) async -> Data? {
    PagePreview.shrink(picture, to: 2400)
  }
  /// A JPEG small enough to send, without where it was taken.
  @concurrent private static func small(_ picture: Data) async -> Data? {
    for (size, quality) in [(1600, 0.6), (1280, 0.5), (1000, 0.4), (700, 0.4)] {
      if let image = PagePreview.shrink(picture, to: size).flatMap(UIImage.init(data:)),
        let data = image.jpegData(compressionQuality: quality), data.count <= 300_000
      {
        return data
      }
    }
    return nil
  }
}

/// Time iOS gives to finish what was begun, should the person leave the app meanwhile.
private final class Allowance {
  private var id = UIBackgroundTaskIdentifier.invalid
  init() { id = UIApplication.shared.beginBackgroundTask { [weak self] in self?.end() } }
  func end() {
    guard id != .invalid else { return }
    UIApplication.shared.endBackgroundTask(id)
    id = .invalid
  }
}
