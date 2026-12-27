import Assistant
import SwiftUI

struct ConversationView<MenuItems: View>: View {
  private enum Question: Identifiable {
    case deleteAll, deleteAllAgain
    var id: Self { self }
  }

  /// What is worth a movement on screen: the words of an answer come too often for one.
  private struct Step: Equatable {
    let id: UUID
    let isWorking: Bool

    init(_ exchange: Exchange) {
      id = exchange.id
      isWorking = exchange.isWorking
    }
  }

  let talk: Talk
  let menu: MenuItems
  @Environment(\.scenePhase) private var scenePhase
  @State private var question: Question?

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 28) {
        if talk.exchanges.isEmpty, talk.isLoaded { opening }
        ForEach(talk.exchanges) { exchange in
          ExchangeView(exchange: exchange) { talk.sendAgain(exchange.id) }
        }
      }
      .frame(maxWidth: .infinity, alignment: .leading)
      .padding(.horizontal, 20)
      .padding(.vertical, 12)
      .animation(.smooth, value: talk.exchanges.map(Step.init))
    }
    .defaultScrollAnchor(.bottom, for: .initialOffset)
    .defaultScrollAnchor(.bottom, for: .sizeChanges)
    .scrollDismissesKeyboard(.interactively)
    .safeAreaBar(edge: .bottom) { AskBar(canSend: talk.canSend, send: talk.send) }
    .toolbar {
      ToolbarItem(placement: .topBarTrailing) {
        MoreMenu {
          menu
          Button(role: .destructive) {
            question = .deleteAll
          } label: {
            Label {
              Text(.conversationDeleteAll)
            } icon: {
              Image(systemName: "trash")
            }
          }
          .disabled(talk.exchanges.isEmpty || talk.isDeleting)
        }
      }
    }
    .alert(
      Text(question == .deleteAllAgain ? .conversationUnreached : .conversationDeleteAllQuestion),
      isPresented: .init(get: { question != nil }, set: { if !$0 { question = nil } })
    ) {
      Button(role: .destructive, action: deleteAll) { Text(.conversationDeleteAllConfirm) }
      Button(role: .cancel) {
      } label: {
        Text(.conversationDeleteAllCancel)
      }
    }
    .task(id: scenePhase) { if scenePhase == .active { await talk.load() } }
  }

  private var opening: some View {
    VStack(alignment: .leading, spacing: 24) {
      Mark().frame(width: 64)
      Text(.conversationEmpty).font(.title2.bold())
      VStack(alignment: .leading, spacing: 10) {
        example(.conversationExampleToday)
        example(.conversationExampleTomorrow)
      }
    }
    .padding(.top, 120)
  }

  private func example(_ text: LocalizedStringResource) -> some View {
    Button {
      talk.send(String(localized: text))
    } label: {
      Text(text).padding(.horizontal, 6).padding(.vertical, 4)
    }
    .buttonStyle(.glass)
    .buttonBorderShape(.capsule)
  }

  private func deleteAll() {
    Task {
      do { try await talk.deleteAll() } catch { question = .deleteAllAgain }
    }
  }
}
