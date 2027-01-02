import Assistant
import Kept
import SwiftUI

/// What the person lets go to Claude, kept on this iPhone.
@Observable final class Sending {
  typealias Kind = Permits.Kind
  static let shared = Sending()
  private(set) var permits = Permits { UserDefaults.standard.object(forKey: $0) as? Bool }

  func may(_ kind: Kind) -> Bool? { permits.may(kind) }
  func set(_ kind: Kind, _ may: Bool) {
    permits.set(kind, may); UserDefaults.standard.set(may, forKey: kind.key)
  }

  /// Whether the server may keep what is said, which only TestFlight builds ask, and staging alone does.
  #if TESTFLIGHT
    var mayKeep = UserDefaults.standard.bool(forKey: "keepsForDebugging") {
      didSet { UserDefaults.standard.set(mayKeep, forKey: "keepsForDebugging") }
    }
  #else
    let mayKeep = false
  #endif
}

extension Permits.Kind {
  var title: String {
    switch self {
    case .words: String(localized: .fieldText);
    case .collected: String(localized: .sendingCollected);
    case .records: String(localized: .sendingRecords);
    case .todos: String(localized: .sendingTodos);
    case .pictures: String(localized: .sendingPictures);
    case .plans: String(localized: .sendingPlans);
    case .receipts: String(localized: .sendingReceipts)
    }
  }
  var symbol: String {
    switch self {
    case .words: "text.bubble";
    case .collected: "square.grid.2x2";
    case .records: "book.closed";
    case .todos: "checklist";
    case .pictures: "photo";
    case .plans: "calendar";
    case .receipts: "person.2"
    }
  }
  var note: String {
    switch self {
    case .words:
      String(localized: .sendingWordsNote)
    case .collected:
      String(localized: .sendingCollectedNote)
    case .records: String(localized: .sendingRecordsNote)
    case .todos: String(localized: .sendingTodosNote)
    case .pictures: String(localized: .sendingPicturesNote)
    case .plans: String(localized: .sendingPlansNote)
    case .receipts: String(localized: .sendingReceiptsNote)
    }
  }
}

/// Says what is sent and where, before anything is.
struct SendingConsent: View {
  let kinds: [Sending.Kind]
  let answer: (Bool) -> Void
  var body: some View {
    // However long it gets, all that is asked can be read before the answer.
    ScrollView {
      VStack(alignment: .leading, spacing: 20) {
        Text(.sendingAsk(kinds.map(\.title).formatted(.list(type: .and)))).font(
          .system(size: 32, weight: .bold)
        ).lineSpacing(6)
        Text(.sendingAskNote)
        ForEach(kinds) { kind in
          HStack(alignment: .top, spacing: 14) {
            Image(systemName: kind.symbol).font(.title3).frame(width: 30)
            VStack(alignment: .leading, spacing: 4) {
              Text(kind.title).font(.headline);
              Text(kind.note).font(.subheadline).foregroundStyle(.secondary)
            }
          }.accessibilityElement(children: .combine)
        }
        Text(.sendingNever).font(.subheadline)
        Text(.sendingLater).font(.footnote).foregroundStyle(.secondary)
      }
      .fixedSize(horizontal: false, vertical: true)
      .frame(maxWidth: .infinity, alignment: .leading).padding(26).padding(.top, 20)
    }
    .scrollBounceBehavior(.basedOnSize)
    .safeAreaInset(edge: .bottom, spacing: 0) {
      HStack(spacing: 12) {
        Button(.sendingNo) { say(false) }.buttonStyle(Pill(isFilled: false))
        Button(.sendingYes) { say(true) }.buttonStyle(Pill(isFilled: true))
      }.padding(.horizontal, 26).padding(.vertical, 14).background(.ground)
    }
    .foregroundStyle(.ink).background(.ground)
  }
  private func say(_ may: Bool) { for kind in kinds { Sending.shared.set(kind, may) }; answer(may) }
}

struct SendingView: View {
  @State private var sending = Sending.shared
  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 28) {
        Text(.sendingTitle).font(.system(size: 32, weight: .bold))
        ForEach(Sending.Kind.allCases) { kind in
          VStack(alignment: .leading, spacing: 6) {
            Toggle(
              isOn: Binding {
                isOn(kind)
              } set: {
                sending.set(kind, $0);
                let isAllowed = $0
                if [.words, .pictures].contains(kind) {
                  Task {
                    if isAllowed { await Bag.shared.lookUp() }
                    await Handing.shared.permitsChanged()
                  }
                }
              }
            ) { Label(kind.title, systemImage: kind.symbol).font(.headline) }.tint(.green)
            Text(kind.note).font(.subheadline).foregroundStyle(.secondary)
          }
        }
        #if TESTFLIGHT
          VStack(alignment: .leading, spacing: 6) {
            Toggle(isOn: $sending.mayKeep) {
              Label(.sendingKeep, systemImage: "ladybug").font(.headline)
            }.tint(.green)
            Text(.sendingKeepNote).font(.subheadline).foregroundStyle(.secondary)
          }
        #endif
        Text(.sendingFooter).font(
          .footnote
        ).foregroundStyle(.secondary)
      }.padding(26)
    }.foregroundStyle(.ink).background(.ground)
  }
  /// Plans go only as far as the calendar is open to perula, which iOS asks about by itself.
  private func isOn(_ kind: Sending.Kind) -> Bool {
    sending.may(kind) ?? (kind == .plans)
  }
}

/// The calendar, unless the person has switched plans off.
final class AllowedCalendar: CalendarReader {
  private let calendar: any CalendarReader
  init(_ calendar: any CalendarReader) { self.calendar = calendar }
  func plans(from: Date, to: Date) async -> CalendarReading {
    Sending.shared.may(.plans) == false ? .denied : await calendar.plans(from: from, to: to)
  }
}
