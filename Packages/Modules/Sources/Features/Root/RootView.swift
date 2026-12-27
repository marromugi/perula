import Assistant
import SwiftUI

/// `menu` is what a build adds to the menu of the conversation, and to the screen before it.
public struct RootView<Menu: View>: View {
  private let account: Account
  private let signInEnded: (Result<Void, any Error>) -> Void
  private let menu: Menu

  public init(
    account: Account, signInEnded: @escaping (Result<Void, any Error>) -> Void = { _ in },
    @ViewBuilder menu: () -> Menu = { EmptyView() }
  ) {
    self.account = account
    self.signInEnded = signInEnded
    self.menu = menu()
  }

  public var body: some View {
    TabView {
      Tab {
        NavigationStack {
          if let talk = account.talk {
            ConversationView(talk: talk, menu: menu)
          } else {
            SignInView(account: account, ended: signInEnded)
              .toolbar {
                if Menu.self != EmptyView.self {
                  ToolbarItem(placement: .topBarTrailing) { MoreMenu { menu } }
                }
              }
          }
        }
        .animation(.smooth, value: account.talk == nil)
      } label: {
        Label {
          Text(.tabConversation)
        } icon: {
          Image(systemName: "bubble.left.and.bubble.right")
        }
      }
      Tab {
        NavigationStack { PlacesView() }
      } label: {
        Label {
          Text(.placesTitle)
        } icon: {
          Image(systemName: "mappin.and.ellipse")
        }
      }
    }
    .tint(.primary)
  }
}
