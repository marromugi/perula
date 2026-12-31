import Kept
import Posters
import SwiftUI

/// The name of a pocket and its largest number, straight on the picture. Each is changed where it stands.
struct PocketHead: View {
  let pocket: Pocket
  let poster: Poster
  let still: Still
  let inside: Still.Inside
  @Binding var isLaying: Bool
  let act: (Still.Tile.Act) -> Void
  let rename: (Still.Place, String) -> Void
  let paint: (Pocket) -> Void
  let back: () -> Void
  let close: () -> Void
  private enum Changing { case name, day }
  @State private var changing: Changing?
  @State private var name = ""
  @State private var isDeleting = false
  @State private var dictation = Dictation()
  @FocusState private var isTyping: Bool
  @Environment(\.colorScheme) private var scheme

  private var project: Project? {
    if case .project(let id) = still.place { still.projects.project(id) } else { nil }
  }

  private var book: Notebook? { inside.book }

  var body: some View {
    VStack(alignment: .leading, spacing: 3) {
      bar
      title
      if let day = inside.day {
        VStack(alignment: .leading, spacing: 12) {
          DayFigure(day: day.date, left: day.left) { turn(to: .day) }
          if changing == .day { calendar(day.date) }
        }
      } else if let book, book.isMonthly {
        month
      } else if let total = inside.total {
        VStack(alignment: .leading, spacing: 2) {
          Text(.partTotal).font(.subheadline.weight(.semibold))
          Text(total).font(.system(size: 42, weight: .bold)).monospacedDigit().lineLimit(1)
            .minimumScaleFactor(0.4)
        }.accessibilityElement(children: .combine)
      }
    }
    .padding(.horizontal, 10)
    .foregroundStyle(Color(poster.ink(isDark: scheme == .dark)))
    .animation(.smooth(duration: 0.3), value: changing)
    .onChange(of: isTyping) { if !isTyping, changing == .name { finish() } }
    .onDisappear(perform: finish)
    .confirmationDialog(
      .deleteAsk(pocket.name), isPresented: $isDeleting, titleVisibility: .visible
    ) {
      if let book {
        Button(.notebookDeleteDo, role: .destructive) {
          still.books.remove(book)
        }
      } else {
        Button(.actionDelete, role: .destructive) {
          if let project { still.projects.remove(project) }
        }
      }
    } message: {
      if let book {
        Text(.notebookDeleteNote(still.books.entries(book).count))
      } else {
        Text(.projectDeleteNote)
      }
    }
  }

  /// What was spent in a month, or on what is looked for.
  private var month: some View {
    VStack(alignment: .leading, spacing: 2) {
      if still.sought.allSatisfy(\.isWhitespace) {
        HStack(spacing: 4) {
          Button(.monthPrevious, systemImage: "chevron.left") { step(-1) }
            .frame(width: 44, height: 44).padding(.leading, -14)
          Text(still.month.formatted(.dateTime.year().month())).font(.headline)
          let isLast = Calendar.current.isDate(still.month, equalTo: .now, toGranularity: .month)
          Button(.monthNext, systemImage: "chevron.right") { step(1) }
            .frame(width: 44, height: 44).disabled(isLast).opacity(isLast ? 0.4 : 1)
        }.labelStyle(.iconOnly).buttonStyle(.plain).padding(.vertical, -9)
      } else {
        Text(.notebookFound(inside.entries.count)).font(.headline)
      }
      Text(inside.total ?? String(localized: .notebookNoRecords))
        .font(.system(size: 42, weight: .bold)).monospacedDigit().lineLimit(1)
        .minimumScaleFactor(0.4)
    }
  }
  private func step(_ by: Int) {
    still.month = Calendar.current.date(byAdding: .month, value: by, to: still.month) ?? still.month
  }

  private var bar: some View {
    HStack(spacing: 8) {
      round(.actionBack, "chevron.left") {
        finish(); back()
      }
      Spacer()
      if changing != nil {
        Button(.pocketChanged, action: finish).font(.body.weight(.semibold))
          .padding(.horizontal, 18).frame(minHeight: 44).contentShape(.capsule)
          .glassEffect(.regular.interactive(), in: .capsule)
      } else {
        if let who = inside.who, !isLaying { audience(who) }
        Menu {
          more
        } label: {
          Image(systemName: "ellipsis").font(.body.weight(.medium)).frame(width: 44, height: 44)
            .contentShape(.circle)
        }.accessibilityLabel(.pocketMore).accessibilityIdentifier("pocketMore")
          .glassEffect(.regular, in: .circle)
        round(.talkPutAway, "chevron.down", close)
      }
    }.buttonStyle(.plain)
  }
  /// Who sees it, by their faces. What they may do with it is said to those who can't see the faces.
  private func audience(_ who: Still.Tile) -> some View {
    let faces = UUID(uuidString: pocket.id).map { Sharing.shared.faces(of: $0) } ?? []
    return Button {
      if let does = who.act { act(does) }
    } label: {
      HStack(spacing: -8) {
        if faces.isEmpty {
          Image(systemName: "lock").font(.body.weight(.medium))
        } else {
          ForEach(faces.prefix(3), id: \.self) { Initial(name: $0, size: 28) }
        }
      }.padding(.horizontal, 8).frame(minWidth: 44, minHeight: 44).contentShape(.capsule)
    }
    .accessibilityElement(children: .ignore).accessibilityAddTraits(.isButton)
    .accessibilityLabel(who.title).accessibilityValue(who.note)
    .accessibilityIdentifier("audience")
    .glassEffect(.regular.interactive(), in: .capsule)
  }
  private func round(
    _ title: LocalizedStringResource, _ symbol: String, _ press: @escaping () -> Void
  ) -> some View {
    Button(title, systemImage: symbol, action: press).labelStyle(.iconOnly)
      .font(.body.weight(.medium)).frame(width: 44, height: 44).contentShape(.circle)
      .glassEffect(.regular.interactive(), in: .circle)
  }

  @ViewBuilder private var title: some View {
    VStack(alignment: .leading, spacing: 4) {
      if changing == .name {
        HStack(spacing: 4) {
          TextField(.fieldName, text: $name).focused($isTyping).submitLabel(.done)
            .font(.title.bold()).onSubmit(finish).accessibilityIdentifier("name")
            .onAppear { isTyping = true }
          DictationButton(dictation: dictation, words: $name).font(.title3.weight(.medium))
        }
        .overlay(alignment: .bottom) { Rectangle().frame(height: 2).opacity(0.5) }
      } else {
        Button {
          name = pocket.name
          turn(to: .name)
        } label: {
          ViewThatFits(in: .horizontal) {
            Text(pocket.name).font(.title2.bold()).lineLimit(1)
            Text(pocket.name).font(.headline).lineLimit(2).multilineTextAlignment(.leading)
          }.contentShape(Rectangle().inset(by: -8))
        }.buttonStyle(.plain).accessibilityIdentifier("name").accessibilityHint(.stayRename)
          .accessibilityAddTraits(.isHeader)
      }
      if let whose = still.whose { Text(whose).font(.subheadline.weight(.medium)) }
    }
  }

  private func calendar(_ day: Date) -> some View {
    VStack(alignment: .leading, spacing: 0) {
      DatePicker(
        String(localized: .projectDay),
        selection: Binding {
          day
        } set: {
          set($0)
        }, displayedComponents: .date
      ).datePickerStyle(.graphical)
      Button(.pocketNoDay) {
        set(nil)
        finish()
      }.font(.body.weight(.semibold)).frame(minHeight: 44)
    }.foregroundStyle(.ink).tint(.ink).modifier(Sheeted())
      .transition(.opacity.combined(with: .offset(y: -8)))
  }

  @ViewBuilder private var more: some View {
    if project != nil, inside.day == nil {
      Button(.pocketAddDay, systemImage: "calendar") {
        set(Calendar.current.startOfDay(for: .now))
        turn(to: .day)
      }
    }
    if !inside.having.isEmpty {
      Button(.pocketLay, systemImage: "square.stack.3d.up") { isLaying = true }
    }
    Button(.pocketLook, systemImage: "paintpalette") { paint(pocket) }
    if let book {
      Button(.handedFields, systemImage: "list.bullet") { act(.open(.fields(book.id))) }
      Button(.notebookDelete, systemImage: "trash", role: .destructive) { isDeleting = true }
    }
    if let project {
      let kinds = still.projects.kinds(project.id).filter {
        $0.items.count > 1 && $0.name != Filed.memo
      }
      if !kinds.isEmpty {
        Section {
          ForEach(kinds, id: \.name) { kind in
            Button([Filed.title(kind.name), kind.items.count.formatted()].dotted) {
              act(.go(.kind(project.id, kind.name)))
            }
          }
        } header: {
          Text(.pocketByKind)
        }
      }
      if !still.projects.deeds(project.id).isEmpty {
        Button(.tileDeeds, systemImage: "clock.arrow.circlepath") {
          act(.go(.deeds(project.id)))
        }
      }
      Section {
        Button(project.isPutAway ? .projectResume : .projectPutAway, systemImage: "archivebox") {
          var new = project
          new.isPutAway.toggle()
          still.projects.put(new)
        }
        Button(.actionDelete, systemImage: "trash", role: .destructive) { isDeleting = true }
      }
    }
  }

  private func set(_ day: Date?) {
    guard var new = project else { return }
    new.day = day
    still.projects.put(new)
  }
  /// One is open at a time.
  private func turn(to new: Changing) {
    let isSame = changing == new
    finish()
    guard !isSame else { return }
    // What was just said would lie over what opens.
    still.forget()
    changing = new
  }
  private func finish() {
    let was = changing
    changing = nil
    isTyping = false
    guard was == .name else { return }
    let new = String(name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(30))
    if !new.isEmpty, new != pocket.name { rename(still.place, new) }
  }
}

/// A day, as large as it can be read from afar.
struct DayFigure: View {
  let day: Date
  var left: String?
  let press: () -> Void
  var body: some View {
    Button(action: press) {
      VStack(alignment: .leading, spacing: 2) {
        Text([day.formatted(.dateTime.weekday(.wide)), left].dotted)
          .font(.subheadline.weight(.semibold))
        Text(day.formatted(.dateTime.month().day())).font(.system(size: 42, weight: .bold))
          .monospacedDigit().lineLimit(1).minimumScaleFactor(0.5)
      }.contentShape(.rect)
    }.buttonStyle(.plain).accessibilityElement(children: .combine)
      .accessibilityHint(.projectDay).accessibilityIdentifier("day")
  }
}

extension Still.Inside {
  var total: String? {
    let all = Money.total(entries.compactMap { $0.entry.money($0.book) })
    return all.isEmpty ? nil : all.map(\.said).formatted(.list(type: .and, width: .narrow))
  }
}
