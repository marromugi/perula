import EventKit
import Kept
import SwiftUI
import UserNotifications

struct Picture: Equatable {
  let name: String
  var isSymbol = true

  private static let words: [(String, Picture)] = [
    ("傘|雨", .init(name: "umbrella.fill")), ("ゴミ|ごみ", .init(name: "thing-bag", isSymbol: false)),
    ("歯", .init(name: "thing-tooth", isSymbol: false)),
    ("本|図書", .init(name: "thing-book", isSymbol: false)),
    ("カレー|ごはん|ご飯|ランチ|ディナー|食", .init(name: "fork.knife")), ("薬|サプリ", .init(name: "pills.fill")),
    ("洗濯", .init(name: "washer.fill")),
    ("電池|充電", .init(name: "battery.100percent")), ("電話", .init(name: "phone.fill")),
    ("鍵|カギ", .init(name: "key.fill")), ("買|牛乳", .init(name: "cart.fill")),
    ("郵便|手紙|はがき|年賀|メール", .init(name: "envelope.fill")),
    ("払|振込|家賃|銀行|お金", .init(name: "yensign")), ("病院|検診|健診|医者", .init(name: "cross.case.fill")),
    ("水やり|植物|花", .init(name: "leaf.fill")), ("誕生日|プレゼント", .init(name: "gift.fill")),
    ("掃除", .init(name: "sparkles")),
    ("寝", .init(name: "bed.double.fill")), ("電車|駅", .init(name: "tram.fill")),
    ("飲み", .init(name: "wineglass.fill")), ("会|打ち合わせ|ミーティング", .init(name: "person.2.fill")),
  ]
  static func of(_ title: String, isPlan: Bool) -> Picture {
    words.first { title.range(of: $0.0, options: .regularExpression) != nil }?.1
      ?? .init(name: isPlan ? "calendar" : "bell.fill")
  }
}

@Observable final class Now {
  static let shared = Now()
  private(set) var arrivals: [Arrival] = []
  /// The one chosen by hand or by its notification goes before the others.
  private(set) var chosen: UUID?
  struct Change: Equatable { let before: Arrival, words: String }
  private(set) var last: Change?
  private(set) var isRefused = false
  /// Those whose plan was deleted in the calendar app. They keep quiet, and speak again if the plan comes back.
  private(set) var gone: Set<UUID> = []
  private var untied = Set(UserDefaults.standard.stringArray(forKey: "untied") ?? [])
  /// What could not be done, for the person to read.
  var trouble: String?
  /// False while the file can't be read, as before the first unlock after a restart: nothing may be written over it then.
  @ObservationIgnored private var isLoaded = false
  @ObservationIgnored private let events = EKEventStore()
  private var center: UNUserNotificationCenter { .current() }

  init() { load() }

  private func load() {
    guard !isLoaded else { return }
    let url = file("arrivals")
    guard FileManager.default.fileExists(atPath: url.path) else { isLoaded = true; return }
    guard let data = try? Data(contentsOf: url) else { return }
    do { arrivals = try JSONDecoder().decode(ArrivalsFile.self, from: data).arrivals } catch {
      // Kept aside rather than lost.
      setAside("arrivals")
      trouble = String(localized: .nowNotLoaded)
    }
    isLoaded = true
  }

  private func store() {
    guard isLoaded else { return }
    arrivals.removeAll { $0.isOver(.now) }
    save(arrivals, "arrivals")
  }

  func waiting(_ now: Date) -> [Arrival] {
    let all = arrivals.filter { $0.isWaiting(now) && !gone.contains($0.id) }.sorted {
      ($0.at ?? now) > ($1.at ?? now)
    }
    return all.filter { $0.id == chosen } + all.filter { $0.id != chosen }
  }

  func ahead(_ now: Date) -> [Arrival] {
    let order: [Cue] = [.time, .leaving, .home, .undecided]
    return arrivals.filter { $0.isAhead(now) }.sorted {
      let (a, b) = (order.firstIndex(of: $0.cue) ?? 0, order.firstIndex(of: $1.cue) ?? 0)
      return a != b ? a < b : ($0.at ?? .distantFuture) < ($1.at ?? .distantFuture)
    }
  }

  /// Keeps it first and sets its notification second, so a refused permission never loses what was asked for.
  func put(_ arrival: Arrival) async {
    load()
    if let index = arrivals.firstIndex(where: { $0.id == arrival.id }) {
      arrivals[index] = arrival
    } else {
      arrivals.append(arrival)
    }
    store()
    center.removePendingNotificationRequests(withIdentifiers: [arrival.id.uuidString])
    center.removeDeliveredNotifications(withIdentifiers: [arrival.id.uuidString])
    if arrival.answer == nil, let at = arrival.at {
      _ = try? await center.requestAuthorization(options: [.alert, .sound])
      await notify(arrival, at: at)
    } else if arrival.cue == .leaving || arrival.cue == .home {
      _ = try? await center.requestAuthorization(options: [.alert, .sound])
    }
    await check()
  }

  private func notify(_ arrival: Arrival, at date: Date) async {
    // Never asked, as when the other put it in: it still comes up on the screen itself.
    guard await center.notificationSettings().authorizationStatus != .notDetermined else { return }
    let content = UNMutableNotificationContent()
    content.title = arrival.title
    content.body = arrival.note
    content.sound = .default
    content.categoryIdentifier = Later.category
    // One stack for all would hide every one but the newest.
    content.threadIdentifier = arrival.id.uuidString
    if let picture = attachment(arrival.picture) { content.attachments = [picture] }
    let trigger = UNTimeIntervalNotificationTrigger(
      timeInterval: max(date.timeIntervalSinceNow, 1), repeats: false)
    do {
      try await center.add(
        .init(identifier: arrival.id.uuidString, content: content, trigger: trigger))
    } catch {
      trouble = String(localized: .nowNoticeFailed(arrival.title))
    }
  }

  /// Whatever lost its notification gets it back.
  func check() async {
    load()
    follow()
    isRefused = await center.notificationSettings().authorizationStatus == .denied
    let set = Set(await center.pendingNotificationRequests().map(\.identifier))
    for arrival in arrivals
    where arrival.answer == nil && !set.contains(arrival.id.uuidString)
      && !gone.contains(arrival.id)
    {
      if let at = arrival.at, at > .now.addingTimeInterval(2) { await notify(arrival, at: at) }
    }
  }

  /// A plan moved in the calendar app takes its notice along, and one deleted there takes it away.
  private func follow() {
    guard EKEventStore.authorizationStatus(for: .event) == .fullAccess else { gone = []; return }
    gone = Set(arrivals.filter { $0.answer == nil && isDeleted($0) }.map(\.id))
    let quiet = gone.map(\.uuidString)
    center.removePendingNotificationRequests(withIdentifiers: quiet)
    center.removeDeliveredNotifications(withIdentifiers: quiet)
    for index in arrivals.indices where arrivals[index].answer == nil {
      let arrival = arrivals[index]
      guard let id = arrival.event, let starts = arrival.starts, let at = arrival.at,
        let new = events.event(withIdentifier: id)?.startDate, new != starts,
        at > .now || new > .now
      else { continue }
      arrivals[index].starts = new
      arrivals[index].at = new.addingTimeInterval(-max(starts.timeIntervalSince(at), 0))
      center.removePendingNotificationRequests(withIdentifiers: [arrival.id.uuidString])
      store()
    }
  }

  /// A sync can change the identifier of a plan, so one of the same name around that day may still be it.
  private func isDeleted(_ arrival: Arrival) -> Bool {
    guard let id = arrival.event, let starts = arrival.starts,
      events.event(withIdentifier: id) == nil
    else { return false }
    let month: TimeInterval = 30 * 24 * 3600
    let around = events.predicateForEvents(
      withStart: starts.addingTimeInterval(-month), end: starts.addingTimeInterval(month),
      calendars: nil)
    return !events.events(matching: around).contains { $0.title == arrival.title }
  }

  /// Brings what waits for leaving or arriving there. The task ends once its notifications are out.
  @discardableResult func crossed(_ cue: Cue, at place: String) -> Task<Void, Never>? {
    load()
    let found = arrivals.filter {
      $0.cue == cue && ($0.place ?? "home") == place && $0.at == nil && $0.answer == nil
    }
    guard !found.isEmpty else { return nil }
    for index in arrivals.indices where found.contains(where: { $0.id == arrivals[index].id }) {
      arrivals[index].at = .now
    }
    store()
    let task = UIApplication.shared.beginBackgroundTask()
    return Task {
      for arrival in found { await notify(arrival, at: .now) }
      UIApplication.shared.endBackgroundTask(task)
    }
  }

  /// What waited at a place that is gone stays in the list.
  func lost(_ place: String) {
    load()
    for index in arrivals.indices
    where arrivals[index].at == nil && arrivals[index].answer == nil
      && [.leaving, .home].contains(arrivals[index].cue)
      && (arrivals[index].place ?? "home") == place
    {
      (arrivals[index].cue, arrivals[index].place) = (.undecided, nil)
    }
    store()
  }

  func choose(_ arrival: Arrival) { chosen = arrival.id }

  func answer(_ arrival: Arrival, _ answer: Arrival.Answer) {
    Task { await take(answer, to: arrival) }
  }

  /// Returns once a later one is set: iOS stops an app it woke for a notification's button as soon as that is handled.
  private func take(_ answer: Arrival.Answer, to arrival: Arrival) async {
    guard let before = arrivals.first(where: { $0.id == arrival.id }), before.answer == nil else {
      return
    }
    var after = before
    (after.answer, after.answered) = (answer, .now)
    last = Change(before: before, words: answer == .yes ? before.yes : "")
    await put(after)
  }

  func putOff(_ arrival: Arrival, _ later: Later) async {
    guard var after = arrivals.first(where: { $0.id == arrival.id }), after.answer == nil else {
      return
    }
    last = Change(before: after, words: later.title)
    after.at = later.date(after: .now)
    await put(after)
  }

  func undo() {
    guard let last else { return }
    forget()
    chosen = last.before.id
    // Brought before, so it needs no second notification.
    load()
    if let index = arrivals.firstIndex(where: { $0.id == last.before.id }) {
      arrivals[index] = last.before
    } else {
      arrivals.append(last.before)
    }
    center.removePendingNotificationRequests(withIdentifiers: [last.before.id.uuidString])
    store()
    Task { await check() }
  }

  func forget() { last = nil }

  func leave(_ project: UUID) {
    for index in arrivals.indices where arrivals[index].project == project {
      arrivals[index].project = nil
    }; store()
  }
  var isReady: Bool { isLoaded }
  /// What the other changed in a shared project. Nothing means it is gone.
  func receive(_ arrival: Arrival?, for id: UUID) {
    arrivals.removeAll { $0.id == id }
    if let arrival { arrivals.append(arrival) }
    center.removePendingNotificationRequests(withIdentifiers: [id.uuidString])
    store()
    Task { await check() }
  }
  /// Puts a day the other decided on this person's calendar too.
  func book(_ id: UUID) async {
    guard let plan = arrivals.first(where: { $0.id == id }), plan.event == nil,
      let starts = plan.starts
    else { return }
    _ = try? await center.requestAuthorization(options: [.alert, .sound])
    guard let event = await self.plan(plan.title, at: starts, changing: nil) else {
      trouble = String(localized: .nowCalendarFailed); return
    }
    if let index = arrivals.firstIndex(where: { $0.id == id }) {
      arrivals[index].event = event; store(); await check()
    }
  }
  /// Done, or not after all.
  func toggle(_ id: UUID) {
    guard var after = arrivals.first(where: { $0.id == id }) else { return }
    if after.answer == nil {
      (after.answer, after.answered) = (.yes, .now)
    } else {
      (after.answer, after.answered) = (nil, nil)
    }
    Task { await put(after) }
  }
  /// The days ahead on the phone's calendar, the next first.
  func coming(_ now: Date, days: Int = 7) -> [(title: String, at: Date, place: String?)] {
    guard EKEventStore.authorizationStatus(for: .event) == .fullAccess,
      let end = Calendar.current.date(byAdding: .day, value: days, to: now)
    else { return [] }
    return Calendars.shared.events(in: events, from: now, to: end)
      .filter { !$0.isAllDay && $0.startDate > now }.sorted { $0.startDate < $1.startDate }.map {
        ($0.title ?? "", $0.startDate, $0.location)
      }
  }

  /// Whether it is gone.
  @discardableResult func remove(_ arrival: Arrival, withPlan: Bool) -> Bool {
    if withPlan, let id = arrival.event, let event = events.event(withIdentifier: id) {
      do { try events.remove(event, span: .thisEvent) } catch {
        trouble = String(localized: .nowCalendarNotDeleted); return false
      }
    }
    last = withPlan ? nil : Change(before: arrival, words: String(localized: .nowDeleted))
    arrivals.removeAll { $0.id == arrival.id }
    center.removePendingNotificationRequests(withIdentifiers: [arrival.id.uuidString])
    center.removeDeliveredNotifications(withIdentifiers: [arrival.id.uuidString])
    store()
    return true
  }

  /// Writes the plan on the phone's calendar, or changes the one already there. Gives nothing when it could not.
  func plan(_ title: String, at start: Date, changing id: String?) async -> String? {
    guard (try? await events.requestFullAccessToEvents()) == true else { return nil }
    let event = id.flatMap { events.event(withIdentifier: $0) } ?? EKEvent(eventStore: events)
    let length =
      event.eventIdentifier.flatMap { _ in
        event.startDate.map { event.endDate.timeIntervalSince($0) }
      } ?? 3600
    event.title = title
    event.startDate = start
    event.endDate = start.addingTimeInterval(length)
    if event.calendar == nil { event.calendar = Calendars.shared.taking(in: events) }
    do { try events.save(event, span: .thisEvent); return event.eventIdentifier } catch {
      return nil
    }
  }

  /// The rest of today on the phone's calendar, apart from what is already listed.
  func today(_ now: Date) -> [(title: String, at: Date, place: String?)] {
    guard EKEventStore.authorizationStatus(for: .event) == .fullAccess,
      let end = Calendar.current.date(
        byAdding: .day, value: 1, to: Calendar.current.startOfDay(for: now))
    else { return [] }
    let known = Set(arrivals.filter { $0.answer == nil }.compactMap(\.event))
    return Calendars.shared.events(in: events, from: now, to: end)
      .filter { !$0.isAllDay && $0.startDate > now && !known.contains($0.eventIdentifier ?? "") }
      .map { ($0.title ?? "", $0.startDate, $0.location) }
  }

  /// What the calendar had at a moment.
  func plan(at date: Date) -> String? {
    guard EKEventStore.authorizationStatus(for: .event) == .fullAccess else { return nil }
    return Calendars.shared.events(
      in: events, from: date.addingTimeInterval(-1800), to: date.addingTimeInterval(1800)
    ).first { !$0.isAllDay }?.title
  }

  /// What was shared about a plan's shop, unless the person said it is another one.
  func shop(of title: String, at place: String? = nil) -> KeptItem? {
    Bag.shared.items.about(title, at: place).flatMap {
      untied.contains(Self.tie(title, $0.id)) ? nil : $0
    }
  }
  func untie(_ title: String, _ id: UUID) {
    untied.insert(Self.tie(title, id)); UserDefaults.standard.set(Array(untied), forKey: "untied")
  }
  private static func tie(_ title: String, _ id: UUID) -> String { "\(id.uuidString) \(title)" }

  /// A tap on the notification itself brings that one to the front.
  func responded(_ id: UUID, to action: String) async {
    load()
    guard let arrival = arrivals.first(where: { $0.id == id }) else { return }
    chosen = id
    if let later = Later(rawValue: action) { await putOff(arrival, later); forget() }
    if let given = Arrival.Answer(rawValue: action) {
      await take(given, to: arrival); forget()
    }
  }

  private func attachment(_ picture: Picture) -> UNNotificationAttachment? {
    let renderer = ImageRenderer(
      content: ThingImage(picture: picture, size: 200).frame(width: 300, height: 300)
        .foregroundStyle(.ink).background(.ground).environment(\.colorScheme, .light))
    let file = URL.temporaryDirectory.appending(path: "\(UUID()).png")
    guard let data = renderer.uiImage?.pngData(), (try? data.write(to: file)) != nil else {
      return nil
    }
    return try? UNNotificationAttachment(identifier: "picture", url: file)
  }
}

struct ThingImage: View {
  let picture: Picture, size: CGFloat
  var body: some View {
    if picture.isSymbol {
      Image(systemName: picture.name).resizable().scaledToFit().frame(
        width: size * 0.72, height: size * 0.72
      ).frame(width: size, height: size)
    } else {
      Image(picture.name).resizable().frame(width: size, height: size)
    }
  }
}
