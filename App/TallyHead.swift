import Kept
import SwiftUI

/// The number Claude put at the head of a pocket. Pressed, it tells what it was made of.
struct TallyHead: View {
  let tally: String
  var day = Date.now
  let act: (Still.Tile.Act) -> Void
  @State private var now: Tally?
  @State private var isWorkedOut = false
  @State private var isOpen = false
  /// More would push the pocket itself out of sight.
  private static let most = 20

  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      if let now {
        Button {
          withAnimation(.smooth) { isOpen.toggle() }
        } label: {
          figure(now)
        }.buttonStyle(.plain).accessibilityElement(children: .combine)
          .accessibilityHint(.tallyHow).accessibilityIdentifier("tally")
        if isOpen { made(now) }
      } else if isWorkedOut {
        Text(.tallyFailed).font(.subheadline).foregroundStyle(.quiet)
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .onAppear(perform: count)
    .onChange(of: tally, count)
    .onChange(of: day.formatted(.iso8601.year().month().day()), count)
    .onChange(of: Notebooks.shared.all, count)
    .onChange(of: Bag.shared.items, count)
    .onChange(of: Now.shared.arrivals, count)
  }
  private func count() { (now, isWorkedOut) = (Desk.count(tally, on: day), true) }

  private func figure(_ now: Tally) -> some View {
    VStack(alignment: .leading, spacing: 2) {
      HStack(spacing: 4) {
        Text(now.label)
        Image(systemName: "chevron.down").font(.caption2.weight(.semibold))
          .rotationEffect(.degrees(isOpen ? 180 : 0)).accessibilityHidden(true)
      }.font(.footnote).foregroundStyle(.quiet)
      HStack(alignment: .firstTextBaseline, spacing: 2) {
        Text(now.text).font(.title.bold()).monospacedDigit()
        if !now.unit.isEmpty { Text(now.unit).font(.headline) }
      }.lineLimit(1).minimumScaleFactor(0.5)
      if !now.lacking.isEmpty {
        Text(.tallyLacking(now.lacking.count)).font(.footnote).foregroundStyle(.soon)
      }
    }.frame(minHeight: 44, alignment: .leading).contentShape(.rect)
  }
  private func made(_ now: Tally) -> some View {
    VStack(alignment: .leading, spacing: 12) {
      Text(now.how).font(.subheadline)
      if !now.lacking.isEmpty { list(.tallyLackingTitle, now.lacking) }
      list(.tallyCounted(now.counted.count), now.counted)
    }.modifier(Sheeted())
  }
  private func list(_ title: LocalizedStringResource, _ ids: [String]) -> some View {
    VStack(alignment: .leading, spacing: 0) {
      Text(title).font(.footnote).foregroundStyle(.quiet)
      ForEach(ids.prefix(Self.most), id: \.self) { id in
        if let behind = Behind(id) {
          Button {
            open(behind)
          } label: {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
              Text(behind.title ?? "").multilineTextAlignment(.leading)
              Spacer(minLength: 0)
              if case .entry(let entry, let book) = behind, let money = entry.money(book) {
                Text(money.said).monospacedDigit()
              }
            }.font(.subheadline).frame(minHeight: 44).contentShape(.rect)
          }.buttonStyle(.plain)
        }
      }
      if ids.count > Self.most {
        Text(.tallyMore(ids.count - Self.most)).font(.footnote).foregroundStyle(.quiet)
      }
    }
  }
  private func open(_ behind: Behind) {
    switch behind {
    case .entry(let entry, _): act(.open(.entry(entry)))
    case .kept(let item): act(item.filed == nil ? .open(.item(item.id)) : .go(.item(item.id)))
    case .arrival(let arrival): act(.open(.ask(arrival, "")))
    case .project(let project): act(.go(.project(project.id)))
    case .book(let book): act(.go(.notebook(book.id)))
    }
  }
}
