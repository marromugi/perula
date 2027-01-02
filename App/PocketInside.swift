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
  /// What is to be done is listed, where only how much is left shows.
  @State private var isListing = false
  /// As wide as an hour is written, so that what is planned begins at one line.
  @ScaledMetric(relativeTo: .footnote) private var hour = 40.0
  private var hours: Double {
    [.zeroToTwentyThree, .oneToTwentyFour].contains(Locale.current.hourCycle) ? hour : hour * 1.6
  }
  private var pockets: Pockets { .shared }

  var body: some View {
    let page = pockets.page(pocket)
    VStack(alignment: .leading, spacing: 28) {
      if let who = inside.who, !who.late.isEmpty, !isLaying { late(who.late) }
      if inside.having.isEmpty, page.isEmpty {
        Text(.pocketEmpty).font(.subheadline).lineSpacing(4).frame(
          maxWidth: .infinity, alignment: .leading
        )
        .modifier(Sheeted())
      }
      if isLaying {
        ForEach(page) { part in
          VStack(alignment: .leading, spacing: 8) {
            handles(part, page)
            show(part).disabled(true).frame(maxHeight: 150, alignment: .top)
              .clipShape(.rect(cornerRadius: 16))
          }.padding(8).background(.surface.opacity(0.5), in: .rect(cornerRadius: 20))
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
    case .all(let kind)?: show(kind, part)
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
      }.labelStyle(.iconOnly).foregroundStyle(.quiet).frame(width: 44, height: 44)
    }
  }
  @ViewBuilder private func show(_ kind: PocketPart, _ part: LaidPart) -> some View {
    VStack(alignment: .leading, spacing: 8) {
      // While it is laid, its name stands beside its handles.
      if !isLaying, let head = head(kind, part) {
        let total = kind == .total ? inside.total : nil
        HStack(alignment: .firstTextBaseline) {
          Text(head).accessibilityAddTraits(.isHeader)
          Spacer()
          if let total { Text(total).monospacedDigit() }
        }.font(.head).padding(.horizontal, 4)
      }
      switch kind {
      case .date: dates
      case .check: if isFigure(part) { left } else { todos }
      case .total: entries
      case .album:
        AlbumView(part: part, items: inside.things, still: still) { act(still.opening($0)) }
      case .notes: notes
      case .map: StopsMap(stops: inside.stops, way: nil)
      }
    }
  }
  private func isFigure(_ part: LaidPart) -> Bool {
    part.form == LaidPart.Form.figure.rawValue
  }
  /// Nothing where what is in it already says what it is.
  private func head(_ kind: PocketPart, _ part: LaidPart) -> LocalizedStringResource? {
    switch kind {
    case .date: return .headPlans
    case .check: return isFigure(part) ? nil : .todoTitle
    case .total:
      // A month and its total stand at the top of the page.
      if inside.book?.isMonthly == true { return nil }
      return inside.total == nil ? .headRecords : .headSpent
    case .album: return .headThings
    case .notes: return .kindMemo
    case .map: return .partMap
    }
  }

  // MARK: The parts

  private func late(_ notes: [String]) -> some View {
    VStack(alignment: .leading, spacing: 4) {
      ForEach(notes, id: \.self) {
        Label($0, systemImage: "clock").font(.footnote.weight(.semibold))
          .foregroundStyle(.deepOrange).padding(.horizontal, 12).padding(.vertical, 6)
          .background(.surface.opacity(0.9), in: .capsule)
      }
    }
  }
  private var dates: some View {
    let days = Daily.grouped(inside.plans) { $0.starts }
    return VStack(alignment: .leading, spacing: 0) {
      ForEach(days) { day in
        DayRows(day: day.id, isFirst: day.id == days.first?.id) {
          ForEach(day.things) { plan in
            Button {
              if let does = plan.act { act(does) }
            } label: {
              HStack(alignment: .firstTextBaseline, spacing: 12) {
                if let starts = plan.starts {
                  Text(starts, format: .dateTime.hour().minute()).font(.footnote)
                    .foregroundStyle(.quiet).monospacedDigit().lineLimit(1)
                    .frame(minWidth: hours, alignment: .leading)
                }
                VStack(alignment: .leading, spacing: 1) {
                  Text(plan.title).font(.subheadline.weight(.medium))
                  if !plan.note.isEmpty {
                    Text(plan.note).font(.footnote).foregroundStyle(.quiet)
                  }
                }.multilineTextAlignment(.leading)
              }.modifier(LineOfDay())
            }.buttonStyle(.plain)
          }
        }
      }
    }.modifier(Sheeted(vertical: 0))
  }
  private var left: some View {
    VStack(alignment: .leading, spacing: 8) {
      Button {
        withAnimation(.smooth) { isListing.toggle() }
      } label: {
        VStack(alignment: .leading, spacing: 4) {
          Text(.todoTitle).font(.footnote)
          Text(.todoLeft(inside.todos.count { !$0.isDone })).font(.title2.bold()).monospacedDigit()
        }.frame(maxWidth: .infinity, alignment: .leading).modifier(Sheeted())
          .contentShape(.rect)
      }.buttonStyle(.plain)
      if isListing { todos }
    }
  }
  private var todos: some View {
    VStack(spacing: 0) {
      ForEach(inside.todos) { todo in
        Button {
          if let does = todo.act { act(does) }
        } label: {
          HStack(spacing: 12) {
            Image(systemName: todo.isDone ? "checkmark.circle.fill" : "circle").font(.title3)
            Text(todo.title).font(.subheadline.weight(.medium)).strikethrough(todo.isDone)
              .multilineTextAlignment(.leading)
            Spacer(minLength: 0)
          }.frame(minHeight: 44).opacity(todo.isDone ? 0.5 : 1).contentShape(.rect)
        }.buttonStyle(.plain).accessibilityValue(todo.note)
          .accessibilityAddTraits(todo.isDone ? .isSelected : [])
      }
    }.modifier(Sheeted(vertical: 4))
  }
  private var entries: some View {
    let days = Daily.grouped(inside.entries) { $0.entry.day($0.book) }
    return LazyVStack(alignment: .leading, spacing: 0) {
      if let book = inside.book { records(book) }
      ForEach(days) { day in
        DayRows(day: day.id, isFirst: inside.book == nil && day.id == days.first?.id) {
          ForEach(day.things, id: \.entry.id) { entry, book in
            Button {
              act(.open(.entry(entry)))
            } label: {
              HStack(alignment: .firstTextBaseline, spacing: 12) {
                VStack(alignment: .leading, spacing: 1) {
                  Text(entry.title(book)).font(.subheadline.weight(.medium))
                  if let seers = still.seers(of: entry, book) {
                    Text(seers).font(.footnote).foregroundStyle(.quiet)
                  }
                }.multilineTextAlignment(.leading)
                Spacer(minLength: 0)
                if let money = entry.money(book) {
                  Text(money.said).font(.subheadline.weight(.semibold)).monospacedDigit()
                }
              }.modifier(LineOfDay())
            }.buttonStyle(.plain)
          }
        }
      }
    }.modifier(Sheeted(vertical: 0)).id(Self.records)
  }
  /// What stands above the records of a notebook: a way to find one, and to write one.
  @ViewBuilder private func records(_ book: Notebook) -> some View {
    @Bindable var still = still
    HStack(spacing: 8) {
      Image(systemName: "magnifyingglass").foregroundStyle(.quiet).accessibilityHidden(true)
      TextField(
        .actionSearch, text: $still.sought,
        prompt: Text(.actionSearch).foregroundStyle(.quiet)
      ).submitLabel(.search).autocorrectionDisabled()
        .focused($isSeeking).frame(minHeight: 44)
        .onChange(of: isSeeking) { Articles.shared.isWriting = isSeeking }
        .onDisappear { if isSeeking { Articles.shared.isWriting = false } }
      Button(.actionWrite, systemImage: "plus") {
        act(.open(.entry(Entry(notebook: book.id))))
      }.labelStyle(.iconOnly).font(.body.weight(.semibold)).frame(width: 44, height: 44)
        .contentShape(.rect).buttonStyle(.plain)
    }
    if inside.entries.isEmpty {
      Text(nothing(book))
        .font(.subheadline).foregroundStyle(.quiet).frame(minHeight: 44)
    }
  }
  /// Only a month may be empty, while there are records in others.
  private func nothing(_ book: Notebook) -> LocalizedStringResource {
    if !still.sought.allSatisfy(\.isWhitespace) { return .keptSearchNone }
    if !book.isMonthly || still.books.entries(book).isEmpty { return .notebookEmpty }
    let isNow = Calendar.current.isDate(still.month, equalTo: .now, toGranularity: .month)
    return isNow ? .notebookEmptyThisMonth : .notebookEmptyMonth
  }
  private var notes: some View {
    let days = Daily.grouped(inside.notes.sorted { $0.at > $1.at }) { $0.at }
    return VStack(alignment: .leading, spacing: 0) {
      ForEach(days) { day in
        DayRows(day: day.id, isFirst: day.id == days.first?.id) {
          ForEach(day.things) { note in
            Button {
              act(still.opening(note))
            } label: {
              Text(note.title).font(.subheadline).lineSpacing(4).multilineTextAlignment(.leading)
                .modifier(LineOfDay())
            }.buttonStyle(.plain)
          }
        }
      }
    }.modifier(Sheeted(vertical: 0))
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
      if !part.forms.isEmpty {
        Menu(.pocketPartForm(title), systemImage: "rectangle.3.group") {
          Picker(
            .pocketPartForm(title),
            selection: Binding {
              part.form
            } set: { form in
              lay { page in
                if let index = page.firstIndex(where: { $0.id == part.id }) {
                  page[index].form = form
                }
              }
            }
          ) {
            Text(.formOwn).tag(String?.none)
            ForEach(part.forms, id: \.form) { Text($0.title).tag(Optional($0.form.rawValue)) }
          }
        }.labelStyle(.iconOnly).frame(width: 44, height: 44)
      }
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
  /// The forms that all in it can be shown in alike.
  fileprivate var forms: [(form: Form, title: LocalizedStringResource)] {
    switch kind {
    case .all(.album)?:
      [
        (.picture, .formPicture), (.row, .formRow), (.text, .formText), (.figure, .formFigure),
        (.map, .formMap),
      ]
    case .all(.check)?: [(.figure, .formFigure)]
    default: []
    }
  }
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
  /// Pressed, its card is opened instead.
  var isOpening = false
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
            if let held, !isOpening {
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
      guard Filed.names.contains(name), let filed = item.filed, filed.kind != Filed.memo
      else {
        return nil
      }
      return (item.field(name), item.value(name))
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
    case .small: .subheadline.weight(.semibold)
    case .medium: .title3.bold()
    case .large: .title.bold()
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

/// The things of a pocket, each in the form it has, and those of one form together.
private struct AlbumView: View {
  let part: LaidPart
  let items: [KeptItem]
  let still: Still
  let open: (KeptItem) -> Void

  private struct Alike: Identifiable {
    let id: LaidPart.Form
    var things: [(item: KeptItem, standing: Standing)]
  }
  /// The form that the first of them has comes first.
  private var groups: [Alike] {
    zip(items, standings).reduce(into: []) { groups, thing in
      let form = thing.1.form
      if let index = groups.firstIndex(where: { $0.id == form }) {
        groups[index].things.append((thing.0, thing.1))
      } else {
        groups.append(Alike(id: form, things: [(thing.0, thing.1)]))
      }
    }
  }
  private var standings: [Standing] {
    let pictured = items.filter(still.hasPicture)
    guard let contents = Safekeeping.shared.keeper?.contents else {
      return items.map { still.hasPicture($0) ? .picture : .row(nil) }
    }
    return part.standings(
      of: items.map(\.id.uuidString), in: contents, pictured: Set(pictured.map(\.id.uuidString)),
      placed: Set(items.filter { !Still.stops([$0]).isEmpty }.map(\.id.uuidString)))
  }

  var body: some View {
    VStack(spacing: 8) {
      ForEach(groups) { group in
        let items = group.things.map(\.item)
        switch group.id {
        case .picture: pictures(items)
        case .map:
          StopsMap(stops: Still.stops(items), way: nil)
          rows(group.things)
        case .figure:
          LazyVGrid(columns: columns, spacing: 8) {
            ForEach(group.things, id: \.item.id) { figure($0.item, $0.standing) }
          }
        case .text: ForEach(group.things, id: \.item.id) { text($0.item, $0.standing) }
        case .row, .check: rows(group.things)
        }
      }
    }
  }
  private var isOneColumn: Bool { part.drawn != .medium }
  private var columns: [GridItem] {
    Array(repeating: GridItem(.flexible(), spacing: 8, alignment: .top), count: isOneColumn ? 1 : 2)
  }

  private func rows(_ things: [(item: KeptItem, standing: Standing)]) -> some View {
    LazyVStack(spacing: 0) {
      ForEach(things, id: \.item.id) { item, standing in
        let note = still.reading(item) ?? item.line
        Button {
          open(item)
        } label: {
          HStack(spacing: 12) {
            if still.hasPicture(item) {
              KeptPicture(kept: .shared, item: item).frame(width: 44, height: 44)
                .clipShape(.rect(cornerRadius: 12))
            }
            VStack(alignment: .leading, spacing: 2) {
              Text(item.title).font(.subheadline.weight(.medium)).lineLimit(2)
              if !note.isEmpty {
                Text(note).font(.footnote).foregroundStyle(.quiet).lineLimit(2)
              }
            }.multilineTextAlignment(.leading)
            Spacer(minLength: 0)
            if case .row(let money?) = standing {
              Text(money.said).font(.subheadline.weight(.semibold)).monospacedDigit()
            }
          }.padding(.vertical, 7).frame(minHeight: 44).contentShape(.rect)
        }.buttonStyle(.plain)
      }
    }.modifier(Sheeted(vertical: 4))
  }
  @ViewBuilder private func figure(_ item: KeptItem, _ standing: Standing) -> some View {
    if case .figure(let label) = standing {
      let card = item.id.uuidString
      ValueTile(
        part: LaidPart(id: "\(card) \(label)", card: card, label: label, part: LaidPart.value),
        isOpening: true, open: open)
    }
  }
  @ViewBuilder private func text(_ item: KeptItem, _ standing: Standing) -> some View {
    if case .text(let words) = standing {
      Button {
        open(item)
      } label: {
        VStack(alignment: .leading, spacing: 4) {
          Text(item.title).font(.subheadline.weight(.medium)).lineLimit(2)
          if words != item.title { Text(words).font(.subheadline).lineSpacing(5).lineLimit(4) }
        }.multilineTextAlignment(.leading).padding(.vertical, 6)
          .frame(maxWidth: .infinity, alignment: .leading).modifier(Sheeted())
          .contentShape(.rect)
      }.buttonStyle(.plain)
    }
  }

  // MARK: Pictures side by side

  /// Each as high as it is. What it is called stands at its foot, and where it is from at its head.
  private func pictures(_ items: [KeptItem]) -> some View {
    let columns = Album.columns(items.map(height), isOneColumn ? 1 : 2)
    return HStack(alignment: .top, spacing: 8) {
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
  private func height(_ item: KeptItem) -> Double {
    170 * min(max(item.shape ?? 1, 0.75), 1.45)
  }
  private func face(_ item: KeptItem) -> some View {
    ZStack(alignment: .bottomLeading) {
      // A picture that is not here yet lets through what lies behind it.
      Color.surface.opacity(0.92)
      KeptPicture(kept: .shared, item: item)
      LinearGradient(
        colors: [.clear, .black.opacity(0.7)], startPoint: .center, endPoint: .bottom)
      VStack(alignment: .leading, spacing: 2) {
        Text(item.title).font(.subheadline.weight(.semibold)).lineLimit(2)
        if let note = still.reading(item) { Text(note).font(.footnote).opacity(0.85) }
      }.multilineTextAlignment(.leading).padding(14)
        .foregroundStyle(.white)
    }
    .frame(height: height(item)).frame(maxWidth: .infinity)
    .overlay(alignment: .topTrailing) {
      if let host = item.link?.host() { SourceMark(host: host).padding(8) }
    }
    .clipShape(.rect(cornerRadius: 16)).contentShape(.rect(cornerRadius: 16))
    // The foot of a picture is as dark as a dark page.
    .overlay { RoundedRectangle(cornerRadius: 16).stroke(.quiet.opacity(0.3), lineWidth: 0.5) }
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
