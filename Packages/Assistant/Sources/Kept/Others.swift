import Cards
import Foundation
import Vault

/// The other cards that things kept point to. Each stands by itself, so none goes with those things unasked.
public struct Others: Equatable, Sendable {
  struct Other: Equatable, Sendable {
    var id: Card.ID
    var name: String
    /// Something that stays points to it too.
    var isHeld: Bool
    /// One of several shops of this thing. It is seen nowhere but there, and has to become a thing to stay.
    var shopOf: KeptItem.ID?
  }
  let all: [Other]
  /// Those that go along when the person says so.
  public var names: [String] { all.filter { !$0.isHeld }.map(\.name) }
  public var held: [String] { all.filter(\.isHeld).map(\.name) }
}

extension Keeper {
  /// `titleOf` tells what the app calls something kept.
  public func others(of ids: [KeptItem.ID], _ titleOf: (KeptItem) -> String) -> Others {
    Others(of: Set(ids.map(\.uuidString)), files, contents, titleOf)
  }
  /// What takes the things away, with or without the others they point to.
  public func removal(of ids: [KeptItem.ID], withOthers: Bool) -> [CardEdit] {
    let gone = Set(ids.map(\.uuidString))
    return Others(of: gone, files, contents) { $0.name ?? "" }
      .removal(of: ids.map(\.uuidString), withOthers: withOthers, files, contents)
  }
}

extension Others {
  init(
    of gone: Set<Card.ID>, _ files: KeptFiles, _ contents: Vault.Contents,
    _ titleOf: (KeptItem) -> String
  ) {
    let items = Dictionary(
      files.items.map { ($0.id.uuidString, $0) }, uniquingKeysWith: { a, _ in a })
    var shops: [Card.ID: KeptItem.ID] = [:]
    var seen: Set<Card.ID> = [], all: [Other] = []
    for item in files.items where gone.contains(item.id.uuidString) {
      // The only one is on the thing itself.
      for shop in item.shops where item.shops.count > 1 {
        let id = shop.id.uuidString
        guard contents.book.own(id) != nil, seen.insert(id).inserted else { continue }
        shops[id] = item.id
        all.append(.init(id: id, name: shop.name, isHeld: false, shopOf: item.id))
      }
    }
    for item in files.items where gone.contains(item.id.uuidString) {
      guard let card = contents.book.own(item.id.uuidString) else { continue }
      for case .card(let id) in Article(on: card).pieces.map(\.what) {
        guard !gone.contains(id), let other = items[id], seen.insert(id).inserted else { continue }
        all.append(.init(id: id, name: titleOf(other), isHeld: false))
      }
    }
    guard !all.isEmpty else {
      self.init(all: [])
      return
    }
    // A pocket that points to a card has no need of it, but for the day it goes by.
    let places: Set = [Slot.home.field, Slot.same.field]
    var held: Set<Card.ID> = []
    for id in contents.book.replica.items.keys where !gone.contains(id) {
      for (slot, value) in contents.book.own(id)?.values ?? [:] where !places.contains(slot.field) {
        if case .card(let to) = value, to != id { held.insert(to) }
      }
    }
    self.init(
      all: all.map {
        var other = $0
        other.isHeld = held.contains(other.id)
        return other
      })
  }

  func removal(
    of ids: [Card.ID], withOthers: Bool, _ files: KeptFiles, _ contents: Vault.Contents
  ) -> [CardEdit] {
    var edits: [CardEdit] = []
    let own = Set(all.map(\.id))
    for id in ids {
      for shop in files.items.first(where: { $0.id.uuidString == id })?.shops ?? []
      where !own.contains(shop.id.uuidString) && contents.book.own(shop.id.uuidString) != nil {
        edits.append(.remove(shop.id.uuidString, withContents: false))
      }
    }
    for other in all {
      if withOthers, !other.isHeld {
        edits.append(.remove(other.id, withContents: false))
      } else if let from = other.shopOf?.uuidString, let old = contents.book.own(from) {
        edits.append(.set(other.id, Self.thing(other, from: old)))
      }
    }
    let along = withOthers ? all.filter { !$0.isHeld }.map(\.id) : []
    edits += (ids + along).flatMap(contents.book.memos).map { .remove($0, withContents: false) }
    return edits + ids.map { .remove($0, withContents: false) }
  }
  /// What makes a thing of a shop, where the one it was found for is.
  private static func thing(_ shop: Other, from old: Card) -> [Slot: Cards.Value?] {
    [
      OwnSlot.was: Was.item.value, OwnSlot.at: old[OwnSlot.at], .order: old[.order],
      AppLabel.sort.slot: old[AppLabel.sort.slot], AppLabel.shop.slot: .text(shop.name),
      // As a card it keeps its id, for what points to it. The shop on it needs one of its own.
      OwnSlot.shop: .text(UUID().uuidString),
    ]
  }
}
