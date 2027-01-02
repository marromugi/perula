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
    switch Safekeeping.shared.read(\.pockets) {
    case .notYet: return
    case .kept(let file): (kept, isLoaded) = (file, true); return
    case .inFile: break
    }
    let url = file("pockets")
    guard FileManager.default.fileExists(atPath: url.path) else { isLoaded = true; return }
    guard (try? Data(contentsOf: url)) != nil else { return }
    kept = stored("pockets") ?? PocketsFile()
    isLoaded = true
  }
  private func store() { if isLoaded { Safekeeping.shared.save(kept, \.pockets, "pockets") } }

  func look(_ pocket: Pocket) -> PocketLook { kept.look(pocket.id, named: pocket.name) }
  func set(_ look: PocketLook, for pocket: Pocket) { kept.looks[pocket.id] = look; store() }
  func follow(_ old: String, to new: String) { kept.follow(old, to: new); store() }
  func forget(_ id: String) { kept.forget(id); store() }

  func screens(_ pocket: Pocket) -> [PocketScreen] { kept.screens[pocket.id] ?? [] }
  func lay(_ design: String, _ state: String?, in pocket: Pocket) {
    kept.lay(design, state, in: pocket.id); store()
  }
  func hold(_ state: String, of screen: PocketScreen, in pocket: Pocket) {
    kept.hold(state, of: screen.id, in: pocket.id); store()
  }

  // MARK: The page, as one list

  func page(_ pocket: Pocket) -> [LaidPart] { kept.page(pocket.id, having: Self.having(pocket)) }
  func more(_ pocket: Pocket) -> [PocketPart] { kept.more(pocket.id, having: Self.having(pocket)) }
  /// Gives the way back, which is false where the person went on with it since.
  @discardableResult func lay(_ parts: [LaidPart], in pocket: Pocket) -> () -> Bool {
    let before = kept.picked(pocket.id)
    kept.lay(parts, in: pocket.id, having: Self.having(pocket))
    let wrote = kept.picked(pocket.id)
    store()
    return { [self] in
      guard kept.putBack(before, in: pocket.id, wrote: wrote) else { return false }
      store()
      return true
    }
  }
  /// What there is something for.
  private static func having(_ pocket: Pocket) -> Set<PocketPart> {
    let things: [KeptItem]
    var having: Set<PocketPart> = []
    if let shelf = Pocket.shelf(in: pocket.id) {
      things = Bag.shared.loose.filter { $0.group == shelf }
    } else if let project = UUID(uuidString: pocket.id).flatMap(Projects.shared.project) {
      let items = Projects.shared.items(project.id)
      things = items.filter { $0.filed?.kind != Filed.memo }
      if things.count < items.count { having.insert(.notes) }
      let ahead = Now.shared.arrivals.filter { $0.project == project.id }
      // The day of the pocket itself stands at its head.
      if ahead.contains(where: { $0.answer == nil && ($0.starts ?? .distantPast) > .now }) {
        having.insert(.date)
      }
      if ahead.contains(where: { $0.event == nil && $0.starts == nil }) { having.insert(.check) }
      if !Notebooks.shared.entries(of: project.id).isEmpty { having.insert(.total) }
    } else {
      // The records are there even before the first, as that is where one is written.
      return UUID(uuidString: pocket.id).flatMap(Notebooks.shared.book) == nil ? [] : [.total]
    }
    if !things.isEmpty { having.insert(.album) }
    if things.contains(where: { $0.shops.filter { $0.center != nil }.count == 1 }) {
      having.insert(.map)
    }
    return having
  }

  /// Every pocket of the person's own.
  var all: [Pocket] {
    Projects.shared.all.map { Pocket(id: $0.id.uuidString, name: $0.name) }
      + Bag.shared.groups.map { .shelf($0.name) }
      + Notebooks.shared.books.map { Pocket(id: $0.id.uuidString, name: $0.name) }
  }
  /// With those that others show the person.
  var seen: [Pocket] {
    all + Sharing.shared.fromOthers.map { Pocket(id: $0.id, name: $0.project.name) }
  }
  /// What an answer shows, as it is now. What was removed since is left out.
  func shown(_ cards: [Block.Shown]?) -> [Pocket] {
    guard let cards else { return seen }
    return cards.compactMap { Self.holding($0.id) }.reduce(into: []) { all, pocket in
      if !all.contains(pocket) { all.append(pocket) }
    }
  }
  /// What the things in a pocket are called.
  func titles(in pocket: Pocket) -> [String] {
    if let shelf = Pocket.shelf(in: pocket.id) {
      return Bag.shared.loose.filter { $0.group == shelf }.map(\.title)
    }
    if let seen = Sharing.shared.fromOthers.first(where: { $0.id == pocket.id }) {
      return seen.items.map(\.title) + seen.plans.map(\.title)
        + (seen.book.map { book in seen.entries.map { $0.title(book) } } ?? [])
    }
    guard let id = UUID(uuidString: pocket.id) else { return [] }
    if let book = Notebooks.shared.book(id) {
      return Notebooks.shared.entries(book).map { $0.title(book) }
    }
    return Projects.shared.items(id).map(\.title)
      + Now.shared.arrivals.filter { $0.project == id }.map(\.title)
      + Notebooks.shared.entries(of: id).map { $0.entry.title($0.book) }
  }
  /// The pocket that a card is, or is in.
  static func holding(_ card: String) -> Pocket? {
    switch Behind(card) {
    case .project(let project)?: Pocket(id: project.id.uuidString, name: project.name)
    case .book(let book)?, .entry(_, let book)?: Pocket(id: book.id.uuidString, name: book.name)
    case .kept(let item)?:
      if let filed = item.filed {
        Projects.shared.project(filed.project).map {
          Pocket(id: $0.id.uuidString, name: $0.name)
        }
      } else {
        .shelf(item.group)
      }
    case .arrival?, nil: nil
    }
  }
}

/// What things are kept in: a project, a group, or a notebook.
struct Pocket: Identifiable, Equatable {
  let id: String
  let name: String
  private static let mark = PocketsFile.shelf
  static func shelf(_ name: String) -> Pocket { .init(id: mark + name, name: name) }
  static func shelf(in id: String) -> String? {
    id.hasPrefix(mark) ? String(id.dropFirst(mark.count)) : nil
  }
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

/// A pocket by its sign, its name and those who see it.
struct PocketRow: View {
  let pocket: Pocket
  /// What was looked for, where it is in the pocket and not in its name.
  var thing: String?
  /// How it is shared, for those who listen.
  var note = ""
  let press: () -> Void
  @State private var pockets = Pockets.shared
  var body: some View {
    let look = pockets.look(pocket), faces = Sharing.shared.faces(of: pocket)
    Button(action: press) {
      HStack(spacing: 12) {
        Image(systemName: look.icon.symbol).font(.title3).foregroundStyle(look.ink)
          .frame(width: 40, height: 40).background(Color.sunk, in: .rect(cornerRadius: 10))
        VStack(alignment: .leading, spacing: 2) {
          Text(pocket.name).font(.body.weight(.semibold)).lineLimit(2)
          if let thing {
            Text(thing).font(.footnote).foregroundStyle(.quiet).lineLimit(1)
          }
        }.multilineTextAlignment(.leading)
        Spacer(minLength: 0)
        Faces(names: faces)
      }.padding(.horizontal, 14).padding(.vertical, 8).frame(minHeight: 60).contentShape(.rect)
    }
    .buttonStyle(Sinks()).accessibilityElement(children: .ignore)
    .accessibilityLabel(pocket.name).accessibilityAddTraits(.isButton)
    .accessibilityValue(
      [thing, note.isEmpty ? faces.formatted(.list(type: .and)) : note].dotted)
  }
}

/// A screen laid in a pocket, drawn again whenever what it is drawn from may have changed.
struct LaidScreen: View {
  let pocket: Pocket
  let screen: PocketScreen
  /// Changes when something was changed over it.
  var turn = 0
  let say: (String) -> Void
  var body: some View {
    ScreenView(
      design: screen.design, state: screen.state, isLive: true, moment: moment, say: say
    ) { Pockets.shared.hold($0, of: screen, in: pocket) }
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
