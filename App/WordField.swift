import SwiftUI

/// Where the person writes: the words above, and what can be done with them in a row beneath.
struct WordField<Adding: View>: View {
  let title: LocalizedStringResource
  let prompt: String
  @Binding var words: String
  let isWriting: FocusState<Bool>.Binding
  /// In one row, for as long as nothing is written.
  var isSlim = false
  let send: (String) -> Void
  @ViewBuilder let adding: Adding
  @State private var dictation = Dictation()

  private var isEmpty: Bool { words.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

  var body: some View {
    // One field in both, or it would lose the keyboard as it grows.
    let layout = isSlim ? AnyLayout(ZStackLayout()) : AnyLayout(VStackLayout(spacing: 0))
    layout {
      TextField(
        title, text: $words,
        prompt: (dictation.state == .listening ? Text(.dictationListening) : Text(prompt))
          .foregroundStyle(Color.ink.opacity(0.6)),
        axis: .vertical
      )
      .lineLimit(1...6).focused(isWriting).submitLabel(.send)
      .accessibilityIdentifier("wordField")
      .padding(.horizontal, isSlim ? 48 : 12).padding(.top, isSlim ? 0 : 10)
      .padding(.bottom, isSlim ? 0 : 2)
      .onChange(of: words) { old, new in
        // The keyboard's Return sends, also when it corrects the last word on the way.
        // Lines that were pasted in stay as they are.
        guard !old.isEmpty, new.hasSuffix("\n"),
          new.count(where: \.isNewline) == old.count(where: \.isNewline) + 1
        else { return }
        words = String(new.dropLast())
        if !isEmpty { send(words) }
      }
      HStack(spacing: 4) {
        adding.labelStyle(.iconOnly).font(.title3.weight(.medium))
        Spacer(minLength: 0)
        DictationButton(dictation: dictation, words: $words).font(.title3.weight(.medium))
        if !isEmpty {
          Button(.actionSend, systemImage: "arrow.up") { send(words) }.labelStyle(.iconOnly)
            .font(.headline).foregroundStyle(.ground).frame(width: 36, height: 36)
            .background(.ink, in: .circle).frame(width: 44, height: 44).contentShape(.circle)
            .transition(.scale.combined(with: .opacity))
        }
      }
    }
    .padding(6).animation(.snappy, value: isEmpty)
  }
}
