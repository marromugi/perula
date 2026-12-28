import Foundation

/// One value, with what kind of value it is. It is written down as `kind|text`.
public enum Value: Equatable, Hashable, Sendable {
  case text(String)
  case number(Decimal, unit: String?)
  case money(Decimal, currency: String)
  /// 2026-12-28, or as much of it as is known: 2026-12 or 2026.
  case day(String)
  /// The time on the clocks where it happens, like 2026-12-28T18:00, and whose clocks those are when they are not the
  /// person's own.
  case moment(String, zone: String?)
  /// When something was, whatever the clocks there showed.
  case instant(Date)
  case place(latitude: Double, longitude: Double)
  case link(URL)
  /// The name of a picture's file.
  case picture(String)
  case flag(Bool)
  case card(Card.ID)
  /// Written by a newer version. It is kept and told on as it came.
  case unknown(String)

  public init(written: String) { self = Self.read(written) ?? .unknown(written) }

  public var written: String {
    switch self {
    case .text(let words): "text|\(words)"
    case .number(let number, let unit): "number|\(number)|\(unit ?? "")"
    case .money(let amount, let currency): "money|\(amount)|\(currency)"
    case .day(let day): "day|\(day)"
    case .moment(let time, let zone): "moment|\(time)|\(zone ?? "")"
    case .instant(let date): "instant|\(date.timeIntervalSinceReferenceDate)"
    case .place(let latitude, let longitude): "place|\(latitude)|\(longitude)"
    case .link(let link): "link|\(link.absoluteString)"
    case .picture(let file): "picture|\(file)"
    case .flag(let isOn): "flag|\(isOn ? 1 : 0)"
    case .card(let id): "card|\(id)"
    case .unknown(let written): written
    }
  }

  private static func read(_ written: String) -> Value? {
    let parts = written.split(separator: "|", maxSplits: 1, omittingEmptySubsequences: false)
    guard parts.count == 2 else { return nil }
    let text = String(parts[1])
    let halves = text.split(separator: "|", maxSplits: 1, omittingEmptySubsequences: false)
      .map(String.init)
    let second = halves.count == 2 && !halves[1].isEmpty ? halves[1] : nil
    switch parts[0] {
    case "text": return .text(text)
    case "number": return decimal(halves[0]).map { .number($0, unit: second) }
    case "money":
      guard let amount = decimal(halves[0]), let second else { return nil }
      return .money(amount, currency: second)
    case "day": return text.wholeMatch(of: /\d{4}(-\d{2}(-\d{2})?)?/) == nil ? nil : .day(text)
    case "moment":
      guard halves[0].wholeMatch(of: /\d{4}-\d{2}-\d{2}T\d{2}:\d{2}/) != nil else { return nil }
      return .moment(halves[0], zone: second)
    case "instant":
      guard let seconds = Double(text), seconds.isFinite else { return nil }
      return .instant(Date(timeIntervalSinceReferenceDate: seconds))
    case "place":
      guard let latitude = Double(halves[0]), let longitude = second.flatMap({ Double($0) }),
        latitude.isFinite, longitude.isFinite
      else { return nil }
      return .place(latitude: latitude, longitude: longitude)
    case "link": return URL(string: text).map { .link($0) }
    case "picture": return text.isEmpty ? nil : .picture(text)
    case "flag": return text == "1" ? .flag(true) : text == "0" ? .flag(false) : nil
    case "card": return text.isEmpty ? nil : .card(text)
    default: return nil
    }
  }

  /// `Decimal(string:)` takes the start of what it can't read whole.
  private static func decimal(_ text: String) -> Decimal? {
    text.wholeMatch(of: /-?\d+(\.\d+)?/) == nil ? nil : Decimal(string: text)
  }
}
