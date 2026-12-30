import BackgroundTasks
import CoreLocation
import Kept
import Observation
import UIKit
import UserNotifications

/// Listens to every way iOS may wake the app, and writes down when each one came. Nothing leaves the phone.
@Observable
final class Watch: NSObject, CLLocationManagerDelegate {
  static let shared = Watch()
  nonisolated static let refresh = "com.marromugi.perula.refresh"
  /// At 200 m, coming near counted as having arrived.
  static let radius = 100.0
  /// How many places iOS watches for one app.
  static let most = 20

  private(set) var entries: [LogEntry] = []
  private(set) var places: [Place] = []
  @ObservationIgnored private var isLoaded = false
  private(set) var status: CLAuthorizationStatus = .notDetermined
  private(set) var precise = true
  private(set) var finding = false

  @ObservationIgnored private let manager = CLLocationManager()
  @ObservationIgnored private var session: CLServiceSession?
  @ObservationIgnored private var monitor: CLMonitor?

  var home: Place? { places.first { $0.id == "home" } }

  /// Before the first unlock after a restart the files are there but can't be read, and must not be written over.
  private func load() {
    guard !isLoaded, isOpen("entries") else { return }
    switch Safekeeping.shared.read(\.places) {
    case .notYet: return
    case .kept(let all): places = all
    case .inFile:
      guard isOpen("places") else { return }
      places = stored("places") ?? []
    }
    entries += stored("entries") ?? []
    isLoaded = true
  }
  private func store() {
    guard isLoaded else { return }
    save(entries, "entries")
    Safekeeping.shared.save(places, \.places, "places")
  }
  /// The app is on the screen, so whatever was locked can be read.
  func opened() {
    StayLog.shared.opened()
    DriveLog.shared.opened()
    guard !isLoaded else { return }
    load()
    resume()
  }

  func launched() {
    load()
    UIDevice.current.isBatteryMonitoringEnabled = true
    manager.delegate = self
    // Woken before the first unlock after a restart, it picks the places up as soon as they can be read.
    NotificationCenter.default.addObserver(
      forName: UIApplication.protectedDataDidBecomeAvailableNotification, object: nil, queue: .main
    ) { _ in MainActor.assumeIsolated { Watch.shared.opened() } }
    UNUserNotificationCenter.current().setNotificationCategories(
      Set([Later.notifications] + Handing.categories))
    settle(since: .now)
    #if DEBUG
      // The simulator can't watch places, so what follows a crossing is tried with a made-up one.
      if let i = CommandLine.arguments.firstIndex(of: "-pretend"),
        let home = places.first(where: { $0.name == CommandLine.arguments.dropFirst(i + 1).first })
          ?? home
      {
        Task {
          try? await Task.sleep(for: .seconds(6));
          crossed(home, isInside(home) ? .left : .entered, at: .now)
        }
      }
    #endif
    // Every launch has to pick the watching up again.
    resume()
    schedule()
  }

  /// Every launch starts in the background, so whether iOS or the person started it shows only a moment later.
  private func settle(since start: Date) {
    Task {
      try? await Task.sleep(for: .seconds(3))
      if UIApplication.shared.applicationState == .background {
        note(.launched, "", at: start)
      } else {
        for i in entries.indices where entries[i].heard >= start { entries[i].inBackground = false }
        store()
      }
    }
  }

  /// Starts listening for stays even before any place is registered, asking for permission if needed.
  func begin() { listen() }

  private func resume() {
    // A crossing told before the places can be read would be lost.
    guard isLoaded else { return }
    let permission: Listening.Permission =
      switch manager.authorizationStatus {
      case .notDetermined: .unasked
      case .authorizedAlways: .always
      default: .less
      }
    guard
      Listening.isDue(
        hasPlaces: !places.isEmpty, keepsStays: StayLog.shared.said, permission: permission)
    else { return }
    listen()
  }

  private func listen() {
    guard session == nil else { return }
    session = CLServiceSession(authorization: .always)
    manager.startMonitoringVisits()
    Task {
      let monitor = await CLMonitor("places")
      self.monitor = monitor
      // iOS can drop a place between launches and does not take it up again by itself.
      for place in places {
        let record = await monitor.record(for: place.id)
        let last = record?.lastEvent
        if let kept = record?.condition as? CLMonitor.CircularGeographicCondition,
          kept.radius != Self.radius
        {
          await monitor.remove(place.id)
          await add(place, inside: isInside(place))
        } else if last == nil || last?.state == .unmonitored {
          await rewatch(place, last)
        }
      }
      do {
        for try await event in await monitor.events { crossed(event) }
      } catch {
        note(.failed, String(localized: .watchStopped(error.localizedDescription)), at: .now)
      }
    }
  }

  private func add(_ place: Place, inside: Bool) async {
    await monitor?.add(
      CLMonitor.CircularGeographicCondition(center: place.center, radius: Self.radius),
      identifier: place.id, assuming: inside ? .satisfied : .unsatisfied)
  }

  private func rewatch(_ place: Place, _ event: CLMonitor.Event?) async {
    // Without permission it would drop again at once; the next launch tries anew.
    guard
      !entries.contains(where: {
        $0.kind == .failed && $0.place.hasPrefix(place.name)
          && $0.heard > .now.addingTimeInterval(-60)
      })
    else { return }
    note(
      .failed,
      String(
        localized: .watchRewatched(
          place.name, event.map(Self.reason) ?? String(localized: .watchReasonNone))),
      at: event?.date ?? .now)
    await monitor?.remove(place.id)
    await add(place, inside: isInside(place))
  }

  private static func reason(_ event: CLMonitor.Event) -> String {
    let reasons = [
      (event.authorizationDenied, String(localized: .watchReasonDenied)),
      (event.authorizationDeniedGlobally, String(localized: .watchReasonOff)),
      (event.authorizationRestricted, String(localized: .watchReasonRestricted)),
      (event.insufficientlyInUse, String(localized: .watchReasonNotInUse)),
      (event.accuracyLimited, String(localized: .watchReasonImprecise)),
      (event.conditionUnsupported, String(localized: .watchReasonUnsupported)),
      (event.conditionLimitExceeded, String(localized: .watchReasonLimit)),
      (event.persistenceUnavailable, String(localized: .watchReasonStorage)),
      (event.serviceSessionRequired, String(localized: .watchReasonSession)),
      (event.authorizationRequestInProgress, String(localized: .watchReasonAsking)),
    ]
    return reasons.filter(\.0).map(\.1).formatted(.list(type: .and))
  }

  private func crossed(_ event: CLMonitor.Event) {
    load()
    if event.state == .unmonitored, let place = places.first(where: { $0.id == event.identifier }) {
      Task {
        try? await Task.sleep(for: .seconds(2)); await rewatch(place, event)
      }
      return
    }
    guard let place = places.first(where: { $0.id == event.identifier }),
      event.state == .satisfied || event.state == .unsatisfied
    else { return }
    crossed(place, event.state == .satisfied ? .entered : .left, at: event.date)
  }

  private func crossed(_ place: Place, _ kind: LogEntry.Kind, at date: Date) {
    // The state it already had comes again after a launch.
    guard let index = places.firstIndex(where: { $0.id == place.id }),
      isInside(places[index]) != (kind == .entered)
    else { return }
    places[index].inside = kind == .entered
    store()
    Now.shared.crossed(kind == .left ? .leaving : .home, at: place.id)
    note(kind, place.name, at: date)
  }

  private func isInside(_ place: Place) -> Bool {
    place.inside
      ?? (entries.first { $0.place == place.name && ($0.kind == .entered || $0.kind == .left) }?
        .kind != .left)
  }

  /// Where the phone is, asking for permission if needed. Nothing without it, or when it takes too long once allowed.
  func spot() async -> CLLocation? {
    let asking = CLServiceSession(authorization: .whenInUse)
    defer { asking.invalidate() }
    let finding = Task { await here() }
    let limit = Task {
      while manager.authorizationStatus == .notDetermined {
        try await Task.sleep(for: .milliseconds(300))
      }
      try await Task.sleep(for: .seconds(12))
      finding.cancel()
    }
    defer { limit.cancel() }
    return await finding.value
  }

  /// Keeps a place chosen on the map, and starts watching it.
  func keep(_ old: Place?, name: String, at center: CLLocationCoordinate2D) async -> Place {
    var place =
      old
      ?? Place(
        id: Place.isHome(name) ? "home" : "m\(UUID().uuidString)", name: name, latitude: 0,
        longitude: 0)
    let hasMoved =
      old == nil
      || CLLocation(latitude: place.latitude, longitude: place.longitude).distance(
        from: .init(latitude: center.latitude, longitude: center.longitude)) > 5
    place.name = name
    if !hasMoved {
      place.inside = isInside(old ?? place)
    } else {
      (place.latitude, place.longitude) = (center.latitude, center.longitude)
      // Being there already is no arrival.
      place.inside =
        await spot().map {
          $0.distance(from: .init(latitude: center.latitude, longitude: center.longitude))
            < Self.radius
        } ?? false
    }
    if let index = places.firstIndex(where: { $0.id == place.id }) {
      places[index] = place
    } else {
      places.append(place)
    }
    store()
    _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [
      .alert, .sound,
    ])
    guard hasMoved else { return place }
    // The first listening takes up every kept place by itself.
    guard session != nil else { listen(); return place }
    while monitor == nil { try? await Task.sleep(for: .milliseconds(50)) }
    await monitor?.remove(place.id)
    await add(place, inside: place.inside == true)
    return place
  }

  /// Starts watching the place the phone is in now.
  func watchHere(_ name: String) async {
    finding = true
    defer { finding = false }
    _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [
      .alert, .sound,
    ])
    let asking = CLServiceSession(authorization: .whenInUse)
    defer { asking.invalidate() }
    guard let spot = await here() else { return }
    let place = Place(
      id: name == String(localized: .placeHome)
        ? "home" : "p\(Int(Date.now.timeIntervalSince1970))", name: name,
      latitude: spot.coordinate.latitude, longitude: spot.coordinate.longitude, inside: true)
    if place.id == "home" { await monitor?.remove("home"); places.removeAll { $0.id == "home" } }
    places.append(place)
    store()
    if session == nil { listen() }
    while monitor == nil { try? await Task.sleep(for: .milliseconds(50)) }
    await add(place, inside: true)
  }

  private func here() async -> CLLocation? {
    let limit = Date.now.addingTimeInterval(15)
    var best: CLLocation?
    do {
      for try await update in CLLocationUpdate.liveUpdates() {
        if update.authorizationDenied { return nil }
        if let found = update.location,
          found.horizontalAccuracy < (best?.horizontalAccuracy ?? .infinity)
        {
          best = found
        }
        if let best, best.horizontalAccuracy < 30 || Date.now > limit { return best }
      }
    } catch { return best }
    return best
  }

  func forget(_ place: Place) async {
    await monitor?.remove(place.id)
    places.removeAll { $0.id == place.id }
    store()
    Now.shared.lost(place.id)
  }

  func clear() { entries = []; store() }

  func refreshed() {
    note(.refreshed, "", at: .now)
    schedule()
  }

  private func schedule() {
    let request = BGAppRefreshTaskRequest(identifier: Self.refresh)
    request.earliestBeginDate = .now.addingTimeInterval(3600)
    try? BGTaskScheduler.shared.submit(request)
  }

  private func note(_ kind: LogEntry.Kind, _ place: String, at: Date) {
    let level = UIDevice.current.batteryLevel
    let entry = LogEntry(
      kind: kind, place: place, at: at, heard: .now,
      battery: level < 0 ? -1 : Int((level * 100).rounded()),
      inBackground: UIApplication.shared.applicationState == .background)
    entries.insert(entry, at: 0)
    store()
  }

  func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
    status = manager.authorizationStatus
    precise = manager.accuracyAuthorization == .fullAccuracy
    resume()
  }

  func locationManager(_ manager: CLLocationManager, didVisit visit: CLVisit) {
    let spot = CLLocation(
      latitude: visit.coordinate.latitude, longitude: visit.coordinate.longitude)
    let from = visit.arrivalDate == .distantPast ? nil : visit.arrivalDate,
      to = visit.departureDate == .distantFuture ? nil : visit.departureDate
    StayLog.shared.hear(
      .init(center: visit.coordinate, accuracy: visit.horizontalAccuracy, from: from, to: to))
    let name =
      places.first {
        spot.distance(from: .init(latitude: $0.latitude, longitude: $0.longitude)) < Self.radius
      }?.name ?? String(localized: .watchElsewhere)
    if visit.departureDate == .distantFuture {
      note(.stayed, name, at: visit.arrivalDate)
    } else {
      note(.moved, name, at: visit.departureDate)
    }
  }

  func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
    note(.failed, error.localizedDescription, at: .now)
  }
}

/// Readable while the phone is locked, once it has been unlocked after a restart: a wake-up can come at any time.
func file(_ name: String) -> URL { URL.applicationSupportDirectory.appending(path: "\(name).json") }

/// Whether there is nothing to lose by going on: no such file, or one that can be read.
func isOpen(_ name: String) -> Bool {
  !FileManager.default.fileExists(atPath: file(name).path)
    || (try? Data(contentsOf: file(name))) != nil
}

/// The settings as they are on the disk, or nothing before the first unlock after a restart. `UserDefaults` says of
/// every one then that it was never made, and may go on saying so.
func settings() -> [String: Any]? {
  guard let app = Bundle.main.bundleIdentifier else { return [:] }
  let url = URL.libraryDirectory.appending(path: "Preferences/\(app).plist")
  guard FileManager.default.fileExists(atPath: url.path) else { return [:] }
  guard let data = try? Data(contentsOf: url) else { return nil }
  return (try? PropertyListSerialization.propertyList(from: data, format: nil)) as? [String: Any]
    ?? [:]
}

/// What was shared of these is brought back from what is kept for sharing. Told as deleted, it would go from the others too.
func setAside(_ name: String) {
  UserDefaults.standard.set(true, forKey: Sharing.lost)
  try? FileManager.default.moveItem(
    at: file(name), to: file("\(name)-unread-\(Int(Date.now.timeIntervalSince1970))"))
}

/// What can't be read is set aside, or the next save would be written over it.
func stored<T: Decodable>(_ name: String) -> T? {
  guard let data = try? Data(contentsOf: file(name)) else { return nil }
  if let found = try? JSONDecoder().decode(T.self, from: data) { return found }
  try? FileManager.default.moveItem(
    at: file(name), to: file("\(name)-unread-\(Int(Date.now.timeIntervalSince1970))"))
  return nil
}

func write(_ value: some Encodable, _ name: String) throws {
  try FileManager.default.createDirectory(
    at: .applicationSupportDirectory, withIntermediateDirectories: true)
  try JSONEncoder().encode(value).write(
    to: file(name), options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
  var url = file(name), keep = URLResourceValues()
  keep.isExcludedFromBackup = true
  try url.setResourceValues(keep)
}
func save(_ value: some Encodable, _ name: String) {
  do { try write(value, name) } catch { assertionFailure("could not save \(name): \(error)") }
}
