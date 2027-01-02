import Cards
import Kept
import SwiftUI

/// One card in a pocket: what it is, what is known of it, and what it leads to. What is not there is not shown.
struct CardPage: View {
  private enum Changing: Equatable { case name, value(String) }

  let item: KeptItem
  let still: Still
  let act: (Still.Tile.Act) -> Void
  let back: () -> Void
  let close: () -> Void
  @State private var changing: Changing?
  @State private var name = ""
  @State private var draft: Kept.Value?
  @State private var before: Kept.Value?
  @FocusState private var isTyping: Bool

  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      head.padding(.horizontal, 4)
      if still.memos.side == .memos { MemoList(item: item, desk: still.memos) } else { facts }
    }
    .animation(.smooth(duration: 0.3), value: changing)
    .onChange(of: isTyping) { if !isTyping, changing == .name { finish() } }
    .onChange(of: still.memos.side) { finish() }
    .onDisappear(perform: finish)
  }
  private var facts: some View {
    VStack(alignment: .leading, spacing: 12) {
      if still.hasPicture(item) {
        KeptPicture(kept: still.bag, item: item, wide: true)
          .frame(height: 240).clipShape(.rect(cornerRadius: 16))
      }
      ways
      KnownTiles(
        known: known, opened: opened, draft: $draft, open: open, done: finish)
      let near = still.around(item)
      if !near.isEmpty {
        VStack(alignment: .leading, spacing: 0) {
          ForEach(near) { tile in
            if tile.id != near.first?.id { Divider() }
            around(tile)
          }
        }.modifier(Sheeted(vertical: 2))
      }
      if item.shops.count > 1 { shops }
      ArticlePictures(item: item)
    }
  }

  // MARK: The head

  private var head: some View {
    VStack(alignment: .leading, spacing: 4) {
      bar.padding(.bottom, 12)
      HStack(spacing: 6) {
        if let pocket = still.pocket { PocketMark(pocket: pocket, size: 20) }
        Text([still.pocket?.name ?? "", item.filed?.kind.map(Filed.title) ?? ""].dotted)
          .font(.footnote.weight(.medium)).foregroundStyle(.quiet).lineLimit(1)
      }
      if changing == .name {
        TextField(.fieldName, text: $name, axis: .vertical).font(.pageTitle)
          .focused($isTyping).submitLabel(.done).accessibilityIdentifier("name")
          .onAppear { isTyping = true }
          .overlay(alignment: .bottom) { Rectangle().frame(height: 2).opacity(0.5) }
      } else {
        Button {
          name = item.title
          turn(to: .name)
        } label: {
          Text(item.title).font(.pageTitle).multilineTextAlignment(.leading)
            .contentShape(Rectangle().inset(by: -8))
        }.buttonStyle(.plain).accessibilityIdentifier("name").accessibilityHint(.stayRename)
          .accessibilityAddTraits(.isHeader)
      }
    }
    .foregroundStyle(.ink).padding(.bottom, 4)
  }
  private var bar: some View {
    HStack(spacing: 8) {
      Button(.actionBack, systemImage: "chevron.left", action: leave).labelStyle(.iconOnly)
        .font(.body.weight(.medium)).frame(width: 44, height: 44).contentShape(.circle)
        .accessibilityValue(still.pocket?.name ?? "")
        .glassEffect(.regular.interactive(), in: .circle)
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
    let project = item.filed.flatMap { Projects.shared.project($0.project) }
    let apps = project.map { Sharing.shared.talkApps(seeing: item.id, in: $0.id) } ?? []
    if shop != nil || item.link != nil || !apps.isEmpty {
      HStack(spacing: 9) {
        if let shop {
          Button(.tileMap, systemImage: "map") { act(.map(item.address?.spot ?? shop)) }
            .buttonStyle(Choice(isFilled: true, isWide: true))
        }
        if let link = item.link {
          Button {
            act(.link(link))
          } label: {
            OriginLabel(item: item, isNamed: shop == nil && apps.isEmpty)
          }.buttonStyle(Choice(isFilled: shop == nil, isWide: true))
            .accessibilityLabel(.tileOrigin).accessibilityValue(link.host() ?? "")
        }
        ForEach(apps) { app in
          TalkAppButton(app: app) {
            let opening = app.opening(item.title, in: project?.name ?? "")
            if let link = app.link(opening: opening) { act(.link(link)) }
          }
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
    }.modifier(Sheeted(vertical: 4))
  }
  private func line(_ shop: KeptItem.Shop) -> some View {
    HStack(spacing: 12) {
      SignMark(sign: .shop)
      VStack(alignment: .leading, spacing: 2) {
        Text(shop.name).font(.line)
        ForEach([shop.shownAddress ?? shop.shownArea, shop.station].compactMap(\.self), id: \.self)
        {
          Text($0).font(.footnote).foregroundStyle(.quiet)
        }
      }
      Spacer(minLength: 0)
      if shop.center != nil {
        Image(systemName: "chevron.right").font(.footnote.weight(.semibold))
          .foregroundStyle(.quiet).accessibilityHidden(true)
      }
    }.multilineTextAlignment(.leading).padding(.vertical, 8).frame(minHeight: 44).contentShape(
      .rect
    )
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
        Text(tile.title).font(.line)
        if !tile.note.isEmpty { Text(tile.note).font(.footnote).foregroundStyle(.quiet) }
      }.multilineTextAlignment(.leading)
      Spacer(minLength: 0)
      if let symbol = tile.symbol {
        Image(systemName: symbol).foregroundStyle(.quiet).accessibilityHidden(true)
      }
    }.padding(.vertical, 11).frame(minHeight: 44).contentShape(.rect)
  }

  // MARK: What is known

  private var opened: Known.ID? { if case .value(let id) = changing { id } else { nil } }

  private var known: [Known] {
    let facts = item.filed?.facts ?? []
    let missing = still.projects.missing(item)
    var all = Filed.names.compactMap { name -> Known? in
      let fact = facts.first { $0.name == name }
      if name == Filed.place, let address = item.address {
        return Known(
          id: name, name: Filed.title(name), text: address.text, sign: .place,
          isGuessed: address.isGuessed, spot: address.spot, remark: address.remark)
      }
      guard fact != nil || missing.contains(name) else { return nil }
      return Known(
        id: name, name: Filed.title(name), text: fact?.shown, sign: .init(fact: name),
        isGuessed: fact?.source == .guessed, source: fact?.source.words, field: item.field(name))
    }
    if item.finding?.kind == .place || item.finding?.kind == .event, let hours = item.finding?.hours
    {
      all.append(Known(id: "hours", name: String(localized: .cardHours), text: hours, sign: .hours))
    }
    if item.shops.count == 1, let station = item.shops.first?.station {
      all.append(
        Known(id: "station", name: String(localized: .cardStation), text: station, sign: .train))
    }
    // What comes first may be the picture, which stands above them all.
    func index(_ id: String?) -> Int? { all.firstIndex { $0.id == id && $0.text != nil } }
    if let index = index(top) ?? index(Filed.cost) {
      all.insert(all.remove(at: index), at: 0)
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
  // MARK: Changing it where it stands

  private func open(_ one: Known) {
    if let spot = one.spot {
      finish()
      return act(.map(spot))
    }
    let field = one.id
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
