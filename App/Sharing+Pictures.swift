import Kept
import SwiftUI
import Together

/// How far the pictures between the person and others have come. It starts anew with the app.
@Observable final class PictureCarrier {
  /// The server takes no more pictures of this person.
  fileprivate(set) var isFull = false
  /// What others show this person that is here by now.
  fileprivate(set) var here: Set<String>
  @ObservationIgnored fileprivate var isRunning = false
  @ObservationIgnored fileprivate var triesRoomAt = Date.distantPast
  @ObservationIgnored fileprivate var triesAgainAt = Date.distantPast
  @ObservationIgnored fileprivate var putOff = PutOff()
  /// What will never come, by the names of its steps.
  @ObservationIgnored fileprivate var lost: Set<String> = []
  @ObservationIgnored private let shown = NSCache<NSString, UIImage>()

  init() {
    let names =
      (try? FileManager.default.contentsOfDirectory(atPath: Self.folder.path())) ?? []
    here = Set(names.map { String($0.prefix { $0 != "." }) })
  }

  // MARK: What others show

  private static let folder = URL.applicationSupportDirectory.appending(path: "seen")
  private static func place(_ id: String) -> URL { folder.appending(path: "\(id).jpg") }
  /// Nothing until it came.
  func picture(_ key: PictureKey) -> UIImage? {
    guard here.contains(key.id) else { return nil }
    if let known = shown.object(forKey: key.id as NSString) { return known }
    guard let image = UIImage(contentsOfFile: Self.place(key.id).path) else { return nil }
    shown.setObject(image, forKey: key.id as NSString)
    return image
  }
  fileprivate func keep(_ picture: Data, _ id: String) throws {
    try FileManager.default.createDirectory(at: Self.folder, withIntermediateDirectories: true)
    var url = Self.place(id), values = URLResourceValues()
    try picture.write(
      to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    values.isExcludedFromBackup = true
    try? url.setResourceValues(values)
    here.insert(id)
  }
  fileprivate func forget(allBut ids: Set<String>) {
    for id in here.subtracting(ids) {
      try? FileManager.default.removeItem(at: Self.place(id))
      if !FileManager.default.fileExists(atPath: Self.place(id).path) { here.remove(id) }
      shown.removeObject(forKey: id as NSString)
    }
  }
}

/// Carries the pictures of what is shared, after the words. The server gets them sealed.
extension Sharing {
  /// Whether something's picture is still on its way from the other.
  func isComing(_ thing: UUID, in whole: UUID?) -> Bool {
    spaces(of: whole).contains { $0.isComing(thing, stored.pictures ?? []) }
  }

  var pictureFiles: [PictureFile] { stored.pictures ?? [] }

  /// Gives those that go to the other a key each. One whose file is gone can't be sent.
  func prepare(for space: SharedProject) {
    guard companion(space.companion)?.agent == nil else { return }
    let names =
      space.isBook == true
      ? Notebooks.shared.book(space.project).map {
        Notebooks.shared.entries($0).compactMap(\.picture)
      } ?? []
      : Projects.shared.items(space.project).compactMap(\.pictures.first)
    let known = Set((stored.pictures ?? []).filter(\.isMine).map(\.name)),
      new = names.filter { !known.contains($0) && Self.place(of: $0) != nil }
    guard !new.isEmpty else { return }
    change { $0.prepare(new) }
  }
  private static func place(of name: String) -> URL? {
    Bag.shared.place(of: name) ?? Notebooks.shared.place(of: name)
  }

  private var steps: [PictureStep] {
    stored.pictureSteps(here: carrier.here).filter { !carrier.lost.contains($0.name) }
  }
  /// What the other put in before it was over stays with this person, pictures too.
  func hasPicturesToCome(_ space: String) -> Bool {
    stored.awaitsPictures(
      space, here: carrier.here, lost: carrier.lost, carrier.putOff, at: .now)
  }

  func carry(_ link: Link) async {
    tidy()
    guard !carrier.isRunning, carrier.triesAgainAt <= .now else { return }
    carrier.isRunning = true
    defer { carrier.isRunning = false }
    // Looked for anew after each step, since the person goes on meanwhile.
    while let step = steps.first(where: { !carrier.putOff.holds($0, at: .now) }) {
      do {
        let isDone =
          switch step {
          case .takeBack(let id, let space): try await takeBack(id, in: space, link)
          case .lend(let id, let space): try await lend(id, in: space, link)
          case .fetch(let key, let item, let space):
            try await fetch(key, for: item, in: space, step.name, link)
          }
        if isDone { carrier.putOff.remove(step) } else { carrier.putOff.add(step, at: .now) }
      } catch .offline {
        carrier.putOff.add(step, at: .now)
        return
      } catch .refused(let status)
        where [401, 429].contains(status) || status >= 500
      {
        // It is the server or the sign-in, and the rest would go the same way.
        if status >= 500 { carrier.putOff.add(step, at: .now) }
        carrier.triesAgainAt = .now.addingTimeInterval(status >= 500 ? 5 : 60)
        return
      } catch {
        // The words between the two tell when it is over. Until then it is tried again later.
        carrier.putOff.add(step, at: .now)
      }
    }
    tidy()
  }
  /// Forgets what is gone from this iPhone, and deletes what others show no more.
  private func tidy() {
    let names = Set(Bag.shared.items.flatMap(\.pictures)).union(Notebooks.shared.pictures)
    if !(stored.pictures ?? []).allSatisfy({ names.contains($0.name) }) {
      change { $0.forget(allBut: names) }
    }
    carrier.forget(
      allBut: Set(
        stored.spaces.filter(\.isSeen).flatMap { $0.picturesFromOther.values.map(\.id) }))
  }
  private func note(_ id: String, _ isLent: Bool?, in space: String) {
    guard let index = index(space), stored.spaces[index].lent?[id] != isLent else { return }
    var lent = stored.spaces[index].lent ?? [:]
    lent[id] = isLent
    change { $0.spaces[index].lent = lent }
  }

  // Each of these is false when it has to be tried again.

  private func takeBack(_ id: String, in space: String, _ link: Link) async throws(Link.Failure)
    -> Bool
  {
    // Written down first: with the answer lost, it would never be sent again.
    note(id, false, in: space)
    do { try await link.call("DELETE", "spaces/\(space)/pictures/\(id)") } catch .refused(404) {}
    note(id, nil, in: space)
    // There may be room now.
    carrier.triesRoomAt = .distantPast
    return true
  }
  private func lend(_ id: String, in space: String, _ link: Link) async throws(Link.Failure) -> Bool
  {
    let path = "spaces/\(space)/pictures/\(id)"
    // Written down first: an answer that got lost must not leave it there unknown.
    note(id, false, in: space)
    do { try await link.call("PUT", path) } catch .refused(409) {
      guard carrier.triesRoomAt <= .now,
        let file = stored.pictures?.first(where: { $0.key.id == id }),
        let place = Self.place(of: file.name), let sealed = await Self.seal(place, file.key)
      else { return false }
      guard try await link.leave(sealed, as: id) else {
        (carrier.isFull, carrier.triesRoomAt) = (true, .now.addingTimeInterval(300))
        return false
      }
      carrier.isFull = false
      // Kept from the other while it was on its way, it is not shown after all.
      guard index(space).map({ stored.spaces[$0].picturesToLend.contains(id) }) ?? false else {
        return true
      }
      try await link.call("PUT", path)
    }
    note(id, true, in: space)
    return true
  }
  private func fetch(
    _ key: PictureKey, for item: String, in space: String, _ step: String, _ link: Link
  ) async throws(Link.Failure) -> Bool {
    let sealed: Data
    do {
      sealed = try await link.call("GET", "spaces/\(space)/pictures/\(key.id)")
    } catch .refused(let status) where [404, 410].contains(status) {
      // Until it is over, the other may still be sending it.
      if isOver(space) { carrier.lost.insert(step) }
      return false
    }
    guard let picture = await Self.open(sealed, key) else {
      carrier.lost.insert(step)
      return false
    }
    guard let index = index(space), stored.spaces[index].picturesFromOther[item] == key,
      let id = SharedProject.thing(item)
    else { return true }
    guard stored.spaces[index].isSeen || has(id) else {
      if isOver(space) { carrier.lost.insert(step) }
      return false
    }
    do { try take(picture, key, for: id, in: stored.spaces[index]) } catch { return false }
    return true
  }
  private func isOver(_ space: String) -> Bool {
    index(space).map { stored.spaces[$0].isEnded } ?? true
  }
  private func has(_ thing: UUID) -> Bool {
    Notebooks.shared.entry(thing) != nil || Bag.shared.items.contains { $0.id == thing }
  }
  private func take(_ picture: Data, _ key: PictureKey, for id: UUID, in space: SharedProject)
    throws
  {
    if space.isSeen { try carrier.keep(picture, key.id); return }
    let name = "\(key.id).jpg"
    if space.isBook == true {
      try Notebooks.shared.receive(picture, as: name, for: id)
    } else {
      let came = (stored.pictures ?? []).filter { !$0.isMine && $0.name != name }.map(\.name)
      try Bag.shared.receive(picture, as: name, for: id, inPlaceOf: Set(came))
    }
    if stored.pictures?.came(key) == nil {
      change {
        $0.pictures = ($0.pictures ?? []) + [PictureFile(name: name, key: key, isMine: false)]
      }
    }
    note(key.id, true, in: space.id)
  }

  // MARK: Ready to go

  /// Made anew, so that where it was taken and with what stays here.
  @concurrent nonisolated private static func seal(_ file: URL, _ key: PictureKey) async -> Data? {
    guard let picture = try? Data(contentsOf: file) else { return nil }
    let small = [1400, 1000, 700].lazy.compactMap { PagePreview.shrink(picture, to: $0) }.first {
      $0.count <= 900_000
    }
    return small.flatMap { try? key.seal($0) }
  }
  /// Made anew here as well: whatever came is a picture and nothing else.
  @concurrent nonisolated private static func open(_ sealed: Data, _ key: PictureKey) async -> Data?
  {
    (try? key.open(sealed)).flatMap { PagePreview.shrink($0, to: 1400) }
  }
}
