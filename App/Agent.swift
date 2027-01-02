import Kept
import SwiftUI

/// What the person calls their agent, kept on this iPhone.
@Observable final class Agent {
  static let shared = Agent()
  static let key = "agent-name"
  var name: AgentName {
    didSet { UserDefaults.standard.set(name.words, forKey: Self.key) }
  }
  private init() {
    name = UserDefaults.standard.string(forKey: Self.key).flatMap(AgentName.init) ?? .usual
  }
}

/// The agent's face: a ball of glass with two eyes.
struct AgentFace: View {
  let size: Double
  var body: some View {
    ZStack {
      Circle().fill(
        RadialGradient(
          colors: [
            Color.both(0xFFB37A, 0xFFB37A).opacity(0.8),
            Color.both(0xF7B7C9, 0xF7B7C9).opacity(0.6),
          ],
          center: .init(x: 0.74, y: 0.82), startRadius: 0, endRadius: size * 0.6))
      Circle().fill(
        RadialGradient(
          colors: [.white, .white.opacity(0.7), .white.opacity(0)],
          center: .init(x: 0.32, y: 0.22), startRadius: 0, endRadius: size * 0.56))
      HStack(spacing: size * 0.13) {
        ForEach(0..<2, id: \.self) { _ in
          Capsule().fill(Color.both(0x3A1A1C, 0x3A1A1C)).frame(
            width: size * 0.077, height: size * 0.19)
        }
      }.offset(y: -size * 0.04)
    }
    .frame(width: size, height: size).glassEffect(.regular, in: .circle).accessibilityHidden(true)
  }
}

/// Gives the agent a name, or its usual one back.
struct NamingView: View {
  let close: () -> Void
  @State private var written = ""
  @FocusState private var isTyping: Bool
  private var isBlank: Bool {
    written.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
  }
  private var note: LocalizedStringResource {
    if let name { .nameNote(name.words) } else { .nameWrong(AgentName.longest) }
  }
  private var name: AgentName? { isBlank ? .usual : AgentName(written) }

  var body: some View {
    ScrollView {
      VStack(spacing: isTyping ? 16 : 32) {
        AgentFace(size: isTyping ? 72 : 112).padding(.top, isTyping ? 0 : 24)
        Text(.nameTitle).font(.title.bold()).multilineTextAlignment(.center)
        TextField(.fieldName, text: $written, prompt: Text(verbatim: AgentName.usual.words))
          .font(.title.bold()).multilineTextAlignment(.center).focused($isTyping)
          .accessibilityLabel(.fieldName)
          .submitLabel(.done).onSubmit { done() }
          .padding(.horizontal, 16).frame(minHeight: 64)
          .background(Color.sunk, in: .rect(cornerRadius: 28, style: .continuous))
        Text(note)
          .font(.callout).lineSpacing(6).multilineTextAlignment(.center)
      }.padding(.horizontal, 32).padding(.bottom, 16)
    }
    .scrollBounceBehavior(.basedOnSize)
    .safeAreaInset(edge: .top, spacing: 0) {
      HStack {
        Button(.actionBack, systemImage: "chevron.left", action: close).labelStyle(.iconOnly)
          .font(.body.weight(.semibold)).frame(width: 44, height: 44)
          .glassEffect(.regular.interactive(), in: .circle)
        Spacer()
      }.padding(.horizontal, 16).padding(.vertical, 8)
    }
    .safeAreaInset(edge: .bottom, spacing: 0) {
      Button(isBlank ? .nameUsual(AgentName.usual.words) : .nameDo) { done() }
        .buttonStyle(Choice(isFilled: true, isWide: true)).disabled(name == nil)
        .opacity(name == nil ? 0.4 : 1).padding(.horizontal, 32).padding(.vertical, 12)
        .background(.ground)
    }
    .foregroundStyle(.ink).tint(.ink).background(.ground)
    .onAppear {
      let now = Agent.shared.name
      written = now == .usual ? "" : now.words
      isTyping = true
    }
  }
  private func done() {
    guard let name else { return }
    Agent.shared.name = name
    close()
  }
}
