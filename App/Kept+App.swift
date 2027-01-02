import CoreLocation
import Kept
import SwiftUI
import UserNotifications

// What is kept, in the words and signs of the screens.

extension Filed {
  /// A name that is kept, in the person's language. Any other is as Claude or the person wrote it.
  static func title(_ name: String) -> String {
    switch name {
    case cost: String(localized: .factCost)
    case people: String(localized: .factPeople)
    case when: String(localized: .factWhen)
    case place: String(localized: .factPlace)
    case remark: String(localized: .factRemark)
    case other: String(localized: .kindOther)
    case memo: String(localized: .kindMemo)
    default: name
    }
  }
  /// What was typed over the name shown. The name shown goes back to the one that is kept.
  static func kind(titled title: String) -> String {
    [other, memo].first { self.title($0) == title } ?? title
  }
}

extension Locale {
  /// Some of what is read on the iPhone is read in Japanese only.
  var isJapanese: Bool { language.languageCode == .japanese }
}

extension [String?] {
  /// Short facts side by side.
  var dotted: String {
    compactMap(\.self).filter { !$0.isEmpty }.joined(separator: String(localized: .listDot))
  }
}
extension [String] {
  var dotted: String { map(Optional.some).dotted }
}

extension Fact {
  var shown: String {
    name == Filed.when ? KeptItem.day(text).map { KeptItem.say($0.date, $0.hasTime) } ?? text : text
  }
}

extension Fact.Source {
  var words: String {
    switch self {
    case .written: String(localized: .sourceWritten)
    case .said: String(localized: .sourceSaid)
    case .guessed: String(localized: .sourceGuessed)
    case .looked: String(localized: .sourceLooked)
    case .theirs: String(localized: .sourceTheirs)
    case .agent: String(localized: .sourceAgent)
    case .told: String(localized: .sourceTold)
    }
  }
}

extension Deed {
  /// What was found, with how it is known said once for all that share it.
  var told: String {
    let order: [Fact.Source] = [.written, .said, .theirs, .told, .agent, .looked, .guessed]
    let known = order.compactMap { source in
      let said = facts.filter { $0.source == source }.map(\.shown)
      return said.isEmpty
        ? nil
        : "\(said.joined(separator: "\n"))\n(\(source == .written ? String(localized: .sourcePage) : source.words))"
    }
    let giver = isGift == true || plan != nil ? by.map { String(localized: .deedBy($0)) } : nil
    let unknown =
      missing.isEmpty
      ? []
      : [String(localized: .deedMissing(missing.map(Filed.title).formatted(.list(type: .and))))]
    return ([note, giver].compactMap(\.self) + known + unknown).joined(separator: "\n\n")
  }
}

extension KeptItem.Shop {
  /// How the area starts when the map has the shop under another name. Kept so, whatever the language.
  static let onMap = "地図では"
  var shownArea: String? {
    guard let area, area.hasPrefix(Self.onMap + "「") else { return area }
    return String(localized: .shopOnMap(String(area.dropFirst(Self.onMap.count + 1).dropLast())))
  }
  var center: CLLocationCoordinate2D? {
    latitude.flatMap { a in longitude.map { .init(latitude: a, longitude: $0) } }
  }
  /// Opens the map app there, or has it look for the name when it isn't known where that is.
  var map: URL? {
    var way = URLComponents(string: "maps://")
    way?.queryItems =
      [.init(name: "q", value: name)]
      + (center.map { [.init(name: "ll", value: "\($0.latitude),\($0.longitude)")] } ?? [])
    return way?.url
  }
}

extension KeptItem {
  static var nameless: String { String(localized: .itemNameless) }
  var title: String { name ?? Self.nameless }
  /// Where to go for it, as a calendar has it. Nothing when it has several places.
  var whereabouts: String? {
    guard shops.count == 1, let shop = shops.first else { return nil }
    return [shop.name, shop.address].compactMap(\.self).joined(separator: " ")
  }
  var symbol: String {
    if filed?.kind == Filed.memo { return "note.text" }
    return switch finding?.kind {
    case .place: "fork.knife"
    case .event: "ticket"
    case .product: "bag"
    case .article: "doc.text"
    default: "photo"
    }
  }
  /// One line under the picture: when it ends, where it is, why it was kept.
  var line: String {
    let place =
      shops.count > 1
      ? String(localized: .countPlaces(shops.count))
      : shops.first.flatMap { $0.station ?? $0.shownArea }
    let said = [days, place, note].dotted
    if !said.isEmpty { return said }
    return switch state {
    case .waiting: String(localized: .itemWaiting)
    case .unread: String(localized: .itemUnread)
    default:
      (finding?.name == nil ? nil : finding?.summary) ?? link?.host()?.replacing("www.", with: "")
        ?? ""
    }
  }
  var days: String? {
    guard finding?.kind == .event else { return nil }
    guard let from = Self.day(finding?.starts) else {
      return Self.day(finding?.ends).map { String(localized: .dateUntil(Self.say($0.date, false))) }
    }
    if let to = Self.day(finding?.ends), !Calendar.current.isDate(from.date, inSameDayAs: to.date) {
      return from.date > .now
        ? String(localized: .range(Self.say(from.date, false), Self.say(to.date, false)))
        : String(localized: .dateUntil(Self.say(to.date, false)))
    }
    return Self.say(from.date, from.hasTime)
  }
  var starts: (date: Date, hasTime: Bool)? {
    finding?.kind == .event ? Self.day(finding?.starts) : nil
  }
  /// Whose name is not yet sure to be the one on the map.
  var doubtful: Shop? {
    shops.count == 1 && state == .found ? shops.first { $0.center != nil && !$0.isSure } : nil
  }
  var origin: String? {
    switch source {
    case .instagram: String(localized: .originInstagram)
    case .x: String(localized: .originX)
    case .tiktok: String(localized: .originTiktok)
    case .youtube: String(localized: .originYoutube)
    case .tabelog: String(localized: .originTabelog)
    case .googleMaps: String(localized: .originGoogleMaps)
    case nil: link?.host()?.replacing("www.", with: "")
    }
  }
  static func say(_ date: Date, _ hasTime: Bool) -> String {
    let style = Date.FormatStyle().month().day().weekday(.abbreviated)
    return date.formatted(hasTime ? style.hour().minute() : style)
  }
}

extension Notebook {
  var symbol: String { isMoney ? "yensign" : "book.closed" }
  /// Its records are looked at a month at a time.
  var isMonthly: Bool { first(.moment) != nil && first(.money) != nil }
}

extension Entry {
  func title(_ book: Notebook) -> String { name(book) ?? String(localized: .entryNameless) }
}

extension Money {
  var said: String {
    amount.formatted(
      .currency(code: currency).precision(.fractionLength(0...2))
    )
  }
}

extension Doubt {
  var words: String {
    switch self {
    case .notInWords: String(localized: .doubtNotInWords)
    case .notYet: String(localized: .doubtNotYet)
    case .twin: String(localized: .doubtTwin)
    case .unread: String(localized: .doubtUnread)
    }
  }
}

extension Measure.Answer {
  var words: String {
    let count = items.count
    func also(_ said: String) -> String {
      guard unknown > 0, let kind else { return said }
      return String(localized: .measureLacking(said, unknown, kind.words))
    }
    func filtered(_ title: String) -> String {
      also(
        count == 0
          ? String(localized: .measureNone(title)) : String(localized: .measureCount(title, count)))
    }
    func ordered(_ title: String) -> String {
      count == 0 ? String(localized: .measureNoneKnown(kind?.words ?? "")) : also(title)
    }
    return switch question {
    case .upTo(let yen):
      filtered(String(localized: .measureUpTo(Still.yen(yen, places: 6))))
    case .seats(let people): filtered(String(localized: .measureSeats(people)))
    case .cheapest(let sizes):
      ordered(
        sizes.count > 1
          ? String(
            localized: .measureCheapestMixed(
              sizes.map { String(localized: .countPeople($0)) }.formatted(.list(type: .and))))
          : String(localized: .measureCheapest))
    case .nearest: ordered(String(localized: .measureNearest))
    case .kind(let kind): String(localized: .measureCount(Filed.title(kind), count))
    case .holding(let words):
      count == 0
        ? String(localized: .measureHoldingNone(words))
        : String(localized: .measureHolding(words, count))
    }
  }
}

extension Measure.Kind {
  var words: String {
    switch self {
    case .cost: Filed.title(Filed.cost)
    case .people: Filed.title(Filed.people)
    case .walk: String(localized: .measureWalk)
    }
  }
}

extension Arrival {
  var note: String {
    if let starts { return String(localized: .dateFrom(Self.say(starts))) }
    if let at, at > .now { return Self.say(at) }
    return switch cue {
    case .leaving where place == Place.car: String(localized: .arrivalGettingOut)
    case .home where place == Place.car: String(localized: .arrivalGettingIn)
    case .time: at.map { Self.say($0) } ?? ""
    case .leaving:
      place.map { String(localized: .arrivalLeaving(Self.name($0))) }
        ?? String(localized: .arrivalGoingOut)
    case .home:
      place.map { String(localized: .arrivalArriving(Self.name($0))) }
        ?? String(localized: .arrivalComingHome)
    case .undecided: String(localized: .arrivalUndecided)
    }
  }
  var yes: String {
    starts == nil ? String(localized: .todoDone) : String(localized: .arrivalGotIt)
  }
  var picture: Picture { .of(title, isPlan: event != nil) }

  private static func name(_ id: String) -> String {
    Watch.shared.places.first { $0.id == id }?.name ?? String(localized: .placeGone)
  }

  static func say(_ date: Date) -> String {
    let time = date.formatted(.dateTime.hour().minute()), calendar = Calendar.current
    if calendar.isDateInToday(date) { return String(localized: .dateToday(time)) }
    if calendar.isDateInTomorrow(date) { return String(localized: .dateTomorrow(time)) }
    return date.formatted(
      Date.FormatStyle().month().day().weekday(.abbreviated).hour().minute())
  }
}

extension Later {
  static let category = "offer.kept"
  static var notifications: UNNotificationCategory {
    .init(
      identifier: category,
      actions: [UNNotificationAction(identifier: "yes", title: String(localized: .todoDone))]
        + allCases.map { UNNotificationAction(identifier: $0.rawValue, title: $0.title) },
      intentIdentifiers: [])
  }
  var title: String {
    switch self {
    case .minutes: String(localized: .laterMinutes)
    case .hour: String(localized: .laterHour)
    case .evening: String(localized: .laterEvening)
    case .tomorrow: String(localized: .laterTomorrow)
    }
  }
}

extension Place {
  static func isHome(_ name: String) -> Bool {
    name == String(localized: .placeHome) || ["家", "自宅", "うち", "Home"].contains(name)
  }
  var center: CLLocationCoordinate2D { .init(latitude: latitude, longitude: longitude) }
}

extension Position {
  init(_ center: CLLocationCoordinate2D) {
    self.init(latitude: center.latitude, longitude: center.longitude)
  }
}

extension Stay {
  var center: CLLocationCoordinate2D { .init(latitude: latitude, longitude: longitude) }
  func distance(to other: CLLocationCoordinate2D) -> Double { position.distance(to: .init(other)) }
}

extension Visit {
  init(center: CLLocationCoordinate2D, accuracy: Double, from: Date?, to: Date?) {
    self.init(position: .init(center), accuracy: accuracy, from: from, to: to)
  }
}
