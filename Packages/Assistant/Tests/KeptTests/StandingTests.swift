import Cards
import Foundation
import Testing

@testable import Kept

struct StandingTests {
  private let listed: Catalog.Reading = {
    var catalog = Catalog(me: "a")
    for label in AppLabel.allCases { catalog.set(label.label) }
    for own in OwnTemplate.allCases { catalog.set(own.template) }
    return catalog.reading()
  }()
  private func stands(
    _ values: [Slot: Cards.Value], _ template: OwnTemplate? = nil, look: CardLook = .init(),
    here form: String? = nil, isPictured: Bool = false, isPlaced: Bool = false
  ) throws -> Standing {
    var all = values.merging(look.written) { $1 }
    all[.template] = template?.value
    all[.name] = .text("見本")
    var book = Book(me: "a")
    book.set("1", all)
    let card = try #require(book.own("1"))
    return LaidPart(id: "album", part: "album", form: form).standing(
      of: card, listed, isPictured: isPictured, isPlaced: isPlaced)
  }
  private let price: [Slot: Cards.Value] = [AppLabel.budget.slot: .money(1200, currency: "JPY")]
  private let yen = Money(amount: 1200, currency: "JPY")

  @Test func thePocketCountsBeforeTheCardAndTheCardBeforeItsTemplate() throws {
    let own = CardLook(form: "figure")
    #expect(try stands(price, .shop, isPictured: true, isPlaced: true) == .picture)
    #expect(
      try stands(price, .shop, look: own, isPictured: true, isPlaced: true)
        == .figure(AppLabel.budget.id))
    #expect(
      try stands(price, .shop, look: own, here: "map", isPictured: true, isPlaced: true) == .map)
  }
  @Test func whatHasNothingForItsFormIsARow() throws {
    for form in ["picture", "map", "text", "check", "row"] {
      #expect(try stands(price, .shop, here: form) == .row(yen))
    }
    #expect(try stands([:], .shop, here: "figure") == .row(nil))
  }
  @Test func whatIsOnItDecidesWhereNothingIsSaid() throws {
    let words: [Slot: Cards.Value] = [AppLabel.text.slot: .text("ABC")]
    let both = words.merging(price) { $1 }
    for form in [nil, "wall"] {
      #expect(try stands(words, here: form, isPictured: true) == .picture)
      #expect(try stands(price, here: form) == .figure(AppLabel.budget.id))
      #expect(try stands(words, here: form) == .text("ABC"))
      #expect(try stands(both, here: form) == .row(yen))
      #expect(try stands([AppLabel.sort.slot: .text("ABC")], here: form) == .row(nil))
      #expect(try stands([AppLabel.address.slot: .text("ABC")], here: form) == .row(nil))
    }
  }
  @Test func leavesOutWhatTheCardDoesNotShow() throws {
    let look = CardLook(form: "figure", shown: [AppLabel.budget.id: false])
    #expect(try stands(price, look: look) == .row(nil))
  }
  @Test func showsWhenItStartsBeforeWhenItEnds() throws {
    let days: [Slot: Cards.Value] = [
      AppLabel.ends.slot: .instant(.init(timeIntervalSince1970: 200)),
      AppLabel.starts.slot: .instant(.init(timeIntervalSince1970: 100)),
    ]
    #expect(try stands(days, .shop, here: "figure") == .figure(AppLabel.starts.id))
  }
  @Test func anArticleShowsHowItBegins() throws {
    let row = CardTable.Row(id: "r", cells: [AppLabel.text.id: ["": .text("DEF")]])
    let body = CardTable.written(row, under: AppLabel.body.id)
    #expect(try stands(body, .article, here: "text") == .text("DEF"))
  }
}
