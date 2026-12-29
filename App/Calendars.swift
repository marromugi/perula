import EventKit
import Kept
import SwiftUI

/// What the person chose of the calendars of this iPhone.
@Observable final class Calendars {
  static let shared = Calendars()
  private var choice = CalendarChoice()
  /// False while the file can't be read, as before the first unlock after a restart. Then no calendar is looked at, as it
  /// is not known which ones the person hid, and nothing may be written over it.
  @ObservationIgnored private var isLoaded = false
  private(set) var isAllowed = false
  private(set) var isAsked = false
  private(set) var all: [CalendarChoice.Name] = []
  private(set) var writable: [CalendarChoice.Name] = []
  private(set) var own: CalendarChoice.Name?
  /// What could not be done, for the person to read.
  var trouble: String?
  @ObservationIgnored private let store = EKEventStore()

  init() { look() }

  private func load() {
    guard !isLoaded else { return }
    guard FileManager.default.fileExists(atPath: file("calendars").path) else {
      isLoaded = true; return
    }
    guard let data = try? Data(contentsOf: file("calendars")) else { return }
    do { choice = try JSONDecoder().decode(CalendarChoice.self, from: data) } catch {
      setAside("calendars")
      trouble = String(localized: .calendarsNotLoaded)
    }
    isLoaded = true
  }

  /// Reads which calendars there are by now.
  func look() {
    load()
    (isAllowed, isAsked) = (access == true, access != nil)
    let found = isAllowed ? store.calendars(for: .event) : []
    all = found.map(\.name).sorted { ($0.account, $0.title) < ($1.account, $1.title) }
    let takes = Set(found.filter(\.allowsContentModifications).map(\.calendarIdentifier))
    writable = all.filter { takes.contains($0.id) }
    own = isAllowed ? store.defaultCalendarForNewEvents?.name : nil
    if isLoaded, isAllowed {
      var now = choice
      now.update(among: all)
      if now != choice { choice = now; keep() }
    }
  }
  /// A store made before the yes may see nothing until it has asked by itself.
  @discardableResult func ask(with asking: EKEventStore? = nil) async -> Bool {
    said = (try? await (asking ?? store).requestFullAccessToEvents()) ?? false
    look()
    return isAllowed
  }
  /// What the person last told iOS here. Its own word can stay at "never asked" until the app is opened anew.
  @ObservationIgnored private var said: Bool?
  /// Nothing before iOS has asked.
  private var access: Bool? {
    let status = EKEventStore.authorizationStatus(for: .event)
    return status == .notDetermined ? said : status == .fullAccess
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

  // A screen asks for the plans while it is drawn, so nothing that is watched may be written from here on, but for the
  // one time that the file can be read at last.

  /// As the calendars are now, which may be other ones than when they were last listed.
  func currentHiddenIDs() -> Set<String> {
    load()
    let all = store.calendars(for: .event)
    guard isLoaded else { return Set(all.map(\.calendarIdentifier)) }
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
  /// What the agent may look through. A plan that something of the app stands for is told as that already.
  func plansToTell(_ now: Date, without known: Set<String>) -> [Telling.CalendarPlan] {
    let day: TimeInterval = 24 * 3600
    guard isOpen else { return [] }
    return events(
      in: store, from: now - Double(Telling.daysBack) * day,
      to: now + Double(Telling.daysAhead) * day
    ).filter { !known.contains($0.eventIdentifier ?? "") }.map {
      .init(
        // One that repeats has the same identifier each time.
        id: "\($0.eventIdentifier ?? "") \($0.startDate.timeIntervalSince1970)",
        title: $0.title ?? "", start: $0.startDate, end: $0.endDate, isAllDay: $0.isAllDay,
        place: $0.location, calendar: $0.calendar?.title ?? "")
    }
  }
  var isOpen: Bool { access == true }
  /// Has iOS ask, if it never did.
  func askOnce() async {
    if access == nil { await ask() }
  }
  /// The one that takes a new plan, as `store` has it.
  func taking(in store: EKEventStore) -> EKCalendar? {
    load()
    let writable = store.calendars(for: .event).filter(\.allowsContentModifications)
    return choice.target(among: writable.map(\.name)).flatMap { chosen in
      writable.first { $0.calendarIdentifier == chosen.id }
    } ?? store.defaultCalendarForNewEvents
  }

  private func keep() {
    guard isLoaded else { return }
    save(choice, "calendars")
  }
}

extension EKCalendar {
  fileprivate var name: CalendarChoice.Name {
    .init(id: calendarIdentifier, title: title, account: source?.title ?? "")
  }
}

struct CalendarsView: View {
  @State private var calendars = Calendars.shared
  @State private var sending = Sending.shared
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
      Toggle(
        .calendarsInTalk,
        isOn: Binding {
          sending.may(.plans) == true
        } set: {
          sending.set(.plans, $0)
        }
      ).font(.headline).tint(.green)
      Text(.calendarsInTalkNote).font(.subheadline).foregroundStyle(.secondary)
    }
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
