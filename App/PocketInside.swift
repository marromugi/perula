import Kept
import SwiftUI

/// What lies in a pocket, each kind of it in its own form, in the order the person laid them.
struct PocketInside: View {
  /// Where the records of a notebook lie, to scroll to.
  static let records = "records"
  let inside: Still.Inside
  let pocket: Pocket
  let still: Still
  @Binding var isLaying: Bool
  let act: (Still.Tile.Act) -> Void
  /// Changes when something was changed over it.
  var turn = 0
  /// Says what a button of a laid screen says.
  let say: (String) -> Void
  /// Takes back the last change of how it is laid.
  @State private var before: (() -> Bool)?
  /// The words that a notebook is searched for are being written.
  @FocusState private var isSeeking: Bool
  private var pockets: Pockets { .shared }

  var body: some View {
    let page = pockets.page(pocket)
    VStack(alignment: .leading, spacing: 20) {
      if let who = inside.who, !isLaying { audience(who) }
      if inside.having.isEmpty, page.isEmpty {
        Text(.pocketEmpty).lineSpacing(4).frame(maxWidth: .infinity, alignment: .leading)
          .modifier(Sheeted())
      }
      if isLaying {
        ForEach(page) { part in
          VStack(alignment: .leading, spacing: 8) {
            handles(part, page)
            show(part).disabled(true).frame(maxHeight: 150, alignment: .top)
              .clipShape(.rect(cornerRadius: 22))
          }.padding(8).background(.surface.opacity(0.5), in: .rect(cornerRadius: 28))
        }
        laying
      } else {
        ForEach(page.rows.map(Row.init)) { row in
          HStack(alignment: .top, spacing: 8) {
            ForEach(row.parts) { show($0).frame(maxWidth: .infinity, alignment: .leading) }
            if row.parts.count == 1, row.parts[0].drawn == .small {
              Color.clear.frame(maxWidth: .infinity, maxHeight: 0)
            }
          }
        }
      }
    }
    .animation(.spring(duration: 0.45, bounce: 0.12), value: page)
    .animation(.smooth, value: isLaying)
    .onChange(of: isLaying) { before = nil }
  }
  private struct Row: Identifiable {
    let parts: [LaidPart]
    var id: String { parts.map(\.id).joined(separator: " ") }
  }

  @ViewBuilder private func show(_ part: LaidPart) -> some View {
    switch part.kind {
    case .all(let kind)?: show(kind, part.drawn)
    case .screen(let id)?:
      if let screen = pockets.screens(pocket).first(where: { $0.id == id }) {
        VStack(alignment: .leading, spacing: 0) {
          LaidScreen(pocket: pocket, screen: screen, turn: turn, say: say)
          if !isLaying { change(screen, part) }
        }.modifier(Sheeted())
      }
    case .value?: ValueTile(part: part) { act(still.opening($0)) }
    case nil: EmptyView()
    }
  }
  private func change(_ screen: PocketScreen, _ part: LaidPart) -> some View {
    HStack {
      Spacer()
      Menu(.screenChange, systemImage: "ellipsis") {
        if part.id != pockets.page(pocket).first?.id {
          Button(.screenUp, systemImage: "arrow.up") { lay { $0.raise(part.id) } }
        }
        Button(.screenTakeOff, systemImage: "minus.circle", role: .destructive) {
          lay { $0.removeAll { $0.id == part.id } }
        }
      }.labelStyle(.iconOnly).foregroundStyle(.secondary).frame(width: 44, height: 44)
    }
  }
  @ViewBuilder private func show(_ part: PocketPart, _ size: LaidPart.Size) -> some View {
    switch part {
    case .date: dates
    case .check: todos
    case .total: entries
    case .album:
      AlbumView(items: inside.things, still: still, isOneColumn: size != .medium) {
        act(still.opening($0))
      }
    case .notes: notes
    case .map: StopsMap(stops: inside.stops, way: nil)
    }
  }

  // MARK: The parts

  private func audience(_ who: Still.Tile) -> some View {
    VStack(alignment: .leading, spacing: 4) {
      Button {
        if let does = who.act { act(does) }
      } label: {
        HStack(spacing: 8) {
          let faces = UUID(uuidString: pocket.id).map { Sharing.shared.faces(of: $0) } ?? []
          if !faces.isEmpty {
            HStack(spacing: -6) {
              ForEach(faces.prefix(3), id: \.self) { Initial(name: $0, size: 26) }
            }
          }
          VStack(alignment: .leading, spacing: 1) {
            Text(who.title).font(.subheadline.weight(.semibold))
            if !faces.isEmpty { Text(who.note).font(.caption) }
          }.multilineTextAlignment(.leading)
        }.padding(.horizontal, 14).padding(.vertical, 6).frame(minHeight: 44)
      }.buttonStyle(.plain).accessibilityIdentifier("audience")
        .glassEffect(.regular.tint(.surface.opacity(0.72)).interactive(), in: .capsule)
      ForEach(who.late, id: \.self) {
        Label($0, systemImage: "clock").font(.footnote.weight(.semibold))
          .foregroundStyle(.deepOrange).padding(.horizontal, 12).padding(.vertical, 6)
          .background(.surface.opacity(0.9), in: .capsule)
      }
    }
  }
  private var dates: some View {
    VStack(alignment: .leading, spacing: 12) {
      ForEach(inside.plans) { plan in
        Button {
          if let does = plan.act { act(does) }
        } label: {
          VStack(alignment: .leading, spacing: 2) {
            Text(plan.title).font(.body.weight(.semibold))
            Text(plan.note).font(.footnote).foregroundStyle(.secondary)
          }.frame(maxWidth: .infinity, minHeight: 44, alignment: .leading).contentShape(.rect)
        }.buttonStyle(.plain)
      }
    }.multilineTextAlignment(.leading).modifier(Sheeted())
  }
  private var todos: some View {
    VStack(spacing: 0) {
      ForEach(inside.todos) { todo in
        Button {
          if let does = todo.act { act(does) }
        } label: {
          HStack(spacing: 12) {
            Image(systemName: todo.isDone ? "checkmark.circle.fill" : "circle").font(.title2)
            Text(todo.title).font(.body.weight(.semibold)).strikethrough(todo.isDone)
              .multilineTextAlignment(.leading)
            Spacer(minLength: 0)
          }.frame(minHeight: 52).opacity(todo.isDone ? 0.5 : 1).contentShape(.rect)
        }.buttonStyle(.plain).accessibilityValue(todo.note)
          .accessibilityAddTraits(todo.isDone ? .isSelected : [])
      }
    }.modifier(Sheeted())
  }
  private var entries: some View {
    LazyVStack(alignment: .leading, spacing: 0) {
      if let book = inside.book { records(book) }
      // Without a day, the total is the large number above.
      if inside.day != nil, let total = inside.total {
        Text(total).font(.title.bold()).monospacedDigit().minimumScaleFactor(0.5).lineLimit(1)
          .padding(.vertical, 6)
      }
      ForEach(inside.entries, id: \.entry.id) { entry, book in
        Button {
          act(.open(.entry(entry)))
        } label: {
          HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
              Text(entry.title(book)).font(.body.weight(.semibold))
              Text(
                [KeptItem.say(entry.day(book), false), still.seers(of: entry, book)].dotted
              ).font(.footnote).foregroundStyle(.secondary)
            }.multilineTextAlignment(.leading)
            Spacer(minLength: 0)
            if let money = entry.money(book) { Text(money.said).monospacedDigit() }
          }.frame(minHeight: 56).contentShape(.rect)
        }.buttonStyle(.plain)
      }
    }.modifier(Sheeted()).id(Self.records)
  }
  /// What stands above the records of a notebook: a way to find one, and to write one.
  @ViewBuilder private func records(_ book: Notebook) -> some View {
    @Bindable var still = still
    HStack(spacing: 8) {
      Image(systemName: "magnifyingglass").foregroundStyle(.secondary).accessibilityHidden(true)
      TextField(.actionSearch, text: $still.sought).submitLabel(.search).autocorrectionDisabled()
        .focused($isSeeking).frame(minHeight: 44)
        .onChange(of: isSeeking) { Articles.shared.isWriting = isSeeking }
        .onDisappear { if isSeeking { Articles.shared.isWriting = false } }
      Button(.actionWrite, systemImage: "plus") {
        act(.open(.entry(Entry(notebook: book.id))))
      }.labelStyle(.iconOnly).font(.body.weight(.semibold)).frame(width: 44, height: 44)
        .contentShape(.rect).buttonStyle(.plain)
    }
    if inside.entries.isEmpty {
      Text(still.sought.allSatisfy(\.isWhitespace) ? .notebookEmpty : .keptSearchNone)
        .foregroundStyle(.secondary).frame(minHeight: 44)
    }
  }
  private var notes: some View {
    VStack(spacing: 8) {
      ForEach(inside.notes) { note in
        Button {
          act(still.opening(note))
        } label: {
          VStack(alignment: .leading, spacing: 4) {
            Text(note.title).lineSpacing(5).multilineTextAlignment(.leading)
            Text(note.at.formatted(.dateTime.month().day())).font(.footnote)
              .foregroundStyle(.secondary)
          }.frame(maxWidth: .infinity, alignment: .leading).modifier(Sheeted())
        }.buttonStyle(.plain)
      }
    }
  }

  // MARK: Laying them

  private func lay(_ make: (inout [LaidPart]) -> Void) {
    var page = pockets.page(pocket)
    make(&page)
    before = pockets.lay(page, in: pocket)
  }
  private func handles(_ part: LaidPart, _ page: [LaidPart]) -> some View {
    let title = part.title
    return HStack(spacing: 0) {
      Text(title).font(.subheadline.weight(.semibold)).padding(.leading, 10)
      Spacer()
      Menu(.pocketPartSize(title), systemImage: "arrow.up.left.and.arrow.down.right") {
        Picker(
          .pocketPartSize(title),
          selection: Binding {
            part.drawn
          } set: { size in
            lay { page in
              if let index = page.firstIndex(where: { $0.id == part.id }) {
                page[index].size = size.rawValue
              }
            }
          }
        ) {
          Text(.sizeSmall).tag(LaidPart.Size.small)
          Text(.sizeMedium).tag(LaidPart.Size.medium)
          Text(.sizeLarge).tag(LaidPart.Size.large)
        }
      }.labelStyle(.iconOnly).frame(width: 44, height: 44)
      if part.id != page.first?.id {
        Button(.pocketPartUp(title), systemImage: "arrow.up") { lay { $0.raise(part.id) } }
          .labelStyle(.iconOnly).frame(width: 44, height: 44)
      }
      Button(.pocketPartOff(title), systemImage: "minus.circle.fill") {
        lay { $0.removeAll { $0.id == part.id } }
      }.labelStyle(.iconOnly).font(.title3).frame(width: 44, height: 44)
    }
  }
  private var laying: some View {
    VStack(alignment: .leading, spacing: 16) {
      Flow(gap: 8) {
        ForEach(pockets.more(pocket), id: \.self) { part in
          Button(part.title, systemImage: "plus") { lay { $0.append(LaidPart(part)) } }
            .buttonStyle(Choice(isSmall: true))
        }
        if let before {
          Button(.actionUndo, systemImage: "arrow.uturn.backward") {
            _ = before()
            self.before = nil
          }.buttonStyle(Choice(isSmall: true))
        }
      }
      Button(.pocketLaid) { isLaying = false }.buttonStyle(Pill(isFilled: true))
    }
  }
}

extension [LaidPart] {
  fileprivate mutating func raise(_ id: LaidPart.ID) {
    guard let index = firstIndex(where: { $0.id == id }), index > 0 else { return }
    swapAt(index, index - 1)
  }
}

extension LaidPart {
  fileprivate var title: String {
    switch kind {
    case .all(let part)?: part.title
    case .value?:
      Safekeeping.shared.keeper.flatMap { value(in: $0.contents) }.map { Worth.title($0.name) }
        ?? ""
    case .screen?, nil: String(localized: .partScreen)
    }
  }
}

/// One value of one card, as it is by now. Pressed, it is changed where it stands.
private struct ValueTile: View {
  let part: LaidPart
  let open: (KeptItem) -> Void
  @State private var draft: Kept.Value?
  @State private var isChanging = false
  var body: some View {
    if let card = part.card,
      let found = Safekeeping.shared.keeper.flatMap({ part.value(in: $0.contents) })
    {
      let behind = Behind(card), held = held(behind, found.name)
      Group {
        if isChanging, let held {
          VStack(alignment: .trailing, spacing: 8) {
            ValueEditor(field: held.field, value: $draft)
            Button(.pocketChanged) { finish(behind, held) }.font(.body.weight(.semibold))
              .frame(minHeight: 44)
          }.onDisappear { finish(behind, held) }
        } else {
          Button {
            if let held {
              (draft, isChanging, Articles.shared.isWriting) = (held.value, true, true)
            } else if case .kept(let item)? = behind {
              open(item)
            }
          } label: {
            VStack(alignment: .leading, spacing: 4) {
              Text([behind?.title, Worth.title(found.name)].dotted).font(.footnote)
              Text(said(found)).font(font).monospacedDigit()
            }.multilineTextAlignment(.leading).padding(.vertical, 8)
              .frame(maxWidth: .infinity, alignment: .leading).contentShape(.rect)
          }.buttonStyle(.plain).accessibilityIdentifier("value")
        }
      }.modifier(Sheeted())
    }
  }

  /// What the person can change here: what is known of a thing, or a field of a record.
  private func held(_ behind: Behind?, _ name: String) -> (field: Field, value: Kept.Value?)? {
    switch behind {
    case .kept(let item)?:
      guard Filed.names.contains(name), let filed = item.filed, filed.kind != Filed.memo else {
        return nil
      }
      let fact = filed.facts.first { $0.name == name }
      let isDay = name == Filed.when && fact.map { KeptItem.day($0.text) != nil } ?? true
      return (
        Field(name: Filed.title(name), type: isDay ? .moment : .text),
        fact.map { Value(text: $0.text, source: .said) }
      )
    case .entry(let entry, let book)?:
      return book.shown.first { $0.name == name }.map { ($0, entry.values[$0.id]) }
    default: return nil
    }
  }
  private func finish(_ behind: Behind?, _ held: (field: Field, value: Kept.Value?)) {
    guard isChanging else { return }
    (isChanging, Articles.shared.isWriting) = (false, false)
    guard draft?.text != held.value?.text, let label = part.label else { return }
    switch behind {
    case .kept(let item)?:
      guard let name = Filed.names.first(where: { Filed.title($0) == held.field.name }) else {
        return
      }
      Bag.shared.alter(item.id) {
        $0.take(
          CardEdits.Change(id: label, fields: [name: draft.map { .words($0.text) } ?? .nothing]))
      }
    case .entry(let entry, _)?:
      // As it is by now: someone else may have changed the rest.
      guard var now = Notebooks.shared.entry(entry.id) else { return }
      now.values[held.field.id] = draft
      Notebooks.shared.put(now)
    default: return
    }
  }

  private func said(_ found: (name: String, worth: Worth)) -> String {
    if case .card(let id) = found.worth { return Behind(id)?.title ?? "" }
    return found.worth.said(as: found.name)
  }
  private var font: Font {
    switch part.drawn {
    case .small: .headline
    case .medium: .title2.bold()
    case .large: .largeTitle.bold()
    }
  }
}

extension PocketPart {
  var title: String {
    switch self {
    case .date: String(localized: .partDate)
    case .check: String(localized: .todoTitle)
    case .total: String(localized: .partTotal)
    case .album: String(localized: .partAlbum)
    case .notes: String(localized: .kindMemo)
    case .map: String(localized: .partMap)
    }
  }
}

/// Pictures side by side, each as high as it is. What it is called stands at its foot, and where it is from at its head.
private struct AlbumView: View {
  let items: [KeptItem]
  let still: Still
  let isOneColumn: Bool
  let open: (KeptItem) -> Void

  private func height(_ item: KeptItem) -> Double {
    guard still.hasPicture(item) else { return 112 }
    return 170 * min(max(item.shape ?? 1, 0.75), 1.45)
  }
  var body: some View {
    let columns = Album.columns(items.map(height), isOneColumn ? 1 : 2)
    HStack(alignment: .top, spacing: 8) {
      ForEach(columns.indices, id: \.self) { column in
        LazyVStack(spacing: 8) {
          ForEach(columns[column], id: \.self) { index in
            Button {
              open(items[index])
            } label: {
              face(items[index])
            }.buttonStyle(Sinks())
          }
        }.frame(maxWidth: .infinity)
      }
    }
  }
  private func face(_ item: KeptItem) -> some View {
    let isPicture = still.hasPicture(item)
    return ZStack(alignment: .bottomLeading) {
      // A picture that is not here yet lets through what lies behind it.
      Color.surface.opacity(0.92)
      if isPicture {
        KeptPicture(kept: .shared, item: item)
        LinearGradient(
          colors: [.clear, .black.opacity(0.7)], startPoint: .center, endPoint: .bottom)
      }
      VStack(alignment: .leading, spacing: 2) {
        Text(item.title).font(.subheadline.weight(.semibold)).lineLimit(isPicture ? 2 : 3)
        if let note = still.reading(item) { Text(note).font(.caption).opacity(0.8) }
      }.multilineTextAlignment(.leading).padding(14)
        .foregroundStyle(isPicture ? Color.white : .ink)
    }
    .frame(height: height(item)).frame(maxWidth: .infinity)
    .overlay(alignment: .topTrailing) {
      if let host = item.link?.host() { SourceMark(host: host).padding(8) }
    }
    .clipShape(.rect(cornerRadius: 24)).contentShape(.rect(cornerRadius: 24))
    .accessibilityElement(children: .combine)
  }
}

/// Where a thing was found.
struct SourceMark: View {
  let host: String
  private var site: String { host.replacing(/^(www|m)\./, with: "") }
  var body: some View {
    Group {
      if site.hasSuffix("instagram.com") {
        ZStack {
          RoundedRectangle(cornerRadius: 4.5).stroke(lineWidth: 1.8).frame(width: 15, height: 15)
          Circle().stroke(lineWidth: 1.8).frame(width: 6.5, height: 6.5)
          Circle().frame(width: 2, height: 2).offset(x: 4.2, y: -4.2)
        }.foregroundStyle(Color.both(0xC13584, 0xC13584))
      } else {
        Text(site.prefix(1).uppercased()).font(.system(size: 14, weight: .bold))
          .foregroundStyle(Color.both(0x3A1A1C, 0x3A1A1C))
      }
    }
    .frame(width: 28, height: 28).background(.white.opacity(0.92), in: .circle)
    .accessibilityElement().accessibilityLabel(site)
  }
}
