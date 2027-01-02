import Cards
import Kept
import LinkPresentation
import SwiftUI

/// Something said about a thing that is kept.
struct Memo: Identifiable {
  enum Kind {
    /// The words every version has for a thing, of which there is one.
    case note
    case piece(Article.Piece)
  }
  let kind: Kind
  var words: String?
  /// Who else wrote it.
  var writer: String?

  var id: String { piece?.id ?? "note" }
  var piece: Article.Piece? { if case .piece(let piece) = kind { piece } else { nil } }

  /// From the newest on.
  static func all(on item: KeptItem) -> [Memo] {
    let sharing = Sharing.shared
    var all = Articles.shared.article(on: item.id).memos.map {
      Memo(kind: .piece($0), words: $0.words, writer: sharing.writer(of: $0.id))
    }
    if let note = item.note, !note.isEmpty {
      all.append(Memo(kind: .note, words: note, writer: sharing.writer(ofNote: note, on: item.id)))
    }
    return all
  }
}

/// What is open of the page of one thing: its two sides, and the memo that is being written.
@Observable final class MemoDesk {
  enum Side { case facts, memos }
  struct Draft: Identifiable {
    let id = UUID()
    /// Nothing for a new one.
    var memo: Memo?
  }
  var side = Side.facts
  var draft: Draft?
  private(set) var undo: (() -> Bool)?
  /// Counts what was taken away, as each has a while to come back.
  private(set) var removals = 0
  /// What was written and not kept, by the thing and the memo it was for, as long as the app runs.
  private static var unkept: [String: String] = [:]

  func reset() { (side, draft, undo) = (.facts, nil, nil) }
  func write(_ memo: Memo? = nil) { (draft, undo) = (Draft(memo: memo), nil) }

  func words(for draft: Draft, on item: KeptItem) -> String {
    Self.unkept[key(draft, item)] ?? draft.memo?.words ?? ""
  }
  func leave(_ words: String, in draft: Draft, on item: KeptItem) {
    Self.unkept[key(draft, item)] = words
  }
  private func key(_ draft: Draft, _ item: KeptItem) -> String {
    // Not for a memo that has other words by now.
    "\(item.id) \(draft.memo?.id ?? "") \(draft.memo?.words ?? "")"
  }

  /// False when it could not be kept, and then what was written stays where it is.
  func keep(_ words: String, in draft: Draft, on item: KeptItem) -> Bool {
    let words = words.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !words.isEmpty else { return false }
    switch draft.memo?.kind {
    case .note: Bag.shared.note(words, on: item)
    case .piece(let piece):
      let isKept = change(item) { pieces in
        // One that was taken away meanwhile is written again.
        if let index = pieces.firstIndex(where: { $0.id == piece.id }) {
          pieces[index] = piece.saying(words)
        } else {
          pieces.append(piece.saying(words))
        }
      }
      guard isKept != nil else { return false }
    case nil:
      guard change(item, { $0.append(.init(at: .now, .words(words))) }) != nil else { return false }
    }
    Self.unkept[key(draft, item)] = nil
    self.draft = nil
    return true
  }
  func remove(_ memo: Memo, from item: KeptItem) {
    removals += 1
    switch memo.kind {
    case .note:
      Bag.shared.note("", on: item)
      undo = {
        guard let now = Bag.shared.items.first(where: { $0.id == item.id }), now.note == nil else {
          return false
        }
        Bag.shared.note(item.note ?? "", on: now)
        return true
      }
    case .piece(let piece): undo = change(item) { $0.removeAll { $0.id == piece.id } }
    }
  }
  func takeBack() {
    if undo?() == false { Bag.shared.trouble = String(localized: .articleNotSaved) }
    undo = nil
  }
  func forget() { undo = nil }

  private func change(_ item: KeptItem, _ make: (inout [Article.Piece]) -> Void) -> (() -> Bool)? {
    var article = Articles.shared.article(on: item.id)
    make(&article.pieces)
    let undo = Articles.shared.write([(item.id, article)])
    if undo == nil { Bag.shared.trouble = String(localized: .articleNotSaved) }
    return undo
  }
}

// MARK: The two sides

/// What is known of a thing, and the memos on it beside that. One goes to the other by a swipe, or by the bar below.
/// It reaches over the margin of the page it is on, so that nothing is cut off on the way.
struct MemoSides<Facts: View>: View {
  static var margin: CGFloat { 14 }
  /// A short side can be swiped below what is on it too.
  static var least: CGFloat { 320 }
  let item: KeptItem
  let desk: MemoDesk
  @ViewBuilder let facts: Facts
  @State private var heights: [MemoDesk.Side: CGFloat] = [:]
  @State private var isMoving = false

  var body: some View {
    ScrollView(.horizontal) {
      HStack(alignment: .top, spacing: 0) {
        side(.facts) { facts }
        side(.memos) { MemoList(item: item, desk: desk) }
      }.scrollTargetLayout()
    }
    .scrollTargetBehavior(.paging).scrollIndicators(.hidden).scrollClipDisabled()
    .scrollPosition(id: shown)
    .onScrollPhaseChange { _, phase in isMoving = phase.isScrolling && phase != .tracking }
    .frame(height: height.map { max($0, Self.least) }, alignment: .top)
    .padding(.horizontal, -Self.margin)
    .animation(.smooth(duration: 0.25), value: desk.side)
    .animation(.smooth(duration: 0.25), value: isMoving)
  }
  /// As high as the side that is seen, or the page would go on below the shorter one. On the way both are seen.
  private var height: CGFloat? { isMoving ? heights.values.max() : heights[desk.side] }
  private var shown: Binding<MemoDesk.Side?> {
    Binding {
      desk.side
    } set: {
      if let side = $0, side != desk.side { desk.side = side }
    }
  }
  private func side(_ side: MemoDesk.Side, @ViewBuilder _ content: () -> some View) -> some View {
    VStack(alignment: .leading, spacing: 12, content: content)
      .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, Self.margin)
      .containerRelativeFrame(.horizontal).fixedSize(horizontal: false, vertical: true)
      .onGeometryChange(for: CGFloat.self) {
        $0.size.height
      } action: {
        heights[side] = $0
      }
      .frame(minHeight: Self.least, alignment: .top)
      .accessibilityHidden(desk.side != side).id(side)
  }
}

// MARK: The list

struct MemoList: View {
  let item: KeptItem
  let desk: MemoDesk

  var body: some View {
    let memos = Memo.all(on: item)
    let isShared = Sharing.shared.seesOwnWords(item) != nil || memos.contains { $0.writer != nil }
    if memos.isEmpty {
      VStack(spacing: 16) {
        Text(.memoNone).foregroundStyle(.quiet)
        Button(.memoWrite) { desk.write() }.buttonStyle(Choice())
      }
      .font(.subheadline).multilineTextAlignment(.center)
      .frame(maxWidth: .infinity).padding(.vertical, 96)
      // There may be facts that the other can't see yet.
      OwnWordsSeen(item: item).padding(.horizontal, 14)
    } else {
      VStack(alignment: .leading, spacing: 12) {
        VStack(spacing: 0) {
          ForEach(memos) { memo in
            if memo.id != memos.first?.id { Divider() }
            MemoRow(memo: memo, item: item, desk: desk, isShared: isShared)
          }
        }.modifier(Sheeted(vertical: 0))
        OwnWordsSeen(item: item).padding(.horizontal, 14)
      }
    }
  }
}

private struct MemoRow: View {
  let memo: Memo
  let item: KeptItem
  let desk: MemoDesk
  let isShared: Bool
  @State private var isWhole = false
  @State private var opened: KeptItem?

  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      HStack(spacing: 8) {
        when
        Spacer(minLength: 8)
        if isShared {
          let name = memo.writer ?? String(localized: .splitMe)
          HStack(spacing: 7) {
            Initial(name: name, size: 24)
            Text(name).fontWeight(.semibold).foregroundStyle(.ink).lineLimit(1)
          }
        }
      }.font(.footnote).foregroundStyle(.quiet).frame(minHeight: 24)
        .accessibilityElement(children: .combine)
      HStack(alignment: .bottom, spacing: 8) {
        said.frame(maxWidth: .infinity, alignment: .leading)
        if memo.writer == nil {
          Menu(.actionMore, systemImage: "ellipsis") {
            if memo.words != nil {
              Button(.actionEdit, systemImage: "pencil") { desk.write(memo) }
            }
            Button(.actionDelete, systemImage: "trash", role: .destructive) {
              withAnimation(.smooth) { desk.remove(memo, from: item) }
            }
          }
          .labelStyle(.iconOnly).foregroundStyle(.quiet).frame(width: 44, height: 44)
          .contentShape(.rect).padding(.init(top: -12, leading: 0, bottom: -12, trailing: -11))
          .accessibilityIdentifier("memoMenu")
        }
      }
      ForEach(links.prefix(3), id: \.self) { LinkCard(link: $0, isSeen: desk.side == .memos) }
    }
    .padding(.vertical, 16)
    .sheet(item: $opened) { KeptView(kept: .shared, now: .shared, id: $0.id) }
  }

  @ViewBuilder private var when: some View {
    if let at = memo.piece?.at {
      if at.needsYear {
        Text(at, format: .dateTime.year().month().day().hour().minute())
      } else {
        Text(at, format: .dateTime.month().day().hour().minute())
      }
    } else if memo.piece == nil {
      Text(.factRemark)
    } else {
      Text(.memoBefore)
    }
  }
  @ViewBuilder private var said: some View {
    if let words = memo.words {
      VStack(alignment: .leading, spacing: 0) {
        // An address alone is told by its card.
        if links.map(\.absoluteString) != [words] {
          let isCut = !isWhole && Self.isLong(words)
          Text(linked(words)).font(.callout).lineSpacing(5).lineLimit(isCut ? 4 : nil)
            .fixedSize(horizontal: false, vertical: true)
          if isCut {
            Button(.memoWhole) { isWhole = true }.buttonStyle(.plain)
              .font(.subheadline.weight(.semibold)).frame(minHeight: 44).contentShape(.rect)
              .padding(.bottom, -12)
          }
        }
      }
    } else if case .card(let id)? = memo.piece?.what {
      card(Behind(id))
    }
  }
  /// What an article showed.
  @ViewBuilder private func card(_ card: Behind?) -> some View {
    if let card {
      let label = Label(card.title ?? "", systemImage: card.symbol)
        .font(.subheadline.weight(.semibold)).frame(minHeight: 44)
      if case .kept(let other) = card, other.id != item.id {
        Button {
          opened = other
        } label: {
          label.contentShape(.rect)
        }.buttonStyle(.plain)
      } else {
        label
      }
    } else {
      Label(.articleGone, systemImage: "questionmark.square.dashed")
        .foregroundStyle(.quiet).frame(minHeight: 44)
    }
  }

  private var links: [URL] {
    Self.found(in: memo.words ?? "").reduce(into: []) { all, one in
      if !all.contains(one.link) { all.append(one.link) }
    }
  }
  private func linked(_ words: String) -> AttributedString {
    var all = AttributedString(words)
    for (place, link) in Self.found(in: words) {
      guard let range = Range(place, in: all) else { continue }
      all[range].link = link
      all[range].underlineStyle = .single
    }
    return all
  }
  private static func found(in words: String) -> [(place: Range<String.Index>, link: URL)] {
    let kind = NSTextCheckingResult.CheckingType.link.rawValue
    guard let detector = try? NSDataDetector(types: kind) else { return [] }
    return detector.matches(in: words, range: NSRange(words.startIndex..., in: words))
      .compactMap { found in
        guard let link = found.url, ["http", "https"].contains(link.scheme?.lowercased()),
          let place = Range(found.range, in: words)
        else { return nil }
        return (place, link)
      }
  }
  /// More than four lines, with letters of half the width counted as half.
  private static func isLong(_ words: String) -> Bool {
    let lines = words.split(separator: "\n", omittingEmptySubsequences: false).map { line in
      max(1, (line.reduce(0.0) { $0 + ($1.isASCII ? 0.5 : 1) } / 20).rounded(.up))
    }
    return lines.reduce(0, +) > 5
  }
}

/// A page that a memo leads to, by its name.
private struct LinkCard: View {
  let link: URL
  /// The page behind it is not asked before someone looks.
  let isSeen: Bool
  private let titles = LinkTitles.shared
  @Environment(\.openURL) private var openURL

  var body: some View {
    let host = link.host() ?? link.absoluteString, title = titles.all[link]
    Button {
      openURL(link)
    } label: {
      HStack(spacing: 12) {
        Image(systemName: "arrow.up.right").foregroundStyle(.quiet).frame(width: 48, height: 48)
          .background(.ink.opacity(0.08), in: .rect(cornerRadius: 9)).accessibilityHidden(true)
        VStack(alignment: .leading, spacing: 2) {
          Text(title ?? host).font(.subheadline.weight(.semibold)).lineLimit(2)
          if title != nil {
            Text(host).font(.footnote).foregroundStyle(.quiet).lineLimit(1)
          }
        }.multilineTextAlignment(.leading)
        Spacer(minLength: 0)
      }
      .padding(8).frame(minHeight: 64).background(.page, in: .rect(cornerRadius: 14))
      .contentShape(.rect)
    }
    .buttonStyle(.plain).accessibilityAddTraits(.isLink)
    .task(id: isSeen ? link : nil) { if isSeen { await titles.look(for: link) } }
  }
}

/// What the pages behind links call themselves. Asked of the page itself, once while the app runs.
@Observable final class LinkTitles {
  static let shared = LinkTitles()
  private(set) var all: [URL: String] = [:]
  @ObservationIgnored private var asked: Set<URL> = []
  private init() {}

  func look(for link: URL) async {
    guard link.scheme?.lowercased() == "https", asked.insert(link).inserted else { return }
    let provider = LPMetadataProvider()
    provider.timeout = 10
    provider.shouldFetchSubresources = false
    guard let found = try? await provider.startFetchingMetadata(for: link) else {
      // It may be there the next time.
      asked.remove(link)
      return
    }
    if let title = found.title, !title.isEmpty { all[link] = title }
  }
}

// MARK: What lies over the page

/// Turns the page over, and begins a memo. It stays where it is while the page is scrolled.
struct MemoBar: View {
  let item: KeptItem
  @Bindable var desk: MemoDesk
  private let round = 52.0

  var body: some View {
    VStack(spacing: 10) {
      if desk.undo != nil {
        HStack(spacing: 14) {
          Text(.memoGone).frame(maxWidth: .infinity, alignment: .leading)
          Button(.actionUndo) { withAnimation(.smooth) { desk.takeBack() } }.frame(minHeight: 44)
        }
        .font(.subheadline.weight(.semibold)).padding(.horizontal, 20).padding(.vertical, 4)
        .glassEffect(.regular, in: .rect(cornerRadius: 26, style: .continuous))
        .transition(.opacity.combined(with: .offset(y: 10)))
        .task(id: desk.removals) {
          try? await Task.sleep(for: .seconds(8))
          if !Task.isCancelled { withAnimation(.smooth) { desk.forget() } }
        }
      }
      HStack(spacing: 8) {
        Color.clear.frame(width: round, height: round).accessibilityHidden(true)
        Spacer(minLength: 0)
        sides
        Spacer(minLength: 0)
        if desk.side == .memos {
          Button(.memoWrite, systemImage: "pencil") { desk.write() }.labelStyle(.iconOnly)
            .font(.title3.weight(.medium)).foregroundStyle(.ground)
            .frame(width: round, height: round).contentShape(.circle)
            .glassEffect(.regular.tint(.ink).interactive(), in: .circle)
            .accessibilityIdentifier("writeMemo")
        } else {
          Color.clear.frame(width: round, height: round).accessibilityHidden(true)
        }
      }
    }
    .buttonStyle(.plain)
    .sheet(item: $desk.draft) { MemoSheet(item: item, desk: desk, draft: $0) }
  }
  private var sides: some View {
    let count = Memo.all(on: item).count
    return HStack(spacing: 0) {
      side(.facts) { Text(.memoSideFacts) }
      side(.memos) {
        HStack(spacing: 6) {
          Text(.kindMemo)
          if count > 0 {
            let isOn = desk.side == .memos
            Text(count, format: .number).font(.caption.weight(.semibold)).monospacedDigit()
              .foregroundStyle(isOn ? .ink : .ground).padding(.horizontal, 6)
              .frame(minWidth: 20, minHeight: 20)
              .background(isOn ? Color.ground : .ink, in: .capsule)
              .accessibilityLabel(.memoCount(count))
          }
        }
      }
    }
    .padding(4).dynamicTypeSize(...DynamicTypeSize.accessibility1)
    .glassEffect(.regular.tint(.surface.opacity(0.85)), in: .capsule)
  }
  private func side(_ side: MemoDesk.Side, @ViewBuilder _ label: () -> some View) -> some View {
    let isOn = desk.side == side, label = label()
    return Button {
      withAnimation(.smooth(duration: 0.25)) { desk.side = side }
    } label: {
      label.font(.subheadline.weight(.semibold)).lineLimit(1)
        .foregroundStyle(isOn ? AnyShapeStyle(.ground) : AnyShapeStyle(.quiet))
        .padding(.horizontal, 14).frame(minWidth: 92, minHeight: 44)
        .background { if isOn { Capsule().fill(.ink) } }.contentShape(.capsule)
    }
    .accessibilityElement(children: .combine)
    .accessibilityAddTraits(isOn ? [.isButton, .isSelected] : .isButton)
    .accessibilityIdentifier(side == .facts ? "facts" : "memos")
  }
}

private struct MemoSheet: View {
  let item: KeptItem
  let desk: MemoDesk
  let draft: MemoDesk.Draft
  @State private var words: String
  @FocusState private var isWriting: Bool

  init(item: KeptItem, desk: MemoDesk, draft: MemoDesk.Draft) {
    (self.item, self.desk, self.draft) = (item, desk, draft)
    _words = State(initialValue: desk.words(for: draft, on: item))
  }

  var body: some View {
    let isBlank = words.allSatisfy(\.isWhitespace)
    VStack(alignment: .leading, spacing: 4) {
      HStack(alignment: .top, spacing: 12) {
        VStack(alignment: .leading, spacing: 2) {
          Text(draft.memo == nil ? .memoWrite : .memoEdit).font(.pageTitle)
            .accessibilityAddTraits(.isHeader)
          if let who = Sharing.shared.seesOwnWords(item) {
            Text(.tileSeenToo(who)).font(.footnote).foregroundStyle(.quiet)
          }
        }.frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
        Button(draft.memo == nil ? .actionAdd : .pocketChanged) {
          _ = desk.keep(words, in: draft, on: item)
        }
        .buttonStyle(Choice(isFilled: !isBlank, isSmall: true))
        .disabled(isBlank).opacity(isBlank ? 0.7 : 1).accessibilityIdentifier("keepMemo")
      }.padding(.horizontal, 20).padding(.top, 22)
      TextEditor(text: $words).focused($isWriting).font(.body).lineSpacing(5)
        .scrollContentBackground(.hidden).accessibilityLabel(.kindMemo)
        .accessibilityIdentifier("memo")
        .overlay(alignment: .topLeading) {
          if words.isEmpty {
            Text(.memoPrompt).foregroundStyle(.quiet).padding(.horizontal, 5).padding(.vertical, 8)
              .allowsHitTesting(false).accessibilityHidden(true)
          }
        }.padding(.horizontal, 15)
    }
    .foregroundStyle(.ink).tint(.ink)
    .presentationDetents([.fraction(0.75), .large]).presentationDragIndicator(.visible)
    .presentationBackground(.page)
    .onAppear { isWriting = true }
    .onChange(of: words) { desk.leave(words, in: draft, on: item) }
  }
}

/// The pictures an article had. They are not among the memos, and stay with the thing.
struct ArticlePictures: View {
  let item: KeptItem
  private let bag = Bag.shared, articles = Articles.shared

  var body: some View {
    let pieces = articles.article(on: item.id).pieces.filter { $0.picture != nil }
    if !pieces.isEmpty {
      VStack(alignment: .leading, spacing: 12) {
        ForEach(pieces) { piece in
          if let picture = piece.picture.flatMap({ bag.picture(named: $0, wide: true) }) {
            Image(uiImage: picture).resizable().scaledToFit().clipShape(.rect(cornerRadius: 16))
              .accessibilityLabel(.articlePicture)
              .overlay(alignment: .topTrailing) { more(piece) }
          } else {
            HStack {
              Label(.articleGone, systemImage: "photo").foregroundStyle(.quiet)
              Spacer()
              more(piece)
            }
          }
        }
        if let who = Sharing.shared.seesOwnWords(item) {
          Text(.articlePicturesStay(who)).font(.footnote).foregroundStyle(.quiet)
            .padding(.horizontal, 14)
        }
      }
    }
  }
  private func more(_ piece: Article.Piece) -> some View {
    Menu(.actionMore, systemImage: "ellipsis") {
      Button(.actionDelete, systemImage: "trash", role: .destructive) {
        var article = articles.article(on: item.id)
        article.pieces.removeAll { $0.id == piece.id }
        if articles.write([(item.id, article)]) == nil {
          bag.trouble = String(localized: .articleNotSaved)
        }
      }
    }
    .labelStyle(.iconOnly).frame(width: 44, height: 44).contentShape(.circle)
    .glassEffect(.regular.interactive(), in: .circle).padding(6)
  }
}
