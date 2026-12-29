import SwiftUI

/// Where the person writes: the words above, and what can be done with them in a row beneath.
struct WordField<Adding: View>: View {
  let title: LocalizedStringResource
  let prompt: String
  @Binding var words: String
  let isWriting: FocusState<Bool>.Binding
  let send: (String) -> Void
  /// Dresses itself: what is set on it from here goes into its menu too, whose rows then can't be pressed.
  @ViewBuilder let adding: Adding

  private var isEmpty: Bool { words.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

  var body: some View {
    VStack(spacing: 0) {
      TextField(
        title, text: $words, prompt: Text(prompt).foregroundStyle(Color.ink.opacity(0.6)),
        axis: .vertical
      )
      .lineLimit(1...6).focused(isWriting).submitLabel(.send)
      .accessibilityIdentifier("wordField")
      .padding(.horizontal, 12).padding(.top, 10).padding(.bottom, 2)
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
        adding
        Spacer(minLength: 0)
        Button(.actionSend, systemImage: "arrow.up") { send(words) }.labelStyle(.iconOnly)
          .font(.headline).foregroundStyle(.ground).frame(width: 36, height: 36)
          .background(.ink, in: .circle).frame(width: 44, height: 44).contentShape(.circle)
          .disabled(isEmpty).opacity(isEmpty ? 0.3 : 1)
      }
    }
    .padding(6)
  }
}
