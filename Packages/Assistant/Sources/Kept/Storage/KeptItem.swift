import Assistant
import Foundation

/// What the page behind a link shows of itself.
public struct PagePreview: Codable, Equatable {
  public var title: String?
  public var words: String?

  public init(title: String? = nil, words: String? = nil) {
    (self.title, self.words) = (title, words)
  }
}

/// Something the person shared to remember, and what was found out about it. `kept.json` is a list of these.
public struct KeptItem: Codable, Identifiable, Equatable {
  public enum State: String, Codable {
    case waiting, found
    /// Read, and no name was in it.
    case unread
    /// Left as it is, by the person's word or because looking up is off.
    case settled
  }

  public struct Shop: Codable, Equatable, Identifiable {
    public var id: UUID
    public var name: String
    public var area: String?
    public var address: String?
    public var station: String?
    public var latitude: Double?
    public var longitude: Double?
    /// True once the map's name is the name that was read, or the person said so.
    public var isSure: Bool

    public init(
      id: UUID = UUID(), name: String, area: String? = nil, address: String? = nil,
      station: String? = nil, latitude: Double? = nil, longitude: Double? = nil,
      isSure: Bool = false
    ) {
      (self.id, self.name, self.area, self.address) = (id, name, area, address)
      (self.station, self.latitude, self.longitude) = (station, latitude, longitude)
      self.isSure = isSure
    }
  }

  public var id: UUID
  public var at: Date
  public var link: URL?
  public var text: String?
  public var note: String?
  public var preview: PagePreview?
  public var pictures: [String]
  /// True once the person gave a picture themself. One that came with a link is part of the page.
  public var isPictured: Bool?
  /// Height over width of the first picture.
  public var shape: Double?
  public var wordsInPicture: String?
  public var state: State
  public var tries: Int
  public var next: Date?
  public var finding: SharedFinding?
  public var shops: [Shop]
  /// The person's word on having been there, and when it was given. Without one it is only guessed from the stays.
  public var wasThere: Bool?
  public var said: Date?
  public var went: Date?
  /// In a project rather than among the shops to go to.
  public var filed: Filed?
  /// What the person has it under, when that is not what it was read to be.
  public var shelf: String?

  public init(
    id: UUID = UUID(), at: Date = .now, link: URL? = nil, text: String? = nil,
    note: String? = nil, preview: PagePreview? = nil, pictures: [String] = [],
    state: State = .waiting, finding: SharedFinding? = nil, shops: [Shop] = [],
    filed: Filed? = nil
  ) {
    (self.id, self.at, self.link, self.text, self.note) = (id, at, link, text, note)
    (self.preview, self.pictures, self.state, tries) = (preview, pictures, state, 0)
    (self.finding, self.shops, self.filed) = (finding, shops, filed)
  }

  public var hasOwnPicture: Bool { isPictured ?? (link == nil && !pictures.isEmpty) }

  /// What it is called, if anything it came with says so.
  public var name: String? { names.lazy.compactMap(Self.unlessBlank).first }
  /// The same for others. Where what comes first is blank, they are not told the next: it may be words they were never
  /// shown.
  var shownName: String? { names.first.flatMap(Self.unlessBlank) }
  /// The first is the best, and may be blank.
  var names: [String] {
    let start = { (words: String) in String(words.prefix(60)) }
    let all: [String?] = [
      filed?.kind == Filed.memo ? text : nil, finding?.name,
      shops.count == 1 ? shops[0].name : nil, finding?.kind == .place ? finding?.summary : nil,
      text.flatMap { $0.isEmpty ? nil : start($0) }, preview?.words.map(start), finding?.summary,
      preview?.title, note,
      link?.host(),
    ]
    return all.compactMap(\.self)
  }
  static func unlessBlank(_ words: String) -> String? {
    words.contains { !$0.isWhitespace } ? words : nil
  }

  /// Days are written in this calendar, whichever one the iPhone shows.
  nonisolated static var calendar: Calendar { Calendar(identifier: .gregorian) }

  /// The day as it is written, for `day` to read.
  public static func written(_ day: Date) -> String {
    let parts = calendar.dateComponents([.year, .month, .day], from: day)
    return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
  }
  /// The same with the time, on the clock of `zone`.
  public static func moment(_ at: Date, in zone: TimeZone) -> String {
    var calendar = calendar
    calendar.timeZone = zone
    let parts = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: at)
    return String(
      format: "%04d-%02d-%02dT%02d:%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0,
      parts.hour ?? 0, parts.minute ?? 0)
  }
  /// Reads a day written like 2026-12-24 or 2026-12-24T18:00.
  public nonisolated static func day(_ said: String?) -> (date: Date, hasTime: Bool)? {
    guard
      let match = said?.firstMatch(
        of: /^([0-9]{4})-([0-9]{2})-([0-9]{2})(?:T([0-9]{2}):([0-9]{2}))?/)
    else { return nil }
    var parts = DateComponents(year: Int(match.1), month: Int(match.2), day: Int(match.3))
    let hour = match.4.flatMap { Int($0) }, minute = match.5.flatMap { Int($0) }
    guard parts.isValidDate(in: calendar), hour ?? 0 < 24, minute ?? 0 < 60 else { return nil }
    // A time in the hour that is skipped in spring is read as the one after it.
    (parts.hour, parts.minute) = (hour, minute)
    return calendar.date(from: parts).map { ($0, match.4 != nil) }
  }
}
