import Assistant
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
  /// Gives the way back, which leaves alone what was picked since.
  func dress(_ pocket: Pocket, _ new: CardEdits.Dressing) -> () -> Void {
    let before = kept.looks[pocket.id], wrote = look(pocket).taking(new)
    set(wrote, for: pocket)
    return { [self] in
      guard kept.looks[pocket.id] == wrote else { return }
      kept.looks[pocket.id] = before
      store()
    }
  }

  /// The number at its head, as it is kept. Nothing for the one the app puts there by itself.
  func tally(_ pocket: Pocket) -> String? { kept.tallies[pocket.id] }
  /// Gives the way back, which leaves alone what was put there since.
  @discardableResult func tally(_ pocket: Pocket, _ new: String?) -> () -> Void {
    let before = kept.tallies[pocket.id]
    kept.tallies[pocket.id] = new
    store()
    return { [self] in
      guard kept.tallies[pocket.id] == new else { return }
      kept.tallies[pocket.id] = before
      store()
    }
  }

  @ObservationIgnored private var isAsking = false
  @ObservationIgnored private var nextAsk = Date.distantPast
  /// Has Claude choose for the pockets whose names don't say how they look. Each is asked about once, by its name.
  func askForLooks() async {
    guard isLoaded, !isAsking, nextAsk < .now, Projects.shared.isReady, Notebooks.shared.isReady,
      Bag.shared.isReady, let reader = Bag.shared.reader()
    else { return }
    let sending = Sending.shared
    let plain = all.filter { pocket in
      let isBook = UUID(uuidString: pocket.id).flatMap(Notebooks.shared.book) != nil
      return sending.may(isBook ? .records : .collected) == true
        && kept.isPlain(pocket.id, named: pocket.name)
    }.prefix(SharedReader.mostPockets)
    guard !plain.isEmpty else { return }
    isAsking = true
    defer { isAsking = false }
    // Also where some were left without an answer, so that they aren't asked about over and over.
    nextAsk = .now.addingTimeInterval(3600)
    guard let looks = try? await reader.looks(for: plain.map(\.name)) else { return }
    for (pocket, look) in zip(plain, looks) {
      // The person may have picked one, or given it another name or taken it away meanwhile.
      guard let look, all.contains(pocket), kept.isPlain(pocket.id, named: pocket.name) else {
        continue
      }
      kept.looks[pocket.id] = PocketLook(icon: look.icon, color: look.color)
    }
    store()
  }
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
  /// What the sign stands on.
  var pale: Color {
    .both(Self.hex(degrees, 0.8 * Self.strength(degrees), 0.91), Self.hex(degrees, 0.35, 0.2))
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
  /// The pictures are of Phosphor Icons, whose licence is in `Phosphor-LICENSE.txt`.
  var picture: String { "sign-\(rawValue)" }
  var title: LocalizedStringResource {
    switch self {
    case .inn: .iconInn
    case .travel: .iconTravel
    case .flight: .iconFlight
    case .train: .iconTrain
    case .car: .iconCar
    case .boat: .iconBoat
    case .bicycle: .iconBicycle
    case .tent: .iconTent
    case .mountain: .iconMountain
    case .sea: .iconSea
    case .bath: .iconBath
    case .place: .iconPlace
    case .map: .iconMap
    case .world: .iconWorld
    case .meal: .iconMeal
    case .noodles: .iconNoodles
    case .fish: .iconFish
    case .burger: .iconBurger
    case .pizza: .iconPizza
    case .cafe: .iconCafe
    case .cake: .iconCake
    case .ice: .iconIce
    case .bread: .iconBread
    case .wine: .iconWine
    case .beer: .iconBeer
    case .cooking: .iconCooking
    case .bag: .iconBag
    case .cart: .iconCart
    case .shop: .iconShop
    case .clothes: .iconClothes
    case .shoes: .iconShoes
    case .handbag: .iconHandbag
    case .gift: .iconGift
    case .jewel: .iconJewel
    case .parcel: .iconParcel
    case .furniture: .iconFurniture
    case .paper: .iconPaper
    case .wallet: .iconWallet
    case .savings: .iconSavings
    case .bank: .iconBank
    case .work: .iconWork
    case .laptop: .iconLaptop
    case .calendar: .iconCalendar
    case .idea: .iconIdea
    case .chart: .iconChart
    case .letter: .iconLetter
    case .home: .iconHome
    case .room: .iconRoom
    case .laundry: .iconLaundry
    case .tools: .iconTools
    case .health: .iconHealth
    case .hospital: .iconHospital
    case .tooth: .iconTooth
    case .hair: .iconHair
    case .baby: .iconBaby
    case .people: .iconPeople
    case .dog: .iconDog
    case .cat: .iconCat
    case .leaf: .iconLeaf
    case .key: .iconKey
    case .book: .iconBook
    case .film: .iconFilm
    case .music: .iconMusic
    case .live: .iconLive
    case .ticket: .iconTicket
    case .art: .iconArt
    case .photo: .iconPhoto
    case .game: .iconGame
    case .gym: .iconGym
    case .sport: .iconSport
    case .swim: .iconSwim
    case .study: .iconStudy
    case .wedding: .iconWedding
    case .party: .iconParty
    case .flower: .iconFlower
    case .tree: .iconTree
    case .snow: .iconSnow
    case .sun: .iconSun
    case .heart: .iconHeart
    case .pencil: .iconPencil
    case .goal: .iconGoal
    case .star: .iconStar
    }
  }
}

extension PocketLook.Group {
  var title: LocalizedStringResource {
    switch self {
    case .travel: .iconGroupTravel
    case .food: .iconGroupFood
    case .shopping: .iconGroupShopping
    case .work: .iconGroupWork
    case .living: .iconGroupLiving
    case .fun: .iconGroupFun
    case .more: .iconGroupMore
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
  var body: some View {
    let faces = Sharing.shared.faces(of: pocket)
    Button(action: press) {
      HStack(spacing: 12) {
        PocketMark(pocket: pocket, size: 40)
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
          Button {
            withAnimation(.smooth) { pockets.lay(design, state, in: pocket) }
          } label: {
            Label(pocket.name, image: pockets.look(pocket).icon.picture)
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
          PocketMark(pocket: pocket)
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
        ForEach(PocketLook.Group.allCases, id: \.self) { group in
          VStack(alignment: .leading, spacing: 8) {
            Text(group.title).font(.footnote.weight(.medium)).foregroundStyle(.quiet)
              .accessibilityAddTraits(.isHeader)
            signs(group.icons, look)
          }
        }
        Button(.pocketDone, action: close).buttonStyle(Choice(isFilled: true, isWide: true))
      }.padding(32)
    }
    .scrollBounceBehavior(.basedOnSize).foregroundStyle(.ink).tint(.ink)
    .presentationDetents([.medium, .large]).presentationBackground(.ground)
  }
  private func signs(_ icons: [PocketLook.Icon], _ look: PocketLook) -> some View {
    let across = 5
    return Grid(horizontalSpacing: 8, verticalSpacing: 8) {
      ForEach(Array(stride(from: 0, to: icons.count, by: across)), id: \.self) { start in
        GridRow {
          ForEach(icons[start..<min(start + across, icons.count)], id: \.self) { sign($0, look) }
          // So that the last row has as many columns as the others.
          ForEach(min(across, icons.count - start)..<across, id: \.self) { _ in
            Color.clear.frame(height: 0)
          }
        }
      }
    }
  }
  private func sign(_ icon: PocketLook.Icon, _ look: PocketLook) -> some View {
    let isOn = icon == look.icon
    return Button {
      pockets.set(.init(hue: look.hue, icon: icon), for: pocket)
    } label: {
      Image(icon.picture).resizable().scaledToFit().frame(width: 26, height: 26)
        .foregroundStyle(isOn ? look.ink : .ink)
        .frame(maxWidth: .infinity, minHeight: 50)
        .background(isOn ? look.pale : .sunk, in: .rect(cornerRadius: 17, style: .continuous))
        .overlay {
          if isOn {
            RoundedRectangle(cornerRadius: 17, style: .continuous)
              .strokeBorder(look.ink, lineWidth: 2)
          }
        }
    }
    .buttonStyle(Sinks()).accessibilityLabel(Text(icon.title))
    .accessibilityAddTraits(isOn ? .isSelected : [])
  }
  private static func name(of hue: Int) -> String {
    [
      String(localized: .hueOrange), String(localized: .huePink), String(localized: .hueYellow),
      String(localized: .hueLeaf), String(localized: .hueGreen), String(localized: .hueSky),
      String(localized: .hueBlue), String(localized: .huePurple),
    ][hue]
  }
}
