import Foundation

/// One drive as it is shown. A stay on the way parts what one connection to the car holds.
public struct Drive: Identifiable, Equatable {
  public struct ID: Hashable {
    fileprivate let connection: UUID
    fileprivate let from: Date
  }
  public enum End: Equatable { case driving, at(Date), unknown }

  public let id: ID
  public let end: End
  public var from: Date { id.from }
}

/// From when to when the iPhone was connected to the car. Neither the way, the speed nor the car is kept.
private struct Connection: Codable, Equatable {
  let id: UUID
  let from: Date
  /// Nothing until the car says it is disconnected, which may never be told.
  var to: Date?
  /// When it last went on after a short break, while `to` is open.
  var resumed: Date?
  /// When the first stay after that began, while `to` is open. The end of the drive if nothing better is told.
  var halted: Date?

  var since: Date { resumed ?? from }
}

/// `drives.json`, in the order the car was connected.
public struct Drives: Codable, Equatable {
  /// Connected again within this, it is the same drive. A stay no longer than this parts nothing.
  static let pause: TimeInterval = 5 * 60
  /// With no end told for this long, it is over.
  static let longest: TimeInterval = 12 * 3600
  /// iOS may tell of a stay again this much later.
  static let late: TimeInterval = 7 * 24 * 3600
  private var all: [Connection] = []
  /// When deleted ones began, for as long as an earlier one waits for its end: theirs is not to be taken for it.
  private var gone: [Date] = []

  public init() {}

  public mutating func connected(at date: Date) {
    forget(now: date)
    // Two that told of the same start may be heard the other way round.
    if all.contains(where: { (0...Self.pause).contains($0.from.timeIntervalSince(date)) }) {
      return
    }
    if let index = latest(at: date) {
      let last = all[index]
      if let to = last.to, date < to { return }
      if let end = last.to ?? last.halted, (0...Self.pause).contains(date.timeIntervalSince(end)) {
        all[index] = .init(id: last.id, from: last.from, resumed: date)
        return
      }
      if last.to == nil, date.timeIntervalSince(last.since) <= Self.pause { return }
    }
    all.append(.init(id: UUID(), from: date))
    all.sort { $0.from < $1.from }
  }

  public mutating func disconnected(at date: Date) {
    if let index = open(at: date) {
      let last = all[index]
      all[index] = .init(id: last.id, from: last.from, to: date)
      // Nothing of it would be shown, or could be deleted.
      if date == last.from { all.remove(at: index) }
    }
    forget(now: date)
  }

  /// Nothing is kept from here on, so no end told later is for the one still open.
  public mutating func switchedOff(at date: Date) {
    guard let index = open(at: date) else { return }
    disconnected(at: all[index].halted ?? date)
  }

  /// Being somewhere ends a drive whose end is not told.
  public mutating func hear(_ visit: Visit) {
    guard let from = visit.from else { return }
    if let index = open(at: from) { all[index].halted = min(all[index].halted ?? from, from) }
    forget(now: from)
  }

  /// The one whose end may be told by then.
  private func open(at date: Date) -> Int? {
    latest(at: date).flatMap { index in
      let lasted = date.timeIntervalSince(all[index].since)
      return all[index].to == nil && lasted >= 0 && lasted < Self.longest ? index : nil
    }
  }

  /// The last one that had begun by then, unless a deleted one began after it.
  private func latest(at date: Date) -> Int? {
    all.lastIndex { $0.from <= date }.flatMap { index in
      gone.contains { $0 > all[index].from && $0 <= date } ? nil : index
    }
  }

  /// What touches the day. One whose end is unknown belongs to the day it began.
  public func on(_ day: DateInterval, stays: Stays, now: Date) -> [Drive] {
    all.flatMap { parts(of: $0, stays: stays, now: now) }.filter { drive in
      guard drive.from < day.end else { return false }
      if drive.from >= day.start { return true }
      return switch drive.end {
      case .driving: now > day.start
      case .at(let to): to > day.start
      case .unknown: false
      }
    }
  }

  private func parts(of connection: Connection, stays: Stays, now: Date) -> [Drive] {
    // Until then it was connected for certain.
    let known = connection.to ?? connection.since
    var parts: [Drive] = [], start = connection.from
    for stay in stays.all {
      guard let from = stay.from, from > connection.from, from < known else { continue }
      let to = connection.to == nil ? min(stay.to ?? known, known) : stay.to ?? .distantFuture
      guard to.timeIntervalSince(from) > Self.pause else { continue }
      if start < from {
        parts.append(.init(id: .init(connection: connection.id, from: start), end: .at(from)))
      }
      start = max(start, to)
    }
    if connection.to == nil || start < known {
      parts.append(
        .init(id: .init(connection: connection.id, from: start), end: end(of: connection, now: now))
      )
    }
    return parts
  }

  private func end(of connection: Connection, now: Date) -> Drive.End {
    if let end = connection.to ?? connection.halted { return .at(end) }
    let isLast = !(all.map(\.from) + gone).contains { $0 > connection.from }
    return isLast && now.timeIntervalSince(connection.since) < Self.longest ? .driving : .unknown
  }

  /// Takes with it whatever else the same connection holds.
  public mutating func remove(_ ids: Set<Drive.ID>, now: Date) {
    let connections = Set(ids.map(\.connection))
    gone += all.filter { connections.contains($0.id) }.map(\.from)
    all.removeAll { connections.contains($0.id) }
    forget(now: now)
  }

  /// Leaves nothing of the day. A stay that goes may have been all that kept a drive out of it.
  public mutating func remove(on day: DateInterval, stays: inout Stays, now: Date) {
    let stops = Set(stays.on(day, now: now).map(\.id))
    remove(Set(on(day, stays: stays, now: now).map(\.id)), now: now)
    stays.remove(stops, now: now)
    remove(Set(on(day, stays: stays, now: now).map(\.id)), now: now)
    // With the stay gone, an end told later would bring a drive from before into the day.
    for index in all.indices {
      if let halted = all[index].halted, halted < day.end {
        all[index] = .init(id: all[index].id, from: all[index].from, to: halted)
      }
    }
    // Nothing of it would be shown, or could be deleted.
    gone += all.filter { $0.to == $0.from }.map(\.from)
    all.removeAll { $0.to == $0.from }
    forget(now: now)
  }

  /// Keeps of the deleted ones only what an earlier one could still be given the end of.
  private mutating func forget(now: Date) {
    gone.removeAll { began in
      let isNeeded = all.contains {
        $0.to == nil && $0.from < began && began.timeIntervalSince($0.since) < Self.longest
      }
      return !isNeeded || now.timeIntervalSince(began) >= Self.late
    }
  }
}
