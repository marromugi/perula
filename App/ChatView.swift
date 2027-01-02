import Assistant
import Kept
import SwiftUI

/// The talk itself: words as they come, with pieces of UI among them.
struct ChatView: View {
  let chat: Chat
  let act: (ComposedScreen.Deed) -> Void
  let write: () -> Void
  let find: (Found) -> Void
  let open: (String) -> Void
  let say: (String) -> Void
  let see: (Still.Place) -> Void
  @State private var height = 0.0

  /// The last thing said, and all that came of it. It stands at the top while the answer grows beneath.
  private var turns: (before: ArraySlice<Chat.Message>, last: ArraySlice<Chat.Message>) {
    let all = chat.messages,
      start = all.lastIndex { if case .said = $0.kind { true } else { false } } ?? 0
    return (all[..<start], all[start...])
  }

  var body: some View {
    ScrollViewReader { scroll in
      ScrollView {
        VStack(alignment: .leading, spacing: 22) {
          ForEach(turns.before) { row($0) }
          VStack(alignment: .leading, spacing: 22) {
            ForEach(turns.last) { row($0).id($0.id) }
            if let pace = chat.pace { Working(doing: pace.shown, past: pace.past) }
          }
          .padding(.top, 14)
          .frame(maxWidth: .infinity, minHeight: max(0, height + 14), alignment: .topLeading)
          .id("last")
        }
        .padding(.horizontal, 20).padding(.top, 10)
      }
      .scrollIndicators(.hidden)
      .scrollDismissesKeyboard(.interactively)
      .onGeometryChange(for: Double.self) {
        $0.size.height - $0.safeAreaInsets.bottom
      } action: {
        height = $0
      }
      .onChange(of: chat.messages.last?.id) {
        guard let last = chat.messages.last else { return }
        // What a button of an answer added comes below it, where it may be out of sight.
        if case .note = last.kind {} else if !last.isOnlyChanges { return }
        Task {
          try? await Task.sleep(for: .milliseconds(80))
          withAnimation(.spring(duration: 0.5)) { scroll.scrollTo(last.id, anchor: .center) }
        }
      }
      .onChange(
        of: chat.messages.last { if case .said = $0.kind { true } else { false } }?.id,
        initial: true
      ) { old, new in
        guard new != nil else { return }
        Task {
          // Once more when the keyboard is gone, which moves everything again.
          for wait in [60, 500] {
            try? await Task.sleep(for: .milliseconds(wait))
            if old == new {
              scroll.scrollTo("last", anchor: .top)
            } else {
              withAnimation(.spring(duration: 0.5)) { scroll.scrollTo("last", anchor: .top) }
            }
          }
        }
      }
    }
  }

  @ViewBuilder private func row(_ message: Chat.Message) -> some View {
    switch message.kind {
    case .said(let words, let about):
      VStack(alignment: .trailing, spacing: 5) {
        if let about {
          Label(about, systemImage: "arrowshape.turn.up.left.fill").font(.caption.weight(.semibold))
            .foregroundStyle(.primary.opacity(0.6)).lineLimit(1)
        }
        Text(words).padding(.horizontal, 16).padding(.vertical, 10).background(
          .primary.opacity(0.08), in: .rect(cornerRadius: 21, style: .continuous))
      }
      .frame(maxWidth: .infinity, alignment: .trailing).padding(.leading, 48)
      .accessibilityElement(children: .ignore).accessibilityLabel(.chatYou(words))
    case .answer(let bits):
      AnswerView(
        id: message.id, bits: bits, chat: chat, isLive: chat.pressable == message.id, act: act,
        write: write, open: open, say: say)
    case .found(let found): FoundView(found: found, open: find)
    case .note(let words, let note):
      let offer = chat.offers[message.id]
      VStack(alignment: .leading, spacing: 10) {
        VStack(alignment: .leading, spacing: 3) {
          Text(words).font(.headline)
          if let note { Text(note).font(.subheadline).foregroundStyle(.primary.opacity(0.66)) }
        }.accessibilityElement(children: .combine)
        if let offer, !offer.choices.isEmpty {
          VStack(alignment: .leading, spacing: 8) {
            ForEach(offer.choices.indices, id: \.self) { index in
              Button(offer.choices[index].words) { chat.choose(message.id, index) }.buttonStyle(
                Small()
              ).accessibilityIdentifier("choice")
            }
          }
        }
        if let offer, offer.undo != nil || offer.place != nil {
          HStack(spacing: 8) {
            if offer.undo != nil {
              Button(.actionUndo, systemImage: "arrow.uturn.backward") { chat.undo(message.id) }
                .buttonStyle(Small())
            }
            if let place = offer.place { Button(.actionSee) { see(place) }.buttonStyle(Small()) }
          }
        }
      }
      // Undone under an answer, it would change what the answer is about.
      .disabled(chat.isThinking)
      .padding(16).frame(maxWidth: .infinity, alignment: .leading)
      .background(.surface.opacity(0.6), in: .rect(cornerRadius: 24, style: .continuous))
      .transition(.blurReplace)
    }
  }
}

private struct AnswerView: View {
  let id: Int
  let bits: [Chat.Bit]
  let chat: Chat
  let isLive: Bool
  let act: (ComposedScreen.Deed) -> Void
  let write: () -> Void
  let open: (String) -> Void
  let say: (String) -> Void
  @Namespace private var inside

  var body: some View {
    VStack(alignment: .leading, spacing: 16) {
      ForEach(bits.indices, id: \.self) { index in
        switch bits[index] {
        case .words(let words): Prose(words: chat.fill(words))
        case .block(let block):
          BlockView(
            block: block, isLast: chat.latest == id, isBusy: chat.isThinking, open: open, say: say,
            take: { chat.take($0) }
          ) {
            chat.tick(id, index, $0)
          } hold: {
            chat.hold(id, index, $0)
          } forget: {
            chat.forget($0)
          } putBack: {
            chat.putBack($0)
          } drop: {
            chat.drop(form: $0)
          } change: { changes in
            ChangesView(
              changes: changes, offer: chat.offers[id],
              decide: { chat.decide(id, $0, withOthers: $1) },
              undo: { chat.undoChanges(id) })
          }.transition(.blurReplace.combined(with: .offset(y: 14)))
        case .drawing: Drawing().transition(.blurReplace)
        case .lost:
          Text(.chatCannotShow).font(.footnote).foregroundStyle(.primary.opacity(0.6))
        case .tool(let tool):
          // Pressed on while its answer still comes, it would be told of an answer Claude is not given.
          ToolView(tool: tool, chat: chat).disabled(!isLive || chat.isThinking).opacity(
            isLive ? 1 : 0.6
          ).transition(
            .blurReplace.combined(with: .offset(y: 14)))
        case .piece(let piece):
          VStack(alignment: .leading, spacing: 14) {
            if let view = piece.view {
              PartView(
                part: view, chat: chat, namespace: inside, path: "0", firsts: PartView.firsts(view),
                act: act
              ).fixedSize(horizontal: false, vertical: true)
            }
            // What is only to be looked at asks for no answer; the bar below is always there.
            if isLive, !piece.buttons.isEmpty || piece.view.map(Self.asks) == true {
              // In one line when they fit. Otherwise the one that does it takes a line of its own, and the rest share the next.
              ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) {
                  ForEach(piece.buttons.indices, id: \.self) {
                    proposal(piece, $0).lineLimit(1).fixedSize()
                  }; writing(isWide: false).fixedSize()
                }
                VStack(spacing: 8) {
                  if !piece.buttons.isEmpty { proposal(piece, 0, isWide: true) }
                  ViewThatFits(in: .horizontal) {
                    HStack(spacing: 8) {
                      if piece.buttons.count > 1 {
                        proposal(piece, 1, isWide: true).lineLimit(1).fixedSize(
                          horizontal: false, vertical: true)
                      };
                      writing(isWide: piece.buttons.count < 2).fixedSize(
                        horizontal: piece.buttons.count > 1, vertical: false)
                    }
                    VStack(spacing: 8) {
                      if piece.buttons.count > 1 { proposal(piece, 1, isWide: true) };
                      writing(isWide: true)
                    }
                  }
                }
              }.frame(maxWidth: .infinity, alignment: .leading)
            }
          }
          // What it moves or renames would take the talk from under the answer.
          .disabled(!isLive || chat.isThinking).opacity(isLive ? 1 : 0.6)
          .transition(.blurReplace.combined(with: .offset(y: 14)))
        }
      }
    }.frame(maxWidth: .infinity, alignment: .leading)
  }
  private static func asks(_ part: ComposedScreen.Part) -> Bool {
    switch part {
    case .choices, .button: true
    case .column(_, let parts), .row(_, _, _, let parts), .grid(_, _, let parts),
      .scroll(let parts):
      parts.contains(where: asks)
    case .card(_, _, let state, _, let parts): state == .tentative || parts.contains(where: asks)
    default: false
    }
  }
  private func proposal(_ piece: TalkPiece, _ index: Int, isWide: Bool = false) -> some View {
    Button(chat.fill(piece.buttons[index].text)) { act(piece.buttons[index].deed) }.buttonStyle(
      Choice(isFilled: index == 0, isWide: isWide)
    ).accessibilityIdentifier("proposal")
  }
  private func writing(isWide: Bool) -> some View {
    Button(.actionWrite, systemImage: "pencil", action: write).labelStyle(.titleAndIcon)
      .buttonStyle(
        Choice(isWide: isWide))
  }
}

/// The companion's words: ordinary text, all of one size, with bold and simple lists and nothing more.
struct Prose: View {
  let words: String
  @Environment(\.colorScheme) private var scheme
  /// Follows the reader's own text size.
  @ScaledMetric(relativeTo: .body) private var scale = 1.0
  /// Light words on a dark ground look thinner and tighter than they are.
  private var isDark: Bool { scheme == .dark }

  var body: some View {
    let lines = words.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.filter
    {
      !$0.isEmpty
    }
    VStack(alignment: .leading, spacing: 16) {
      ForEach(lines.indices, id: \.self) { index in
        let line = lines[index]
        if line.hasPrefix("- ") {
          HStack(alignment: .firstTextBaseline, spacing: 9) {
            Text(verbatim: "・").foregroundStyle(.primary.opacity(0.5)).accessibilityHidden(true);
            text(String(line.dropFirst(2)))
          }
          .padding(.top, index > 0 && lines[index - 1].hasPrefix("- ") ? -10 : 0)
        } else {
          text(line)
        }
      }
    }.textSelection(.enabled)
  }

  private func text(_ line: String) -> some View {
    styled(line).font(.system(size: 16.5 * scale, weight: isDark ? .medium : .regular)).tracking(
      isDark ? 0.2 : 0
    ).lineSpacing((isDark ? 9.5 : 8) * scale).fixedSize(horizontal: false, vertical: true)
  }
  private func styled(_ line: String) -> Text {
    // Markdown does not see bold that ends in a Japanese mark, as in **2,900,000 円〜**だよ, so it is read here.
    let parts = line.components(separatedBy: "**")
    return Text(
      parts.indices.reduce(into: AttributedString()) { all, index in
        var piece = AttributedString(parts[index])
        if index % 2 == 1 {
          if index == parts.count - 1 {
            piece = AttributedString("**") + piece
          } else {
            piece.font = .system(size: 16.5 * scale, weight: .bold)
          }
        }
        all += piece
      })
  }
}

/// What is being done until there are words. A light runs over them, so that it is seen to go on.
private struct Working: View {
  /// Nothing while it may still be over before it could be read.
  let doing: Doing?
  /// What was done before it, for this question.
  let past: [Doing]
  @State private var began = Date.now
  @Environment(\.accessibilityReduceMotion) private var isStill

  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      ForEach(past.indices, id: \.self) { index in
        HStack(spacing: 10) {
          Image(systemName: "checkmark").font(.footnote.weight(.bold)).frame(width: 32)
          words(past[index]).font(.subheadline)
        }.foregroundStyle(.primary.opacity(0.6)).transition(.opacity)
      }
      HStack(spacing: 10) {
        WorkIcon(kind: doing?.kind ?? .think)
        if let doing {
          lit(doing).id(doing.words ?? "\(doing.kind)").transition(
            isStill ? .opacity : AnyTransition(.blurReplace))
        }
      }
    }
    .accessibilityElement(children: .ignore).accessibilityLabel(words(doing ?? Doing(.think)))
    .accessibilityAddTraits(.updatesFrequently).accessibilityIdentifier("working")
  }
  private func lit(_ doing: Doing) -> some View {
    let label = words(doing).font(.body.weight(.medium))
    return label.opacity(isStill ? 0.9 : 0.75).overlay {
      if !isStill {
        label.mask {
          // Told by the clock: a repeating animation ends when the words change under it.
          TimelineView(.animation) { clock in
            GeometryReader { space in
              LinearGradient(
                colors: [.clear, .black, .clear], startPoint: .leading, endPoint: .trailing
              ).frame(width: space.size.width / 2)
                .offset(x: space.size.width * (1.5 * across(at: clock.date) - 0.5))
                .transaction { $0.animation = nil }
            }
          }
        }
      }
    }
  }
  /// How far the light has come, from 0 to 1, slow at both ends.
  private func across(at date: Date) -> Double {
    let part = (date.timeIntervalSince(began) / 1.4).truncatingRemainder(dividingBy: 1)
    return part * part * (3 - 2 * part)
  }
  private func words(_ doing: Doing) -> Text {
    if let own = doing.words { return Text(verbatim: own) }
    return switch doing.kind {
    case .think: Text(.chatThinking)
    case .look: Text(.chatLooking)
    case .read: Text(.chatReading)
    case .plan: Text(.chatPlans)
    case .place: Text(.chatPlaces)
    case .sum: Text(.chatSumming)
    case .write: Text(.chatChanging)
    case .remember: Text(.chatRemembering)
    case .lay: Text(.chatLaying)
    }
  }
}
/// Holds the place of a piece that is still being made.
private struct Drawing: View {
  @State private var isUp = false
  @Environment(\.accessibilityReduceMotion) private var isStill
  var body: some View {
    RoundedRectangle(cornerRadius: 28, style: .continuous).fill(
      .surface.opacity(isUp ? 0.75 : 0.35)
    ).frame(height: 132)
      .overlay {
        Label(.chatLaying, systemImage: "sparkles").font(.subheadline.weight(.medium))
          .foregroundStyle(
            .primary.opacity(0.6))
      }
      .onAppear {
        if !isStill {
          withAnimation(.easeInOut(duration: 0.8).repeatForever()) { isUp = true }
        } else {
          isUp = true
        }
      }
  }
}
