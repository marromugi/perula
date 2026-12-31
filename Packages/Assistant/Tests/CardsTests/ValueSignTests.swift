import Testing

@testable import Cards

struct ValueSigns {
  @Test(arguments: ValueKind.allCases) func everyKindHasItsOwn(_ kind: ValueKind) {
    #expect(ValueSign(kind, called: "なにか").rawValue == kind.rawValue)
  }
  @Test func thereAreTwentyFive() { #expect(ValueSign.allCases.count == 25) }

  @Test(
    arguments: [
      ("営業時間", .hours), ("定休日", .closed), ("休みの日", .closed), ("駅から徒歩", .walk),
      ("電車", .train), ("駅", .train), ("車で", .car), ("Parking", .car), ("電話番号", .phone),
      ("支払い方法", .payment), ("分類", .sort), ("人数", .people), ("店名", .shop), ("宿", .stay),
      ("評価", .rating), ("持ち物", .belongings), ("Card number", .text), ("メモ", .text),
    ] as [(String, ValueSign)])
  func whatIsKeptOftenGoesByItsName(_ name: String, _ sign: ValueSign) {
    #expect(ValueSign(.text, called: name) == sign)
  }
  @Test func anAmountStaysOneWhateverItIsFor() {
    #expect(ValueSign(.money, called: "食事") == .money)
  }
  @Test func severalPeopleAreNotOne() {
    #expect(ValueSign(.person, called: "払った人") == .person)
    #expect(ValueSign(.person, called: "分ける人", severalPeople: true) == .people)
  }
  @Test func theAppsOwnKeepTheirsUnderAnotherName() {
    #expect(ValueSign(CardLabel(id: "app/shop", name: "電話", kind: .text)) == .shop)
    #expect(ValueSign(CardLabel(id: "app/note", name: "電話", kind: .text)) == .text)
    #expect(ValueSign(CardLabel(name: "電話", kind: .text)) == .phone)
  }
}
