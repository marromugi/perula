import Assistant
import SwiftUI

/// How the companion talks, kept on this iPhone. What it does, and what it says is so, are not decided here.
@Observable final class Speaking {
  struct Tried: Codable, Equatable { var words: String, answer: String }
  struct Trouble: Equatable { var words: String, note: String }
  static let shared = Speaking()
  static let keys = ["speaking-way", "speaking-words", "speaking-tried"]

  var choice: VoiceChoice {
    didSet {
      // What was being tried, or went wrong, was of another way.
      if choice != oldValue { leave() }
      UserDefaults.standard.set(choice.way.rawValue, forKey: "speaking-way")
      UserDefaults.standard.set(choice.words, forKey: "speaking-words")
    }
  }
  private(set) var tried: Tried? {
    didSet { UserDefaults.standard.set(try? JSONEncoder().encode(tried), forKey: "speaking-tried") }
  }
  private(set) var isTrying = false
  private(set) var trouble: Trouble?
  @ObservationIgnored private var work: Task<Void, Never>?

  private init() {
    let kept = UserDefaults.standard
    choice = VoiceChoice(
      way: kept.string(forKey: "speaking-way").flatMap(VoiceChoice.Way.init) ?? VoiceChoice().way,
      words: kept.string(forKey: "speaking-words") ?? "")
    tried = kept.data(forKey: "speaking-tried").flatMap {
      try? JSONDecoder().decode(Tried.self, from: $0)
    }
  }

  /// Nothing where what is written was not tried yet.
  var sample: String? {
    guard choice.way == .own else { return choice.way.sample }
    return tried.flatMap { $0.words == choice.written ? $0.answer : nil }
  }

  func tryIt() {
    let words = choice.written
    guard !words.isEmpty else { return }
    trouble = nil
    guard Sending.shared.may(.words) == true else {
      trouble = Trouble(
        words: String(localized: .chatOff),
        note: String(localized: .chatOffNote(Sending.Kind.words.title)))
      return
    }
    guard let reader = Bag.shared.reader() else {
      trouble = Self.signedOut
      return
    }
    work?.cancel()
    isTrying = true
    work = Task {
      var said = "", refusal: SharedRefusal?
      do throws(SharedRefusal) {
        try await reader.talk(
          String(localized: .voiceAsked), about: String(localized: .voiceTitle), things: [],
          earlier: [], voice: .own(words), canPress: false
        ) { if case .words(let more) = $0 { said += more } }
      } catch { refusal = error }
      guard !Task.isCancelled else { return }
      isTrying = false
      said = said.trimmingCharacters(in: .whitespacesAndNewlines)
      // An answer that is only drawn shows no voice.
      if refusal == nil, said.isEmpty { refusal = .failed }
      switch refusal {
      case nil:
        tried = Tried(words: words, answer: said)
      case .signedOut: trouble = Self.signedOut
      case .dailyLimit:
        trouble = Trouble(
          words: String(localized: .chatUsedUp), note: String(localized: .chatUsedUpNote))
      case .failed:
        trouble = Trouble(
          words: String(localized: .chatFailed), note: String(localized: .chatFailedNote))
      }
    }
  }
  private static var signedOut: Trouble {
    Trouble(
      words: String(localized: .chatNeedsSignIn), note: String(localized: .chatNeedsSignInNote))
  }
  func leave() { work?.cancel(); (isTrying, trouble) = (false, nil) }
}

extension VoiceChoice.Way {
  var title: String {
    switch self {
    case .usual: String(localized: .voiceUsual)
    case .polite: String(localized: .voicePolite)
    case .brief: String(localized: .voiceBrief)
    case .lively: String(localized: .voiceLively)
    case .own: String(localized: .voiceOwn)
    }
  }
  fileprivate var sample: String? {
    switch self {
    case .usual: String(localized: .voiceUsualSample)
    case .polite: String(localized: .voicePoliteSample)
    case .brief: String(localized: .voiceBriefSample)
    case .lively: String(localized: .voiceLivelySample)
    case .own: nil
    }
  }
}

struct SpeakingView: View {
  private var speaking = Speaking.shared
  @FocusState private var isWriting: Bool
  @State private var isAskingToSend = false
  @State private var isNaming = false
  @State private var typed = Speaking.shared.choice.words
  @State private var height: CGFloat = 0
  /// A press of the button, until its try begins.
  @State private var press: Task<Void, Never>?

  var body: some View {
    ScrollViewReader { scroll in
      ScrollView {
        VStack(alignment: .leading, spacing: 26) {
          Text(.voiceTitle).font(.system(size: 32, weight: .bold))
          name
          sample
          VStack(spacing: 0) {
            ForEach(VoiceChoice.Way.allCases, id: \.self) { way in
              row(way)
              if way != .own { Divider().padding(.leading, 42) }
            }
          }
          if speaking.choice.way == .own {
            writing.transition(.blurReplace.combined(with: .offset(y: 10)))
          }
          Text(.voiceScope).font(.footnote).foregroundStyle(.secondary)
        }.padding(26)
      }
      .scrollDismissesKeyboard(.interactively)
      .onChange(of: height) {
        if isWriting { withAnimation(.smooth) { scroll.scrollTo("own", anchor: .bottom) } }
      }
      .onChange(of: isWriting) {
        guard isWriting else { return cut() }
        Task {
          // Once the keyboard stands.
          try? await Task.sleep(for: .milliseconds(350))
          withAnimation(.smooth) { scroll.scrollTo("own", anchor: .bottom) }
        }
      }
    }
    .foregroundStyle(.ink).background(.ground)
    .sheet(isPresented: $isAskingToSend) {
      SendingConsent(kinds: [.words]) { _ in
        isAskingToSend = false
        // After a no, this says how to change it.
        speaking.tryIt()
      }
    }
    .fullScreenCover(isPresented: $isNaming) { NamingView { isNaming = false } }
    .onChange(of: speaking.choice.way) { letGo() }
    .onDisappear {
      letGo()
      speaking.leave()
    }
  }
  private func letGo() { press?.cancel(); press = nil }

  private var name: some View {
    Button {
      isNaming = true
    } label: {
      HStack(spacing: 12) {
        Text(.fieldName)
        Spacer(minLength: 0)
        Text(Agent.shared.name.words).fontWeight(.semibold)
        Image(systemName: "chevron.right").font(.footnote.weight(.semibold))
          .foregroundStyle(.secondary)
      }.padding(.horizontal, 16).frame(minHeight: 54)
        .background(.primary.opacity(0.05), in: .rect(cornerRadius: 20, style: .continuous))
        .contentShape(.rect)
    }.buttonStyle(.plain).accessibilityLabel(.nameChange(Agent.shared.name.words))
  }

  /// The same words answered in the way that is picked, as they would stand in a talk.
  private var sample: some View {
    let asked = String(localized: .voiceAsked)
    let answer =
      speaking.isTrying
      ? String(localized: .chatThinking) : speaking.sample ?? String(localized: .voiceUntried)
    let isAnswer = !speaking.isTrying && speaking.sample != nil
    return VStack(alignment: .leading, spacing: 16) {
      Text(asked).padding(.horizontal, 16).padding(.vertical, 10)
        .background(.primary.opacity(0.08), in: .rect(cornerRadius: 21, style: .continuous))
        .frame(maxWidth: .infinity, alignment: .trailing)
      Text(answer).foregroundStyle(isAnswer ? .primary : .secondary)
        .lineSpacing(6).id(answer).transition(.blurReplace)
    }
    // As tall for the longest as for the shortest, so that the ways below stay under the finger.
    .frame(maxWidth: .infinity, minHeight: 130, alignment: .topLeading)
    .animation(.smooth(duration: 0.35), value: answer)
    .accessibilityElement(children: .ignore).accessibilityLabel(.voiceSample)
    .accessibilityValue(.voiceSampleSaid(asked, answer))
  }

  private func row(_ way: VoiceChoice.Way) -> some View {
    let isPicked = speaking.choice.way == way
    return Button {
      withAnimation(.smooth(duration: 0.35)) { speaking.choice.way = way }
      isWriting = way == .own && speaking.choice.words.isEmpty
    } label: {
      HStack(spacing: 14) {
        Image(systemName: isPicked ? "checkmark.circle.fill" : "circle").font(.title2)
          .foregroundStyle(isPicked ? AnyShapeStyle(.ink) : AnyShapeStyle(.tertiary))
          .contentTransition(.symbolEffect(.replace)).frame(minWidth: 28)
        Text(way.title).fontWeight(isPicked ? .semibold : .regular)
        Spacer(minLength: 0)
      }.frame(minHeight: 54).contentShape(.rect)
    }
    .buttonStyle(.plain).sensoryFeedback(.selection, trigger: speaking.choice.way) { $1 == way }
    .accessibilityAddTraits(isPicked ? .isSelected : [])
  }

  /// While it is written the field may hold more than is sent: a cut then would end a conversion to
  /// kanji midway, and take from the end what is put in the middle.
  private func cut() {
    // Cut within the update that typed it, the field can stay as it was.
    Task { if !isWriting, typed != speaking.choice.words { typed = speaking.choice.words } }
  }

  private var writing: some View {
    let isEmpty = speaking.choice.written.isEmpty, length = typed.utf16.count
    return VStack(alignment: .leading, spacing: 12) {
      VStack(alignment: .leading, spacing: 12) {
        TextField(.voiceExample, text: $typed, axis: .vertical)
          .onChange(of: typed) {
            speaking.choice.words = typed
            if !isWriting { cut() }
          }
          .focused($isWriting).lineLimit(2...6).padding(16).accessibilityLabel(.voiceField)
          .background(.primary.opacity(0.05), in: .rect(cornerRadius: 20, style: .continuous))
        HStack {
          Button {
            let settles = isWriting
            isWriting = false
            press = Task {
              // A correction can still change the words as the keyboard goes, which would stop the try.
              if settles { try? await Task.sleep(for: .milliseconds(200)) }
              guard !Task.isCancelled else { return }
              press = nil
              if Sending.shared.may(.words) == nil {
                isAskingToSend = true
              } else {
                speaking.tryIt()
              }
            }
          } label: {
            Text(.voiceTry).fixedSize()
          }
          .buttonStyle(Choice(isFilled: true))
          .disabled(isEmpty || speaking.isTrying || press != nil)
          .opacity(isEmpty ? 0.4 : 1)
          Spacer()
          if length > VoiceChoice.most - 50 {
            Text(.voiceLength(length, VoiceChoice.most)).font(.footnote.monospacedDigit())
              .foregroundStyle(.secondary)
          }
        }
      }
      // What is kept in sight over the keyboard.
      .id("own").onGeometryChange(for: CGFloat.self) {
        $0.size.height
      } action: {
        height = $0
      }
      if let trouble = speaking.trouble {
        VStack(alignment: .leading, spacing: 3) {
          Text(trouble.words).font(.headline)
          Text(trouble.note).font(.subheadline).foregroundStyle(.secondary)
        }.accessibilityElement(children: .combine)
      }
      Text(.voiceSent).font(.footnote).foregroundStyle(.secondary)
    }
  }
}
