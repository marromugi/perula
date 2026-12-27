import Foundation

/// One line of a day: a stop with its number on the map, a drive, or the time between two stops.
public enum DayLine: Identifiable, Equatable {
  public enum ID: Hashable { case stay(Stay.ID), drive(Drive.ID), moving(Stay.ID) }
  case stay(Int, Stay)
  case drive(Drive)
  /// How long it took to get to the stop below it, where no drive says so.
  case moving(TimeInterval, to: Stay.ID)

  public var id: ID {
    switch self {
    case .stay(_, let stay): .stay(stay.id)
    case .drive(let drive): .drive(drive.id)
    case .moving(_, let stay): .moving(stay)
    }
  }

  /// Less than this between two stops is not said.
  static let least: TimeInterval = 5 * 60

  /// Both are given in the order they began.
  public static func all(_ stays: [Stay], _ drives: [Drive]) -> [DayLine] {
    var lines: [DayLine] = [], left = drives[...]
    for (index, stay) in stays.enumerated() {
      let before = left.prefix { !began(stay, before: $0) }
      left = left.dropFirst(before.count)
      if before.isEmpty, index > 0, let left = stays[index - 1].to, let from = stay.from,
        from.timeIntervalSince(left) >= least,
        !drives.contains(where: { $0.from < from && goesOn($0, past: left) })
      {
        lines.append(.moving(from.timeIntervalSince(left), to: stay.id))
      }
      lines += before.map(DayLine.drive) + [.stay(index + 1, stay)]
    }
    return lines + left.map(DayLine.drive)
  }

  /// A stop of which only the end is known began before whatever went on past that end.
  private static func began(_ stay: Stay, before drive: Drive) -> Bool {
    if let from = stay.from { return from <= drive.from }
    return stay.to.map { goesOn(drive, past: $0) } ?? true
  }
  private static func goesOn(_ drive: Drive, past date: Date) -> Bool {
    switch drive.end {
    case .driving: true
    case .at(let end): end > date
    case .unknown: drive.from >= date
    }
  }
}
