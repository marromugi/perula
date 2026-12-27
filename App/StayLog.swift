import Kept
import MapKit
import Observation

/// Where the person stopped. It stays on this phone; only a position whose name is looked up goes to Apple's map.
@Observable final class StayLog {
  static let shared = StayLog()
  private(set) var stays: Stays
  private(set) var isLooking = false
  /// True when the last look-up could not reach the map.
  private(set) var isCutOff = false
  /// What the person said to keeping new stays and drives. Nothing until they do.
  private(set) var said: Bool?
  var isOn: Bool { said ?? true }

  @ObservationIgnored private var isLoaded = false
  /// Whether `said` is what the person said, and not only what could not be read yet.
  @ObservationIgnored private(set) var isSettingRead = false

  private init() {
    stays = Stays()
    opened()
  }

  /// Before the first unlock after a restart the file is there but can't be read, and must not be written over.
  private func load() {
    guard !isLoaded, isSettingRead, isOpen("stays") else { return }
    let heard = isOn ? stays.all : []
    stays = stored("stays") ?? Stays()
    isLoaded = true
    guard !heard.isEmpty else { return }
    for stay in heard {
      stays.hear(.init(center: stay.center, accuracy: stay.accuracy, from: stay.from, to: stay.to))
    }
    store()
  }

  func keep(_ isOn: Bool) {
    if self.isOn, !isOn { DriveLog.shared.switchedOff() }
    said = isOn
    UserDefaults.standard.set(isOn, forKey: "keepsStays")
  }

  func hear(_ visit: Visit) {
    opened()
    guard isOn else { return }
    stays.hear(visit)
    store()
    DriveLog.shared.hear(visit)
  }

  /// Takes up what could not be read at launch.
  func opened() {
    if !isSettingRead, let settings = settings() {
      said =
        said ?? UserDefaults.standard.object(forKey: "keepsStays") as? Bool
        ?? settings["keepsStays"] as? Bool
      isSettingRead = true
    }
    load()
  }

  func on(_ date: Date) -> [Stay] {
    Calendar.current.dateInterval(of: .day, for: date).map { stays.on($0, now: .now) } ?? []
  }
  func drives(on date: Date) -> [Drive] {
    Calendar.current.dateInterval(of: .day, for: date).map(DriveLog.shared.on) ?? []
  }

  /// The surest name first: a registered place, the person's word, something kept, then what the map has near.
  func title(_ stay: Stay) -> String {
    if let name = known(stay) { return name }
    if let shop = shop(stay) { return String(localized: .stayMaybe(shop.name)) }
    if let near = stay.nearby?.first ?? stay.area { return String(localized: .stayNear(near)) }
    return stay.nearby == nil
      ? String(localized: .stayNotLookedUp) : String(localized: .stayNameless)
  }
  /// Its name when that is no guess.
  func known(_ stay: Stay) -> String? { stay.name ?? place(stay)?.name ?? stays.called(near: stay) }
  func place(_ stay: Stay) -> Place? {
    Watch.shared.places.filter {
      stay.distance(to: $0.center) < Watch.radius + min(stay.accuracy, Stays.near)
    }.min { stay.distance(to: $0.center) < stay.distance(to: $1.center) }
  }

  /// The kept shop the person seems to have been at: the nearest one, close by, and not just passed.
  func shop(_ stay: Stay) -> KeptItem.Shop? {
    guard place(stay) == nil, let from = stay.from,
      (stay.to ?? .now).timeIntervalSince(from) >= 10 * 60
    else { return nil }
    let shops = Bag.shared.items.flatMap(\.shops).filter { $0.isSure && $0.center != nil }
    if let name = known(stay) {
      return shops.first {
        Names.isSame($0.name, name) && $0.center.map { stay.distance(to: $0) < 300 } == true
      }
    }
    let near = shops.compactMap { shop in shop.center.map { (shop, stay.distance(to: $0)) } }.min {
      $0.1 < $1.1
    }
    return near.flatMap { $0.1 <= min(max(stay.accuracy, 50), Stays.near) ? $0.0 : nil }
  }
  /// Whether something kept was visited, and on which day. It is worked out each time, so deleting the stay takes it back.
  func been(_ item: KeptItem) -> (day: Date?, isSure: Bool)? {
    if item.wasThere == true { return (item.went, true) }
    let mine = Set(item.shops.map(\.id)),
      since = item.wasThere == false ? item.said ?? .distantPast : .distantPast
    let stay = stays.all.last { stay in
      (stay.from ?? .distantPast) > since && shop(stay).map { mine.contains($0.id) } == true
    }
    return stay.map { ($0.from, false) }
  }

  func call(_ stay: Stay, _ name: String) {
    stays.change(stay.id) { $0.name = name.isEmpty ? nil : name }; store()
  }
  func forget(_ gone: [Stay]) { stays.remove(Set(gone.map(\.id)), now: .now); store() }
  func forgetDay(_ day: Date) {
    if let day = Calendar.current.dateInterval(of: .day, for: day) { forget(on: day) }
  }
  func forgetAll() { forget(on: .init(start: .distantPast, end: .distantFuture)) }
  private func forget(on day: DateInterval) {
    opened()
    DriveLog.shared.forget(on: day, &stays)
    store()
  }

  /// Looks up what is near the given stops that have no name yet.
  func lookUp(_ asked: [Stay]) async {
    guard !isLooking else { return }
    isLooking = true
    defer { isLooking = false }
    isCutOff = false
    for stay in asked where stay.nearby == nil && known(stay) == nil {
      guard !Task.isCancelled else { return }
      do {
        let (near, area) = try await Self.around(stay)
        stays.change(stay.id) { ($0.nearby, $0.area) = (near, area) }
        store()
      } catch { if !Task.isCancelled { isCutOff = true }; return }
    }
  }

  private static func around(_ stay: Stay) async throws -> ([String], String?) {
    var names: [String] = []
    do {
      let request = MKLocalPointsOfInterestRequest(
        center: stay.center, radius: min(max(stay.accuracy, 60), 150))
      let found = try await MKLocalSearch(request: request).start().mapItems
      let sorted = found.sorted {
        stay.distance(to: $0.location.coordinate) < stay.distance(to: $1.location.coordinate)
      }
      for name in sorted.compactMap(\.name) where !names.contains(name) && names.count < 6 {
        names.append(name)
      }
    } catch let error as MKError where error.code == .placemarkNotFound {}
    let item = try await MKReverseGeocodingRequest(
      location: .init(latitude: stay.latitude, longitude: stay.longitude))?.mapItems.first
    return (
      names, item?.addressRepresentations?.cityWithContext(.short) ?? item?.address?.shortAddress
    )
  }

  private func store() { if isLoaded { save(stays, "stays") } }
}
