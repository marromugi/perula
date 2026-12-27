import Foundation
import Together

extension SharedProject {
  /// The field that tells of a thing's picture.
  static let picture = "picture"

  /// Whether pictures go to the other at all. Those of a book of accounts are receipts, which only who it is used with sees.
  func givesPictures(isForAgent: Bool, isMoney: Bool) -> Bool {
    !isForAgent && !(isMoney && access == .view)
  }

  private func told(_ item: String) -> (key: PictureKey, isMine: Bool)? {
    guard !replica.isGone(item), let word = replica.items[item]?[Self.picture],
      let key = word.text.flatMap(PictureKey.init)
    else { return nil }
    return (key, word.stamp.by == replica.me)
  }
  private func told(isMine: Bool) -> [String: PictureKey] {
    replica.items.keys.reduce(into: [:]) { all, item in
      if let told = told(item), told.isMine == isMine { all[item] = told.key }
    }
  }
  /// What a picture is told of as, for a thing whose own is `file`. `.none` leaves what is there: the other's is not here, or
  /// the person's own can't be sent.
  func tells(_ file: String?, of item: String, _ files: [PictureFile]) -> String?? {
    if let told = told(item), !told.isMine {
      guard file != nil, let came = files.came(told.key) else { return .none }
      if came == file { return .some(told.key.words) }
    }
    guard let file else { return .some(nil) }
    return files.sent(file).map { .some($0.words) } ?? .none
  }

  /// What the other sent for each thing, by the name it goes by between the two. What was used together can still be
  /// fetched once it is over.
  public var picturesFromOther: [String: PictureKey] {
    guard !isEnded || access == .edit else { return [:] }
    return told(isMine: false).filter { item, _ in
      Self.thing(item).map { !hidden.contains($0) } ?? false
    }
  }
  /// What the other sent for one thing that this iPhone doesn't have yet.
  public func isComing(_ thing: UUID, _ files: [PictureFile]) -> Bool {
    guard !isEnded, !hidden.contains(thing),
      let told = told("\(isBook == true ? "entry" : "item"):\(thing)")
    else { return false }
    return !told.isMine && files.came(told.key) == nil
  }

  /// What is to be on the server for the other: the person's own, which are told of and not hidden since.
  public var picturesToLend: Set<String> {
    guard !isEnded, !isSeen else { return [] }
    return Set(
      told(isMine: true).filter { item, _ in Self.thing(item).map { !hidden.contains($0) } ?? false
      }
      .values.map(\.id))
  }
  /// From when it is to be taken back, nobody can tell whether it still lies there. Shown again, it is lent anew.
  mutating func doubtPictures() { for id in picturesToTakeBack { lent?[id] = false } }
  /// Those of them that the server has not said yes to.
  public var picturesYetToLend: Set<String> { picturesToLend.filter { lent?[$0] != true } }
  /// What lies there for nobody any more, whichever of the two put it there.
  public var picturesToTakeBack: Set<String> {
    guard !isEnded, !isSeen else { return [] }
    return Set((lent ?? [:]).keys).subtracting(picturesToLend).subtracting(
      picturesFromOther.values.map(\.id))
  }
}

extension KeptItem {
  /// Those the person gave, or that came with a link. What the other sent is not read, and so not sent on: the person said
  /// yes to what they hand over themself.
  public func ownPictures(_ files: [PictureFile]) -> [String] {
    pictures.filter { !files.isFromOther($0) }
  }
  /// Takes in what the other sent, before the person's own.
  public mutating func take(_ picture: String, inPlaceOf old: Set<String>) {
    if pictures.isEmpty { isPictured = false }
    pictures.removeAll(where: old.contains)
    pictures.insert(picture, at: 0)
  }
}

/// One thing to do so that each has the pictures they are to have.
public enum PictureStep: Equatable {
  case takeBack(String, in: String), lend(String, in: String)
  case fetch(PictureKey, for: String, in: String)

  /// What tells it from the others when it is put off.
  public var name: String {
    switch self {
    case .takeBack(let id, let space): "takeBack \(id) \(space)"
    case .lend(let id, let space): "lend \(id) \(space)"
    case .fetch(let key, _, let space): "fetch \(key.id) \(space)"
    }
  }
}

/// Steps that did not go well, each put off twice as long as the time before, up to five minutes.
public struct PutOff {
  private var all: [String: (tries: Int, last: Date, until: Date)] = [:]
  public init() {}
  public func holds(_ step: PictureStep, at now: Date) -> Bool {
    all[step.name].map { $0.until > now } ?? false
  }
  public mutating func add(_ step: PictureStep, at now: Date) {
    let tries = all[step.name]?.tries ?? 0
    all[step.name] = (tries + 1, now, now + min(4 * pow(2, Double(tries)), 300))
  }
  func hasFailed(_ step: PictureStep, since time: Date) -> Bool {
    all[step.name].map { $0.last >= time } ?? false
  }
  public mutating func remove(_ step: PictureStep) { all[step.name] = nil }
}

extension TogetherFile {
  /// All there is to do, what nobody is to see any more first. `here` is what others only show this person that came.
  public func pictureSteps(here: Set<String>) -> [PictureStep] {
    let open = spaces.filter { space in
      space.isMade && !space.isUnopened && (!space.isEnded || leaving.contains(space.id))
        && companions.first { $0.id == space.companion }?.agent == nil
    }
    return open.flatMap { space in
      space.picturesToTakeBack.sorted().map { .takeBack($0, in: space.id) }
    }
      + open.flatMap { space in
        space.picturesYetToLend.sorted().map { .lend($0, in: space.id) }
      } + open.flatMap { missing($0, here) }
  }
  /// Whether a space that is over is not to be left yet, for the pictures the other put in before. If the other ended it, they
  /// are waited for as long as the server has them. Ended from here, the other is to hear of it soon: after ten minutes, each
  /// is tried once more at most.
  public func awaitsPictures(
    _ space: String, here: Set<String>, lost: Set<String>, _ putOff: PutOff, at now: Date
  ) -> Bool {
    let late = spaces.first { $0.id == space }?.leftAt.map { $0 + 600 }
    return pictureSteps(here: here).contains { step in
      guard case .fetch(_, _, in: space) = step, !lost.contains(step.name) else { return false }
      return late.map { now < $0 || !putOff.hasFailed(step, since: $0) } ?? true
    }
  }
  private func missing(_ space: SharedProject, _ here: Set<String>) -> [PictureStep] {
    space.picturesFromOther.filter {
      space.isSeen ? !here.contains($0.value.id) : (pictures ?? []).came($0.value) == nil
    }.sorted { $0.key < $1.key }.map { .fetch($0.value, for: $0.key, in: space.id) }
  }

  /// Whether anyone gets the picture of what the person puts in there.
  public func givesPictures(in whole: UUID, isMoney: Bool) -> Bool {
    spaces.contains {
      $0.project == whole && !$0.isEnded && !$0.isSeen
        && $0.givesPictures(isForAgent: !isPerson($0.companion), isMoney: isMoney)
    }
  }
  /// Gives each of these files a key to be sent with, where others are to have it.
  public mutating func prepare(_ names: [String]) {
    for name in names where pictures?.sent(name) == nil {
      pictures = (pictures ?? []) + [PictureFile(name: name, key: PictureKey(), isMine: true)]
    }
  }
  /// Forgets the files that are gone from this iPhone.
  public mutating func forget(allBut names: Set<String>) {
    guard let all = pictures, !all.allSatisfy({ names.contains($0.name) }) else { return }
    pictures = all.filter { names.contains($0.name) }
  }
}
