import EventKit
import Kept
import SwiftUI

/// What the person chose of the calendars of this iPhone.
@Observable final class Calendars {
  static let shared = Calendars()
  private static let key = "calendars"
  private var choice: CalendarChoice
  private(set) var isAllowed = false
  private(set) var isAsked = false
  private(set) var all: [CalendarChoice.Name] = []
  private(set) var writable: [CalendarChoice.Name] = []
  private(set) var own: CalendarChoice.Name?
  @ObservationIgnored private let store = EKEventStore()

  init() {
    choice =
      UserDefaults.standard.data(forKey: Self.key).flatMap {
        try? JSONDecoder().decode(CalendarChoice.self, from: $0)
      } ?? CalendarChoice()
    look()
  }

  /// Reads which calendars there are by now.
  func look() {
    let status = EKEventStore.authorizationStatus(for: .event)
    (isAllowed, isAsked) = (status == .fullAccess, status != .notDetermined)
    let found = isAllowed ? store.calendars(for: .event) : []
    all = found.map(\.name).sorted { ($0.account, $0.title) < ($1.account, $1.title) }
    let takes = Set(found.filter(\.allowsContentModifications).map(\.calendarIdentifier))
    writable = all.filter { takes.contains($0.id) }
    own = isAllowed ? store.defaultCalendarForNewEvents?.name : nil
  }
  func ask() async {
    _ = try? await store.requestFullAccessToEvents()
    look()
  }

  /// Nothing while the iPhone's own takes the new plans.
  var target: CalendarChoice.Name? { choice.target(among: writable) }
  func setTarget(_ id: String?) {
    choice.setTarget(writable.first { $0.id == id })
    keep()
  }
  private var taking: String? { (target ?? own)?.id }
  func takesNew(_ name: CalendarChoice.Name) -> Bool { name.id == taking }
  func isShown(_ name: CalendarChoice.Name) -> Bool { !hiddenIDs.contains(name.id) }
  func show(_ name: CalendarChoice.Name, _ isShown: Bool) {
    choice.show(name, isShown, among: all)
    keep()
  }
  private var hiddenIDs: Set<String> { choice.hiddenIDs(among: all, target: taking) }

  // A screen asks for the plans while it is drawn, so nothing that is watched may be written from here on.

  /// As the calendars are now, which may be other ones than when they were last listed.
  func currentHiddenIDs() -> Set<String> {
    let all = store.calendars(for: .event)
    return choice.hiddenIDs(
      among: all.map(\.name), target: taking(in: store)?.calendarIdentifier)
  }
  /// What is looked at, as `store` has it.
  func events(in store: EKEventStore, from: Date, to: Date) -> [EKEvent] {
    let hidden = currentHiddenIDs()
    let shown = store.calendars(for: .event).filter { !hidden.contains($0.calendarIdentifier) }
    // Given no calendars, EventKit would look at all of them.
    guard !shown.isEmpty else { return [] }
    return store.events(
      matching: store.predicateForEvents(withStart: from, end: to, calendars: shown))
  }
  /// The one that takes a new plan, as `store` has it.
  func taking(in store: EKEventStore) -> EKCalendar? {
    let writable = store.calendars(for: .event).filter(\.allowsContentModifications)
    return choice.target(among: writable.map(\.name)).flatMap { chosen in
      writable.first { $0.calendarIdentifier == chosen.id }
    } ?? store.defaultCalendarForNewEvents
  }

  private func keep() {
    do { UserDefaults.standard.set(try JSONEncoder().encode(choice), forKey: Self.key) } catch {
      preconditionFailure("words can always be written: \(error)")
    }
  }
}

extension EKCalendar {
  fileprivate var name: CalendarChoice.Name {
    .init(id: calendarIdentifier, title: title, account: source?.title ?? "")
  }
}

struct CalendarsView: View {
  @State private var calendars = Calendars.shared
  @Environment(\.openURL) private var openURL
  @Environment(\.scenePhase) private var scenePhase

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 28) {
        Text(.calendarsTitle).font(.system(size: 32, weight: .bold))
        if calendars.isAllowed { choices } else { closed }
      }.frame(maxWidth: .infinity, alignment: .leading).padding(26)
    }
    .foregroundStyle(.ink).background(.ground)
    // The access may have been changed in Settings.
    .onChange(of: scenePhase, initial: true) { calendars.look() }
  }

  private var closed: some View {
    VStack(alignment: .leading, spacing: 14) {
      Text(calendars.isAsked ? .calendarsClosed : .calendarsAsk)
      if calendars.isAsked {
        Button(.actionOpenSettings) {
          if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
        }.buttonStyle(Pill(isFilled: true))
      } else {
        Button(.calendarsAllow) { Task { await calendars.ask() } }
          .buttonStyle(Pill(isFilled: true))
      }
    }
  }

  @ViewBuilder private var choices: some View {
    VStack(alignment: .leading, spacing: 6) {
      Text(.calendarsTarget).font(.headline)
      Picker(
        String(localized: .calendarsTarget),
        selection: Binding {
          calendars.target?.id
        } set: {
          calendars.setTarget($0)
        }
      ) {
        Text(calendars.own.map { .calendarsOwnNamed($0.title) } ?? .calendarsOwn)
          .tag(String?.none)
        ForEach(calendars.writable) { one in
          Text(.calendarsOf(one.title, one.account)).tag(String?.some(one.id))
        }
      }.pickerStyle(.menu).labelsHidden().tint(.ink)
      Text(.calendarsTargetNote).font(.subheadline).foregroundStyle(.secondary)
    }
    VStack(alignment: .leading, spacing: 14) {
      VStack(alignment: .leading, spacing: 6) {
        Text(.calendarsShown).font(.headline)
        Text(.calendarsShownNote).font(.subheadline).foregroundStyle(.secondary)
      }
      ForEach(calendars.all) { one in
        Toggle(
          isOn: Binding {
            calendars.isShown(one)
          } set: {
            calendars.show(one, $0)
          }
        ) {
          VStack(alignment: .leading, spacing: 2) {
            Text(one.title)
            Text(one.account).font(.footnote).foregroundStyle(.secondary)
          }
        }.tint(.green).disabled(calendars.takesNew(one))
      }
    }
    Text(.calendarsFooter).font(.footnote).foregroundStyle(.secondary)
  }
}
