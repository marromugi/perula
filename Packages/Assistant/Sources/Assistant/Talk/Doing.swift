import Foundation
import ServerAPI

/// What the agent is doing while no words come.
public struct Doing: Equatable, Sendable {
  public enum Kind: Int, CaseIterable, Sendable {
    case think, look, read, plan, place, sum, write, remember, lay
  }
  public var kind: Kind
  /// As the agent put it. Nothing where it is told by its kind alone.
  public var words: String?
  public init(_ kind: Kind, _ words: String? = nil) { (self.kind, self.words) = (kind, words) }

  init(_ told: Components.Schemas.TurnedDoing) {
    let kind: Kind =
      switch told.kind {
      case .look: .look
      case .read: .read
      case .plan: .plan
      case .place: .place
      case .sum: .sum
      case .write: .write
      case .remember: .remember
      case .lay: .lay
      }
    self.init(kind, told.words)
  }
}

/// Which doing is on screen, so that what is soon over doesn't flicker by.
public struct Pace: Equatable, Sendable {
  /// What is over before this is not told in words at all.
  public static let quiet: TimeInterval = 0.6
  /// How many of those that are over are told.
  public static let most = 4
  /// How long each one stays, for it to be read.
  public static let reading: TimeInterval = 0.9

  /// Nothing until the first has gone on for long enough.
  public private(set) var shown: Doing?
  /// What was shown in the agent's own words before it, and is over.
  public private(set) var past: [Doing] = []
  private var next: Doing?
  private var isFree: Date

  public init(_ first: Doing = Doing(.think), at now: Date) {
    (next, isFree) = (first, now + Self.quiet)
  }
  /// When there is something else to show. Nothing while what is on screen still holds.
  public var due: Date? { next == nil ? nil : isFree }

  /// Only the newest waits its turn. What came between is never shown.
  public mutating func take(_ doing: Doing) {
    let latest = next ?? shown
    // Less is known of the same than is told already.
    if doing.words == nil, doing.kind == latest?.kind { return }
    next = doing == shown ? nil : doing
  }
  public mutating func pass(to now: Date) {
    guard let next, now >= isFree else { return }
    if let shown, shown.words != nil { past = (past + [shown]).suffix(Self.most) }
    (shown, self.next, isFree) = (next, nil, now + Self.reading)
  }
}
