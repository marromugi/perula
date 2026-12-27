import Assistant
import AuthenticationServices
import CryptoKit
import OSLog
import SwiftUI

/// Says what is sent, where, and what is kept. Continuing from here is the person's yes to it.
struct SignInView: View {
  private struct NoIdentityToken: Error {}

  private static let logger = Logger(subsystem: "com.marromugi.perula", category: "sign-in")

  let account: Account
  /// Told how each try ended, `ASAuthorizationError.canceled` included.
  let ended: (Result<Void, any Error>) -> Void
  @Environment(\.colorScheme) private var colorScheme
  @State private var nonce = ""
  @State private var isSigningIn = false
  @State private var hasFailed = false

  var body: some View {
    GeometryReader { screen in
      ScrollView {
        // As tall as the screen, and taller when the text is large.
        VStack(alignment: .leading, spacing: 0) {
          Spacer()
          VStack(alignment: .leading, spacing: 28) {
            Mark().frame(width: 92)
            Text(.signInTitle).font(.largeTitle.bold())
          }
          Spacer(minLength: 40)
          VStack(alignment: .leading, spacing: 16) {
            fact(.signInSentTitle, .signInSentBody)
            fact(.signInDestinationTitle, .signInDestinationBody)
            fact(.signInKeptTitle, .signInKeptBody)
          }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 28)
        .frame(minHeight: screen.size.height)
      }
      .scrollBounceBehavior(.basedOnSize)
    }
    .safeAreaInset(edge: .bottom) {
      VStack(spacing: 14) {
        SignInWithAppleButton(.continue) { request in
          nonce = Self.newNonce()
          request.requestedScopes = []
          request.nonce = SHA256.hash(data: Data(nonce.utf8)).hex
        } onCompletion: { result in
          signIn(result)
        }
        .signInWithAppleButtonStyle(colorScheme == .dark ? .white : .black)
        // The button keeps the style it was made with.
        .id(colorScheme)
        .frame(height: 52)
        .clipShape(.capsule)
        .disabled(isSigningIn)
        .overlay { if isSigningIn { ProgressView() } }
        Text(.signInAgreement).font(.footnote).foregroundStyle(.secondary)
      }
      .padding(.horizontal, 28)
      .padding(.vertical, 20)
    }
    .alert(Text(.conversationUnreached), isPresented: $hasFailed) {
      Button(role: .cancel) {
      } label: {
        Text(.failureClose)
      }
    }
  }

  private func fact(_ title: LocalizedStringResource, _ body: LocalizedStringResource) -> some View
  {
    VStack(alignment: .leading, spacing: 3) {
      Text(title).font(.footnote).foregroundStyle(.secondary)
      Text(body).font(.callout)
    }
    .accessibilityElement(children: .combine)
  }

  private func signIn(_ result: Result<ASAuthorization, any Error>) {
    switch result {
    case .failure(let error):
      ended(.failure(error))
      if (error as? ASAuthorizationError)?.code == .canceled { return }
      Self.logger.error("Apple: \(error)")
      hasFailed = true
    case .success(let authorization):
      guard let credential = authorization.credential as? ASAuthorizationAppleIDCredential,
        let data = credential.identityToken, let token = String(data: data, encoding: .utf8)
      else {
        Self.logger.error("Apple gave no identity token")
        ended(.failure(NoIdentityToken()))
        hasFailed = true
        return
      }
      isSigningIn = true
      Task {
        defer { isSigningIn = false }
        do {
          try await account.signIn(identityToken: token, nonce: nonce)
          ended(.success(()))
        } catch {
          ended(.failure(error))
          Self.logger.error("server: \(error, privacy: .private)")
          hasFailed = true
        }
      }
    }
  }

  private static func newNonce() -> String {
    SymmetricKey(size: .bits256).withUnsafeBytes { $0.hex }
  }
}

extension Sequence<UInt8> {
  fileprivate var hex: String {
    map { byte in
      let digits = String(byte, radix: 16)
      return digits.count == 1 ? "0" + digits : digits
    }.joined()
  }
}
