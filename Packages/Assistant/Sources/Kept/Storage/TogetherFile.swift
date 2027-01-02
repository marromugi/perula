import Foundation
import Together

/// Someone the person met with their iPhones, or an outside agent they let in. Being connected shows them nothing.
public struct Companion: Codable, Identifiable, Equatable {
  /// Not a person but an outside agent, such as Claude Code, and whether it may write.
  public struct Agent: Codable, Equatable {
    public var canWrite: Bool

    public init(canWrite: Bool) { self.canWrite = canWrite }
  }
  /// Word of a project that is shared, sealed and sent as it is written here.
  public struct Offer: Codable, Equatable {
    public var id: String
    public var space: String
    public var key: SealingKey
    public var project: UUID
    public var name: String
    /// Only to be seen: the server takes nothing from whoever is given it.
    public var isViewing: Bool?
    /// A notebook, whose id stands where a project's would.
    public var isBook: Bool?
    /// The space it comes in place of, when what the other may do was changed.
    public var replaces: String?

    public init(
      id: String = freshID(), space: String, key: SealingKey, project: UUID, name: String,
      isViewing: Bool? = nil, isBook: Bool? = nil, replaces: String? = nil
    ) {
      (self.id, self.space, self.key) = (id, space, key)
      (self.project, self.name) = (project, name)
      (self.isViewing, self.isBook, self.replaces) = (isViewing, isBook, replaces)
    }
  }

  /// The space where the two leave word for each other.
  public var id: String
  public var name: String
  public var at: Date
  public var seen: Int
  public var outbox: [Offer]
  public var isGone: Bool
  public var agent: Agent?
  /// Conversations they are asked into, and were not told of yet.
  public var invites: [RoomInvite]?

  public init(id: String, name: String, at: Date = .now, agent: Agent? = nil) {
    (self.id, self.name, self.at, self.agent) = (id, name, at, agent)
    (seen, outbox, isGone) = (0, [], false)
  }
}

/// A project or a notebook as one other keeps it: a person it is used with or shown to, or one of the agents it is
/// shown to. Each has a key and a copy of its own.
public struct SharedProject: Codable, Identifiable {
  public struct Post: Codable {
    public var id: String
    public var change: Change

    public init(id: String = freshID(), change: Change) { (self.id, self.change) = (id, change) }
  }
  public var id: String
  public var companion: Companion.ID
  /// Or the notebook's id.
  public var project: Project.ID
  public var replica: Replica
  public var seen: Int
  public var outbox: [Post]
  /// What the person keeps to themself, though it is in the project.
  public var hidden: Set<UUID>
  public var isMade: Bool
  /// Shared by this person, so that its name goes out from here.
  public var isHosted: Bool
  public var isEnded: Bool
  /// What this iPhone had before the other told of it. Kept from this person by the other, it stays here.
  public var own: Set<UUID>?
  /// It was this person who ended it.
  public var isLeft: Bool?
  /// When it ended from here, whichever way, and not because the other ended it.
  public var leftAt: Date?
  /// Written by the one who shares it alone. Whoever sees it keeps it nowhere but here.
  public var isViewing: Bool?
  public var isBook: Bool?
  /// What it was called when it was offered.
  public var name: String?
  /// What came is in the replica, and the app may have been stopped before the things here were made the same.
  public var isBehind: Bool?
  /// The pictures that lie on the server for the two, whoever of them sent them. False while the server was asked and has
  /// not said yes.
  public var lent: [String: Bool]?
  /// What of each thing was written before the other was told of `OwnWords`, and is kept from them. Nothing until that
  /// was made out, and as long as it was not none of it is told.
  public var heldBack: [UUID: [String: String]]?
  /// The memos that the other wrote. Nothing until the first came after this version, and then the stamps tell.
  public var theirMemos: Set<String>?

  public init(
    id: String, companion: Companion.ID, project: Project.ID, hidden: Set<UUID> = [],
    isMade: Bool, isHosted: Bool, isViewing: Bool? = nil, isBook: Bool? = nil, name: String? = nil
  ) {
    (self.isViewing, self.isBook, self.name) = (isViewing, isBook, name)
    (self.id, self.companion, self.project, self.hidden) = (id, companion, project, hidden)
    (self.isMade, self.isHosted, isEnded) = (isMade, isHosted, false)
    (replica, seen, outbox) = (Replica(), 0, [])
    own = isHosted ? nil : hidden
    (heldBack, theirMemos) = ([:], [])
  }
}

/// Who a project or a notebook is shown to beyond those it is with already, and what of it is kept from them.
public struct Audience: Codable, Identifiable, Equatable {
  /// The project's or the notebook's.
  public var id: UUID
  /// Whoever the person connects with later sees it too.
  public var isForAll: Bool
  /// Those it is not shown to, though it is for everyone.
  public var leftOut: Set<String>
  /// False where an earlier version kept from the others what was in it before. `showAll` makes it true.
  public var isAll: Bool
  /// What was in it before, as an earlier version kept it. Nothing since.
  public var before: Set<UUID>
  /// Single things the person keeps to themself.
  public var onlyMe: Set<UUID>

  public init(
    id: UUID, isForAll: Bool = false, leftOut: Set<String> = [], isAll: Bool = true,
    before: Set<UUID> = [], onlyMe: Set<UUID> = []
  ) {
    (self.id, self.isForAll, self.leftOut) = (id, isForAll, leftOut)
    (self.isAll, self.before, self.onlyMe) = (isAll, before, onlyMe)
  }
}

/// `together.json`.
public struct TogetherFile: Codable {
  public var companions: [Companion]
  public var spaces: [SharedProject]
  /// Spaces left here and not yet on the server.
  public var leaving: [String]
  public var audiences: [Audience]?
  /// Of what is for everyone, what the person said the one they are connecting with may see.
  public var showsNext: [UUID]?
  /// Those that go between the person and others.
  public var pictures: [PictureFile]?

  public init(
    companions: [Companion] = [], spaces: [SharedProject] = [], leaving: [String] = []
  ) {
    (self.companions, self.spaces, self.leaving) = (companions, spaces, leaving)
  }
}

/// What opens the words that are shared. It is kept in the keychain alone. The keys of pictures are among those words, and so
/// lie in `together.json`.
public struct TogetherKeys: Codable {
  public var keys: [String: SealingKey]
  public var host: Together.Host?
  public var guest: Guest?
  public var bond: Bond?

  public init(
    keys: [String: SealingKey] = [:], host: Together.Host? = nil, guest: Guest? = nil,
    bond: Bond? = nil
  ) {
    (self.keys, self.host, self.guest, self.bond) = (keys, host, guest, bond)
  }
}
