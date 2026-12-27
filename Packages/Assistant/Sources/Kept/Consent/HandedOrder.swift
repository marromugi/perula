import Assistant
import Foundation

#if canImport(FoundationNetworking)
  import FoundationNetworking
#endif

extension HandedPictures {
  /// What there is to read with now.
  public struct Means {
    /// What the person said to sending such a picture, and nil when they were not asked yet.
    public var mayRead: (HandedPicture) -> Bool?
    public var isSignedIn: Bool
    public var isOnline: Bool
    public init(mayRead: @escaping (HandedPicture) -> Bool?, isSignedIn: Bool, isOnline: Bool) {
      (self.mayRead, self.isSignedIn, self.isOnline) = (mayRead, isSignedIn, isOnline)
    }
  }
  public enum Next: Equatable {
    case read(HandedPicture.ID)
    /// Nothing before then.
    case later(Date)
    case held(Hold)
    case nothing
  }
  /// What keeps every picture from being read.
  public enum Hold: Equatable {
    case notAsked, refused, signedOut, offline
    case usedUp(until: Date)
  }
  /// Why a picture was not read.
  public enum Stop: Equatable {
    /// It did not get to the server and back, or iOS called it off. `SharedRefusal.failed` does not tell this from what
    /// is the server's fault.
    case offline
    case signedOut
    /// The day it was sent on is the one that is used up. Its reply may come on the next.
    case usedUp(sent: Date)
    /// The server could not do it this time.
    case failed
    /// The picture can't be opened.
    case broken
  }

  /// A picture that failed this often is given up, nearly six hours after the first time.
  static let mostTries = 6

  /// The one to read next, the first handed over first. `sending` are those on their way.
  public func next(
    with means: Means, sending: Set<HandedPicture.ID> = [], now: Date = .now,
    calendar: Calendar = .current
  ) -> Next {
    let waiting = all.filter { $0.state == .waiting && !sending.contains($0.id) }
    guard !waiting.isEmpty else { return .nothing }
    let said = waiting.map(means.mayRead)
    let allowed = zip(waiting, said).filter { $1 == true }.map(\.0)
    guard !allowed.isEmpty else { return .held(said.contains(nil) ? .notAsked : .refused) }
    guard means.isSignedIn else { return .held(.signedOut) }
    if let usedUp, calendar.isDate(usedUp, inSameDayAs: now),
      let tomorrow = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: now))
    {
      return .held(.usedUp(until: tomorrow))
    }
    guard means.isOnline else { return .held(.offline) }
    let times = allowed.map { $0.next ?? .distantPast }
    if let ready = zip(allowed, times).first(where: { $1 <= now }) { return .read(ready.0.id) }
    return times.min().map(Next.later) ?? .nothing
  }

  public mutating func stopped(_ id: HandedPicture.ID, round: Int, by stop: Stop, now: Date = .now)
  {
    if case .usedUp(let sent) = stop {
      // One from ahead was written before the clock was set back.
      usedUp = max(usedUp.flatMap { $0 <= now ? $0 : nil } ?? sent, sent)
    }
    guard let index = index(id), all[index].state == .waiting, all[index].round == round else {
      return
    }
    switch stop {
    case .signedOut: break
    case .usedUp: break
    // Not the picture's fault, so it is not counted. The iPhone may still take itself to be online.
    case .offline: all[index].next = now.addingTimeInterval(60)
    case .broken: all[index].become(.unread)
    case .failed:
      all[index].tries += 1
      if all[index].tries >= Self.mostTries {
        all[index].become(.unread)
      } else {
        // 1, 4, 16, 64 and 256 minutes.
        all[index].next = now.addingTimeInterval(60 * pow(4, Double(all[index].tries - 1)))
      }
    }
  }
}

extension HandedPictures.Stop {
  /// Why the server gave no reading for what was sent then.
  public init(_ refusal: SharedRefusal, sent: Date) {
    self =
      switch refusal {
      case .signedOut: .signedOut
      case .dailyLimit: .usedUp(sent: sent)
      case .failed: .failed
      }
  }
  /// Nil when it was called off.
  public init?(_ error: URLError) {
    switch error.code {
    case .cancelled: return nil
    case .notConnectedToInternet, .networkConnectionLost, .timedOut, .cannotFindHost,
      .cannotConnectToHost, .dnsLookupFailed, .dataNotAllowed, .internationalRoamingOff,
      .callIsActive, .secureConnectionFailed, .serverCertificateHasBadDate,
      .serverCertificateUntrusted, .serverCertificateHasUnknownRoot,
      .serverCertificateNotYetValid, .cannotLoadFromNetwork, .backgroundSessionWasDisconnected,
      .backgroundSessionInUseByAnotherProcess:
      self = .offline
    default: self = .failed
    }
  }
}

extension HandedPicture {
  /// Whether the words found in it leave open what it says, so that the picture itself has to go too.
  public var needsPicture: Bool { !Handed.areEnough(words ?? "") }

  /// Whether the server has failed to read it before.
  public var hasFailed: Bool { tries > 0 }

  /// What goes to Claude to have it read. `picture` is left out unless it is needed.
  public func thing(picture: Data?, books: [Notebook], declined: [String]) -> HandedThing {
    let chosen = books.filter { $0.id == notebook }
    return HandedThing(
      request: request, wordsInPicture: words.map(Handed.hidden),
      picture: needsPicture ? picture : nil,
      notebooks: (chosen.isEmpty ? books : chosen).map(\.shape), declined: declined)
  }
}
