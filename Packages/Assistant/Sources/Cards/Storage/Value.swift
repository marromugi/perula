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
  /// A time on the clock on no day, like 18:00.
  case clock(String)
  /// From one day or moment to another, both known in the same detail and both in it.
  case span(from: String, to: String, zone: String?)
  case place(latitude: Double, longitude: Double)
  /// One known only by what it is called.
  case spot(String)
  case link(URL)
  /// The name of a picture's file.
  case picture(String)
  case flag(Bool)
  case card(Card.ID)
  /// Someone in the `Catalog`.
  case person(Person.ID)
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
    case .clock(let time): "clock|\(time)"
    case .span(let from, let to, let zone): "span|\(from)|\(to)|\(zone ?? "")"
    case .place(let latitude, let longitude): "place|\(latitude)|\(longitude)"
    case .spot(let name): "spot|\(name)"
    case .link(let link): "link|\(link.absoluteString)"
    case .picture(let file): "picture|\(file)"
    case .flag(let isOn): "flag|\(isOn ? 1 : 0)"
    case .card(let id): "card|\(id)"
    case .person(let id): "person|\(id)"
    case .unknown(let written): written
    }
  }

  private static func read(_ written: String) -> Value? {
    let (kind, rest) = written.cut(at: "|")
    guard let text = rest else { return nil }
    let (first, after) = text.cut(at: "|")
    let second = after == "" ? nil : after
    switch kind {
    case "text": return .text(text)
    case "number": return decimal(first).map { .number($0, unit: second) }
    case "money":
      guard let amount = decimal(first), let second else { return nil }
      return .money(amount, currency: second)
    case "day":
      return text.wholeMatch(of: /[0-9]{4}(-[0-9]{2}(-[0-9]{2})?)?/) == nil ? nil : .day(text)
    case "moment":
      guard first.wholeMatch(of: /[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}/) != nil else {
        return nil
      }
      return .moment(first, zone: second)
    case "instant":
      guard let seconds = Double(text), seconds.isFinite else { return nil }
      return .instant(Date(timeIntervalSinceReferenceDate: seconds))
    case "clock":
      return text.wholeMatch(of: /([01][0-9]|2[0-3]):[0-5][0-9]/) == nil ? nil : .clock(text)
    case "span":
      let (to, zone) = (second ?? "").cut(at: "|")
      let detail = /[0-9]{4}-[0-9]{2}-[0-9]{2}(T[0-9]{2}:[0-9]{2})?/
      guard first.wholeMatch(of: detail) != nil, to.wholeMatch(of: detail) != nil,
        first.utf8.count == to.utf8.count, first <= to
      else { return nil }
      return .span(from: first, to: to, zone: zone == "" ? nil : zone)
    case "place":
      guard let latitude = Double(first), let longitude = second.flatMap({ Double($0) }),
        latitude.isFinite, longitude.isFinite
      else { return nil }
      return .place(latitude: latitude, longitude: longitude)
    case "spot": return text.isEmpty ? nil : .spot(text)
    case "link": return URL(string: text).map { .link($0) }
    case "picture": return text.isEmpty ? nil : .picture(text)
    case "flag": return text == "1" ? .flag(true) : text == "0" ? .flag(false) : nil
    case "card": return text.isEmpty ? nil : .card(text)
    case "person": return text.isEmpty ? nil : .person(text)
    default: return nil
    }
  }

  /// `Decimal(string:)` takes the start of what it can't read whole, and cuts what is longer than it can hold.
  private static func decimal(_ text: String) -> Decimal? {
    guard text.wholeMatch(of: /-?[0-9]+(\.[0-9]+)?/) != nil,
      text.filter(\.isNumber).drop(while: { $0 == "0" }).count <= 38
    else { return nil }
    return Decimal(string: text)
  }
}
