import Kept
import SwiftUI

/// Asks before something kept goes, and once for all the cards it points to.
struct DeleteAsk: ViewModifier {
  let item: KeptItem?
  let title: String
  @Binding var isAsking: Bool
  let done: () -> Void

  func body(content: Content) -> some View {
    let others = isAsking ? item.flatMap(Bag.shared.others) : nil
    let names = others?.names ?? []
    content.confirmationDialog(.deleteAsk(title), isPresented: $isAsking, titleVisibility: .visible)
    {
      Button(names.isEmpty ? .actionDelete : .deleteOnly, role: .destructive) { remove(false) }
      if !names.isEmpty {
        Button(.deleteOthers(names.count), role: .destructive) { remove(true) }
      }
    } message: {
      if let words = others?.said { Text(words) }
    }
  }
  private func remove(_ withOthers: Bool) {
    if let item { Bag.shared.remove(item, withOthers: withOthers) }
    done()
  }
}

extension Others {
  /// What there is besides, in words. Nothing where it points to nothing.
  var said: String? {
    let all = [
      names.isEmpty ? nil : String(localized: .deleteLinked(names.formatted(.list(type: .and)))),
      held.isEmpty ? nil : String(localized: .deleteHeld(held.formatted(.list(type: .and)))),
    ].compactMap(\.self)
    return all.isEmpty ? nil : all.joined(separator: "\n")
  }
}
