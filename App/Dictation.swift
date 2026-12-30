import AVFoundation
import Kept
import SwiftUI

/// Writes what the person says into a field.
@Observable final class Dictation {
  enum State { case off, preparing, listening, finishing }
  private(set) var state = State.off
  var trouble: Ear.Trouble?
  @ObservationIgnored private var spoken = Spoken(after: "")
  @ObservationIgnored private var ear: Ear?
  @ObservationIgnored private var work: Task<Void, Never>?

  func begin(into words: Binding<String>) {
    guard state == .off else { return }
    let last = work
    let ear = Ear()
    (state, spoken, self.ear) = (.preparing, Spoken(after: words.wrappedValue), ear)
    work = Task {
      // The microphone is let go of before it is taken again.
      await last?.value
      do {
        let phrases = try await Self.phrases(ear)
        try Task.checkCancellation()
        state = .listening
        for try await phrase in phrases {
          guard !Task.isCancelled, isUntouched(words.wrappedValue) else { break }
          spoken.hear(phrase)
          words.wrappedValue = spoken.words
        }
      } catch {
        if !Task.isCancelled { trouble = error as? Ear.Trouble ?? .noSound }
      }
      let isCurrent = !Task.isCancelled
      await ear.close()
      if isCurrent, !Task.isCancelled { state = .off }
    }
  }

  /// Stops hearing, and still writes what was said until now.
  func finish() {
    switch state {
    case .off, .finishing: break
    case .preparing: cancel()
    case .listening:
      state = .finishing
      Task { [ear] in await ear?.finish() }
    }
  }

  func cancel() {
    work?.cancel()
    state = .off
  }

  /// Sent, cleared or typed over, the words are the person's again.
  func look(at words: String) { if state != .off, !isUntouched(words) { cancel() } }
  private func isUntouched(_ words: String) -> Bool { words == spoken.words }

  /// A call or another app may have taken the microphone.
  func check() async {
    guard state == .listening, let ear, await !ear.hears else { return }
    finish()
  }

  private static func phrases(_ ear: Ear) async throws
    -> AsyncThrowingStream<Spoken.Phrase, any Error>
  {
    #if DEBUG
      // A UI test has no voice, so it brings what is made out.
      if let said = ProcessInfo.processInfo.environment["PERULA_SAID"] {
        return AsyncThrowingStream { phrases in
          for words in said.split(separator: "|") {
            phrases.yield(.init(String(words), isSettled: words.hasSuffix("。")))
          }
          phrases.finish()
        }
      }
    #endif
    return try await ear.listen()
  }
}

/// Starts and stops writing by voice into the words beside it.
struct DictationButton: View {
  let dictation: Dictation
  @Binding var words: String
  @Environment(\.scenePhase) private var scenePhase
  @Environment(\.openURL) private var openURL

  var body: some View {
    Button(isOn ? .dictationStop : .dictationStart, systemImage: isOn ? "waveform" : "mic") {
      if isOn { dictation.finish() } else { dictation.begin(into: $words) }
    }
    .labelStyle(.iconOnly).contentTransition(.symbolEffect(.replace))
    .symbolEffect(.variableColor.iterative, isActive: dictation.state == .listening)
    .opacity(dictation.state == .preparing || dictation.state == .finishing ? 0.4 : 1)
    .frame(width: 36, height: 36).background(.ink.opacity(isOn ? 0.12 : 0), in: .circle)
    .frame(width: 44, height: 44).contentShape(.circle)
    .sensoryFeedback(.selection, trigger: dictation.state == .listening)
    .onChange(of: words) { dictation.look(at: words) }
    .onChange(of: scenePhase) { if scenePhase == .background { dictation.finish() } }
    .onDisappear { dictation.cancel() }
    .task {
      for await _ in NotificationCenter.default.notifications(
        named: AVAudioSession.interruptionNotification
      ).map({ _ in }) { await dictation.check() }
    }
    .task {
      for await _ in NotificationCenter.default.notifications(
        named: .AVAudioEngineConfigurationChange
      ).map({ _ in }) { await dictation.check() }
    }
    .alert(
      String(localized: .dictationTrouble),
      isPresented: Binding {
        dictation.trouble != nil
      } set: {
        if !$0 { dictation.trouble = nil }
      }, presenting: dictation.trouble
    ) { trouble in
      if trouble == .notAllowed {
        Button(.actionOpenSettings) {
          if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
        }
      }
      Button(.actionClose, role: .cancel) {}
    } message: { trouble in
      switch trouble {
      case .notAllowed: Text(.dictationNotAllowed)
      case .unknownLanguage: Text(.dictationUnknownLanguage)
      case .noSound: Text(.dictationNoSound)
      }
    }
  }
  private var isOn: Bool { dictation.state != .off }
}

/// Where the person answers in words of their own, typed or spoken.
struct ReplyField: View {
  @Binding var words: String
  /// Whether the keyboard comes up by itself.
  var isFirst = false
  @State private var dictation = Dictation()
  @FocusState private var isWriting: Bool

  var body: some View {
    HStack(alignment: .bottom, spacing: 4) {
      TextField(.handedAnswer, text: $words, axis: .vertical).focused($isWriting).padding(
        .vertical, 14)
      DictationButton(dictation: dictation, words: $words).font(.title3.weight(.medium))
        .padding(.bottom, 3)
    }
    .padding(.leading, 20).padding(.trailing, 6)
    .overlay { RoundedRectangle(cornerRadius: 24).stroke(.ink, lineWidth: 1.5) }
    .onAppear { isWriting = isFirst }
  }
}
