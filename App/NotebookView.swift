import Assistant
import Kept
import SwiftUI

extension FieldType {
  var title: String {
    switch self {
    case .text: String(localized: .fieldText);
    case .number: String(localized: .fieldNumber);
    case .money: String(localized: .fieldMoney);
    case .moment: String(localized: .factWhen);
    case .place: String(localized: .factPlace);
    case .person: String(localized: .fieldPerson)
    }
  }
}

func said(_ field: Field, _ value: Value) -> String {
  switch field.type {
  case .money: Money(value.text)?.said ?? value.text
  case .moment: KeptItem.day(value.text).map { KeptItem.say($0.date, $0.hasTime) } ?? value.text
  case .text, .number, .place, .person: value.text
  }
}

struct FieldLine: View {
  let field: Field, value: Value
  var body: some View {
    HStack(alignment: .firstTextBaseline) {
      Text(field.name).font(.subheadline).foregroundStyle(.secondary)
      Spacer(minLength: 20)
      Text(said(field, value)).font(.headline).multilineTextAlignment(.trailing)
    }.accessibilityElement(children: .combine)
  }
}

/// One value, changed where it stands. What the person changes is their word from then on.
struct ValueEditor: View {
  let field: Field
  @Binding var value: Value?
  var doubt: String?
  @State private var typed = ""
  @State private var currency = "JPY"

  var body: some View {
    VStack(alignment: .leading, spacing: 6) {
      HStack(spacing: 8) {
        Text(field.name).font(.subheadline).foregroundStyle(.secondary).fixedSize()
        if value?.source == .guessed {
          Text(.fieldGuess).font(.caption2.weight(.semibold)).padding(.horizontal, 7).padding(
            .vertical, 2
          )
          .overlay { Capsule().stroke(.secondary) }.foregroundStyle(.secondary)
        }
        Spacer(minLength: 0)
        editor
      }
      if let doubt {
        Label(doubt, systemImage: "exclamationmark.triangle.fill").font(.footnote.weight(.semibold))
          .foregroundStyle(.orange)
      }
      Divider()
    }
    .onAppear(perform: show)
  }

  @ViewBuilder private var editor: some View {
    switch field.type {
    case .moment:
      if let day = value.flatMap({ KeptItem.day($0.text) }) {
        DatePicker(
          field.name,
          selection: Binding {
            day.date
          } set: {
            value = Value(text: Self.write($0, day.hasTime), source: .said)
          }, displayedComponents: day.hasTime ? [.date, .hourAndMinute] : [.date]
        ).labelsHidden().fixedSize()
        Menu(.fieldTime, systemImage: "ellipsis") {
          Button(
            day.hasTime ? String(localized: .fieldTimeRemove) : String(localized: .fieldTimeAdd)
          ) {
            value = Value(text: Self.write(day.date, !day.hasTime), source: .said)
          }
          Button(.fieldClear, role: .destructive) { value = nil }
        }.labelStyle(.iconOnly).frame(width: 30, height: 34)
      } else {
        Button(.fieldNow) { value = Value(text: Self.write(.now, true), source: .said) }.font(
          .subheadline.weight(.semibold))
      }
    case .money:
      TextField(.fieldAmount, text: $typed).keyboardType(.decimalPad).multilineTextAlignment(
        .trailing
      )
      .font(.headline).onChange(of: typed) { change() }
      Menu(currency) {
        ForEach(["JPY", "USD", "EUR", "GBP", "KRW", "TWD", "CNY", "THB"], id: \.self) { code in
          Button(code) {
            currency = code; change()
          }
        }
      }.font(.subheadline.weight(.semibold))
    case .number:
      TextField(.fieldNumber, text: $typed).keyboardType(.decimalPad).multilineTextAlignment(
        .trailing
      ).font(
        .headline
      ).onChange(of: typed) { change() }
    case .text, .place, .person:
      TextField(.fieldEmpty, text: $typed, axis: .vertical).multilineTextAlignment(.trailing).font(
        .headline
      ).onChange(of: typed) { change() }
    }
  }

  private func show() {
    guard let value else { return }
    if field.type == .money, let money = Money(value.text) {
      (typed, currency) = ("\(money.amount)", money.currency)
    } else {
      typed = value.text
    }
  }
  private func change() {
    let plain = typed.trimmingCharacters(in: .whitespacesAndNewlines)
    let text: String? =
      switch field.type {
      case .money: Decimal(string: Self.digits(plain)).map { "\($0) \(currency)" }
      case .number: Decimal(string: Self.digits(plain)).map { "\($0)" }
      default: plain.isEmpty ? nil : plain
      }
    if let text, value?.says(text, field.type) == true { return }
    value = text.map { Value(text: $0, source: .said) }
  }
  private static func digits(_ text: String) -> String {
    (text.applyingTransform(.fullwidthToHalfwidth, reverse: false) ?? text).filter {
      $0.isNumber || $0 == "." || $0 == "-"
    }
  }
  static func write(_ date: Date, _ hasTime: Bool) -> String {
    let c = Calendar(identifier: .gregorian).dateComponents(
      [.year, .month, .day, .hour, .minute], from: date)
    let day = String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    return hasTime ? day + String(format: "T%02d:%02d", c.hour ?? 0, c.minute ?? 0) : day
  }
}

/// Fields are added and put away, never taken from what is already written.
struct FieldsEditor: View {
  @Binding var book: Notebook
  @State private var name = ""
  @State private var type = FieldType.text
  /// What a sum is made of can't be put away.
  private func isFixed(_ field: Field) -> Bool {
    book.isMoney
      && (field.id == book.fields.first { $0.type == .money }?.id
        || field.id == book.fields.first { $0.type == .moment }?.id)
  }
  private var isTaken: Bool {
    book.fields.contains { $0.name == name.trimmingCharacters(in: .whitespaces) }
  }

  var body: some View {
    Text(.fieldsTitle(book.name)).font(.system(size: 28, weight: .bold))
    ForEach($book.fields) { $field in
      Toggle(
        isOn: Binding {
          !field.isHidden
        } set: {
          field.isHidden = !$0
        }
      ) {
        VStack(alignment: .leading, spacing: 2) {
          Text(field.name).font(.headline);
          Text(
            isFixed(field) ? String(localized: .fieldsNeeded(field.type.title)) : field.type.title
          ).font(
            .footnote
          ).foregroundStyle(.secondary)
        }
      }.tint(.green).disabled(isFixed(field))
    }
    Text(.fieldsNote).font(.footnote).foregroundStyle(.secondary)
    HStack(spacing: 12) {
      TextField(.fieldsName, text: $name).padding(.horizontal, 18).frame(height: 48).overlay {
        Capsule().stroke(.ink, lineWidth: 1.5)
      }
      Menu(type.title) {
        ForEach(FieldType.allCases, id: \.self) { each in Button(each.title) { type = each } }
      }.font(.headline)
      Button(.actionAdd) {
        book.fields.append(
          Field(name: String(name.trimmingCharacters(in: .whitespaces).prefix(30)), type: type));
        name = ""
      }.font(.headline).disabled(
        name.trimmingCharacters(in: .whitespaces).isEmpty || isTaken || book.fields.count >= 20)
    }
    if isTaken { Text(.fieldsSameName).font(.footnote).foregroundStyle(.secondary) }
  }
}

struct NotebookView: View {
  let id: Notebook.ID
  /// Says what a button of a laid screen says.
  var say: (String) -> Void = { _ in }
  @State private var books = Notebooks.shared
  @State private var month = Date.now
  @State private var words = ""
  @State private var opened: Entry?
  @State private var isChanging = false
  @State private var isDeleting = false
  @State private var isSharing = false
  @State private var isMeeting = false
  @State private var isMeetingNext = false
  @State private var passing: (words: String, undo: () -> Void)?
  let sharing = Sharing.shared
  @Environment(\.dismiss) private var dismiss

  var body: some View {
    NavigationStack {
      ScrollView {
        if let book = books.book(id) {
          VStack(alignment: .leading, spacing: 22) { page(book) }.padding(26)
        }
      }
      .background(.ground)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) { Button(.notebookClose) { dismiss() } }
        ToolbarItem(placement: .primaryAction) {
          Button(.actionWrite, systemImage: "plus") { opened = Entry(notebook: id) }
        }
        ToolbarItem(placement: .primaryAction) {
          Menu(.actionMore, systemImage: "ellipsis") {
            Button(.handedFields, systemImage: "list.bullet") { isChanging = true }
            Button(.notebookDelete, systemImage: "trash", role: .destructive) { isDeleting = true }
          }
        }
      }
    }
    .foregroundStyle(.ink).tint(.ink).presentationBackground(.ground)
    .sheet(item: $opened) { EntryView(entry: $0) }
    .overlay(alignment: .bottom) {
      if let passing {
        Passing(words: passing.words) {
          passing.undo()
          withAnimation(.smooth) { self.passing = nil }
        }
      }
    }
    .task(id: passing?.words) {
      guard passing != nil else { return }
      try? await Task.sleep(for: .seconds(8))
      if !Task.isCancelled { withAnimation(.smooth) { passing = nil } }
    }
    .sheet(isPresented: $isMeeting) { MeetView {} }
    .sheet(
      isPresented: $isSharing, onDismiss: { (isMeeting, isMeetingNext) = (isMeetingNext, false) }
    ) {
      if let thing = sharing.thing(id) {
        ShareView(thing: thing) {
          isMeetingNext = true
        } done: { words, back in
          withAnimation(.smooth) { passing = (words, back) }
          Task {
            await sharing.reach()
            guard !sharing.late(id).isEmpty else { return }
            withAnimation(.smooth) { passing = (String(localized: .audienceOffline), back) }
          }
        }
      }
    }
    .sheet(isPresented: $isChanging) {
      if let book = books.book(id) {
        ScrollView {
          VStack(alignment: .leading, spacing: 20) {
            FieldsEditor(
              book: Binding {
                books.book(id) ?? book
              } set: {
                books.change($0)
              })
          }.padding(26).padding(.top, 10)
        }.foregroundStyle(.ink).presentationBackground(.ground).presentationDragIndicator(.visible)
      }
    }
    .confirmationDialog(
      .deleteAsk(books.book(id)?.name ?? ""), isPresented: $isDeleting, titleVisibility: .visible
    ) {
      Button(.notebookDeleteDo, role: .destructive) {
        if let book = books.book(id) { dismiss(); books.remove(book) }
      }
    } message: {
      Text(.notebookDeleteNote(books.book(id).map { books.entries($0).count } ?? 0))
    }
  }

  @ViewBuilder private func page(_ book: Notebook) -> some View {
    let asked = words.split(whereSeparator: \.isWhitespace)
    let isMonthly = book.first(.moment) != nil && book.first(.money) != nil
    let all = isMonthly && asked.isEmpty ? books.entries(book, in: month) : books.entries(book)
    let found = all.filter { entry in
      let text = entry.words(book); return asked.allSatisfy { text.localizedStandardContains($0) }
    }
    let sums = Money.total(found.compactMap { $0.money(book) })
    Text(book.name).font(.system(size: 34, weight: .bold))
    audience(book)
    PocketScreens(
      pocket: Pocket(id: book.id.uuidString, name: book.name), turn: opened == nil ? 0 : 1, say: say
    )
    if isMonthly {
      VStack(alignment: .leading, spacing: 4) {
        if asked.isEmpty {
          HStack {
            Button(.monthPrevious, systemImage: "chevron.left") { step(-1) }
            Text(month.formatted(.dateTime.year().month())).font(
              .headline
            ).frame(minWidth: 110)
            Button(.monthNext, systemImage: "chevron.right") { step(1) }.disabled(
              Calendar.current.isDate(month, equalTo: .now, toGranularity: .month))
          }.labelStyle(.iconOnly)
        } else {
          Text(.notebookFound(found.count)).font(.headline)
        }
        ForEach(sums, id: \.currency) {
          Text($0.said).font(.system(size: 44, weight: .bold)).monospacedDigit()
        }
        if sums.isEmpty { Text(.notebookNoRecords).font(.system(size: 44, weight: .bold)) }
      }
    }
    TextField(.actionSearch, text: $words).submitLabel(.search).autocorrectionDisabled().padding(
      .horizontal, 20
    ).frame(height: 50).overlay { Capsule().stroke(.ink, lineWidth: 1.5) }
    if found.isEmpty {
      Text(asked.isEmpty ? String(localized: .notebookEmpty) : String(localized: .keptSearchNone))
        .foregroundStyle(.secondary)
    }
    LazyVStack(alignment: .leading, spacing: 18) {
      ForEach(found) { entry in
        Button {
          opened = entry
        } label: {
          HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 3) {
              Text(entry.title(book)).font(.headline).lineLimit(2)
              Text(
                entry.moment(book).map { KeptItem.say($0.date, $0.hasTime) }
                  ?? KeptItem.say(entry.at, false)
              ).font(.footnote).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
            if let money = entry.money(book) { Text(money.said).font(.headline).monospacedDigit() }
            Image(systemName: "chevron.right").foregroundStyle(.secondary)
          }.contentShape(.rect)
        }.buttonStyle(.plain)
      }
    }
  }
  private func audience(_ book: Notebook) -> some View {
    let isTheirs = sharing.isTheirs(book.id), name = sharing.person(of: book.id)?.name ?? "",
      said = sharing.said(book.id), late = sharing.waits(book.id)
    return Button {
      isSharing = true
    } label: {
      HStack(spacing: 12) {
        VStack(alignment: .leading, spacing: 2) {
          if isTheirs {
            Text(.seenWith(name)).font(.headline)
            let others = sharing.audience(book.id)
            if !others.isEmpty {
              Text(.seenViewers(others.formatted(.list(type: .and)))).font(.footnote)
                .foregroundStyle(.secondary)
            }
          } else {
            Text(said.title).font(.headline)
            if late.isEmpty { Text(said.note).font(.footnote).foregroundStyle(.secondary) }
          }
          ForEach(late, id: \.self) {
            Label($0, systemImage: "clock").font(.footnote.weight(.semibold))
              .foregroundStyle(.deepOrange)
          }
        }.multilineTextAlignment(.leading)
        Spacer(minLength: 0)
        Image(systemName: "chevron.right").font(.footnote.weight(.semibold))
      }
      .padding(.horizontal, 18).padding(.vertical, 12).overlay {
        RoundedRectangle(cornerRadius: 22).stroke(.ink, lineWidth: 1.5)
      }.contentShape(.rect)
    }.buttonStyle(.plain).accessibilityIdentifier("audience")
  }
  private func step(_ by: Int) {
    month = Calendar.current.date(byAdding: .month, value: by, to: month) ?? month
  }
}

struct EntryView: View {
  @State private var entry: Entry
  /// As it was when this came up, and nothing for a new one.
  @State private var opened: Entry?
  /// Changed here, and so only when the entry is kept.
  @State private var isOnlyMine: Bool?
  let sharing = Sharing.shared
  @State private var books = Notebooks.shared
  @State private var isDeleting = false
  @Environment(\.dismiss) private var dismiss
  @Environment(\.split) private var split

  init(entry: Entry) {
    _entry = State(initialValue: entry)
    _opened = State(initialValue: Notebooks.shared.entry(entry.id))
  }

  var body: some View {
    NavigationStack {
      ScrollView {
        if let book = books.book(entry.notebook) {
          VStack(alignment: .leading, spacing: 18) {
            // It may come while this is open.
            if let image = books.picture(books.entry(entry.id) ?? entry) {
              Image(uiImage: image).resizable().scaledToFit().frame(maxHeight: 360).clipShape(
                .rect(cornerRadius: 18)
              ).frame(maxWidth: .infinity)
            } else if sharing.isComing(entry.id, in: book.id) {
              Coming().frame(maxWidth: .infinity, minHeight: 120)
            }
            ForEach(book.shown) { field in ValueEditor(field: field, value: $entry.values[field.id])
            }
            if let items = entry.items { lines(items, book) }
            if !choices.isEmpty { belonging }
            SeenBy(thing: entry.id, whole: entry.notebook, isOnlyMine: $isOnlyMine)
            ForEach(links(book), id: \.words) {
              Label($0.words, systemImage: $0.symbol).font(.subheadline)
            }
            if let request = entry.request {
              Label(.quote(request), systemImage: "text.bubble").font(.subheadline).foregroundStyle(
                .secondary)
            }
          }.padding(26)
        }
      }
      .background(.ground)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) { Button(.actionCancel) { dismiss() } }
        if isOld {
          ToolbarItem(placement: .destructiveAction) {
            Button(.actionDelete, systemImage: "trash") { isDeleting = true }
          }
        }
        ToolbarItem(placement: .confirmationAction) {
          Button(.handedKeep) {
            keep()
            dismiss()
          }.disabled(entry.values.isEmpty)
        }
      }
    }
    .foregroundStyle(.ink).tint(.ink).presentationBackground(.ground)
    .confirmationDialog(.entryDelete, isPresented: $isDeleting, titleVisibility: .visible) {
      Button(.actionDelete, role: .destructive) {
        books.remove(entry); dismiss()
      }
    } message: {
      Text(
        (books.entry(entry.id) ?? entry).picture == nil
          ? String(localized: .deleteFinal) : String(localized: .entryDeletePicture))
    }
  }
  /// False for one taken away by someone else since it came up. It is not put back.
  @discardableResult private func keep() -> Bool {
    let now = books.entry(entry.id)
    if opened != nil, now == nil { return false }
    SeenBy.keep(isOnlyMine, entry.id, in: entry.notebook)
    books.put(now.map { $0.taking(entry, since: opened ?? $0) } ?? entry)
    return true
  }
  private func lines(_ items: [Entry.Item], _ book: Notebook) -> some View {
    VStack(alignment: .leading, spacing: 12) {
      Text(.entryItems).font(.subheadline).foregroundStyle(.secondary)
      ForEach(items, id: \.id) { line($0.name, $0.price) }
      if let shares = entry.split {
        Text(.entrySplit).font(.subheadline).foregroundStyle(.secondary).padding(.top, 8)
        ForEach(shares, id: \.name) { line($0.name, $0.amount).fontWeight(.semibold) }
      }
      if let split, isOld, entry.splittable(book) != nil {
        Button(
          entry.split == nil
            ? String(localized: .handedSplit) : String(localized: .entrySplitChange),
          systemImage: "person.2"
        ) {
          if keep() { split(entry.id) } else { dismiss() }
        }.buttonStyle(Small()).padding(.top, 4)
      }
      Divider()
    }
  }
  private func line(_ name: String, _ amount: Decimal) -> some View {
    HStack(alignment: .firstTextBaseline) {
      Text(name); Spacer();
      Text(
        Money(
          amount: amount,
          currency: books.book(entry.notebook).flatMap(entry.money)?.currency ?? "JPY"
        )
        .said
      ).monospacedDigit()
    }.accessibilityElement(children: .combine)
  }
  private var choices: [Project] {
    Projects.shared.all + Projects.shared.away.filter { $0.id == entry.project }
  }
  private var belonging: some View {
    VStack(alignment: .leading, spacing: 6) {
      HStack {
        Text(.entryProject).font(.subheadline).foregroundStyle(.secondary)
        Spacer()
        Picker(String(localized: .entryProject), selection: $entry.project) {
          Text(.entryProjectNone).tag(Project.ID?.none)
          ForEach(choices) { Text($0.name).tag(Project.ID?.some($0.id)) }
        }.labelsHidden().accessibilityIdentifier("project")
      }
      if sharing.partner(of: entry.project) != nil, sharing.partner(of: entry.notebook) == nil {
        Text(.entryOnlyYou).font(.footnote).foregroundStyle(.secondary)
      }
      Divider()
    }
  }
  private var isOld: Bool {
    books.book(entry.notebook).map { books.entries($0).contains { $0.id == entry.id } } == true
  }

  /// Worked out each time from what else is on the iPhone, so that deleting a stay takes it from here too.
  private func links(_ book: Notebook) -> [(words: String, symbol: String)] {
    var found: [(words: String, symbol: String)] = []
    if let moment = entry.moment(book), moment.hasTime {
      let near = StayLog.shared.on(moment.date).first {
        ($0.from ?? .distantPast) <= moment.date.addingTimeInterval(600)
          && ($0.to ?? .now) >= moment.date.addingTimeInterval(-600)
      }
      if let near {
        found.append((String(localized: .entryStay(StayLog.shared.title(near))), "mappin"))
      }
      if let plan = Now.shared.plan(at: moment.date) {
        found.append((String(localized: .entryPlan(plan)), "calendar"))
      }
    }
    if let shop = book.first(.place).flatMap({ entry.values[$0.id]?.text }),
      let item = Bag.shared.items.about(shop, at: nil)
    {
      found.append((String(localized: .entryKept(item.title)), "bookmark"))
    }
    return found
  }
}
