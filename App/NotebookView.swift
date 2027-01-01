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
      Text(field.name).font(.subheadline).foregroundStyle(.quiet)
      Spacer(minLength: 20)
      Text(said(field, value)).font(.line).multilineTextAlignment(.trailing)
    }.accessibilityElement(children: .combine)
  }
}

/// One value, changed where it stands. What the person changes is their word from then on.
struct ValueEditor: View {
  let field: Field
  @Binding var value: Value?
  var doubt: String?
  /// Opened by a press on the value: only the value is here, and the keyboard comes up by itself.
  var isOpened = false
  @FocusState private var isTyping: Bool
  @State private var typed = ""
  @State private var currency = "JPY"

  var body: some View {
    VStack(alignment: .leading, spacing: 6) {
      if isOpened {
        HStack(spacing: 8) { editor }
      } else {
        HStack(spacing: 8) {
          Text(field.name).font(.subheadline).foregroundStyle(.quiet).fixedSize()
          if value?.source == .guessed {
            Text(.fieldGuess).font(.caption2.weight(.semibold)).padding(.horizontal, 7)
              .padding(.vertical, 2).overlay { Capsule().stroke(.secondary) }
              .foregroundStyle(.quiet)
          }
          Spacer(minLength: 0)
          editor.multilineTextAlignment(.trailing)
        }
      }
      if let doubt {
        Label(doubt, systemImage: "exclamationmark.triangle.fill").font(.footnote.weight(.semibold))
          .foregroundStyle(.soon)
      }
    }
    .onAppear {
      show()
      isTyping = isOpened && field.type != .moment
    }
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
      TextField(.fieldAmount, text: $typed, prompt: asked(.fieldAmount)).keyboardType(.decimalPad)
        .focused($isTyping)
        .font(.line).onChange(of: typed) { change() }
      Menu(currency) {
        ForEach(["JPY", "USD", "EUR", "GBP", "KRW", "TWD", "CNY", "THB"], id: \.self) { code in
          Button(code) {
            currency = code; change()
          }
        }
      }.font(.subheadline.weight(.semibold))
    case .number:
      TextField(.fieldNumber, text: $typed, prompt: asked(.fieldNumber)).keyboardType(.decimalPad)
        .focused($isTyping).font(.line)
        .onChange(of: typed) { change() }
    case .text, .place, .person:
      TextField(.fieldEmpty, text: $typed, prompt: asked(.fieldEmpty), axis: .vertical).focused(
        $isTyping
      ).font(.line).onChange(
        of: typed
      ) { change() }
    }
  }

  private func asked(_ words: LocalizedStringResource) -> Text {
    Text(words).foregroundStyle(.quiet)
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

/// The values of something in one card, a line for each.
struct ValueLines: View {
  let fields: [Field]
  @Binding var values: [Field.ID: Value]
  var doubts: [Field.ID: String] = [:]

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      ForEach(fields) { field in
        if field.id != fields.first?.id { Divider() }
        ValueEditor(field: field, value: $values[field.id], doubt: doubts[field.id])
          .padding(.vertical, 6).frame(minHeight: 48)
      }
    }.modifier(Sheeted(vertical: 2))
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
  private var plain: String { name.trimmingCharacters(in: .whitespaces) }
  private var isTaken: Bool { book.fields.contains { $0.name == plain } }

  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      Text(.fieldsTitle(book.name)).font(.pageTitle).accessibilityAddTraits(.isHeader)
        .padding(.horizontal, 4)
      VStack(alignment: .leading, spacing: 0) {
        ForEach($book.fields) { $field in
          if field.id != book.fields.first?.id { Divider() }
          row($field)
        }
      }.modifier(Sheeted(vertical: 2))
      Text(.fieldsNote).font(.footnote).foregroundStyle(.quiet).padding(.horizontal, 4)
      added.padding(.top, 8)
    }
  }

  private func row(_ field: Binding<Field>) -> some View {
    let isFixed = isFixed(field.wrappedValue), type = field.wrappedValue.type.title
    return Toggle(
      isOn: Binding {
        !field.wrappedValue.isHidden
      } set: {
        field.wrappedValue.isHidden = !$0
      }
    ) {
      VStack(alignment: .leading, spacing: 1) {
        Text(field.wrappedValue.name).font(.line)
        Text(isFixed ? String(localized: .fieldsNeeded(type)) : type).font(.footnote)
          .foregroundStyle(.quiet)
      }
    }.tint(.green).disabled(isFixed).padding(.vertical, 8).frame(minHeight: 44)
  }
  private var added: some View {
    VStack(alignment: .leading, spacing: 6) {
      HStack(spacing: 12) {
        TextField(
          .fieldsName, text: $name, prompt: Text(.fieldsName).foregroundStyle(.quiet)
        ).font(.line).frame(minHeight: 44)
        if !plain.isEmpty {
          Menu(type.title) {
            ForEach(FieldType.allCases, id: \.self) { each in Button(each.title) { type = each } }
          }.font(.subheadline)
          Button(.actionAdd) {
            book.fields.append(Field(name: String(plain.prefix(30)), type: type))
            name = ""
          }.font(.amount).frame(minHeight: 44)
            .disabled(isTaken || book.fields.count >= 20)
        }
      }
      if isTaken {
        Text(.fieldsSameName).font(.footnote).foregroundStyle(.quiet).padding(.bottom, 8)
      }
    }.modifier(Sheeted(vertical: 4))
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
  /// The value that is being changed.
  @State private var changing: Field.ID?
  @Environment(\.dismiss) private var dismiss
  @Environment(\.split) private var split

  init(entry: Entry) {
    _entry = State(initialValue: entry)
    _opened = State(initialValue: Notebooks.shared.entry(entry.id))
  }

  private var hasChanged: Bool {
    opened?.values != entry.values || opened?.project != entry.project || isOnlyMine != nil
  }

  var body: some View {
    ScrollView {
      if let book = books.book(entry.notebook) {
        VStack(alignment: .leading, spacing: 12) {
          head(book)
          if opened == nil {
            ValueLines(fields: book.shown, values: $entry.values)
          } else {
            KnownTiles(
              known: known(book), opened: changing?.uuidString,
              draft: Binding {
                changing.flatMap { entry.values[$0] }
              } set: {
                if let changing { entry.values[changing] = $0 }
              }, open: { changing = $0.field?.id }, done: { changing = nil })
          }
          if let items = entry.items { lines(items, book).modifier(Sheeted()) }
          // It may come while this is open.
          if let image = books.picture(books.entry(entry.id) ?? entry) {
            Image(uiImage: image).resizable().scaledToFit().clipShape(.rect(cornerRadius: 16))
              .frame(maxHeight: 420).frame(maxWidth: .infinity)
          } else if sharing.isComing(entry.id, in: book.id) {
            Coming().frame(maxWidth: .infinity, minHeight: 120).modifier(Sheeted())
          }
          if hasMore(book) { more(book).modifier(Sheeted()) }
        }.padding(.horizontal, 14).padding(.vertical, 16)
      }
    }
    .animation(.smooth(duration: 0.3), value: changing)
    .scrollDismissesKeyboard(.immediately)
    .foregroundStyle(.ink).tint(.ink)
    .presentationBackground(.page)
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

  private func head(_ book: Notebook) -> some View {
    VStack(alignment: .leading, spacing: 4) {
      HStack(spacing: 8) {
        RoundButton(.actionCancel, "xmark") { dismiss() }
        Spacer()
        if isOld { RoundButton(.actionDelete, "trash") { isDeleting = true } }
        if hasChanged {
          KeepButton(isReady: !entry.values.isEmpty) {
            keep()
            dismiss()
          }
        }
      }.padding(.bottom, 12)
      Text(book.name).font(.footnote.weight(.medium)).foregroundStyle(.quiet)
      if opened != nil {
        Text(entry.title(book)).font(.pageTitle).accessibilityAddTraits(.isHeader)
      }
    }.padding(.horizontal, 4).foregroundStyle(.ink)
  }
  /// The total comes first, and larger than the rest.
  private func known(_ book: Notebook) -> [Known] {
    var all = book.shown.map { field in
      let value = entry.values[field.id]
      return Known(
        id: field.id.uuidString, name: field.name, text: value.map { said(field, $0) },
        sign: field.type.sign(called: field.name), isGuessed: value?.source == .guessed,
        field: field)
    }
    if let index = all.firstIndex(where: { $0.field?.type == .money && $0.text != nil }) {
      var first = all.remove(at: index)
      first.isTop = true
      all.insert(first, at: 0)
    }
    return all
  }

  /// What else there is to it: where it is shown, who sees it, and what was going on then.
  private func hasMore(_ book: Notebook) -> Bool {
    !choices.isEmpty || sharing.partner(of: entry.notebook) != nil || !links(book).isEmpty
      || entry.request != nil
  }
  private func more(_ book: Notebook) -> some View {
    VStack(alignment: .leading, spacing: 18) {
      if !choices.isEmpty { belonging }
      SeenBy(
        thing: entry.id, whole: entry.notebook, isOnlyMine: $isOnlyMine, isInCard: true)
      ForEach(links(book), id: \.words) {
        Label($0.words, systemImage: $0.symbol).font(.subheadline)
      }
      if let request = entry.request {
        Label(.quote(request), systemImage: "text.bubble").font(.subheadline)
          .foregroundStyle(.quiet)
      }
    }.padding(.vertical, 8).frame(maxWidth: .infinity, alignment: .leading)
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
      Text(.entryItems).font(.footnote).foregroundStyle(.quiet)
      ForEach(items, id: \.id) { line($0.name, $0.price) }
      if let shares = entry.split {
        Text(.entrySplit).font(.footnote).foregroundStyle(.quiet).padding(.top, 8)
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
    }.padding(.vertical, 8)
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
    }.font(.subheadline).accessibilityElement(children: .combine)
  }
  private var choices: [Project] {
    Projects.shared.all + Projects.shared.away.filter { $0.id == entry.project }
  }
  private var belonging: some View {
    VStack(alignment: .leading, spacing: 6) {
      HStack {
        Text(.entryProject).font(.subheadline).foregroundStyle(.quiet)
        Spacer()
        Picker(String(localized: .entryProject), selection: $entry.project) {
          Text(.entryProjectNone).tag(Project.ID?.none)
          ForEach(choices) { Text($0.name).tag(Project.ID?.some($0.id)) }
        }.labelsHidden().accessibilityIdentifier("project")
      }
      if sharing.partner(of: entry.project) != nil, sharing.partner(of: entry.notebook) == nil {
        Text(.entryOnlyYou).font(.footnote).foregroundStyle(.quiet)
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
