import Kept
import SwiftUI

/// A screen Claude put together from the parts, drawn from the cards as they are now.
struct ScreenView: View {
  let design: String
  let state: String?
  /// Whether anything can still be pressed.
  let isLive: Bool
  /// Changes when what it is drawn from may have.
  var moment = 0
  /// Adds what a button names to the person's own things.
  var take: (([String: String]) -> Void)? = nil
  let say: (String) -> Void
  let hold: (String) -> Void
  @State private var world: Composed?

  var body: some View {
    VStack(alignment: .leading, spacing: 32) {
      if let drawn = world?.drawn, drawn.failed == nil, let view = drawn.view {
        ForEach(view.children?.named ?? [], id: \.id) { ScreenGroup(node: $0.node) }
      } else if world != nil {
        Text(.chatCannotShow).font(.footnote).foregroundStyle(.primary.opacity(0.6))
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .environment(world)
    .environment(\.keep) { does in if let words = does["say"], !words.isEmpty { say(words) } }
    .environment(\.take, take)
    .disabled(!isLive)
    .onAppear { if world == nil { draw() } }
    // An answer may have changed what it is drawn from.
    .onChange(of: isLive) { draw() }
    .onChange(of: moment) { draw() }
    .onChange(of: world?.pressed) {
      if let world, world.pressed > 0, let left = world.told("left") { hold(left) }
    }
    .accessibilityIdentifier("screen")
  }
  private func draw() {
    let given = Desk.telling(Sending.shared.permits).given
    world = Composed(script: Desk.script.drawing, [given, design] + (state.map { [$0] } ?? []))
  }
}

private struct ScreenGroup: View {
  let node: Node
  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      if let title = node.title, !title.isEmpty {
        Text(title).font(.title3.bold()).padding(.leading, node.card == true ? 16 : 0)
          .accessibilityAddTraits(.isHeader)
      }
      if node.card == true {
        parts.padding(16).background(
          .primary.opacity(0.055), in: .rect(cornerRadius: 26, style: .continuous)
        ).environment(\.isOnSheet, true)
      } else {
        parts
      }
    }
  }
  private var parts: some View {
    let all = (node.children ?? []).named
    return VStack(alignment: .leading, spacing: 0) {
      ForEach(Array(all.enumerated()), id: \.element.id) { index, one in
        // Words that belong together stand closer than what is unlike.
        let isClose = index > 0 && one.node.t == "text" && all[index - 1].node.t == "text"
        ScreenPart(node: one.node).padding(.top, index == 0 ? 0 : isClose ? 4 : 16)
      }
    }.frame(maxWidth: .infinity, alignment: .leading)
  }
}

/// One of the parts a screen is made of. Those that a tool has as well are drawn as they are there.
private struct ScreenPart: View {
  let node: Node
  @Environment(\.keep) private var keep
  @Environment(\.isInRow) private var isInRow
  @Environment(\.isStacked) private var isStacked
  @State private var isWhole = false
  private static let most = 20

  var body: some View {
    let kids = (node.children ?? []).named
    switch node.t {
    case "row":
      HStack(spacing: 12) {
        ForEach(kids, id: \.id) { kid in
          if kid.node.fill == true {
            ScreenPart(node: kid.node).frame(maxWidth: .infinity, alignment: .leading)
          } else {
            ScreenPart(node: kid.node).fixedSize()
          }
        }
      }.environment(\.isInRow, true).frame(minHeight: 44)
    case "equal":
      HStack(alignment: .top, spacing: 8) {
        ForEach(kids, id: \.id) {
          ScreenPart(node: $0.node).frame(maxWidth: .infinity, alignment: .leading)
        }
      }
    case "list":
      VStack(alignment: .leading, spacing: 4) {
        ForEach(isWhole ? kids[...] : kids.prefix(Self.most), id: \.id) { kid in
          if kid.id != kids.first?.id { Divider() }
          ScreenPart(node: kid.node)
        }
        if !isWhole, kids.count > Self.most {
          Button(.screenAll(kids.count)) { isWhole = true }.buttonStyle(Small())
        }
      }
    case "stack":
      VStack(alignment: .leading, spacing: 8) {
        ForEach(kids, id: \.id) { ScreenPart(node: $0.node) }
      }.environment(\.isStacked, true).frame(maxWidth: .infinity, alignment: .leading)
    case "scroll" where node.look == "cards":
      ScrollView(.horizontal) {
        HStack(alignment: .top, spacing: 12) {
          ForEach(kids, id: \.id) { kid in
            // As wide inside as `screens.mjs` takes it to be.
            ScreenPart(node: kid.node).frame(width: 216).padding(16)
              .frame(maxHeight: .infinity, alignment: .top)
              .background(.primary.opacity(0.055), in: .rect(cornerRadius: 26, style: .continuous))
              .accessibilityElement(children: .contain)
          }
        }.fixedSize(horizontal: false, vertical: true).scrollTargetLayout()
      }.scrollIndicators(.hidden).scrollClipDisabled().scrollTargetBehavior(.viewAligned)
    case "scroll":
      ScrollView(.horizontal) {
        LazyHStack(alignment: .top, spacing: 8) {
          ForEach(kids, id: \.id) { ScreenPart(node: $0.node).frame(width: 148) }
        }
      }.scrollIndicators(.hidden).scrollClipDisabled()
    case "number": number
    case "ratio": Ratio(items: node.items ?? [], unit: node.unit ?? "")
    case "bars": Columns(items: node.items ?? [], unit: node.unit ?? "")
    case "photo" where node.page != nil:
      PagePhoto(page: node.page ?? "", name: node.name ?? "", shape: node.shape)
    case "source": PageLink(page: node.page ?? "")
    case "button" where node.does?["add"] != nil:
      AddButton(words: node.text ?? "", does: node.does ?? [:])
    case "map" where node.places != nil: FoundMap(places: node.places ?? [])
    case "photo": Photo(id: node.id ?? "", shape: node.shape)
    case "map":
      StopsMap(
        stops: (node.ids ?? []).map { .init(id: $0, name: Behind($0)?.title ?? "") },
        way: node.by.flatMap(Block.Way.init(rawValue:)))
    case "icon":
      Image(systemName: Self.symbols[node.name ?? ""] ?? "star.fill").foregroundStyle(.deepOrange)
        .frame(width: 28).accessibilityHidden(true)
    case "button" where isInRow:
      Button(node.text ?? "") { keep(node.does ?? [:]) }.buttonStyle(Small())
        .disabled(node.ready == false).opacity(node.ready == false ? 0.5 : 1)
    // As high as the one that adds, which stands in the next card.
    case "button" where isStacked && !node.isMain:
      Button {
        keep(node.does ?? [:])
      } label: {
        Text(node.text ?? "").frame(maxWidth: .infinity)
      }.buttonStyle(Small()).disabled(node.ready == false).opacity(node.ready == false ? 0.5 : 1)
    default: Piece(node: node)
    }
  }
  private var number: some View {
    VStack(alignment: .leading, spacing: 4) {
      if let label = node.label, !label.isEmpty {
        Text(label).font(.footnote).foregroundStyle(.primary.opacity(0.6))
      }
      HStack(alignment: .firstTextBaseline, spacing: 2) {
        Text(node.text ?? "")
          .font(node.huge == true ? .system(size: 42, weight: .bold) : .title3.bold())
          .monospacedDigit().contentTransition(.numericText())
          .animation(.snappy(duration: 0.25), value: node.text)
        if let unit = node.unit, !unit.isEmpty {
          Text(unit).font(node.huge == true ? .title3.bold() : .footnote)
        }
      }.lineLimit(1).minimumScaleFactor(0.6)
    }.accessibilityElement(children: .combine)
  }
  /// By the names Claude is given, in `screens.mjs`.
  private static let symbols = [
    "place": "mappin.circle.fill", "bag": "bag.fill", "book": "book.fill",
    "paper": "doc.text.fill", "case": "suitcase.fill", "gift": "gift.fill", "pencil": "pencil",
    "food": "fork.knife", "star": "star.fill", "home": "house.fill", "music": "music.note",
    "leaf": "leaf.fill",
  ]
}

extension EnvironmentValues {
  @Entry fileprivate var isStacked = false
}

/// What a whole is made up of, the largest first.
private struct Ratio: View {
  let items: [Node.Item]
  let unit: String
  var body: some View {
    let whole = max(items.map(\.value).reduce(0, +), .leastNonzeroMagnitude)
    VStack(alignment: .leading, spacing: 12) {
      GeometryReader { space in
        HStack(spacing: 2) {
          ForEach(items.indices, id: \.self) { index in
            Rectangle().fill(shade(index)).frame(
              width: max(
                2,
                (space.size.width - 2 * CGFloat(items.count - 1)) * items[index].value / whole))
          }
        }
      }.frame(height: 14).clipShape(.capsule).accessibilityHidden(true)
      VStack(spacing: 8) {
        ForEach(items.indices, id: \.self) { index in
          HStack(spacing: 8) {
            Circle().fill(shade(index)).frame(width: 10, height: 10).accessibilityHidden(true)
            Text(items[index].label)
            Spacer(minLength: 8)
            Text(items[index].said(unit)).monospacedDigit().foregroundStyle(.primary.opacity(0.75))
          }.font(.subheadline).accessibilityElement(children: .combine)
        }
      }
    }
  }
  private func shade(_ index: Int) -> Color {
    .orange.opacity(max(0.18, 1 - 0.8 * Double(index) / Double(max(items.count - 1, 1))))
  }
}

/// How much there was of something, one after another.
private struct Columns: View {
  let items: [Node.Item]
  let unit: String
  var body: some View {
    let most = max(items.map(\.value).max() ?? 0, .leastNonzeroMagnitude)
    HStack(alignment: .bottom, spacing: 8) {
      ForEach(items.indices, id: \.self) { index in
        VStack(spacing: 4) {
          Text(items[index].value.formatted(.number.notation(.compactName))).font(.caption)
            .monospacedDigit().foregroundStyle(.primary.opacity(0.75))
          RoundedRectangle(cornerRadius: 8, style: .continuous).fill(.orange)
            .frame(maxWidth: 44).frame(height: max(4, 96 * items[index].value / most))
          Text(items[index].label).font(.caption).foregroundStyle(.primary.opacity(0.6))
        }.lineLimit(1).minimumScaleFactor(0.7).frame(maxWidth: .infinity)
          .accessibilityElement(children: .ignore)
          .accessibilityLabel(items[index].label)
          .accessibilityValue(items[index].said(unit))
      }
    }
  }
}
extension Node.Item {
  fileprivate func said(_ unit: String) -> String {
    let number = value.formatted(.number.precision(.fractionLength(0...2)))
    return unit.isEmpty ? number : String(localized: .barAmount(number, unit))
  }
}

/// The picture of a card, or what kind of thing it is.
private struct Photo: View {
  let id: String
  let shape: String?
  var body: some View {
    let behind = Behind(id), isTiny = shape == "tiny"
    let picture: UIImage? =
      if case .kept(let item)? = behind { Bag.shared.picture(item) } else { nil }
    Color.primary.opacity(0.07).overlay {
      if let picture {
        Image(uiImage: picture).resizable().scaledToFill()
      } else {
        Image(systemName: behind?.symbol ?? "questionmark").font(isTiny ? .body : .title)
          .foregroundStyle(.primary.opacity(0.65))
      }
    }.aspectRatio(shape == "wide" ? 16 / 9 : 1, contentMode: .fit)
      .frame(width: isTiny ? 44 : nil)
      .clipShape(.rect(cornerRadius: isTiny ? 12 : 18, style: .continuous))
      .accessibilityElement().accessibilityLabel(behind?.title ?? "")
  }
}
