import Foundation

extension HandedPictures {
  /// The one notification for what came of the pictures since the app was last open. A later one takes its place.
  public struct Notice: Equatable {
    public enum About: Equatable {
      case kept(HandedPicture.ID)
      /// The question goes back with the answer given on the notification.
      case question(HandedPicture.ID, HandedPicture.Question)
      case unread(HandedPicture.ID)
      /// `questions` are among those read, and `unread` are not.
      case several(read: Int, questions: Int, unread: Int)
    }
    public var about: About
    /// Only something new to ask makes a sound.
    public var hasSound: Bool
  }

  /// What to notify of now, once: nothing when the app is open, where the person sees it, or when nothing is new.
  public mutating func notice(isOpen: Bool) -> Notice? {
    let ended = all.indices.filter { all[$0].notice != nil && all[$0].news != .seen }
    let fresh = ended.filter { all[$0].news == .fresh }
    for index in ended { all[index].news = isOpen ? .seen : .notified }
    let abouts = ended.compactMap { all[$0].notice }
    guard !isOpen, !fresh.isEmpty, let first = abouts.first else { return nil }
    let questions = abouts.count { if case .question = $0 { true } else { false } }
    let unread = abouts.count { if case .unread = $0 { true } else { false } }
    return Notice(
      about: abouts.count == 1
        ? first
        : .several(read: abouts.count - unread, questions: questions, unread: unread),
      hasSound: fresh.contains { all[$0].state != .done(.entry) })
  }
  /// What was to be notified of could not be, so all of it is new again.
  public mutating func untold() {
    for index in all.indices where all[index].news == .notified { all[index].news = .fresh }
  }
}

extension HandedPicture {
  fileprivate var notice: HandedPictures.Notice.About? {
    switch state {
    case .asking(let question): .question(id, question)
    case .unread: .unread(id)
    case .done(.entry): .kept(id)
    case .waiting, .done(.words), .done(.dropped): nil
    }
  }
}
