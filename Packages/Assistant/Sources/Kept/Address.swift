import Foundation

/// Where something is, as an address, and what a map is opened with.
public struct Address: Equatable {
  public let text: String
  public let spot: KeptItem.Shop
  public let isGuessed: Bool
  /// What a person wrote of the place, when that is no address.
  public let remark: String?

  /// Whether the words hold an address, rather than a name or the way from a station.
  public static func isWritten(in words: String) -> Bool {
    words.contains(/[都道府県市区町村郡]\S{0,20}?\d+(?:丁目|番|号|[-−–ー‐－]\d)/)
      || words.contains(/[都道府県市区町村郡][^\s駅口]{0,20}?\s?\d+(?:\s|$)/)
  }
}

extension KeptItem {
  /// An address a person wrote goes before the one the map has. Nothing when it has several places.
  public var address: Address? {
    guard shops.count < 2 else { return nil }
    let fact = filed?.facts.first { $0.name == Filed.place }
    let isPersons = fact.map { [.said, .told, .theirs].contains($0.source) } ?? false
    let written = fact.flatMap { Address.isWritten(in: $0.text) ? $0 : nil }
    if let shop = shops.first, let text = shop.address, written == nil || !isPersons {
      return Address(
        text: text, spot: shop, isGuessed: !shop.isSure, remark: isPersons ? fact?.text : nil)
    }
    return written.map {
      Address(
        text: $0.text, spot: Shop(name: $0.text), isGuessed: $0.source == .guessed, remark: nil)
    }
  }
}
