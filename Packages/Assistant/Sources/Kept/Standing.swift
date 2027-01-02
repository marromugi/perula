import Cards
import Foundation
import Vault

/// How one card stands among the others of a pocket, with what of it shows there besides its name.
public enum Standing: Equatable {
  case row(Money?), picture, map
  case figure(CardLabel.ID)
  case text(String)

  public var form: LaidPart.Form {
    switch self {
    case .row: .row
    case .picture: .picture
    case .map: .map
    case .figure: .figure
    case .text: .text
    }
  }
}

extension LaidPart {
  public typealias Form = CardLook.Form

  /// How each of these cards stands here, in the same order. `pictured` and `placed` are those that there is a picture
  /// and a place to draw for.
  public func standings(
    of ids: [Card.ID], in contents: Vault.Contents, pictured: Set<Card.ID>, placed: Set<Card.ID>
  ) -> [Standing] {
    let listed = contents.catalog.reading()
    return ids.map { id in
      guard let card = contents.book.withMemos(id) else {
        return pictured.contains(id) ? .picture : .row(nil)
      }
      return standing(
        of: card, listed, isPictured: pictured.contains(id), isPlaced: placed.contains(id))
    }
  }

  /// As the pocket has it, or else the card, or its template. Where none says, or in a word of a newer version, what is
  /// on the card decides. One that has nothing for its form is a row.
  func standing(
    of card: Card, _ listed: Catalog.Reading, isPictured: Bool, isPlaced: Bool
  ) -> Standing {
    let look = listed.look(of: card), shown = Shown(card, look, listed)
    let usual: Form =
      if isPictured { .picture } else if shown.all.count == 1, shown.figure != nil {
        .figure
      } else if shown.isOnlyText, shown.words != nil { .text } else { .row }
    let row = Standing.row(shown.money)
    return switch (form ?? look.form).flatMap(Form.init) ?? usual {
    case .picture: isPictured ? .picture : row
    case .map: isPlaced ? .map : row
    case .figure: shown.figure.map(Standing.figure) ?? row
    case .text: shown.words.map(Standing.text) ?? row
    // What is to be done has a part of its own, and nothing else can be ticked off yet.
    case .row, .check: row
    }
  }

  /// What a card shows under its labels, what is said to come first at the top.
  private struct Shown {
    let all: [(slot: Slot, value: Cards.Value)]
    private let top: CardLabel.ID?
    private let written: String?

    init(_ card: Card, _ look: CardLook, _ listed: Catalog.Reading) {
      let template: CardTemplate.ID? =
        if case .text(let id)? = card[.template] { id } else { nil }
      let fields = listed.fields(of: card, by: template).map(\.path.label)
      let own = Set(card.values.keys.map(\.field))
      var seen: Set<CardLabel.ID> = [AppLabel.sort.id]
      let labels =
        ([look.top].compactMap(\.self) + look.order + fields
        + AppLabel.allCases.map(\.id).filter(own.contains) + own.sorted())
        .compactMap(listed.label)
        .filter { look.shown[$0.id] != false && seen.insert($0.id).inserted }
      all = labels.filter { $0.kind != .table }.flatMap { label in
        listed.values(of: label.id, on: card).sorted { $0.key.key < $1.key.key }
          .map { (slot: $0.key, value: $0.value) }
      }
      top = look.top
      written =
        labels.contains { $0.id == AppLabel.body.id }
        ? card.table(AppLabel.body.id).rows.lazy.compactMap {
          Self.words($0.cells[AppLabel.text.id]?[""])
        }.first : nil
    }

    var isOnlyText: Bool { all.allSatisfy { $0.value.kind == .text } }
    /// What it says at length. A name of a place or a price in words is no text to read.
    var words: String? {
      let known = [top, AppLabel.text.id, AppLabel.summary.id, AppLabel.note.id]
      let said = known.lazy.compactMap { label in
        all.lazy.filter { $0.slot.field == label }.compactMap { Self.words($0.value) }.first
      }
      return written ?? said.first
    }
    /// The label of what can be read as one large number or day.
    var figure: CardLabel.ID? {
      all.first {
        $0.slot.key.isEmpty && [.money, .number, .when].contains($0.value.kind)
      }?.slot.field
    }
    var money: Money? {
      all.lazy.compactMap {
        if case .money(let amount, let currency) = $0.value {
          Money(amount: amount, currency: currency)
        } else {
          nil
        }
      }.first
    }
    private static func words(_ value: Cards.Value?) -> String? {
      guard case .text(let words)? = value, words.contains(where: { !$0.isWhitespace }) else {
        return nil
      }
      return words
    }
  }
}
