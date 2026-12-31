import Foundation

/// The sign at the right end of a value. There is one for each kind, and one for each of the few things that are kept
/// so often that their kind says too little. The list stays this short so that each can be told from the others.
public enum ValueSign: String, CaseIterable, Sendable {
  // The kinds.
  case text, number, money, when, place, picture, link, flag, person, card, table
  // What is kept often.
  case hours, closed, walk, train, car, phone, payment, sort, people, shop, meal, stay, rating,
    belongings

  /// The app's own labels go by their id, so that another name changes nothing. The others go by their name.
  public init(_ label: CardLabel, severalPeople: Bool = false) {
    let own: ValueSign? =
      switch label.id {
      case "app/shop", "app/shops": .shop
      case "app/hours": .hours
      case "app/closed": .closed
      case "app/station": .train
      case "app/sort": .sort
      case "app/area", "app/address": .place
      default: nil
      }
    let isOwn = label.id.hasPrefix("app/")
    self =
      own ?? ValueSign(label.kind, called: isOwn ? "" : label.name, severalPeople: severalPeople)
  }

  /// By the kind, and by what the label is called where the kind alone says little.
  public init(_ kind: ValueKind, called name: String, severalPeople: Bool = false) {
    self =
      switch kind {
      case .number: Self.named(name) ?? .number
      case .text: Self.named(name) ?? .text
      case .flag: Self.named(name) ?? .flag
      case .card: Self.named(name) ?? .card
      case .person: severalPeople ? .people : .person
      case .money: .money
      case .when: .when
      case .place: .place
      case .picture: .picture
      case .link: .link
      case .table: .table
      }
  }

  /// The first that fits holds, so what is narrower stands above.
  private static let words: [(ValueSign, [String])] = [
    (.phone, ["電話", "phone", "tel"]),
    (.closed, ["休み", "定休", "休業", "closed"]),
    (.hours, ["営業", "時間", "hours", "opening"]),
    (.payment, ["払い方", "支払い方法", "支払方法", "payment"]),
    (.walk, ["徒歩", "歩き", "歩い", "walk"]),
    (.train, ["駅", "電車", "station", "train"]),
    (.car, ["車", "parking", "car"]),
    (.sort, ["分類", "種類", "ジャンル", "カテゴリ", "category", "genre"]),
    (.rating, ["評価", "星", "点数", "rating", "score"]),
    (.belongings, ["持ち物", "荷物", "belongings", "packing"]),
    (.people, ["人数", "people", "guests"]),
    (.stay, ["宿", "ホテル", "hotel"]),
    (.meal, ["食事", "料理", "メニュー", "ごはん", "meal", "menu", "food"]),
    (.shop, ["店", "shop", "store"]),
  ]
  private static func named(_ name: String) -> ValueSign? {
    let name = name.lowercased()
    let parts = Set(name.split { !$0.isLetter }.map(String.init))
    // "car" is not in "card": words of a language that has spaces are compared whole.
    return words.first { _, words in
      words.contains { $0.allSatisfy(\.isASCII) ? parts.contains($0) : name.contains($0) }
    }?.0
  }
}
