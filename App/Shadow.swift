#if TESTFLIGHT
  import Assistant
  import Foundation
  import Kept

  /// Writes everything down in the new form as well, and logs whether it says the same. The app reads none of it.
  final class Shadow {
    static let shared = Shadow()

    private let keeper = BookKeeper(folder: .applicationSupportDirectory)
    private var isOwed = false
    private var work: Task<Void, Never>?
    private var logged: (at: Date, outcome: Outcome)?

    private enum Outcome: Equatable { case compared([String: Int]), failed }

    func opened() { keepUp() }
    func saved(_ name: String) { if BookKeeper.names.contains(name) { keepUp() } }

    private func keepUp() {
      isOwed = true
      guard work == nil else { return }
      work = Task {
        while isOwed {
          // Several files are often saved one after another.
          try? await Task.sleep(for: .seconds(3))
          isOwed = false
          await compare()
        }
        work = nil
      }
    }

    private func compare() async {
      let clock = ContinuousClock(), began = clock.now
      do {
        let found = try await keeper.keepUp()
        guard isNews(.compared(found.differences)) else { return }
        Account.log.bookCompared(
          cards: found.cards, differences: found.differences,
          seconds: (clock.now - began) / .seconds(1))
      } catch { if isNews(.failed) { Account.log.bookFailed(error) } }
    }
    /// The same outcome is told once a day, and again when the app is started anew.
    private func isNews(_ outcome: Outcome) -> Bool {
      if let logged, logged.outcome == outcome, Calendar.current.isDateInToday(logged.at) {
        return false
      }
      logged = (.now, outcome)
      return true
    }
  }
#endif
