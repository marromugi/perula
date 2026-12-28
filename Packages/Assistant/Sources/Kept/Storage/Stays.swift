import Foundation

public nonisolated struct Position: Equatable, Sendable {
  public var latitude: Double
  public var longitude: Double

  public init(latitude: Double, longitude: Double) {
    (self.latitude, self.longitude) = (latitude, longitude)
  }

  /// In metres along the ground, taking the earth for a ball.
  public func distance(to other: Position) -> Double {
    let radians = Double.pi / 180
    let across = sin((other.latitude - latitude) * radians / 2)
    let along = sin((other.longitude - longitude) * radians / 2)
    let part =
      across * across + cos(latitude * radians) * cos(other.latitude * radians) * along * along
    return 2 * 6_371_000 * asin(min(part.squareRoot(), 1))
  }
}

/// Somewhere the person stopped, and from when to when. How they got there is not kept.
public struct Stay: Codable, Identifiable, Equatable {
  public var id: UUID
  public var latitude: Double
  public var longitude: Double
  /// How far off the position may be, in metres.
  public var accuracy: Double
  /// Nothing when iOS noticed only the end.
  public var from: Date?
  /// Nothing while still there.
  public var to: Date?
  /// When iOS last told of coming back here, after too short a time away to be a stop of its own.
  public var resumed: Date?
  /// Other arrivals here that iOS told before any end. Each may be a visit of its own.
  public var joined: [Date]?
  /// What the person calls it.
  public var name: String?
  /// What the map has near there, the nearest first. Nothing until it was asked.
  public var nearby: [String]?
  public var area: String?

  public init(
    id: UUID = UUID(), at position: Position, accuracy: Double, from: Date?, to: Date?
  ) {
    (self.id, latitude, longitude) = (id, position.latitude, position.longitude)
    (self.accuracy, self.from, self.to) = (accuracy, from, to)
  }

  public var position: Position { .init(latitude: latitude, longitude: longitude) }
  var arrivals: [Date] { [from, resumed].compactMap(\.self) + (joined ?? []) }
  /// The earliest it is known of.
  var begins: Date? { from ?? to ?? arrivals.min() }
}

/// One visit as iOS tells it.
public struct Visit {
  public var position: Position
  public var accuracy: Double
  public var from: Date?
  public var to: Date?

  public init(position: Position, accuracy: Double, from: Date?, to: Date?) {
    (self.position, self.accuracy, self.from, self.to) = (position, accuracy, from, to)
  }
}

/// When something deleted was, and not where.
private struct Removed: Codable, Equatable {
  /// The arrivals there that were known when it was deleted.
  let arrivals: [Date]
  /// Nothing until its end is told.
  var to: Date?
  let at: Date
}

/// Stays in the order they began. `stays.json`.
public struct Stays: Codable, Equatable {
  /// Two stops this near are the same place.
  public static let near = 100.0
  /// Away for less than this was no leaving.
  static let pause: TimeInterval = 10 * 60
  /// iOS may tell of a visit again this much later.
  private static let late: TimeInterval = 7 * 24 * 3600
  public private(set) var all: [Stay] = []
  /// When what was deleted began, which is all that older versions wrote down and read of it.
  public private(set) var gone: [Date] = []
  /// iOS tells of what was deleted once more when it ends, and it must not come back.
  private var removed: [Removed]?

  public init() {}

  /// iOS tells the arrival first and the same visit again once it ended, sometimes only the end, and not always in
  /// the order they were.
  public mutating func hear(_ visit: Visit) {
    guard let told = visit.to ?? visit.from else { return }
    defer { forget(now: told) }
    guard !isRemoved(visit) else { return }
    let index =
      all.lastIndex { isArrival(of: $0, visit) && isSame($0, visit) }
      ?? all.lastIndex { isSame($0, visit) }
    guard let index else {
      if !endsRemoved(visit) { begin(visit) }
      return
    }
    if let from = visit.from { arrive(at: from, index) }
    if let to = visit.to { leave(at: to, index) }
    if visit.accuracy >= 0, all[index].accuracy < 0 || visit.accuracy < all[index].accuracy {
      (all[index].latitude, all[index].longitude, all[index].accuracy) = (
        visit.position.latitude, visit.position.longitude, visit.accuracy
      )
    }
    sort()
  }

  /// Takes up what an arrival tells of a stay that is known already.
  private mutating func arrive(at from: Date, _ index: Int) {
    let stay = all[index]
    if stay.from == nil, let end = stay.to, from < end {
      all[index].from = from
      leaveOthers(at: from, for: index)
      return
    }
    guard let arrived = stay.arrivals.max() ?? stay.to, from > arrived, !isClose(from, arrived)
    else { return }
    if let end = stay.to, from >= end {
      // Back before it counted as leaving.
      (all[index].resumed, all[index].to) = (from, next(after: from, but: index))
    } else {
      all[index].joined = (stay.joined ?? []) + [from]
    }
    leaveOthers(at: from, for: index)
  }

  private mutating func leave(at to: Date, _ index: Int) {
    let stay = all[index], later = (stay.joined ?? []).filter { $0 > to }
    // Told again, the end from before a short time away is not the end of the whole.
    if let resumed = stay.resumed, resumed > to, resumed < later.first ?? .distantFuture { return }
    guard let next = later.first else {
      all[index].to = max(to, stay.from ?? to)
      return
    }
    guard next.timeIntervalSince(to) >= Self.pause else { return }
    // They were two visits, and the second arrival was told before the first end.
    var second = Stay(at: stay.position, accuracy: stay.accuracy, from: next, to: stay.to)
    if later.count > 1 { second.joined = Array(later.dropFirst()) }
    if let resumed = stay.resumed, resumed > next {
      (second.resumed, all[index].resumed) = (resumed, nil)
    }
    let first = (stay.joined ?? []).filter { $0 <= to }
    (all[index].to, all[index].joined) = (to, first.isEmpty ? nil : first)
    all.append(second)
  }

  private mutating func begin(_ visit: Visit) {
    // Without a position there is no place to show.
    guard visit.accuracy >= 0 else { return }
    var stay = Stay(at: visit.position, accuracy: visit.accuracy, from: visit.from, to: visit.to)
    if let from = visit.from, visit.to == nil { stay.to = next(after: from, but: nil) }
    all.append(stay)
    if let from = visit.from { leaveOthers(at: from, for: all.count - 1) }
    sort()
  }

  /// Being somewhere new means the one before ended, though when is not known better than this.
  private mutating func leaveOthers(at date: Date, for index: Int) {
    for other in all.indices where other != index {
      guard let arrived = all[other].arrivals.max(), arrived <= date else { continue }
      guard let end = all[other].to else {
        all[other].to = date
        continue
      }
      // An end that is just when another began was never told, only taken from that.
      let isTaken = arrivals(but: nil).contains(end)
      if isTaken, date < end { all[other].to = date }
    }
  }

  /// When the next arrival after that was, anywhere else.
  private func next(after date: Date, but index: Int?) -> Date? {
    arrivals(but: index).filter { $0 > date }.min()
  }
  /// Those at what was deleted among them.
  private func arrivals(but index: Int?) -> [Date] {
    all.indices.filter { $0 != index }.flatMap { all[$0].arrivals }
      + (removed ?? []).flatMap(\.arrivals)
  }

  private mutating func sort() {
    all.sort { ($0.begins ?? .distantPast) < ($1.begins ?? .distantPast) }
  }

  /// Two that iOS tells of the same moment.
  private func isClose(_ one: Date?, _ other: Date?) -> Bool {
    guard let one, let other else { return false }
    return abs(one.timeIntervalSince(other)) < 60
  }

  private func isArrival(of stay: Stay, _ visit: Visit) -> Bool {
    stay.arrivals.contains { isClose($0, visit.from) }
  }
  private func isSame(_ stay: Stay, _ visit: Visit) -> Bool {
    let isPlaced = stay.accuracy >= 0 && visit.accuracy >= 0
    let slack = Self.near + min(max(stay.accuracy, visit.accuracy), Self.near)
    guard !isPlaced || stay.position.distance(to: visit.position) < slack else { return false }
    if isArrival(of: stay, visit) || isClose(visit.to, stay.to) { return true }
    guard let from = visit.from else {
      guard let to = visit.to, (stay.from ?? to) <= to else { return false }
      guard let end = stay.to else { return true }
      guard isPlaced else { return false }
      return to < end ? stay.from != nil : to.timeIntervalSince(end) < Self.pause
    }
    guard isPlaced else { return false }
    guard let end = stay.to else { return from >= (stay.from ?? from) }
    if let began = stay.from { return from >= began && from.timeIntervalSince(end) < Self.pause }
    if from >= end { return from.timeIntervalSince(end) < Self.pause }
    // Only its end was told so far, and this may be its beginning.
    if let to = visit.to { return end.timeIntervalSince(to) < Self.pause }
    return !hasBegun(after: from, by: end)
  }

  /// Whether it is told again of something deleted. If so, its end is taken down.
  private mutating func isRemoved(_ visit: Visit) -> Bool {
    guard
      let index = removed?.firstIndex(where: { gone in
        gone.arrivals.contains { isClose($0, visit.from) }
          || (gone.arrivals.isEmpty || visit.from == nil) && isClose(gone.to, visit.to)
      })
    else { return gone.contains { isClose($0, visit.from) } }
    end(index, with: visit)
    return true
  }

  /// Whether only the end of something deleted is told. Where that was is not kept, so what began last before it is
  /// taken to be what ended.
  private mutating func endsRemoved(_ visit: Visit) -> Bool {
    guard visit.from == nil, let to = visit.to,
      let index = removed?.lastIndex(where: { gone in
        guard let from = gone.arrivals.min(), let last = gone.arrivals.max(), from <= to else {
          return false
        }
        if let end = gone.to { return to.timeIntervalSince(end) < Self.pause }
        return !hasBegun(after: last, by: to)
      })
    else { return false }
    end(index, with: visit)
    return true
  }

  private mutating func end(_ index: Int, with visit: Visit) {
    guard let gone = removed?[index], let to = visit.to, to >= gone.arrivals.max() ?? .distantPast
    else {
      return
    }
    removed?[index].to = to
  }

  private func hasBegun(after date: Date, by end: Date) -> Bool {
    arrivals(but: nil).contains { $0 > date && $0 <= end }
  }

  /// What touches the day, the still open one until now.
  public func on(_ day: DateInterval, now: Date) -> [Stay] {
    all.filter { ($0.begins ?? now) < day.end && ($0.to ?? now) > day.start }
  }

  public mutating func change(_ id: Stay.ID, _ make: (inout Stay) -> Void) {
    if let index = all.firstIndex(where: { $0.id == id }) { make(&all[index]) }
  }
  public mutating func remove(_ ids: Set<Stay.ID>, now: Date) {
    let old = all.filter { ids.contains($0.id) }
    gone += old.compactMap(\.from)
    removed =
      (removed ?? []) + old.map { .init(arrivals: $0.arrivals, to: $0.to, at: now) }
    all.removeAll { ids.contains($0.id) }
    forget(now: now)
  }
  /// Keeps of what was deleted only what iOS may still tell of.
  private mutating func forget(now: Date) {
    let recent = now.addingTimeInterval(-Self.late)
    gone = gone.filter { began in
      guard began <= recent else { return true }
      if (removed ?? []).contains(where: { $0.arrivals.contains(began) }) { return false }
      // An older version did not write down whether it was over.
      return next(after: began, but: nil).map { $0 > recent } ?? true
    }
    // One the person may still be at waits for its end, or for the next arrival, however long that takes.
    let kept = (removed ?? []).filter { one in
      let next = arrivals(but: nil).filter { $0 > one.arrivals.max() ?? one.at }.min()
      guard let over = one.to ?? next else { return true }
      return max(one.at, over) > recent
    }
    removed = kept.isEmpty ? nil : kept
  }

  /// What the person called the nearest stop around there, the latest word first.
  public func called(near stay: Stay) -> String? {
    all.last { $0.name != nil && $0.position.distance(to: stay.position) < Self.near }?.name
  }
}
