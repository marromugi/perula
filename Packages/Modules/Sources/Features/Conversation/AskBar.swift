import Assistant
import SwiftUI

struct AskBar: View {
  let canSend: (String) -> Bool
  let send: (String) -> Void
  @State private var draft = ""
  @FocusState private var isFocused: Bool

  var body: some View {
    HStack(alignment: .bottom, spacing: 8) {
      TextField(text: $draft, axis: .vertical) { Text(.conversationField) }
        .lineLimit(1...4)
        .focused($isFocused)
        .submitLabel(.send)
        .onChange(of: draft) { old, new in
          guard let text = Talk.returned(from: old, to: new) else { return }
          draft = text
          if canSend(text) { submit(text) }
        }
        .padding(.leading, 18)
        .padding(.vertical, 13)
      Button(action: sendDraft) {
        Image(systemName: "arrow.up")
          .font(.body.weight(.semibold))
          .foregroundStyle(Color(.systemBackground))
          .frame(width: 36, height: 36)
          .background(.primary, in: .circle)
          .frame(width: 44, height: 44)
      }
      .buttonStyle(.plain)
      .opacity(canSend(draft) ? 1 : 0.35)
      .disabled(!canSend(draft))
      .accessibilityLabel(Text(.conversationSend))
      .padding(.trailing, 3)
      .padding(.bottom, 1)
    }
    .glassEffect(.regular.interactive(), in: .rect(cornerRadius: 25))
    .padding(.horizontal, 16)
    .padding(.bottom, 8)
  }

  private func sendDraft() {
    guard canSend(draft) else { return }
    submit(draft)
  }

  private func submit(_ text: String) {
    send(text)
    draft = ""
    isFocused = false
  }
}
