import Kept
import SwiftUI

/// Draws one piece of an answer, in perula's own look.
struct BlockView<Changed: View>: View {
  let block: Block
  /// Whether its choices still stand.
  let isLast: Bool
  /// While something is being answered, nothing it goes by is changed.
  let isBusy: Bool
  let open: (String) -> Void
  let say: (String) -> Void
  /// Adds what a button of a screen names.
  let take: ([String: String]) -> Void
  let tick: (Int) -> Void
  /// Keeps what was set in a screen.
  let hold: (String) -> Void
  let forget: (String) -> Void
  let putBack: (Block.Memory) -> Void
  /// Drops the look of a screen that is kept.
  let drop: (String) -> Void
  @ViewBuilder let change: (Block.Changes) -> Changed

  var body: some View {
    switch block {
    case .words(let words): Prose(words: words)
    case .cards(let cards):
      sheet {
        ForEach(cards) { card in
          if card.id != cards.first?.id { Divider().padding(.leading, 72).padding(.trailing, 14) }
          CardRow(card: card, open: open)
        }
      }
    case .pockets(let cards):
      let pockets = Pockets.shared.shown(cards)
      if pockets.isEmpty {
        Text(.pocketNone).font(.footnote).foregroundStyle(.primary.opacity(0.6))
      } else {
        sheet { ForEach(pockets) { pocket in PocketRow(pocket: pocket) { open(pocket.id) } } }
      }
    case .times(let times):
      sheet {
        ForEach(times.indices, id: \.self) {
          TimeRow(time: times[$0], isLast: $0 == times.count - 1)
        }
      }
    case .bars(let bars, let unit): Bars(bars: bars, unit: unit)
    case .check(let items, let ticked):
      sheet {
        ForEach(items.indices, id: \.self) { index in
          if index > 0 { Divider().padding(.leading, 52).padding(.trailing, 14) }
          let isTicked = ticked.contains(index)
          Button {
            tick(index)
          } label: {
            HStack(spacing: 12) {
              Image(systemName: isTicked ? "checkmark.circle.fill" : "circle").font(.title3)
                .foregroundStyle(isTicked ? AnyShapeStyle(.green) : AnyShapeStyle(.tertiary))
                .frame(width: 26)
              Text(items[index]).foregroundStyle(.primary.opacity(isTicked ? 0.5 : 1))
                .multilineTextAlignment(.leading)
              Spacer(minLength: 0)
            }.padding(.horizontal, 14).frame(minHeight: 48).contentShape(.rect)
          }.buttonStyle(.plain).accessibilityAddTraits(isTicked ? .isSelected : [])
        }
      }.sensoryFeedback(.selection, trigger: ticked)
    case .choice(let options):
      VStack(alignment: .leading, spacing: 8) {
        Flow(gap: 8) {
          ForEach(options.indices, id: \.self) { index in
            Button(options[index]) { say(options[index]) }.buttonStyle(Small())
              .accessibilityIdentifier("option")
          }
        }
        // Gone once it is answered, so that what stays is what there was to choose from.
        if isLast, !isBusy { OwnAnswer(say: say) }
      }.disabled(!isLast || isBusy).opacity(isLast && !isBusy ? 1 : 0.6)
    case .memories(let memories):
      sheet {
        ForEach(memories) { memory in
          if memory.id != memories.first?.id {
            Divider().padding(.leading, 52).padding(.trailing, 14)
          }
          MemoryRow(memory: memory) {
            forget(memory.id)
          } putBack: {
            putBack(memory)
          }
        }
      }.disabled(isBusy)
    case .forms(let forms):
      sheet {
        ForEach(forms) { form in
          if form.id != forms.first?.id {
            Divider().padding(.leading, 52).padding(.trailing, 14)
          }
          FormRow(form: form) { drop(form.id) }
        }
      }.disabled(isBusy)
    case .map(let stops, let way): StopsMap(stops: stops, way: way)
    case .screen(let design, let state):
      VStack(alignment: .leading, spacing: 8) {
        ScreenView(
          design: design, state: state, isLive: isLast && !isBusy, take: take, say: say, hold: hold)
        // What was found on the web stays as it was found, so there is nothing to follow in a pocket.
        if !Block.isFound(design) { LayInPocket(design: design, state: state) }
      }
    case .changes(let changes): sheet { change(changes) }.disabled(isBusy)
    case .unknown:
      Text(.chatCannotShow).font(.footnote).foregroundStyle(.primary.opacity(0.6))
    }
  }

  private func sheet(@ViewBuilder _ rows: () -> some View) -> some View {
    VStack(alignment: .leading, spacing: 0, content: rows).padding(.vertical, 6).frame(
      maxWidth: .infinity, alignment: .leading
    ).background(.primary.opacity(0.055), in: .rect(cornerRadius: 26, style: .continuous))
  }
}

/// The choice that none of the others is: what the person writes.
private struct OwnAnswer: View {
  let say: (String) -> Void
  @State private var words = ""

  var body: some View {
    TextField(
      .chatOwnAnswer, text: $words,
      prompt: Text(.chatOwnAnswer).foregroundStyle(Color.ink.opacity(0.6))
    ).font(.subheadline.weight(.semibold))
      .submitLabel(.send).onSubmit {
        let own = words.trimmingCharacters(in: .whitespacesAndNewlines)
        if !own.isEmpty { say(own) }
      }
      .padding(.horizontal, 16).padding(.vertical, 8).frame(minHeight: 44)
      .overlay { Capsule().strokeBorder(.primary.opacity(0.22)) }
      .accessibilityIdentifier("own")
  }
}

/// A card and what was asked to be seen of it. It opens where it stands, unless it was removed since.
private struct CardRow: View {
  let card: Block.Shown
  let open: (String) -> Void

  var body: some View {
    let behind = Behind(card.id), isThere = behind != nil || isOfCalendar
    Button {
      open(card.id)
    } label: {
      HStack(spacing: 12) {
        face(behind).frame(width: 46, height: 46).clipShape(
          .rect(cornerRadius: 13, style: .continuous))
        VStack(alignment: .leading, spacing: 3) {
          Text(behind?.title ?? (card.name.isEmpty ? String(localized: .entryNameless) : card.name))
            .font(.headline)
          if !card.facts.isEmpty {
            Flow(gap: 4) {
              ForEach(card.facts.indices, id: \.self) { index in
                let fact = card.facts[index], said = fact.value.said(as: fact.name)
                if !said.isEmpty {
                  HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text(Worth.title(fact.name)).foregroundStyle(.primary.opacity(0.55))
                    Text(said)
                  }.font(.footnote).padding(.trailing, 8).accessibilityElement(children: .combine)
                }
              }
            }
          }
        }.multilineTextAlignment(.leading)
        Spacer(minLength: 0)
      }.padding(.horizontal, 14).padding(.vertical, 9).frame(minHeight: 62).contentShape(.rect)
        .opacity(isThere ? 1 : 0.55)
    }.buttonStyle(Sinking()).disabled(behind == nil).accessibilityElement(children: .combine)
      .accessibilityIdentifier("card")
  }
  /// It can be seen here, and opened only in the calendar app.
  private var isOfCalendar: Bool { card.id.hasPrefix(Telling.CalendarPlan.mark) }
  @ViewBuilder private func face(_ behind: Behind?) -> some View {
    if case .kept(let item)? = behind, let picture = Bag.shared.picture(item) {
      Color.clear.overlay { Image(uiImage: picture).resizable().scaledToFill() }.clipped()
        .accessibilityHidden(true)
    } else {
      ZStack {
        Color.primary.opacity(0.07)
        Image(systemName: behind?.symbol ?? (isOfCalendar ? "calendar" : "questionmark")).font(
          .body.weight(.medium)
        )
        .foregroundStyle(.primary.opacity(0.65))
      }.accessibilityHidden(true)
    }
  }
}

/// What stands behind a card that was shown, by the id it was told with.
enum Behind {
  case kept(KeptItem), entry(Entry, Notebook), arrival(Arrival), project(Project), book(Notebook)

  init?(_ card: String) {
    guard let id = UUID(uuidString: card) else { return nil }
    let bag = Bag.shared, books = Notebooks.shared
    // A shop is seen on the thing it was found for.
    if let item = bag.items.first(where: { item in
      item.id == id || item.shops.contains { $0.id == id }
    }) {
      self = .kept(item)
    } else if let entry = books.entry(id), let book = books.book(entry.notebook) {
      self = .entry(entry, book)
    } else if let arrival = Now.shared.arrivals.first(where: { $0.id == id }) {
      self = .arrival(arrival)
    } else if let project = Projects.shared.project(id) {
      self = .project(project)
    } else if let book = books.book(id) {
      self = .book(book)
    } else {
      return nil
    }
  }
  /// Its name as it is now. Nothing for a thing with several shops, any of which may have been meant.
  var title: String? {
    switch self {
    case .kept(let item): item.shops.count > 1 ? nil : item.title
    case .entry(let entry, let book): entry.title(book)
    case .arrival(let arrival): arrival.title
    case .project(let project): project.name
    case .book(let book): book.name
    }
  }
  var symbol: String {
    switch self {
    case .kept(let item): item.symbol
    case .entry(_, let book), .book(let book): book.symbol
    case .arrival(let arrival): arrival.starts == nil ? "checklist" : "calendar"
    case .project: "square.grid.2x2"
    }
  }
}

private struct TimeRow: View {
  let time: Block.Time
  let isLast: Bool
  var body: some View {
    HStack(alignment: .top, spacing: 12) {
      Text(said).font(.subheadline.weight(.semibold).monospacedDigit())
        .foregroundStyle(.deepOrange).frame(minWidth: 52, alignment: .trailing)
      VStack(spacing: 0) {
        Circle().fill(.primary.opacity(0.35)).frame(width: 8, height: 8).padding(.top, 6)
        if !isLast { Rectangle().fill(.primary.opacity(0.14)).frame(width: 2) }
      }.accessibilityHidden(true)
      VStack(alignment: .leading, spacing: 2) {
        Text(time.label).fontWeight(.medium)
        if let note = time.note {
          Text(note).font(.footnote).foregroundStyle(.primary.opacity(0.66))
        }
      }.padding(.bottom, isLast ? 8 : 18)
      Spacer(minLength: 0)
    }.padding(.horizontal, 14).padding(.top, 4).fixedSize(horizontal: false, vertical: true)
      .accessibilityElement(children: .combine)
  }
  private var said: String { time.at.clock }
}

extension String {
  /// A time as Claude writes one, the way the reader's own clock says it.
  var clock: String {
    let parts = split(separator: ":").compactMap { Int($0) }
    guard parts.count == 2,
      let date = Calendar.current.date(
        bySettingHour: parts[0], minute: parts[1], second: 0, of: .now)
    else { return self }
    return date.formatted(.dateTime.hour().minute())
  }
}

private struct Bars: View {
  let bars: [Block.Bar]
  let unit: String?
  var body: some View {
    let most = max(bars.map(\.value).max() ?? 0, .leastNonzeroMagnitude)
    VStack(alignment: .leading, spacing: 14) {
      ForEach(bars.indices, id: \.self) { index in
        let bar = bars[index]
        VStack(alignment: .leading, spacing: 6) {
          HStack(alignment: .firstTextBaseline) {
            Text(bar.label).fontWeight(.medium)
            Spacer(minLength: 8)
            Text(said(bar.value)).monospacedDigit().foregroundStyle(.primary.opacity(0.75))
          }.font(.subheadline)
          Capsule().fill(.primary.opacity(0.08)).frame(height: 8).overlay(alignment: .leading) {
            GeometryReader { space in
              Capsule().fill(.orange).frame(width: space.size.width * bar.value / most)
            }
          }.accessibilityHidden(true)
        }.accessibilityElement(children: .combine)
      }
    }.padding(16).frame(maxWidth: .infinity, alignment: .leading).background(
      .primary.opacity(0.055), in: .rect(cornerRadius: 26, style: .continuous))
  }
  private func said(_ value: Double) -> String {
    let number = value.formatted(.number.precision(.fractionLength(0...2)))
    return unit.map { String(localized: .barAmount(number, $0)) } ?? number
  }
}

private struct MemoryRow: View {
  let memory: Block.Memory
  let forget: () -> Void
  let putBack: () -> Void
  var body: some View {
    // What it says by now. It may have been told anew since.
    let now = Memories.shared.kept.memories.first { $0.id == memory.id }
    // Only while what the answer wrote still stands.
    let was = now?.text == memory.text ? memory.was : nil
    HStack(alignment: .firstTextBaseline, spacing: 12) {
      Image(systemName: "brain.head.profile").foregroundStyle(.primary.opacity(0.55)).frame(
        width: 26
      ).accessibilityHidden(true)
      VStack(alignment: .leading, spacing: 2) {
        VStack(alignment: .leading, spacing: 2) {
          if let about = memory.of {
            Text(.talkAbout(about)).font(.footnote).foregroundStyle(.primary.opacity(0.6))
          }
          Text(now?.text ?? memory.text).strikethrough(now == nil).foregroundStyle(
            .primary.opacity(now == nil ? 0.5 : 1))
          if let was {
            Text(.memoryWas(was)).font(.footnote).foregroundStyle(.primary.opacity(0.6))
          }
        }.accessibilityElement(children: .combine)
        if was != nil {
          Button(.actionUndo, action: putBack).font(.subheadline.weight(.semibold)).buttonStyle(
            .borderless
          ).tint(.primary.opacity(0.7)).frame(minHeight: 44)
        }
      }
      Spacer(minLength: 0)
      if now != nil {
        Button(.memoryForget, action: forget).font(.subheadline.weight(.semibold)).buttonStyle(
          .borderless
        ).tint(.primary.opacity(0.7)).frame(minHeight: 44)
      } else {
        Text(.memoryForgotten).font(.footnote).foregroundStyle(.primary.opacity(0.6)).frame(
          minHeight: 44)
      }
    }.padding(.horizontal, 14)
  }
}

/// The look of a screen that is kept, as it is called by now.
private struct FormRow: View {
  let form: Block.Form
  let drop: () -> Void
  var body: some View {
    let now = Memories.shared.kept.forms.first { $0.id == form.id }
    HStack(alignment: .firstTextBaseline, spacing: 12) {
      Image(systemName: "rectangle.3.group").foregroundStyle(.primary.opacity(0.55)).frame(
        width: 26
      ).accessibilityHidden(true)
      VStack(alignment: .leading, spacing: 2) {
        Text(.formKept).font(.footnote).foregroundStyle(.primary.opacity(0.6))
        Text(now?.name ?? form.name).strikethrough(now == nil).foregroundStyle(
          .primary.opacity(now == nil ? 0.5 : 1))
        Text(now?.when ?? form.when).font(.footnote).foregroundStyle(.primary.opacity(0.6))
      }.accessibilityElement(children: .combine).padding(.bottom, 12)
      Spacer(minLength: 0)
      if now != nil {
        Button(action: drop) {
          Text(.formDrop).font(.subheadline.weight(.semibold)).frame(
            minWidth: 44, minHeight: 44, alignment: .trailing
          ).contentShape(.rect)
        }.buttonStyle(.borderless).tint(.primary.opacity(0.7))
      } else {
        Text(.memoryForgotten).font(.footnote).foregroundStyle(.primary.opacity(0.6)).frame(
          minHeight: 44)
      }
    }.padding(.horizontal, 14)
  }
}

/// What becomes of the cards, as it was and as it is then.
struct ChangesView: View {
  let changes: Block.Changes
  /// Gone once the app was closed.
  let offer: Chat.Offer?
  /// Whether it is to be done, and with the cards that go along.
  let decide: (_ isWanted: Bool, _ withOthers: Bool) -> Void
  let undo: () -> Void

  private var isRemoval: Bool {
    changes.rows.allSatisfy {
      [
        Block.Changes.removed, Block.Changes.removedThing, Block.Changes.removedRecord,
        Block.Changes.memosGone,
      ].contains($0.what)
    }
  }
  /// Whether it is new, so that there is nothing it was before.
  private func isNew(_ card: String) -> Bool {
    let new = [Block.Changes.pocket, Block.Changes.record, Block.Changes.thing]
    return changes.rows.contains { $0.card == card && new.contains($0.what) }
  }
  /// Whether nothing of it holds.
  private var isOff: Bool { changes.state == .undone || changes.state == .dropped }
  /// The calendar is what most often refuses, and else it is what is kept on the iPhone.
  private var isOfCalendar: Bool {
    changes.rows.contains {
      [Block.Changes.plan, Block.Changes.removed, "始まる時"].contains($0.what)
    }
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      ForEach(changes.rows) { row in
        let isFirst = changes.rows.first { $0.card == row.card } == row
        if isFirst, row != changes.rows.first { Divider() }
        VStack(alignment: .leading, spacing: 3) {
          if isFirst {
            // One that gets another name goes by the new one here, over what it was.
            Text(row.what == Block.Changes.name ? said(row.now, row) : row.name).font(.headline)
          }
          line(row)
        }.accessibilityElement(children: .combine).opacity(isOff ? 0.5 : 1)
      }
      if let said { Text(said).font(.footnote).foregroundStyle(.primary.opacity(0.66)) }
      if changes.state == .asked, let offer {
        let others = offer.changing?.others
        if let others, let words = others.said {
          Text(words).font(.footnote).foregroundStyle(.primary.opacity(0.66))
        }
        Flow(gap: 8) {
          Button(isRemoval ? .changeRemove : .changeDo) { decide(true, false) }.buttonStyle(
            Choice(isFilled: true)
          )
          .accessibilityIdentifier("change")
          if let others, !others.names.isEmpty {
            Button(.deleteOthers(others.names.count)) { decide(true, true) }.buttonStyle(Choice())
          }
          Button(.actionCancel) { decide(false, false) }.buttonStyle(Choice())
        }.disabled(offer.isTaken).opacity(offer.isTaken ? 0.6 : 1)
      } else if changes.state == .done, offer?.giveBack != nil {
        Button(.actionUndo, systemImage: "arrow.uturn.backward", action: undo).buttonStyle(Small())
      }
    }.padding(.horizontal, 16).padding(.vertical, 10)
  }
  @ViewBuilder private func line(_ row: Block.Changes.Row) -> some View {
    let now = said(row.now, row)
    switch row.what {
    case Block.Changes.name: was(row)
    case Block.Changes.todo:
      added(String(localized: changes.state == .done ? .changeTodoDone : .changeTodo), row)
    case Block.Changes.removed:
      let isDone = changes.state == .done
      if let was = row.was {
        let when = said(was, row)
        Text(isDone ? .changeRemovePlanDone(when) : .changeRemovePlan(when)).font(.subheadline)
      } else {
        Text(isDone ? .changeRemoveTodoDone : .changeRemoveTodo).font(.subheadline)
      }
    case Block.Changes.removedThing, Block.Changes.removedRecord:
      Text(changes.state == .done ? .changeRemoved : .changeRemove).font(.subheadline)
      if let home = row.home { Text(.changeInPocket(home)).font(.subheadline) }
      if row.was != nil { Text(said(row.was, row)).font(.subheadline) }
    case Block.Changes.pocket:
      added(
        String(localized: changes.state == .done ? .changePocketDone : .changePocket), row)
    case Block.Changes.record:
      added(
        String(localized: changes.state == .done ? .changeRecordDone : .changeRecord), row)
    case Block.Changes.thing:
      added(String(localized: changes.state == .done ? .changeThingDone : .changeThing), row)
    case Block.Changes.laid: Text(.changeLaid).font(.subheadline)
    case Block.Changes.look: Text(.changeLook).font(.subheadline)
    case Block.Changes.tally: Text(.changeTally).font(.subheadline)
    case Block.Changes.article:
      Text(changes.state == .done ? .changeArticleDone : .changeArticle).font(.subheadline)
    case Block.Changes.memosGone:
      Text(changes.state == .done ? .memoGone : .changeMemoGone).font(.subheadline)
    case Block.Changes.done: Text(.todoDone).font(.subheadline)
    case Block.Changes.plan:
      added(
        String(localized: changes.state == .done ? .changePlanDone(now) : .changePlan(now)), row)
    default:
      VStack(alignment: .leading, spacing: 1) {
        Text(title(row.what)).font(.footnote).foregroundStyle(.primary.opacity(0.6))
        Text(now).fontWeight(.medium)
        if !isNew(row.card) { was(row) }
      }
    }
  }
  private func was(_ row: Block.Changes.Row) -> some View {
    Text(.memoryWas(said(row.was, row))).font(.footnote).foregroundStyle(.primary.opacity(0.6))
  }
  @ViewBuilder private func added(_ words: String, _ row: Block.Changes.Row) -> some View {
    Text(words).font(.subheadline)
    if let home = row.home { Text(.changeInPocket(home)).font(.subheadline) }
    if let about = row.about {
      Text(.talkAbout(about)).font(.footnote).foregroundStyle(.primary.opacity(0.6))
    }
    if let link = row.link {
      Text(link).font(.footnote).foregroundStyle(.primary.opacity(0.6)).lineLimit(2)
    }
  }
  private func title(_ what: String) -> String {
    switch what {
    case Block.Changes.home: String(localized: .changeProject)
    default: Worth.title(what)
    }
  }
  private func said(_ worth: Worth?, _ row: Block.Changes.Row) -> String {
    guard let worth else { return String(localized: .changeNothing) }
    if row.what == Worth.kind, case .words(let kind) = worth { return Filed.title(kind) }
    // The year is told where it is another one, so that a wrong one is seen before the person says yes.
    if case .words(let words) = worth, let day = KeptItem.day(words),
      !Calendar.current.isDate(day.date, equalTo: .now, toGranularity: .year),
      words.contains(/^\d{4}-\d{2}-\d{2}(?:T\d{2}:\d{2})?$/)
    {
      let style = Date.FormatStyle().year().month().day().weekday(.abbreviated)
      return day.date.formatted(day.hasTime ? style.hour().minute() : style)
    }
    return worth.said(as: row.what)
  }
  private var said: String? {
    switch changes.state {
    case .asked: changes.seers.map { String(localized: .changeSeen($0)) }
    case .done: nil
    case .undone: String(localized: .undoDone)
    case .dropped: String(localized: .changeDropped)
    case .failed: String(localized: isOfCalendar ? .chatCalendarFailedNote : .changeFailed)
    case .gone: String(localized: .changeGone)
    }
  }
}

extension Worth {
  fileprivate static let kind = "分類"
  /// As it is read on a screen. `field` is what holds it.
  func said(as field: String) -> String {
    switch self {
    case .words(let words):
      if field == "答え" {
        return words == Arrival.Answer.yes.rawValue
          ? String(localized: .todoDone) : String(localized: .cardNotDone)
      }
      // Only what is nothing but a day or a time.
      guard words.contains(/^\d{4}-\d{2}-\d{2}(?:T\d{2}:\d{2})?$/), let day = KeptItem.day(words)
      else { return words }
      return KeptItem.say(day.date, day.hasTime)
    case .number(let number): return number.formatted()
    case .money(let amount, let currency): return Money(amount: amount, currency: currency).said
    case .flag(let isOn): return isOn ? String(localized: .cardYes) : String(localized: .cardNo)
    case .list(let all):
      return all.map { $0.said(as: field) }.filter { !$0.isEmpty }.formatted(.list(type: .and))
    case .parts(let parts): return parts.sorted { $0.key > $1.key }.map { $1.said(as: $0) }.dotted
    // Claude's script looks up the name of a card, so that none is left here.
    case .card, .nothing: return ""
    }
  }
  /// The name of a field of the app's own in the person's language. Any other is as the person has it.
  static func title(_ field: String) -> String {
    switch field {
    case "作った時": String(localized: .cardMade)
    case "日付": String(localized: .cardDay)
    case "しまった": String(localized: .cardPutAway)
    case "分類": String(localized: .cardKind)
    case "棚": String(localized: .cardShelf)
    case "リンク": String(localized: .cardLink)
    case "本文": String(localized: .fieldText)
    case "要約": String(localized: .cardSummary)
    case "始まり": String(localized: .cardStarts)
    case "終わり": String(localized: .cardEnds)
    case "営業時間": String(localized: .cardHours)
    case "地域": String(localized: .cardArea)
    case "駅": String(localized: .cardStation)
    case "確か": String(localized: .cardSure)
    case "頼んだ言葉": String(localized: .cardRequest)
    case "始まる時": String(localized: .cardBegins)
    case "終わる時", "最後の日": String(localized: .cardEnds)
    case "カレンダー": String(localized: .calendarsTitle)
    case "について": String(localized: .cardAbout)
    case "答え": String(localized: .cardAnswer)
    case "答えた時": String(localized: .cardAnswered)
    case "写真の文字": String(localized: .cardWordsInPicture)
    case "明細": String(localized: .entryItems)
    case "分担": String(localized: .entrySplit)
    default: Filed.title(field)
    }
  }
}
