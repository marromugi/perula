import Kept
import SwiftUI

/// Every pocket by its sign, its name and those who see it, always in the same order.
struct PocketList: View {
  let still: Still
  let tiles: [Still.Tile]
  @Binding var sought: String
  let act: (Still.Tile.Act) -> Void
  /// Asks for another name.
  let rename: (Still.Place) -> Void
  /// Picks another colour and sign.
  let paint: (Pocket) -> Void
  @FocusState private var isSeeking: Bool

  var body: some View {
    VStack(alignment: .leading, spacing: 16) {
      field
      let all = found
      if all.isEmpty {
        Text(.pocketNotFound).font(.subheadline).foregroundStyle(.quiet).padding(.horizontal, 8)
      } else {
        VStack(alignment: .leading, spacing: 0) {
          ForEach(all, id: \.tile.id) { row($0.tile, $0.thing) }
        }.padding(.vertical, 4).background(.surface, in: .rect(cornerRadius: 16))
      }
    }
  }

  private var field: some View {
    HStack(spacing: 8) {
      Image(systemName: "magnifyingglass").foregroundStyle(.quiet).accessibilityHidden(true)
      TextField(
        .pocketSeek, text: $sought, prompt: Text(.pocketSeek).foregroundStyle(.quiet)
      ).submitLabel(.search).autocorrectionDisabled().focused($isSeeking).frame(minHeight: 44)
        // The field at the foot would lie over what is found.
        .onChange(of: isSeeking) { Articles.shared.isWriting = isSeeking }
        .onDisappear { if isSeeking { Articles.shared.isWriting = false } }
      if !sought.isEmpty {
        Button(.pocketSeekClear, systemImage: "xmark.circle.fill") { sought = "" }
          .labelStyle(.iconOnly).foregroundStyle(.quiet).frame(width: 44, height: 44)
          .contentShape(.rect).buttonStyle(.plain)
      }
    }.padding(.leading, 12).padding(.trailing, sought.isEmpty ? 12 : 0)
      .background(Color.sunk, in: .rect(cornerRadius: 14))
  }

  /// Those with the words in their name, or in what is in them, which is then told.
  private var found: [(tile: Still.Tile, thing: String?)] {
    let words = sought.trimmingCharacters(in: .whitespacesAndNewlines)
    return tiles.compactMap { tile in
      guard let pocket = tile.pocket else { return nil }
      if words.isEmpty || pocket.name.localizedStandardContains(words) { return (tile, nil) }
      return Pockets.shared.titles(in: pocket).first { $0.localizedStandardContains(words) }
        .map { (tile, $0) }
    }
  }

  @ViewBuilder private func row(_ tile: Still.Tile, _ thing: String?) -> some View {
    if let pocket = tile.pocket, let does = tile.act {
      PocketRow(pocket: pocket, thing: thing, note: tile.note) { act(does) }
        .contextMenu {
          if case .go(let place) = does, still.name(of: place) != nil {
            Button(.stayRename, systemImage: "pencil") { rename(place) }
          }
          Button(.pocketLook, systemImage: "paintpalette") { paint(pocket) }
        }
    }
  }
}

/// Those who see something, in the same little room however many they are.
struct Faces: View {
  let names: [String]
  var size = 28.0
  var body: some View {
    HStack(spacing: -size / 4) {
      ForEach(Array(names.prefix(names.count > 2 ? 1 : 2).enumerated()), id: \.offset) {
        Initial(name: $1, size: size)
      }
      if names.count > 2 {
        Text(names.count - 1, format: .number.sign(strategy: .always()))
          .font(.system(size: size * 0.42, weight: .bold)).minimumScaleFactor(0.6).lineLimit(1)
          .foregroundStyle(.ink).padding(.horizontal, 2).frame(width: size, height: size)
          .background { Circle().fill(.surface).overlay { Circle().fill(Color.sunk) } }
      }
    }.accessibilityHidden(true)
  }
}
