import Cards
import Kept
import Posters
import SwiftUI

/// One card in a pocket: what it is, what is known of it, and what it leads to. What is not there is not shown.
struct CardPage: View {
  /// One thing known. Without a field it can't be changed here.
  fileprivate struct Known: Identifiable {
    let id: String
    let name: String
    var text: String?
    let sign: ValueSign
    var isGuessed = false
    var source: String?
    var field: String?
    /// Read first, and larger than the rest.
    var isTop = false
    /// Half the width holds seven Japanese letters beside the sign, or twice as many Latin ones.
    var isWide: Bool {
      isTop || (text ?? "").reduce(0) { $0 + ($1.isASCII ? 1 : 2) } > 14
        || text?.contains("\n") == true
    }
  }
  private enum Changing: Equatable { case name, value(String) }

  let item: KeptItem
  let poster: Poster
  let still: Still
  let act: (Still.Tile.Act) -> Void
  let back: () -> Void
  let close: () -> Void
  @State private var changing: Changing?
  @State private var name = ""
  @State private var draft: Kept.Value?
  @State private var before: Kept.Value?
  @FocusState private var isTyping: Bool
  @Environment(\.colorScheme) private var scheme

  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      head.padding(.horizontal, 10)
      if still.hasPicture(item) {
        KeptPicture(kept: still.bag, item: item, wide: true)
          .frame(height: 240).clipShape(.rect(cornerRadius: 28))
      }
      ways
      ForEach(rows, id: \.first?.id) { row in
        HStack(spacing: 9) {
          ForEach(row) { tile($0) }
        }.fixedSize(horizontal: false, vertical: true)
      }
      ForEach(still.around(item)) { around($0) }
      if item.shops.count > 1 { shops }
      ArticleView(item: item).frame(maxWidth: .infinity, alignment: .leading).modifier(Sheeted())
    }
    .animation(.smooth(duration: 0.3), value: changing)
    .onChange(of: isTyping) { if !isTyping, changing == .name { finish() } }
    .onDisappear(perform: finish)
  }

  // MARK: The head

  private var head: some View {
    VStack(alignment: .leading, spacing: 4) {
      bar.padding(.bottom, 12)
      if let kind = item.filed?.kind {
        Text(Filed.title(kind)).font(.subheadline.weight(.semibold))
      }
      if changing == .name {
        TextField(.fieldName, text: $name, axis: .vertical).font(.title.bold())
          .focused($isTyping).submitLabel(.done).accessibilityIdentifier("name")
          .onAppear { isTyping = true }
          .overlay(alignment: .bottom) { Rectangle().frame(height: 2).opacity(0.5) }
      } else {
        Button {
          name = item.title
          turn(to: .name)
        } label: {
          Text(item.title).font(.title.bold()).multilineTextAlignment(.leading)
            .contentShape(Rectangle().inset(by: -8))
        }.buttonStyle(.plain).accessibilityIdentifier("name").accessibilityHint(.stayRename)
          .accessibilityAddTraits(.isHeader)
      }
      if let note = item.note, !note.isEmpty { Text(note).font(.subheadline).lineSpacing(3) }
    }
    .foregroundStyle(Color(poster.ink(isDark: scheme == .dark)))
    .padding(.bottom, 8)
  }
  private var bar: some View {
    HStack(spacing: 8) {
      Button(action: leave) {
        HStack(spacing: 6) {
          Image(systemName: "chevron.left").font(.body.weight(.medium))
          Text(still.pocket?.name ?? "").font(.subheadline.weight(.semibold)).lineLimit(1)
        }.padding(.horizontal, 16).frame(minHeight: 44).contentShape(.capsule)
      }.accessibilityLabel(.actionBack).accessibilityValue(still.pocket?.name ?? "")
        .glassEffect(.regular.interactive(), in: .capsule)
      Spacer(minLength: 8)
      if changing == .name {
        Button(.pocketChanged, action: finish).font(.body.weight(.semibold))
          .padding(.horizontal, 18).frame(minHeight: 44).contentShape(.capsule)
          .glassEffect(.regular.interactive(), in: .capsule)
      } else {
        Button(.actionEdit, systemImage: "ellipsis") { act(.open(.sorting(item.id))) }
          .labelStyle(.iconOnly).font(.body.weight(.medium)).frame(width: 44, height: 44)
          .contentShape(.circle).accessibilityHint(.tileEditNote)
          .glassEffect(.regular.interactive(), in: .circle)
        Button(.talkPutAway, systemImage: "chevron.down", action: close).labelStyle(.iconOnly)
          .font(.body.weight(.medium)).frame(width: 44, height: 44).contentShape(.circle)
          .glassEffect(.regular.interactive(), in: .circle)
      }
    }.buttonStyle(.plain)
  }
  private func leave() {
    finish()
    back()
  }

  // MARK: Where it leads

  /// The first is what the card is most likely opened for.
  @ViewBuilder private var ways: some View {
    let shop = item.shops.count == 1 ? item.shops.first { $0.center != nil } : nil
    if shop != nil || item.link != nil {
      HStack(spacing: 9) {
        if let shop {
          Button(.tileMap, systemImage: "map") { act(.map(shop)) }
            .buttonStyle(Choice(isFilled: true, isWide: true))
        }
        if let link = item.link {
          Button(.tileOrigin, systemImage: "arrow.up.right") { act(.link(link)) }
            .buttonStyle(Choice(isFilled: shop == nil, isWide: true))
            .accessibilityValue(link.host() ?? "")
        }
      }
    }
  }
  private var shops: some View {
    VStack(spacing: 0) {
      ForEach(item.shops) { shop in
        if shop.center == nil {
          line(shop)
        } else {
          Button {
            act(.map(shop))
          } label: {
            line(shop)
          }.buttonStyle(.plain)
        }
      }
    }.modifier(Sheeted())
  }
  private func line(_ shop: KeptItem.Shop) -> some View {
    HStack(spacing: 12) {
      SignMark(sign: .shop)
      VStack(alignment: .leading, spacing: 2) {
        Text(shop.name).font(.body.weight(.semibold))
        if let station = shop.station ?? shop.shownArea {
          Text(station).font(.footnote).foregroundStyle(.secondary)
        }
      }
      Spacer(minLength: 0)
      if shop.center != nil {
        Image(systemName: "chevron.right").font(.footnote.weight(.semibold))
          .foregroundStyle(.secondary).accessibilityHidden(true)
      }
    }.multilineTextAlignment(.leading).frame(minHeight: 56).contentShape(.rect)
      .accessibilityElement(children: .combine)
  }
  @ViewBuilder private func around(_ tile: Still.Tile) -> some View {
    if let does = tile.act {
      Button {
        act(does)
      } label: {
        face(tile)
      }.buttonStyle(.plain)
    } else {
      face(tile).accessibilityElement(children: .combine)
    }
  }
  private func face(_ tile: Still.Tile) -> some View {
    HStack(spacing: 12) {
      VStack(alignment: .leading, spacing: 2) {
        Text(tile.title).font(.body.weight(.semibold))
        if !tile.note.isEmpty { Text(tile.note).font(.footnote).foregroundStyle(.secondary) }
      }.multilineTextAlignment(.leading)
      Spacer(minLength: 0)
      if let symbol = tile.symbol {
        Image(systemName: symbol).font(.title3).opacity(0.62).accessibilityHidden(true)
      }
    }.frame(minHeight: 48).contentShape(.rect).modifier(Sheeted())
  }

  // MARK: What is known

  private var known: [Known] {
    let facts = item.filed?.facts ?? []
    let missing = still.projects.missing(item)
    var all = Filed.names.compactMap { name -> Known? in
      let fact = facts.first { $0.name == name }
      guard fact != nil || missing.contains(name) else { return nil }
      return Known(
        id: name, name: Filed.title(name), text: fact?.shown, sign: Self.sign(name),
        isGuessed: fact?.source == .guessed, source: fact?.source.words, field: name)
    }
    if item.finding?.kind == .place || item.finding?.kind == .event, let hours = item.finding?.hours
    {
      all.append(Known(id: "hours", name: String(localized: .cardHours), text: hours, sign: .hours))
    }
    if item.shops.count == 1, let shop = item.shops.first {
      if let station = shop.station {
        all.append(
          Known(id: "station", name: String(localized: .cardStation), text: station, sign: .train))
      }
      if let address = shop.address, item.filed?.text(Filed.place) != address {
        all.append(
          Known(id: "address", name: String(localized: .cardAddress), text: address, sign: .place))
      }
    }
    // What comes first may be the picture, which stands above them all.
    func index(_ id: String?) -> Int? { all.firstIndex { $0.id == id && $0.text != nil } }
    if let index = index(top) ?? index(Filed.cost) {
      var first = all.remove(at: index)
      first.isTop = true
      all.insert(first, at: 0)
    }
    return all
  }
  /// What the card or its template puts first.
  private var top: String? {
    guard let contents = Safekeeping.shared.keeper?.contents,
      let card = contents.book.reading().card(item.id.uuidString)
    else { return nil }
    let catalog = contents.catalog.reading()
    return catalog.look(of: card).top.flatMap { catalog.label($0)?.name }
  }
  private static func sign(_ name: String) -> ValueSign {
    switch name {
    case Filed.cost: .money
    case Filed.people: .people
    case Filed.when: .when
    case Filed.place: .place
    default: .text
    }
  }
  /// Two short ones share a row. The one that is being changed has a row of its own.
  private var rows: [[Known]] {
    var rows: [[Known]] = []
    var isOpen = false
    for one in known {
      let isWide = one.isWide || changing == .value(one.id)
      if isOpen, !isWide {
        rows[rows.count - 1].append(one)
        isOpen = false
      } else {
        rows.append([one])
        isOpen = !isWide
      }
    }
    return rows
  }
  @ViewBuilder private func tile(_ one: Known) -> some View {
    if changing == .value(one.id), let field = one.field {
      VStack(alignment: .leading, spacing: 0) {
        // Above the value: the keyboard hides what is below, and the top of the page may have gone up.
        HStack(spacing: 8) {
          Text([one.name, one.source ?? ""].dotted).font(.footnote).foregroundStyle(.secondary)
          Spacer(minLength: 0)
          Button(.pocketChanged, action: finish).font(.body.weight(.semibold))
            .frame(minWidth: 44, minHeight: 44).contentShape(.rect).buttonStyle(.plain)
        }
        HStack(spacing: 8) {
          ValueEditor(field: item.field(field), value: $draft, isOpened: true)
          SignMark(sign: one.sign)
        }.padding(.bottom, 8)
      }.modifier(Sheeted())
    } else if let field = one.field {
      Button {
        open(field)
      } label: {
        face(one)
      }.buttonStyle(.plain)
    } else {
      face(one).accessibilityElement(children: .combine)
    }
  }
  private func face(_ one: Known) -> some View {
    HStack(spacing: 8) {
      VStack(alignment: .leading, spacing: 3) {
        Text(one.name).font(.footnote).foregroundStyle(.secondary)
        if let text = one.text {
          Text(text).font(one.isTop ? .title2.bold() : .headline)
        } else {
          Text(.cardNotYet).font(.headline).foregroundStyle(.secondary)
        }
        if one.isGuessed {
          Text(.cardToCheck).font(.caption.weight(.semibold)).padding(.horizontal, 8)
            .padding(.vertical, 3).overlay { Capsule().stroke(.secondary) }
        }
      }.multilineTextAlignment(.leading)
      Spacer(minLength: 0)
      SignMark(sign: one.sign)
    }.frame(maxWidth: .infinity, minHeight: 56, maxHeight: .infinity).contentShape(.rect)
      .modifier(Sheeted())
  }

  // MARK: Changing it where it stands

  private func open(_ field: String) {
    let value = item.value(field)
    turn(to: .value(field))
    (draft, before) = (value, value)
  }
  /// One is open at a time.
  private func turn(to new: Changing) {
    finish()
    still.forget()
    (changing, Articles.shared.isWriting) = (new, true)
  }
  private func finish() {
    guard let was = changing else { return }
    (changing, isTyping, Articles.shared.isWriting) = (nil, false, false)
    // As it is by now: someone else may have changed the rest.
    guard let now = still.item(item.id), var filed = now.filed else { return }
    switch was {
    case .name:
      let new = name.trimmingCharacters(in: .whitespacesAndNewlines)
      if !new.isEmpty, new != item.title { still.bag.set(now.id, name: new, filed) }
    case .value(let field):
      guard draft?.text != before?.text else { return }
      filed.set(field, draft?.text, .said)
      still.bag.set(now.id, name: now.title, filed)
    }
  }
}

extension KeptItem {
  /// How what is known of it is changed. A day that was not read as one is changed as words.
  func field(_ name: String) -> Field {
    let isDay = name == Filed.when && (filed?.text(name).map { Self.day($0) != nil } ?? true)
    return Field(name: Filed.title(name), type: isDay ? .moment : .text)
  }
  func value(_ name: String) -> Kept.Value? {
    filed?.text(name).map { Kept.Value(text: $0, source: .said) }
  }
}

/// The sign of a value, at its right end.
struct SignMark: View {
  let sign: ValueSign
  var body: some View {
    Image(systemName: sign.symbol).font(.title3).opacity(0.62).frame(minWidth: 26)
      .accessibilityHidden(true)
  }
}

extension ValueSign {
  var symbol: String {
    switch self {
    case .text: "text.alignleft"
    case .number: "number"
    case .money: "yensign"
    case .when: "calendar"
    case .place: "mappin.and.ellipse"
    case .picture: "photo"
    case .link: "link"
    case .flag: "checkmark.circle"
    case .person: "person"
    case .card: "rectangle.on.rectangle"
    case .table: "list.bullet.rectangle"
    case .hours: "clock"
    case .closed: "moon.zzz"
    case .walk: "figure.walk"
    case .train: "tram"
    case .car: "car"
    case .phone: "phone"
    case .payment: "creditcard"
    case .sort: "tag"
    case .people: "person.2"
    case .shop: "storefront"
    case .meal: "fork.knife"
    case .stay: "bed.double"
    case .rating: "star"
    case .belongings: "bag"
    }
  }
}
