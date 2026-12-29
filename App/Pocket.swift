import Kept
import SwiftUI

/// The looks of the pockets, kept on this iPhone.
@Observable final class Pockets {
  static let shared = Pockets()
  private var kept = PocketsFile()
  @ObservationIgnored private var isLoaded = false

  private init() { load() }
  /// Takes up what could not be read while the iPhone was locked.
  func load() {
    guard !isLoaded else { return }
    let url = file("pockets")
    guard FileManager.default.fileExists(atPath: url.path) else { isLoaded = true; return }
    guard (try? Data(contentsOf: url)) != nil else { return }
    kept = stored("pockets") ?? PocketsFile()
    isLoaded = true
  }
  private func store() { if isLoaded { save(kept, "pockets") } }

  func look(_ pocket: Pocket) -> PocketLook { kept.look(pocket.id, named: pocket.name) }
  func set(_ look: PocketLook, for pocket: Pocket) { kept.looks[pocket.id] = look; store() }
  func follow(_ old: String, to new: String) { kept.follow(old, to: new); store() }
  func forget(_ id: String) { kept.forget(id); store() }

  func lay(_ pocket: Pocket) -> PocketLay { kept.lays[pocket.id] ?? PocketLay() }
  func set(_ lay: PocketLay, for pocket: Pocket) { kept.lays[pocket.id] = lay; store() }
  func screens(_ pocket: Pocket) -> [PocketScreen] { kept.screens[pocket.id] ?? [] }
  func lay(_ design: String, _ state: String?, in pocket: Pocket) {
    kept.lay(design, state, in: pocket.id); store()
  }
  func hold(_ state: String, of screen: PocketScreen, in pocket: Pocket) {
    kept.hold(state, of: screen.id, in: pocket.id); store()
  }
  func raise(_ screen: PocketScreen, in pocket: Pocket) {
    kept.raise(screen.id, in: pocket.id); store()
  }
  func takeOff(_ screen: PocketScreen, in pocket: Pocket) {
    kept.takeOff(screen.id, in: pocket.id); store()
  }

  /// Every pocket of the person's own.
  var all: [Pocket] {
    Projects.shared.all.map { Pocket(id: $0.id.uuidString, name: $0.name) }
      + Bag.shared.groups.map { .shelf($0.name) }
      + Notebooks.shared.books.map { Pocket(id: $0.id.uuidString, name: $0.name) }
  }
}

/// What things are kept in: a project, a group, or a notebook.
struct Pocket: Identifiable, Equatable {
  let id: String
  let name: String
  static func shelf(_ name: String) -> Pocket { .init(id: "shelf:\(name)", name: name) }
}

extension PocketLook {
  /// Greens are strong to the eye, so they get less of the colour.
  private static func strength(_ hue: Int) -> Double { hue > 70 && hue < 185 ? 0.55 : 1 }
  private var degrees: Int { Self.hues[hue] }
  private static func hex(_ hue: Int, _ strength: Double, _ light: Double) -> UInt32 {
    let turned = Double((hue + 360) % 360), a = strength * min(light, 1 - light)
    func part(_ n: Double) -> UInt32 {
      let k = (n + turned / 30).truncatingRemainder(dividingBy: 12)
      return UInt32(((light - a * max(-1, min(k - 3, 9 - k, 1))) * 255).rounded())
    }
    return part(0) << 16 | part(8) << 8 | part(4)
  }
  static func swatch(_ hue: Int) -> Color {
    let degrees = hues[hue], color = hex(degrees, 0.78 * strength(degrees), 0.66)
    return .both(color, color)
  }
  /// For the sign, which has to be read on white.
  var ink: Color {
    let light = degrees > 35 && degrees < 185 ? 0.33 : 0.46
    return .both(Self.hex(degrees, 0.74, light), Self.hex(degrees, 0.88, 0.74))
  }
  /// The ground of the pocket, in the colour of its sign.
  var pools: [Pool] {
    let one = Self.hex(degrees, 0.9 * Self.strength(degrees), 0.78)
    let other = Self.hex(degrees + 28, 0.94 * Self.strength(degrees), 0.8)
    return [
      Pool(x: 0, y: 0, size: 0.72, hex: one, amount: 1.1),
      Pool(x: 1, y: 0.05, size: 0.66, hex: other),
      Pool(x: 0.5, y: 0.1, size: 0.4, hex: one, amount: 0.5),
    ]
  }
}

extension PocketLook.Icon {
  var symbol: String {
    switch self {
    case .place: "mappin.circle.fill"
    case .bag: "bag.fill"
    case .book: "book.fill"
    case .paper: "doc.text.fill"
    case .travel: "suitcase.fill"
    case .gift: "gift.fill"
    case .pencil: "pencil"
    case .meal: "fork.knife"
    case .star: "star.fill"
    case .home: "house.fill"
    case .music: "music.note"
    case .leaf: "leaf.fill"
    }
  }
  var title: String {
    switch self {
    case .place: String(localized: .factPlace)
    case .bag: String(localized: .iconBag)
    case .book: String(localized: .iconBook)
    case .paper: String(localized: .iconPaper)
    case .travel: String(localized: .iconTravel)
    case .gift: String(localized: .iconGift)
    case .pencil: String(localized: .iconPencil)
    case .meal: String(localized: .iconMeal)
    case .star: String(localized: .iconStar)
    case .home: String(localized: .placeHome)
    case .music: String(localized: .iconMusic)
    case .leaf: String(localized: .iconLeaf)
    }
  }
}

/// Lays the cells in rows that reach both sides.
struct PocketGrid: Layout {
  nonisolated struct Grow: LayoutValueKey { nonisolated static let defaultValue = 1.0 }
  let gap: Double

  func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
    let width = proposal.width ?? 350
    return CGSize(width: width, height: frames(subviews, width).last?.maxY ?? 0)
  }
  func placeSubviews(
    in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()
  ) {
    for (view, frame) in zip(subviews, frames(subviews, bounds.width)) {
      view.place(
        at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY),
        proposal: .init(frame.size))
    }
  }
  private func frames(_ subviews: Subviews, _ width: Double) -> [CGRect] {
    let sizes = subviews.map { $0.sizeThatFits(.unspecified) }
    let tall = sizes.map(\.height).max() ?? 0
    let rows = PocketRows.widths(
      zip(subviews, sizes).map { ($1.width, $0[Grow.self]) }, in: width, gap: gap)
    return rows.enumerated().flatMap { index, row in
      var x = 0.0
      return row.map { width in
        defer { x += width + gap }
        return CGRect(x: x, y: Double(index) * (tall + gap), width: width, height: tall)
      }
    }
  }
}

struct PocketCell: View {
  let pocket: Pocket
  /// Those it is shared with.
  let people: [String]
  /// What is in it, for those who listen.
  let note: String
  let press: () -> Void
  @State private var pockets = Pockets.shared
  var body: some View {
    let look = pockets.look(pocket)
    Button(action: press) {
      VStack(alignment: .leading, spacing: 0) {
        HStack(spacing: 3) {
          Image(systemName: look.icon.symbol).font(.title2).foregroundStyle(look.ink)
          Spacer(minLength: 8)
          ForEach(people.prefix(2), id: \.self) { Initial(name: $0) }
          if people.count > 2 {
            Text(verbatim: "+\(people.count - 2)").font(.caption2.weight(.semibold))
          }
        }.frame(minHeight: 26)
        Spacer(minLength: 16)
        Text(pocket.name).font(.footnote.weight(.semibold)).lineLimit(1)
      }
      .padding(16).frame(minWidth: 104, maxWidth: .infinity, minHeight: 104, alignment: .leading)
      .contentShape(.rect(cornerRadius: 28))
      .glassEffect(.regular.interactive(), in: .rect(cornerRadius: 28, style: .continuous))
    }
    .buttonStyle(Sinks()).accessibilityElement(children: .ignore)
    .accessibilityLabel(pocket.name).accessibilityValue(note).accessibilityAddTraits(.isButton)
  }
}

/// A person, by the first letter of their name.
private struct Initial: View {
  let name: String
  var body: some View {
    let sum = name.unicodeScalars.reduce(0) { ($0 + Int($1.value)) % Person.hues.count }
    Text(name.prefix(1)).font(.caption2.weight(.bold)).foregroundStyle(.white)
      .frame(minWidth: 24, minHeight: 24)
      .background(Person.hues[sum][1], in: .circle)
  }
}

/// The screens laid in a pocket, drawn again whenever what they are drawn from may have changed.
struct PocketScreens: View {
  let pocket: Pocket
  /// Changes when something was changed over it.
  var turn = 0
  let say: (String) -> Void
  @State private var pockets = Pockets.shared
  var body: some View {
    let screens = pockets.screens(pocket)
    ForEach(screens) { screen in
      VStack(alignment: .leading, spacing: 0) {
        ScreenView(
          design: screen.design, state: screen.state, isLive: true, moment: moment, say: say
        ) { pockets.hold($0, of: screen, in: pocket) }
        HStack {
          Spacer()
          Menu(.screenChange, systemImage: "ellipsis") {
            if screen.id != screens.first?.id {
              Button(.screenUp, systemImage: "arrow.up") {
                withAnimation(.smooth) { pockets.raise(screen, in: pocket) }
              }
            }
            Button(.screenTakeOff, systemImage: "minus.circle", role: .destructive) {
              withAnimation(.smooth) { pockets.takeOff(screen, in: pocket) }
            }
          }.labelStyle(.iconOnly).foregroundStyle(.secondary).frame(width: 44, height: 44)
        }
      }
    }
  }
  private var moment: Int {
    var all = Hasher()
    all.combine(turn)
    all.combine(Bag.shared.items.count)
    all.combine(Notebooks.shared.all.entries.count)
    for arrival in Now.shared.arrivals {
      all.combine(arrival.id)
      all.combine(arrival.answer)
    }
    return all.finalize()
  }
}

/// Lays a screen from a talk in a pocket, where it goes on being drawn.
struct LayInPocket: View {
  let design: String, state: String?
  @State private var pockets = Pockets.shared
  var body: some View {
    let all = pockets.all
    let there = all.filter { pocket in
      pockets.screens(pocket).contains { $0.design == design }
    }
    if !all.isEmpty {
      Menu {
        ForEach(all) { pocket in
          Button(pocket.name, systemImage: pockets.look(pocket).icon.symbol) {
            withAnimation(.smooth) { pockets.lay(design, state, in: pocket) }
          }
        }
      } label: {
        Label(
          there.isEmpty
            ? String(localized: .screenLay)
            : String(localized: .screenLaid(there.map(\.name).formatted(.list(type: .and)))),
          systemImage: there.isEmpty ? "square.grid.2x2" : "checkmark"
        ).font(.footnote.weight(.semibold)).frame(minHeight: 44).contentShape(.rect)
      }
    }
  }
}

/// Picks the colour and the sign. Each shows at once.
struct PocketLookView: View {
  let pocket: Pocket
  let close: () -> Void
  @State private var pockets = Pockets.shared
  var body: some View {
    let look = pockets.look(pocket)
    ScrollView {
      VStack(alignment: .leading, spacing: 24) {
        HStack(spacing: 16) {
          Image(systemName: look.icon.symbol).font(.title2).foregroundStyle(look.ink)
            .frame(width: 52, height: 52)
            .background(Color.sunk, in: .rect(cornerRadius: 17, style: .continuous))
            .accessibilityHidden(true)
          Text(pocket.name).font(.title3.bold())
        }
        LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 8), spacing: 8) {
          ForEach(PocketLook.hues.indices, id: \.self) { hue in
            Button {
              pockets.set(.init(hue: hue, icon: look.icon), for: pocket)
            } label: {
              Circle().fill(PocketLook.swatch(hue)).frame(width: 30, height: 30).padding(5)
                .overlay { if hue == look.hue { Circle().strokeBorder(.ink, lineWidth: 2) } }
                .frame(maxWidth: .infinity, minHeight: 44).contentShape(.rect)
            }
            .buttonStyle(Sinks()).accessibilityLabel(Self.name(of: hue))
            .accessibilityAddTraits(hue == look.hue ? .isSelected : [])
          }
        }
        LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 6), spacing: 8) {
          ForEach(PocketLook.Icon.allCases, id: \.self) { icon in
            let isOn = icon == look.icon
            Button {
              pockets.set(.init(hue: look.hue, icon: icon), for: pocket)
            } label: {
              Image(systemName: icon.symbol).font(.title3)
                .foregroundStyle(isOn ? look.ink : .ink)
                .frame(maxWidth: .infinity, minHeight: 50)
                .background(Color.sunk, in: .rect(cornerRadius: 17, style: .continuous))
                .overlay {
                  if isOn {
                    RoundedRectangle(cornerRadius: 17, style: .continuous)
                      .strokeBorder(look.ink, lineWidth: 2)
                  }
                }
            }
            .buttonStyle(Sinks()).accessibilityLabel(icon.title)
            .accessibilityAddTraits(isOn ? .isSelected : [])
          }
        }
        Button(.pocketDone, action: close).buttonStyle(Choice(isFilled: true, isWide: true))
      }.padding(32)
    }
    .scrollBounceBehavior(.basedOnSize).foregroundStyle(.ink).tint(.ink)
    .presentationDetents([.medium, .large]).presentationBackground(.ground)
  }
  private static func name(of hue: Int) -> String {
    [
      String(localized: .hueOrange), String(localized: .huePink), String(localized: .hueYellow),
      String(localized: .hueLeaf), String(localized: .hueGreen), String(localized: .hueSky),
      String(localized: .hueBlue), String(localized: .huePurple),
    ][hue]
  }
}
