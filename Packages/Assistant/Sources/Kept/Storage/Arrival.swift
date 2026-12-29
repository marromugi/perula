import Foundation

/// What brings something asked for.
public enum Cue: String, Codable { case time, leaving, home, undecided }

/// One thing to bring, asked for by the person or put in by someone a project is shared with.
public struct Arrival: Codable, Identifiable, Equatable {
  public enum Answer: String, Codable { case yes, no }
  public var id: UUID
  public var title: String
  public var cue: Cue
  /// The id of the place to leave or arrive at, `Place.car` among them; home when not said.
  public var place: String?
  /// When it is brought. Nothing until the person leaves or comes home, or until they say when.
  public var at: Date?
  /// The plan on the phone's calendar it stands for.
  public var event: String?
  public var starts: Date?
  public var answer: Answer?
  public var answered: Date?
  /// The kept thing it is about.
  public var kept: UUID?
  /// The page of what is planned.
  public var link: URL?
  /// What to begin the asking with, for one not asked for yet.
  public var wish: String?
  public var wishAt: Date?
  /// The project it is part of.
  public var project: UUID?

  public init(
    id: UUID = UUID(), title: String = "", cue: Cue = .time, place: String? = nil,
    at: Date? = nil, event: String? = nil, starts: Date? = nil, answer: Answer? = nil,
    answered: Date? = nil, kept: UUID? = nil, wish: String? = nil, wishAt: Date? = nil,
    project: UUID? = nil, link: URL? = nil
  ) {
    (self.id, self.title, self.cue, self.place) = (id, title, cue, place)
    (self.at, self.event, self.starts) = (at, event, starts)
    (self.answer, self.answered, self.kept) = (answer, answered, kept)
    (self.wish, self.wishAt, self.project, self.link) = (wish, wishAt, project, link)
  }
}

/// `arrivals.json`, which is a list.
public struct ArrivalsFile: Codable {
  /// Builds up to 20261225.122450 also wrote made-up ones there, to try the notifications with. Those are not taken up.
  private struct Written: Decodable {
    let arrival: Arrival?
    private enum Key: CodingKey { case offer }

    init(from decoder: any Decoder) throws {
      let keys = try decoder.container(keyedBy: Key.self)
      let isMadeUp = try keys.contains(.offer) && !keys.decodeNil(forKey: .offer)
      arrival = isMadeUp ? nil : try Arrival(from: decoder)
    }
  }
  public var arrivals: [Arrival]

  public init(arrivals: [Arrival] = []) { self.arrivals = arrivals }
  public init(from decoder: any Decoder) throws {
    arrivals = try [Written](from: decoder).compactMap(\.arrival)
  }
  public func encode(to encoder: any Encoder) throws { try arrivals.encode(to: encoder) }
}
