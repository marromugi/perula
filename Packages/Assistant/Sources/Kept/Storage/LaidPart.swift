import Cards
import Foundation

/// One thing on the page of a pocket: which card's, under which label, and what draws it. The card has no say in how it
/// is shown. The names are those of the parts and sizes the app has, and one of a newer version stays as it is.
public struct LaidPart: Codable, Equatable, Identifiable, Sendable {
  public enum Size: String, CaseIterable, Sendable { case small, medium, large }
  /// A screen that was put together in a talk, which goes by its id.
  public static let screen = "screen"
  /// One value of one card.
  public static let value = "value"

  public var id: String
  /// Every card of the pocket when nothing.
  public var card: Card.ID?
  /// The whole card when nothing.
  public var label: CardLabel.ID?
  public var part: String
  public var size: String
  /// The form its card takes here. As the card says, or its template, when nothing.
  public var form: String?

  public init(
    id: String, card: Card.ID? = nil, label: CardLabel.ID? = nil, part: String,
    size: String = Size.medium.rawValue, form: String? = nil
  ) {
    (self.id, self.card, self.label, self.part) = (id, card, label, part)
    (self.size, self.form) = (size, form)
  }
  public init(_ part: PocketPart, _ size: Size = .medium) {
    self.init(id: part.rawValue, part: part.rawValue, size: size.rawValue)
  }
  init(_ screen: PocketScreen) { self.init(id: screen.id.uuidString, part: Self.screen) }

  public enum Kind: Equatable, Sendable {
    case all(PocketPart), screen(PocketScreen.ID), value(Card.ID, CardLabel.ID)
  }
  /// Nothing for one that this version can't draw.
  public var kind: Kind? {
    switch part {
    case Self.screen: UUID(uuidString: id).map(Kind.screen)
    case Self.value:
      if let card, let label { .value(card, label) } else { nil }
    default: PocketPart(rawValue: part).map(Kind.all)
    }
  }
  public var drawn: Size { Size(rawValue: size) ?? .medium }
}

extension PocketsFile {
  /// What the page of a pocket shows, from the top. `having` is what there is something for. What came to be since the
  /// person laid it goes below the others, and a screen that was just laid above them.
  public func page(_ id: String, having: Set<PocketPart>) -> [LaidPart] {
    whole(id, having: having).filter { part in
      switch part.kind {
      case .all(let kind)?: having.contains(kind)
      case .screen(let screen)?: screens[id]?.contains { $0.id == screen } == true
      case .value?: true
      case nil: false
      }
    }
  }
  /// The same with what is not shown now, which keeps its place.
  private func whole(_ id: String, having: Set<PocketPart>) -> [LaidPart] {
    let screens = (screens[id] ?? []).map(LaidPart.init)
    guard let own = laid[id] else {
      return screens + (lays[id] ?? PocketLay()).parts(having: having).map { LaidPart($0) }
    }
    let known = Set(own.map(\.id)), off = lays[id]?.off ?? []
    // Asked for in a talk, a map is there at once; here only when the person wants it.
    let new = PocketPart.allCases.filter {
      $0 != .map && having.contains($0) && !known.contains($0.rawValue)
        && !off.contains($0.rawValue)
    }
    return screens.filter { !known.contains($0.id) } + own + new.map { LaidPart($0) }
  }
  /// What there is something for and the page doesn't show.
  public func more(_ id: String, having: Set<PocketPart>) -> [PocketPart] {
    let shown = page(id, having: having).map(\.id)
    return PocketPart.allCases.filter { having.contains($0) && !shown.contains($0.rawValue) }
  }

  /// Shows these from the top, and none of the others there is something for now.
  public mutating func lay(_ parts: [LaidPart], in id: String, having: Set<PocketPart>) {
    var ids: Set<String> = []
    let parts = parts.filter { ids.insert($0.id).inserted }
    let shown = Set(page(id, having: having).map(\.id))
    // What can't be shown now is not the person's to have taken off.
    let hidden = whole(id, having: having).filter {
      !shown.contains($0.id) && !ids.contains($0.id)
    }
    laid[id] = parts + hidden
    screens[id]?.removeAll { shown.contains($0.id.uuidString) && !ids.contains($0.id.uuidString) }
    if screens[id]?.isEmpty == true { screens[id] = nil }
    var lay = lays[id] ?? PocketLay()
    lay.off = PocketPart.allCases.map(\.rawValue).filter { name in
      ids.contains(name)
        ? false : lay.off.contains(name) || having.contains { $0.rawValue == name }
    }
    lays[id] = lay
  }

  /// All that was picked for one pocket, so that it can be put back.
  public struct Picked: Equatable, Sendable {
    var look: PocketLook?, lay: PocketLay?, screens: [PocketScreen]?, laid: [LaidPart]?,
      tally: String?
  }
  public func picked(_ id: String) -> Picked {
    Picked(
      look: looks[id], lay: lays[id], screens: screens[id], laid: laid[id],
      tally: tallies[id])
  }
  /// False where the person went on with it since, and then it stays.
  public mutating func putBack(_ old: Picked, in id: String, wrote: Picked) -> Bool {
    guard picked(id) == wrote else { return false }
    (looks[id], lays[id], screens[id], laid[id]) = (old.look, old.lay, old.screens, old.laid)
    tallies[id] = old.tally
    return true
  }
}
