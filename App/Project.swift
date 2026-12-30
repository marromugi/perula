import Assistant
import Foundation
import Kept

@Observable final class Projects {
  static let shared = Projects()
  private(set) var stored = ProjectsFile()
  var trouble: String?
  @ObservationIgnored private var isLoaded = false

  init() { load() }
  func load() {
    guard !isLoaded else { return }
    switch Safekeeping.shared.read(\.projects) {
    case .notYet: return
    case .kept(let file): (stored, isLoaded) = (file, true); return
    case .inFile: break
    }
    let url = file("projects")
    guard FileManager.default.fileExists(atPath: url.path) else { isLoaded = true; return }
    guard let data = try? Data(contentsOf: url) else { return }
    do { stored = try JSONDecoder().decode(ProjectsFile.self, from: data) } catch {
      setAside("projects")
      trouble = String(localized: .projectNotLoaded)
    }
    isLoaded = true
  }
  private func store() {
    guard isLoaded else { return }
    Safekeeping.shared.save(stored, \.projects, "projects")
    offer()
  }
  private func offer() { Drop.offer(all.map { .init(id: $0.id, name: $0.name) }) }

  /// Takes in what was done to the cards themselves.
  func reread() {
    guard isLoaded, case .kept(let file) = Safekeeping.shared.read(\.projects) else { return }
    stored = file
    offer()
  }

  var isReady: Bool { isLoaded }
  /// Those still going on, the newest first.
  var all: [Project] { stored.projects.filter { !$0.isPutAway }.sorted { $0.at > $1.at } }
  var away: [Project] { stored.projects.filter(\.isPutAway) }
  func project(_ id: Project.ID) -> Project? { stored.projects.first { $0.id == id } }
  func put(_ project: Project) {
    load()
    if let index = stored.projects.firstIndex(where: { $0.id == project.id }) {
      stored.projects[index] = project
    } else {
      stored.projects.append(project)
    }
    store()
  }
  /// What was in it goes back among the things kept.
  func remove(_ project: Project) {
    for item in items(project.id) { Bag.shared.take(item.id, outOf: project.id) }
    Now.shared.leave(project.id)
    Notebooks.shared.leave(project.id)
    stored.projects.removeAll { $0.id == project.id }
    Pockets.shared.forget(project.id.uuidString)
    stored.deeds.removeAll { $0.project == project.id }
    store()
  }

  func items(_ id: Project.ID) -> [KeptItem] { Bag.shared.items.filter { $0.filed?.project == id } }
  func kinds(_ id: Project.ID) -> [(name: String, items: [KeptItem])] { items(id).kinds }
  func missing(_ item: KeptItem) -> [String] { Bag.shared.items.missing(item) }

  func deeds(_ id: Project.ID) -> [Deed] {
    stored.deeds.filter { $0.project == id }.sorted { $0.at > $1.at }
  }
  /// Not read yet, one project at a time.
  var news: [Deed] {
    let unseen = stored.deeds.filter { !$0.isSeen && project($0.project)?.isPutAway == false }
    return unseen.first.map { first in unseen.filter { $0.project == first.project } } ?? []
  }
  func did(_ deed: Deed) { stored.deeds.append(deed); store() }
  func takeBack(_ deeds: Set<Deed.ID>) {
    stored.deeds.removeAll { deeds.contains($0.id) }; store()
  }
  func see(_ deeds: [Deed]) {
    for index in stored.deeds.indices
    where deeds.contains(where: { $0.id == stored.deeds[index].id }) {
      stored.deeds[index].isSeen = true
    }; store()
  }
  func forget(_ item: KeptItem.ID, in project: Project.ID? = nil) {
    stored.deeds.removeAll {
      $0.item == item && !$0.isSeen && (project == nil || $0.project == project)
    }; store()
  }
}
