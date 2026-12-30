import Cards
import Foundation
import Vault

nonisolated extension CardEdits {
  /// What a script would have the page of a pocket show, from the top.
  public struct Laying: Equatable, Sendable {
    public struct Part: Decodable, Equatable, Sendable {
      /// Nothing for a value that is new there.
      public var id: String?
      public var part: String
      public var size: String
      public var card: Card.ID?
      /// What the field is called.
      public var label: String?
    }
    /// The note, or a loose thing in the pocket.
    public var id: Card.ID
    public var parts: [Part]
  }
}

extension CardEdits.Laying {
  /// As the page is kept. `page` is how it is now. A value that is gone by now is left out.
  public func laid(on page: [LaidPart], in contents: Vault.Contents?) -> [LaidPart] {
    let (cards, listed) = (contents?.book.reading(), contents?.catalog.reading())
    let old = Dictionary(page.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
    return parts.compactMap { new in
      if var part = new.id.flatMap({ old[$0] }) {
        part.size = new.size
        return part
      }
      if let part = PocketPart(rawValue: new.part) {
        return LaidPart(part, LaidPart.Size(rawValue: new.size) ?? .medium)
      }
      guard new.part == LaidPart.value, let id = new.card, let name = new.label,
        let label = cards?.card(id)?.values.keys.map(\.field).sorted()
          .first(where: { listed?.label($0)?.name == name })
      else { return nil }
      // By what it shows, so that the same one is there once.
      return LaidPart(id: "\(id) \(label)", card: id, label: label, part: new.part, size: new.size)
    }
  }
}
