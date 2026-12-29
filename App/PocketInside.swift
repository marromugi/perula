import Kept
import SwiftUI

/// What lies in a pocket, each kind of it in its own form, in the order the person laid them.
struct PocketInside: View {
  let inside: Still.Inside
  let pocket: Pocket
  let still: Still
  @Binding var isLaying: Bool
  let act: (Still.Tile.Act) -> Void
  @State private var before: PocketLay?
  private var pockets: Pockets { .shared }

  var body: some View {
    let having = inside.having, parts = pockets.lay(pocket).parts(having: having)
    VStack(alignment: .leading, spacing: 20) {
      if let who = inside.who, !isLaying { audience(who) }
      if having.isEmpty {
        Text(.pocketEmpty).foregroundStyle(.secondary).lineSpacing(4).padding(.horizontal, 10)
      }
      ForEach(parts, id: \.self) { part in
        VStack(alignment: .leading, spacing: 8) {
          if isLaying { handles(part, isFirst: part == parts.first, having) }
          show(part).disabled(isLaying)
            .frame(maxHeight: isLaying ? 150 : nil, alignment: .top)
            .clipShape(.rect(cornerRadius: isLaying ? 22 : 0))
        }
        .padding(isLaying ? 8 : 0)
        .background(.surface.opacity(isLaying ? 0.5 : 0), in: .rect(cornerRadius: 28))
      }
      if isLaying { laying(parts, having) }
    }
    .animation(.spring(duration: 0.45, bounce: 0.12), value: parts)
    .animation(.smooth, value: isLaying)
    .onChange(of: isLaying) { before = nil }
  }

  @ViewBuilder private func show(_ part: PocketPart) -> some View {
    switch part {
    case .date: dates
    case .check: todos
    case .total: entries
    case .album: AlbumView(items: inside.things, still: still) { act(still.opening($0)) }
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
          let faces = still.project.map { Sharing.shared.faces(of: $0.id) } ?? []
          HStack(spacing: -6) {
            ForEach(faces.prefix(3), id: \.self) { Initial(name: $0, size: 26) }
          }
          VStack(alignment: .leading, spacing: 1) {
            Text(who.title).font(.subheadline.weight(.semibold))
            if !faces.isEmpty { Text(who.note).font(.caption).foregroundStyle(.secondary) }
          }.multilineTextAlignment(.leading)
        }.padding(.horizontal, 14).padding(.vertical, 6).frame(minHeight: 44)
      }.buttonStyle(.plain).glassEffect(.regular.interactive(), in: .capsule)
      ForEach(who.late, id: \.self) {
        Label($0, systemImage: "clock").font(.footnote.weight(.semibold))
          .foregroundStyle(.deepOrange).padding(.horizontal, 10)
      }
    }
  }
  private var dates: some View {
    VStack(alignment: .leading, spacing: 12) {
      if let day = inside.day {
        Button {
          if let project = still.project { act(.open(.project(project))) }
        } label: {
          HStack(alignment: .firstTextBaseline) {
            Text(KeptItem.say(day.date, false)).font(.headline)
            Spacer()
            if let left = day.left { Text(left).font(.title2.bold()).monospacedDigit() }
          }.frame(minHeight: 44).contentShape(.rect)
        }.buttonStyle(.plain)
      }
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
    let total = Money.total(inside.entries.compactMap { $0.entry.money($0.book) })
    return VStack(alignment: .leading, spacing: 12) {
      if !total.isEmpty {
        Text(total.map(\.said).formatted(.list(type: .and, width: .narrow)))
          .font(.system(size: 38, weight: .bold)).monospacedDigit().minimumScaleFactor(0.5)
          .lineLimit(1).padding(.horizontal, 10)
      }
      VStack(spacing: 0) {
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
      }.modifier(Sheeted())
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

  private func change(_ make: (inout PocketLay) -> Void) {
    var lay = pockets.lay(pocket)
    before = lay
    make(&lay)
    pockets.set(lay, for: pocket)
  }
  private func handles(_ part: PocketPart, isFirst: Bool, _ having: Set<PocketPart>) -> some View {
    HStack(spacing: 0) {
      Text(part.title).font(.subheadline.weight(.semibold)).padding(.leading, 10)
      Spacer()
      if !isFirst {
        Button(.pocketPartUp(part.title), systemImage: "arrow.up") {
          change { $0.raise(part, having: having) }
        }.labelStyle(.iconOnly).frame(width: 44, height: 44)
      }
      Button(.pocketPartOff(part.title), systemImage: "minus.circle.fill") {
        change { $0.takeOff(part) }
      }.labelStyle(.iconOnly).font(.title3).frame(width: 44, height: 44)
    }
  }
  private func laying(_ parts: [PocketPart], _ having: Set<PocketPart>) -> some View {
    VStack(alignment: .leading, spacing: 16) {
      let more = PocketPart.allCases.filter { having.contains($0) && !parts.contains($0) }
      Flow(gap: 8) {
        ForEach(more, id: \.self) { part in
          Button(part.title, systemImage: "plus") { change { $0.add(part, having: having) } }
            .buttonStyle(Choice(isSmall: true))
        }
        if let before {
          Button(.actionUndo, systemImage: "arrow.uturn.backward") {
            pockets.set(before, for: pocket)
            self.before = nil
          }.buttonStyle(Choice(isSmall: true))
        }
      }
      Button(.pocketLaid) { isLaying = false }.buttonStyle(Pill(isFilled: true))
    }
  }
}

/// A sheet of glass under what is read.
private struct Sheeted: ViewModifier {
  func body(content: Content) -> some View {
    content.padding(.horizontal, 16).padding(.vertical, 8)
      .background(.surface.opacity(0.72), in: .rect(cornerRadius: 28))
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
  let open: (KeptItem) -> Void

  private func height(_ item: KeptItem) -> Double {
    guard still.hasPicture(item) else { return 112 }
    return 170 * min(max(item.shape ?? 1, 0.75), 1.45)
  }
  var body: some View {
    let columns = Album.columns(items.map(height))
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
      if isPicture {
        KeptPicture(kept: .shared, item: item)
        LinearGradient(
          colors: [.clear, .black.opacity(0.7)], startPoint: .center, endPoint: .bottom)
      } else {
        Color.surface.opacity(0.72)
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
