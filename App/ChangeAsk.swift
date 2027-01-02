import Cards
import Kept
import SwiftUI

/// Asks about what is to become of the cards, from below and in place of the field, until the person has answered.
struct ChangeAsk: View {
  let changing: Changing
  /// The person said yes, and it is on its way.
  let isTaken: Bool
  let decide: (_ refused: Set<Card.ID>, _ withOthers: Bool) -> Void
  let refuse: () -> Void
  @State private var refused: Set<Card.ID> = []
  @State private var height = 0.0

  var body: some View {
    let all = Block.Changes.asked(changing.rows), gone = changing.edits.bound(to: refused)
    let left = all.filter { !gone.contains($0.id) }
    VStack(alignment: .leading, spacing: 16) {
      // As high as what is in it, and no higher than leaves the talk in sight.
      ScrollView {
        VStack(alignment: .leading, spacing: 12) {
          if all.count == 1, let only = all.first {
            AskedAlone(asked: only)
          } else {
            AskedTogether(all: all, gone: gone) { refused.formSymmetricDifference([$0]) }
          }
          notes
        }.frame(maxWidth: .infinity, alignment: .leading)
          .onGeometryChange(for: Double.self) {
            $0.size.height
          } action: {
            height = $0
          }
      }.frame(height: min(height, 400)).scrollBounceBehavior(.basedOnSize)
      buttons(all, left)
    }
    .disabled(isTaken).opacity(isTaken ? 0.6 : 1)
    .padding(.horizontal, 20).padding(.top, 24).padding(.bottom, 12)
    .background {
      UnevenRoundedRectangle(topLeadingRadius: 32, topTrailingRadius: 32, style: .continuous)
        .fill(.surface).shadow(color: .black.opacity(0.14), radius: 16, y: -4)
        .ignoresSafeArea(edges: .bottom)
    }
    .accessibilityElement(children: .contain).accessibilityIdentifier("changeAsk")
  }

  @ViewBuilder private var notes: some View {
    let left = changing.without(refused)
    if let seers = left.seers {
      HStack(spacing: 8) {
        Initial(name: seers, size: 24)
        Text(.changeSeen(seers)).font(.subheadline).foregroundStyle(.quiet)
      }
    }
    if let words = left.others?.said {
      Text(words).font(.subheadline).foregroundStyle(.quiet)
    }
  }

  @ViewBuilder private func buttons(
    _ all: [Block.Changes.Asked], _ left: [Block.Changes.Asked]
  ) -> some View {
    let isRemoval = !left.isEmpty && left.allSatisfy(\.aim.isRemoval)
    VStack(spacing: 8) {
      if let others = changing.without(refused).others, !others.names.isEmpty {
        Button(.deleteOthers(others.names.count)) { decide(refused, true) }
          .buttonStyle(Choice(isWide: true))
      }
      HStack(spacing: 8) {
        let only = all.count == 1 ? all.first : nil
        Button(only?.aim.no ?? .actionCancel, action: refuse)
          .buttonStyle(Choice(isWide: only != nil)).accessibilityIdentifier("refuse")
        Button(only?.aim.yes ?? Self.yes(all.count, left.count, isRemoval)) {
          decide(refused, false)
        }
        .buttonStyle(AskedYes(isRemoval: isRemoval)).disabled(left.isEmpty)
        .accessibilityIdentifier("change")
      }
    }
  }
  private static func yes(_ all: Int, _ left: Int, _ isRemoval: Bool) -> LocalizedStringResource {
    if left == 0 { return .askNone }
    if isRemoval { return .askRemoveSome(left) }
    return left == all ? .askAll(left) : .askSome(left)
  }
}

/// The button that does it. One that takes something away is red.
private struct AskedYes: ButtonStyle {
  let isRemoval: Bool
  @Environment(\.isEnabled) private var isEnabled
  func makeBody(configuration: Configuration) -> some View {
    configuration.label.font(.body.weight(.semibold)).multilineTextAlignment(.center)
      .padding(.horizontal, 20).padding(.vertical, 8).frame(maxWidth: .infinity, minHeight: 48)
      .foregroundStyle(isRemoval ? AnyShapeStyle(.white) : AnyShapeStyle(.ground))
      .background(
        isRemoval ? AnyShapeStyle(Color.both(0xB3261E, 0xB3261E)) : AnyShapeStyle(.ink),
        in: .rect(cornerRadius: 24, style: .continuous)
      )
      .opacity(isEnabled ? 1 : 0.4).scaleEffect(configuration.isPressed ? 0.97 : 1)
      .animation(.snappy, value: configuration.isPressed)
  }
}

/// The only one there is, as large as can be.
private struct AskedAlone: View {
  let asked: Block.Changes.Asked

  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      Text(asked.aim.question).font(.subheadline).foregroundStyle(.quiet)
      Text(asked.title).font(.title2.bold()).strikethrough(asked.aim.isRemoval)
        .accessibilityAddTraits(.isHeader)
      if asked.isOfCalendar { AskedTime(asked: asked).font(.headline) }
      ForEach(asked.besides) { ChangeLine(row: $0, rows: asked.rows, isDone: false) }
      AskedPlace(asked: asked)
    }.accessibilityElement(children: .combine)
  }
}

/// All there are, one below the other, each to be left out by a press.
private struct AskedTogether: View {
  let all: [Block.Changes.Asked]
  let gone: Set<Card.ID>
  let turn: (Card.ID) -> Void

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      Text(question).font(.title3.bold()).padding(.bottom, 4).accessibilityAddTraits(.isHeader)
      ForEach(all) { asked in
        if asked.id != all.first?.id { Divider() }
        let isIn = !gone.contains(asked.id)
        Button {
          turn(asked.id)
        } label: {
          HStack(spacing: 14) {
            Image(systemName: isIn ? "checkmark.circle.fill" : "circle").font(.title2)
            HStack(spacing: 10) {
              VStack(alignment: .leading, spacing: 2) {
                if asked.isOfCalendar { AskedTime(asked: asked).font(.subheadline) }
                Text(asked.title).font(.body.weight(.semibold))
                  .strikethrough(asked.aim.isRemoval)
                ForEach(asked.besides) { ChangeLine(row: $0, rows: asked.rows, isDone: false) }
                AskedPlace(asked: asked)
              }.multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
              Text(asked.aim.yes).font(.footnote.weight(.semibold)).lineLimit(1).fixedSize()
                .padding(.horizontal, 10).padding(.vertical, 4)
                .foregroundStyle(asked.aim.ink).background(asked.aim.back, in: .capsule)
            }.opacity(isIn ? 1 : 0.5)
          }.padding(.vertical, 12).frame(minHeight: 44).contentShape(.rect)
        }.buttonStyle(.plain).accessibilityAddTraits(isIn ? .isSelected : [])
          .accessibilityIdentifier("asked")
      }
    }.sensoryFeedback(.selection, trigger: gone)
  }
  private var question: LocalizedStringResource {
    if all.allSatisfy(\.aim.isRemoval) { return .askRemove }
    return all.allSatisfy(\.isOfCalendar) ? .askCalendar : .askChange
  }
}

/// When it is. Where that changes, what it was stands before it.
private struct AskedTime: View {
  let asked: Block.Changes.Asked

  var body: some View {
    if let row = asked.rows.first(where: { $0.was == asked.when?.was && $0.now == asked.when?.now })
    {
      if let was = row.was, let now = row.now {
        ViewThatFits(in: .horizontal) {
          HStack(spacing: 6) { change(row, was, now) }.lineLimit(1)
          VStack(alignment: .leading, spacing: 2) { change(row, was, now) }
        }
      } else {
        Text(row.said(row.now ?? row.was)).strikethrough(asked.aim.isRemoval)
      }
    }
  }
  @ViewBuilder private func change(_ row: Block.Changes.Row, _ was: Worth, _ now: Worth)
    -> some View
  {
    Text(row.said(was)).strikethrough().foregroundStyle(.quiet).fontWeight(.regular)
      .accessibilityLabel(.memoryWas(row.said(was)))
    HStack(spacing: 6) {
      Image(systemName: "arrow.right").font(.footnote).foregroundStyle(.quiet)
        .accessibilityHidden(true)
      Text(hour(was, now) ?? row.said(now))
    }
  }
  /// The time alone, where the day stays.
  private func hour(_ was: Worth, _ now: Worth) -> String? {
    guard case .words(let old) = was, case .words(let new) = now, let old = KeptItem.day(old),
      let new = KeptItem.day(new), Calendar.current.isDate(old.date, inSameDayAs: new.date)
    else { return nil }
    return new.date.formatted(.dateTime.hour().minute())
  }
}

/// Where it is or goes, and what it is about.
private struct AskedPlace: View {
  let asked: Block.Changes.Asked

  var body: some View {
    if let row = asked.rows.first(where: asked.isTold) {
      if row.what == Block.Changes.removedRecord, row.was != nil {
        Text(row.said(row.was)).font(.subheadline)
      }
      if let home = row.home { Text(.changeInPocket(home)).font(.subheadline) }
      if let about = row.about {
        Text(.talkAbout(about)).font(.footnote).foregroundStyle(.quiet)
      }
      if let link = row.link {
        Text(link).font(.footnote).foregroundStyle(.quiet).lineLimit(2)
      }
    }
  }
}

extension Block.Changes.Asked {
  /// One that gets another name goes by the new one.
  fileprivate var title: String {
    rows.first { $0.what == Block.Changes.name }.map { $0.said($0.now) } ?? rows.first?.name ?? ""
  }
  /// What the question and the time do not tell.
  fileprivate var besides: [Block.Changes.Row] { rows.filter { !isTold($0) } }
  /// Whether the question or the time tells it already.
  fileprivate func isTold(_ row: Block.Changes.Row) -> Bool {
    switch row.what {
    case Block.Changes.plan, Block.Changes.todo, Block.Changes.starts, Block.Changes.removed,
      Block.Changes.removedThing, Block.Changes.removedRecord, Block.Changes.pocket,
      Block.Changes.record, Block.Changes.thing:
      true
    case Block.Changes.article, Block.Changes.memosGone: rows.count == 1
    default: false
    }
  }
}

extension Block.Changes.Asked.Aim {
  fileprivate var question: LocalizedStringResource {
    switch self {
    case .plan: .askPlan
    case .todo: .askTodo
    case .make: .askMake
    case .add: .askAdd
    case .move: .askMove
    case .change: .askChange
    case .removePlan: .askRemovePlan
    case .removeTodo: .askRemoveTodo
    case .remove: .askRemove
    case .removeMemos: .askRemoveMemos
    }
  }
  fileprivate var yes: LocalizedStringResource {
    switch self {
    case .plan, .todo: .askPut
    case .make: .askDoMake
    case .add: .actionAdd
    case .move, .change: .actionChange
    case .removePlan, .removeTodo, .remove, .removeMemos: .changeRemove
    }
  }
  fileprivate var no: LocalizedStringResource {
    switch self {
    case .plan, .todo: .askPutNot
    case .make, .add: .actionCancel
    case .move, .change: .askLeave
    case .removePlan, .removeTodo, .remove, .removeMemos: .askKeep
    }
  }
  fileprivate var ink: Color {
    switch self {
    case .plan, .todo, .make, .add: .both(0x14664A, 0x8FE3C0)
    case .move, .change: .both(0x1F4FA8, 0xA9C6FB)
    case .removePlan, .removeTodo, .remove, .removeMemos: .both(0xB3261E, 0xFFB0A8)
    }
  }
  fileprivate var back: Color {
    switch self {
    case .plan, .todo, .make, .add: .both(0xDCF1E8, 0x1C3A2F)
    case .move, .change: .both(0xDFE9FB, 0x223352)
    case .removePlan, .removeTodo, .remove, .removeMemos: .both(0xFBE3E0, 0x4A2320)
    }
  }
}
