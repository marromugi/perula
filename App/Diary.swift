import Assistant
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

/// Every page of the diary. The one of the day before is written by itself once the app is open, and any other when it is
/// asked for.
@Observable final class Diary {
  enum Trouble { case notAllowed, signedOut, usedUp, failed }
  static let shared = Diary()
  private var kept = DaysFile()
  private(set) var writing: Set<String> = []
  private(set) var troubles: [String: Trouble] = [:]
  @ObservationIgnored private var isLoaded = false

  private init() { load() }
  /// Takes up what could not be read while the iPhone was locked.
  func load() {
    guard !isLoaded else { return }
    switch Safekeeping.shared.read(\.days) {
    case .notYet: return
    case .kept(let file): (kept, isLoaded) = (file, true); return
    case .inFile: break
    }
    let url = file("days")
    guard FileManager.default.fileExists(atPath: url.path) else { isLoaded = true; return }
    guard (try? Data(contentsOf: url)) != nil else { return }
    kept = stored("days") ?? DaysFile()
    isLoaded = true
  }

  var pages: [DayPage] { kept.pages }
  func page(_ day: String) -> DayPage? { kept.page(day) }
  func read(_ day: String) {
    guard isLoaded, page(day)?.isRead == false else { return }
    kept.read(day)
    Safekeeping.shared.save(kept, \.days, "days")
  }

  /// What came about on a day that is over, as far as it may be sent.
  func gathering(_ date: Date) -> DayGathering {
    DayGathering(
      before: Calendar.current.date(byAdding: .day, value: 1, to: date) ?? date,
      items: Bag.shared.items, projects: Projects.shared.stored, notebooks: Notebooks.shared.all,
      arrivals: Now.shared.arrivals, permits: Sending.shared.permits, nameless: KeptItem.nameless)
  }

  /// Has the page of the day before there before anyone looks for it. What went wrong is told where the diary is opened.
  func writeAhead(_ now: Date) {
    let day = DiaryWeek.yesterday(now)
    guard Sending.shared.may(.days) == true, troubles[day] == nil, Bag.shared.isReady,
      Projects.shared.isReady, Notebooks.shared.isReady, Now.shared.isReady
    else { return }
    write(day)
  }
  func write(_ day: String) {
    load()
    guard isLoaded, page(day) == nil, !writing.contains(day), let date = KeptItem.day(day)?.date
    else { return }
    guard Sending.shared.may(.days) == true else { troubles[day] = .notAllowed; return }
    guard let reader = Bag.shared.reader() else { troubles[day] = .signedOut; return }
    // A day would be taken for a quiet one if what was kept can't be read yet.
    guard Bag.shared.isReady, Projects.shared.isReady, Notebooks.shared.isReady, Now.shared.isReady
    else { troubles[day] = .failed; return }
    let gathered = gathering(date)
    let likes = DayGathering.likes(Bag.shared.items, permits: Sending.shared.permits)
    let bag = Bag.shared, projects = Projects.shared
    let pockets = DayGathering.pockets(
      projects.all.map { ($0.name, projects.items($0.id)) }
        + bag.groups.map { ($0.name, $0.items) },
      Notebooks.shared.all, permits: Sending.shared.permits)
    troubles[day] = nil
    writing.insert(day)
    Task {
      do throws(SharedRefusal) {
        let page: DayPage
        if gathered.all.isEmpty {
          page = DayPage(
            day: day,
            try await reader.find(day, likes: likes, pockets: pockets, after: kept.foundTitles))
        } else {
          page = gathered.page(try await reader.write(day, gathered.all.map(\.happened)))
        }
        kept.put(page)
        Safekeeping.shared.save(kept, \.days, "days")
      } catch {
        switch error {
        case .signedOut: troubles[day] = .signedOut
        case .dailyLimit: troubles[day] = .usedUp
        case .failed: troubles[day] = .failed
        }
      }
      writing.remove(day)
    }
  }

  /// The pictures of what a part tells of.
  func picture(_ part: DayPage.Part) -> UIImage? {
    part.of.lazy.compactMap { subject in
      switch subject.kind {
      case .item: self.picture(ofItem: subject.id)
      case .deed:
        Projects.shared.stored.deeds.first { $0.id == subject.id }?.item.flatMap(
          self.picture(ofItem:))
      case .entry: Notebooks.shared.entry(subject.id).flatMap(Notebooks.shared.picture)
      case .arrival: nil
      }
    }.first
  }
  private func picture(ofItem id: KeptItem.ID) -> UIImage? {
    Bag.shared.items.first { $0.id == id }.flatMap { Bag.shared.picture($0, wide: true) }
  }
}
