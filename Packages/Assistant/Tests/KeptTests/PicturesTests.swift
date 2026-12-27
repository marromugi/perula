import Assistant
import Foundation
import Testing
import Together

@testable import Kept

/// Which pictures go to whom, and which are taken back.
struct PicturesTests {
  /// One iPhone's side of what two use together, or of what one shows the other, doing what `App/Sharing.swift` does.
  private struct Side {
    var space: SharedProject
    var items: [KeptItem] = [], entries: [Entry] = []
    var project: Project, book: Notebook?
    var file = TogetherFile()

    /// Every picture has its key before anything is told.
    mutating func tell(isForAgent: Bool = false) {
      file.prepare(items.compactMap(\.pictures.first) + entries.compactMap(\.picture))
      let pictures = file.pictures ?? []
      let there =
        if let book {
          Outgoing(book, entries, to: space, mine: ["自分"], name: "ソラ", pictures: pictures)
        } else {
          Outgoing(
            project, items, [], to: space, isForAgent: isForAgent, nameless: "写真",
            pictures: pictures)
        }
      there.tell(&space, others: [])
    }
    mutating func take(_ changes: [Change]) { for change in changes { _ = space.take(change) } }
    mutating func send(to other: inout Side) {
      tell()
      other.take(space.outbox.map(\.change))
      space.outbox = []
    }
    /// It came, and is kept under this name.
    mutating func receive(_ key: PictureKey, as name: String) {
      file.pictures = (file.pictures ?? []) + [PictureFile(name: name, key: key, isMine: false)]
    }
    func isComing(_ thing: UUID) -> Bool { space.isComing(thing, file.pictures ?? []) }
  }
  private let wedding = Project(name: "春の結婚式")
  private func item(_ picture: String?) -> KeptItem {
    KeptItem(
      pictures: picture.map { [$0, "second"] } ?? [], state: .settled,
      filed: .init(project: wedding.id, kind: "式場"))
  }
  private func sides(_ access: Access = .edit, book: Notebook? = nil) -> (Side, Side) {
    func side(_ isHosted: Bool) -> Side {
      Side(
        space: SharedProject(
          id: "s", companion: isHosted ? "yuki" : "sora", project: book?.id ?? wedding.id,
          isMade: true, isHosted: isHosted, isViewing: access == .view ? true : nil,
          isBook: book == nil ? nil : true),
        project: wedding, book: book)
    }
    return (side(true), side(false))
  }

  @Test(arguments: [Access.view, .edit]) func theOneOnTheScreenIsTold(_ access: Access) throws {
    var (sora, yuki) = sides(access)
    let hall = item("hall.jpg"), plain = item(nil)
    sora.items = [hall, plain]
    sora.send(to: &yuki)
    let key = try #require(sora.file.pictures?.sent("hall.jpg"))
    #expect(yuki.space.picturesFromOther == ["item:\(hall.id)": key])
    #expect(sora.space.picturesToLend == [key.id])
    #expect(yuki.space.picturesToLend.isEmpty && sora.space.picturesFromOther.isEmpty)
    #expect(yuki.isComing(hall.id) && !yuki.isComing(plain.id) && !sora.isComing(hall.id))
    yuki.receive(key, as: "came.jpg")
    #expect(!yuki.isComing(hall.id))
    // Told once, it goes by the same key ever after.
    sora.tell()
    #expect(sora.space.outbox.isEmpty)
  }
  @Test func eachIsShownItUnderTheSameKey() {
    var (yuki, _) = sides(.view), (ao, _) = sides(.view)
    yuki.items = [item("hall.jpg")]
    yuki.tell()
    (ao.items, ao.file) = (yuki.items, yuki.file)
    ao.tell()
    #expect(yuki.space.picturesToLend == ao.space.picturesToLend)
    #expect(!yuki.space.picturesToLend.isEmpty)
  }

  @Test(arguments: [Access.view, .edit]) func whatIsHiddenIsNeitherToldNorLeftThere(
    _ access: Access
  ) throws {
    var (sora, yuki) = sides(access)
    let hall = item("hall.jpg"), secret = item("secret.jpg")
    sora.items = [hall, secret]
    sora.space.hidden = [secret.id]
    sora.send(to: &yuki)
    let key = try #require(sora.file.pictures?.sent("hall.jpg"))
    #expect(sora.space.picturesToLend == [key.id] && yuki.space.picturesFromOther.count == 1)
    sora.space.lent = [key.id: true]
    #expect(sora.space.picturesToTakeBack.isEmpty)
    // From the moment it is hidden, before the other is told.
    sora.space.hidden.insert(hall.id)
    #expect(sora.space.picturesToLend.isEmpty && sora.space.picturesToTakeBack == [key.id])
    sora.send(to: &yuki)
    #expect(sora.space.picturesToTakeBack == [key.id] && yuki.space.picturesFromOther.isEmpty)
    sora.space.hidden.remove(hall.id)
    sora.send(to: &yuki)
    #expect(sora.space.picturesToLend == [key.id] && yuki.space.picturesFromOther.count == 1)
  }
  @Test func whatEitherDeletesIsTakenBack() throws {
    var (sora, yuki) = sides()
    sora.items = [item("hall.jpg")]
    sora.send(to: &yuki)
    let key = try #require(yuki.space.picturesFromOther.values.first)
    yuki.items = sora.items
    yuki.items[0].pictures = ["came.jpg"]
    yuki.receive(key, as: "came.jpg")
    yuki.space.lent = [key.id: true]
    yuki.send(to: &sora)
    #expect(yuki.space.picturesToTakeBack.isEmpty)
    yuki.items = []
    yuki.tell()
    #expect(yuki.space.picturesToTakeBack == [key.id])
  }
  @Test func nothingIsLentOrTakenBackWhereItIsOver() {
    var (sora, yuki) = sides(.view)
    sora.items = [item("hall.jpg")]
    sora.send(to: &yuki)
    (sora.space.lent, yuki.space.lent) = (["old": true], ["old": true])
    // Whoever only sees has nothing there to take back.
    #expect(yuki.space.picturesToTakeBack.isEmpty && yuki.space.picturesToLend.isEmpty)
    #expect(!yuki.space.picturesFromOther.isEmpty)
    (sora.space.isEnded, yuki.space.isEnded) = (true, true)
    #expect(sora.space.picturesToTakeBack.isEmpty && sora.space.picturesToLend.isEmpty)
    #expect(yuki.space.picturesFromOther.isEmpty)
  }

  @Test func whatWasUsedTogetherCanStillBeFetchedWhenItIsOver() {
    var (sora, yuki) = sides()
    let hall = item("hall.jpg")
    sora.items = [hall]
    sora.send(to: &yuki)
    yuki.space.isEnded = true
    #expect(yuki.space.picturesFromOther.count == 1)
    // Nobody is told to wait for it, and nothing goes back there.
    #expect(!yuki.isComing(hall.id))
    #expect(yuki.space.picturesToLend.isEmpty && yuki.space.picturesToTakeBack.isEmpty)
  }
  /// Asked for and never answered, it may lie there all the same.
  @Test func whatMayLieThereIsTakenBackToo() throws {
    var (sora, yuki) = sides(.view)
    let hall = item("hall.jpg")
    sora.items = [hall]
    sora.send(to: &yuki)
    let id = try #require(sora.space.picturesToLend.first)
    #expect(sora.space.picturesYetToLend == [id])
    sora.space.lent = [id: false]
    #expect(sora.space.picturesYetToLend == [id] && sora.space.picturesToTakeBack.isEmpty)
    sora.space.hidden.insert(hall.id)
    #expect(sora.space.picturesYetToLend.isEmpty && sora.space.picturesToTakeBack == [id])
    sora.space.hidden.remove(hall.id)
    sora.space.lent = [id: true]
    #expect(sora.space.picturesYetToLend.isEmpty)
  }

  /// Taken back, or about to be, it may be gone from there. The answer may get lost, and the other may have deleted it.
  @Test func whatIsShownAgainIsSentAgain() throws {
    var (sora, yuki) = sides()
    let hall = item("hall.jpg")
    sora.items = [hall]
    sora.send(to: &yuki)
    let id = try #require(sora.space.picturesToLend.first)
    sora.space.lent = [id: true]
    sora.tell()
    #expect(sora.space.lent == [id: true])
    sora.space.hidden.insert(hall.id)
    sora.tell()
    #expect(sora.space.lent == [id: false])
    sora.space.hidden.remove(hall.id)
    sora.tell()
    #expect(sora.space.picturesYetToLend == [id])
    // It is worth keeping, although nothing is to be sent.
    let nobody = Outgoing(wedding, [], [], to: sora.space, isForAgent: false, nameless: "写真")
    nobody.tell(&sora.space, others: [])
    sora.space.lent = [id: true]
    #expect(nobody.tell(&sora.space, others: []) && !nobody.tell(&sora.space, others: []))
  }
  @Test func whatIsNotHereIsNotEmptiedForTheOther() throws {
    var (sora, yuki) = sides()
    sora.items = [item("hall.jpg")]
    sora.send(to: &yuki)
    let key = try #require(yuki.space.picturesFromOther.values.first)
    yuki.items = sora.items
    yuki.items[0].pictures = []
    // Word of the file was kept, and the file was not.
    yuki.receive(key, as: "came.jpg")
    yuki.send(to: &sora)
    #expect(yuki.space.picturesFromOther.count == 1 && sora.space.picturesToLend == [key.id])
  }
  @Test func anotherOneForWhatCameIsTold() throws {
    var (sora, yuki) = sides()
    sora.items = [item("hall.jpg")]
    sora.send(to: &yuki)
    let key = try #require(yuki.space.picturesFromOther.values.first)
    yuki.items = sora.items
    yuki.items[0].pictures = ["yukis.jpg", "came.jpg"]
    yuki.receive(key, as: "came.jpg")
    yuki.send(to: &sora)
    #expect(sora.space.picturesFromOther.values.first == yuki.file.pictures?.sent("yukis.jpg"))
    #expect(sora.space.picturesToLend.isEmpty)
  }

  /// Until it is here, what this iPhone has says nothing of it, or it would be emptied for both.
  @Test func whatIsOnItsWayStaysTheOthers() throws {
    var (sora, yuki) = sides()
    let hall = item("hall.jpg")
    sora.items = [hall]
    sora.send(to: &yuki)
    let key = try #require(yuki.space.picturesFromOther.values.first)
    for own in [nil, "own.jpg"] as [String?] {
      yuki.items = [hall]
      yuki.items[0].pictures = own.map { [$0] } ?? []
      yuki.tell()
      #expect(yuki.space.picturesFromOther.values.first == key)
      #expect(yuki.space.picturesToLend.isEmpty)
    }
    yuki.items[0].pictures = ["came.jpg", "own.jpg"]
    yuki.receive(key, as: "came.jpg")
    yuki.send(to: &sora)
    #expect(sora.space.picturesToLend == [key.id])
    #expect(yuki.space.picturesToLend.isEmpty)
  }
  @Test func whatCameGoesOnUnderAKeyOfThePersonsOwn() throws {
    var (sora, yuki) = sides()
    yuki.items = [item("yukis.jpg")]
    yuki.send(to: &sora)
    let hers = try #require(sora.space.picturesFromOther.values.first)
    sora.items = yuki.items
    sora.items[0].pictures = ["came.jpg"]
    sora.receive(hers, as: "came.jpg")
    var (toAo, ao) = sides(.view)
    (toAo.items, toAo.file) = (sora.items, sora.file)
    toAo.send(to: &ao)
    let his = try #require(ao.space.picturesFromOther.values.first)
    #expect(his.id != hers.id && his == toAo.file.pictures?.sent("came.jpg"))
    // Yuki still has it from herself.
    sora.file = toAo.file
    sora.tell()
    #expect(sora.space.picturesToLend.isEmpty)
  }
  @Test func anotherOneInItsPlaceIsTold() throws {
    var (sora, yuki) = sides()
    sora.items = [item(nil)]
    sora.send(to: &yuki)
    yuki.items = sora.items
    yuki.items[0].pictures = ["yukis.jpg"]
    yuki.send(to: &sora)
    #expect(sora.space.picturesFromOther.values.first == yuki.file.pictures?.sent("yukis.jpg"))
    yuki.items[0].pictures = []
    yuki.send(to: &sora)
    #expect(sora.space.picturesFromOther.isEmpty)
  }

  @Test(arguments: [Access.view, .edit], [true, false]) func receiptsGoOnlyToWhoItIsUsedWith(
    _ access: Access, isMoney: Bool
  ) {
    let book = Notebook(name: "ノート", isMoney: isMoney)
    var (sora, yuki) = sides(access, book: book)
    sora.entries = [Entry(notebook: book.id, picture: "receipt.jpg")]
    sora.send(to: &yuki)
    let goes = access == .edit || !isMoney
    #expect(yuki.space.picturesFromOther.count == (goes ? 1 : 0))
    #expect(sora.space.picturesToLend.count == (goes ? 1 : 0))
    let words = yuki.space.replica.items.values.flatMap(\.values).compactMap(\.text)
    #expect(goes || !words.contains { PictureKey($0) != nil })
  }
  @Test(arguments: [Access.view, .edit], [true, false]) func saysWhetherAPictureGoesToAnyone(
    _ access: Access, _ isMoney: Bool
  ) {
    var file = TogetherFile()
    let space = sides(access).0.space
    file.companions = [Companion(id: "yuki", name: "ゆき")]
    file.spaces = [space]
    #expect(file.givesPictures(in: wedding.id, isMoney: isMoney) == (access == .edit || !isMoney))
    #expect(!file.givesPictures(in: UUID(), isMoney: isMoney))
    file.spaces[0].isEnded = true
    #expect(!file.givesPictures(in: wedding.id, isMoney: isMoney))
    file.spaces = [space]
    file.companions[0].agent = .init(canWrite: true)
    #expect(!file.givesPictures(in: wedding.id, isMoney: isMoney))
    file.companions = [Companion(id: "sora", name: "ソラ")]
    file.spaces = [sides(.view).1.space]
    #expect(!file.givesPictures(in: wedding.id, isMoney: isMoney))
  }
  @Test func saysThatAPictureGoesWhereOneOfSeveralGetsIt() {
    var file = TogetherFile()
    #expect(!file.givesPictures(in: wedding.id, isMoney: true))
    var other = sides().0.space, viewed = sides(.view).0.space
    (other.id, other.project) = ("other", UUID())
    (viewed.id, viewed.companion) = ("viewed", "ao")
    file.companions = [Companion(id: "yuki", name: "ゆき"), Companion(id: "ao", name: "あお")]
    file.spaces = [other, viewed]
    #expect(!file.givesPictures(in: wedding.id, isMoney: true))
    file.spaces.append(sides().0.space)
    #expect(file.givesPictures(in: wedding.id, isMoney: true))
    file.companions[0].isGone = true
    #expect(!file.givesPictures(in: wedding.id, isMoney: true))
  }
  @Test func aBookThatBecomesOneOfAccountsTakesItsPicturesBack() throws {
    let book = Notebook(name: "ノート", isMoney: false)
    var (sora, yuki) = sides(.view, book: book)
    sora.entries = [Entry(notebook: book.id, picture: "receipt.jpg")]
    sora.send(to: &yuki)
    sora.space.lent = .init(uniqueKeysWithValues: sora.space.picturesToLend.map { ($0, true) })
    sora.book?.isMoney = true
    sora.send(to: &yuki)
    #expect(yuki.space.picturesFromOther.isEmpty && sora.space.picturesToTakeBack.count == 1)
  }
  @Test func aReceiptOnItsWayIsWaitedFor() throws {
    let book = Notebook(name: "ノート", isMoney: true)
    var (sora, yuki) = sides(book: book)
    let entry = Entry(notebook: book.id, picture: "receipt.jpg")
    sora.entries = [entry]
    sora.send(to: &yuki)
    #expect(yuki.isComing(entry.id))
    yuki.receive(try #require(yuki.space.picturesFromOther.values.first), as: "came.jpg")
    #expect(!yuki.isComing(entry.id))
  }
  /// What it says is read for Claude, and only what the person handed over is.
  @Test func whatTheOtherSentIsNotThePersonsOwn() {
    let files = [PictureFile(name: "came.jpg", key: PictureKey(), isMine: false)]
    var bare = KeptItem(text: "式場")
    bare.take("came.jpg", inPlaceOf: [])
    #expect(bare.pictures == ["came.jpg"] && bare.ownPictures(files).isEmpty && !bare.hasOwnPicture)
    var pictured = KeptItem(pictures: ["own.jpg"])
    pictured.isPictured = true
    pictured.take("old.jpg", inPlaceOf: [])
    pictured.take("came.jpg", inPlaceOf: ["old.jpg"])
    #expect(pictured.pictures == ["came.jpg", "own.jpg"] && pictured.hasOwnPicture)
    #expect(pictured.ownPictures(files) == ["own.jpg"])
  }
  @Test func anAgentIsToldOfNone() {
    var (sora, _) = sides()
    sora.items = [item("hall.jpg")]
    sora.tell(isForAgent: true)
    #expect(sora.space.picturesToLend.isEmpty)
    #expect(!sora.space.outbox.contains { $0.change.fields.keys.contains(SharedProject.picture) })
  }
  /// Its key is made before it is told of; without one there is nothing to say yet.
  @Test func aPictureWithoutAKeySaysNothing() {
    let (sora, _) = sides()
    var space = sora.space
    Outgoing(wedding, [item("hall.jpg")], [], to: space, isForAgent: false, nameless: "写真")
      .tell(&space, others: [])
    #expect(space.picturesToLend.isEmpty)
    // One told of before stays until there is.
    var (yuki, _) = sides()
    yuki.items = [item("hall.jpg")]
    yuki.tell()
    let before = yuki.space.picturesToLend
    yuki.items[0].pictures = ["new.jpg"]
    Outgoing(
      wedding, yuki.items, [], to: yuki.space, isForAgent: false, nameless: "写真",
      pictures: yuki.file.pictures ?? []
    ).tell(&yuki.space, others: [])
    #expect(!before.isEmpty && yuki.space.picturesToLend == before)
  }

  @Test func seenThingsHaveTheirPictures() throws {
    var (sora, yuki) = sides(.view)
    let hall = item("hall.jpg")
    sora.items = [hall, item(nil)]
    sora.send(to: &yuki)
    let seen = try #require(Seen(yuki.space, nameless: "写真", me: "自分", name: "ゆき"))
    let key = try #require(sora.file.pictures?.sent("hall.jpg"))
    #expect(seen.pictures == [hall.id: key])
    // They are not among the person's own.
    #expect(seen.items.allSatisfy { $0.pictures.isEmpty })
  }

  // MARK: What to do, and when

  /// The side's space among all there is, with the one it is with.
  private func steps(
    _ side: Side, here: Set<String> = [], isAgent: Bool = false, isLeaving: Bool = false
  ) -> [PictureStep] {
    var file = side.file
    file.companions = [
      Companion(id: side.space.companion, name: "ゆき", agent: isAgent ? .init(canWrite: true) : nil)
    ]
    (file.spaces, file.leaving) = ([side.space], isLeaving ? [side.space.id] : [])
    return file.pictureSteps(here: here)
  }
  @Test func takesBackBeforeItLendsAndLendsBeforeItFetches() throws {
    var (sora, yuki) = sides()
    sora.items = [item("hall.jpg")]
    yuki.items = sora.items + [item("dress.jpg")]
    sora.send(to: &yuki)
    yuki.send(to: &sora)
    sora.space.lent = ["old": true]
    let mine = try #require(sora.space.picturesToLend.first)
    let (thing, key) = try #require(sora.space.picturesFromOther.first)
    #expect(
      steps(sora) == [
        .takeBack("old", in: "s"), .lend(mine, in: "s"), .fetch(key, for: thing, in: "s"),
      ])
    #expect(steps(sora, isAgent: true).isEmpty)
    sora.receive(key, as: "came.jpg")
    sora.space.lent = [mine: true, key.id: true]
    #expect(steps(sora).isEmpty)
  }
  @Test func fetchesNothingThatIsHereOrHidden() throws {
    var (sora, yuki) = sides(.view)
    let hall = item("hall.jpg")
    sora.items = [hall]
    sora.send(to: &yuki)
    let key = try #require(yuki.space.picturesFromOther.values.first)
    #expect(steps(yuki) == [.fetch(key, for: "item:\(hall.id)", in: "s")])
    #expect(steps(yuki, here: [key.id]).isEmpty)
    yuki.space.hidden = [hall.id]
    #expect(steps(yuki).isEmpty && !yuki.isComing(hall.id))
  }
  @Test func fetchesTheRestOfWhatIsOverUntilItIsLeft() {
    for access in [Access.edit, .view] {
      var (sora, yuki) = sides(access)
      sora.items = [item("hall.jpg")]
      sora.send(to: &yuki)
      yuki.space.isEnded = true
      #expect(steps(yuki).isEmpty)
      #expect(steps(yuki, isLeaving: true).count == (access == .edit ? 1 : 0))
      yuki.space.isMade = false
      #expect(steps(yuki, isLeaving: true).isEmpty)
    }
  }
  /// One that goes wrong holds up no other.
  @Test func eachStepGoesByANameOfItsOwn() {
    let (one, other) = (PictureKey(), PictureKey())
    let steps: [PictureStep] = [one, other].flatMap { key in
      ["s", "t"].flatMap { space -> [PictureStep] in
        [
          .takeBack(key.id, in: space), .lend(key.id, in: space),
          .fetch(key, for: "item", in: space),
        ]
      }
    }
    #expect(Set(steps.map(\.name)).count == 12)
  }
  /// Whoever ends it is gone soon. Whoever it was ended for has as long as the server keeps them.
  @Test(arguments: [true, false]) func staysUntilThePicturesAreHere(byOther: Bool) throws {
    var (sora, yuki) = sides()
    let hall = item("hall.jpg"), now = Date(timeIntervalSince1970: 0)
    sora.items = [hall]
    sora.send(to: &yuki)
    let key = try #require(yuki.space.picturesFromOther.values.first)
    let step = PictureStep.fetch(key, for: "item:\(hall.id)", in: "s")
    var file = yuki.file, putOff = PutOff()
    (file.companions, file.spaces) = ([Companion(id: "sora", name: "ソラ")], [yuki.space])
    file.end("s", byOther: byOther, at: now)
    func awaits(_ time: Double, lost: Set<String> = [], _ file: TogetherFile) -> Bool {
      file.awaitsPictures("s", here: [], lost: lost, putOff, at: now + time)
    }
    #expect(awaits(0, file) && awaits(86400, file))
    putOff.add(step, at: now + 599)
    // It failed before the ten minutes were over, and gets another try after them.
    #expect(awaits(600, file) && awaits(86400, file))
    putOff.add(step, at: now + 600)
    #expect(awaits(599, file) && awaits(600, file) == byOther)
    #expect(!awaits(0, lost: [step.name], file))
    #expect(!file.awaitsPictures("t", here: [], lost: [], putOff, at: now))
    file.pictures = [PictureFile(name: "came.jpg", key: key, isMine: false)]
    #expect(!awaits(0, file))
  }
  @Test func waitsTwiceAsLongEachTimeUpToFiveMinutes() {
    var putOff = PutOff()
    let step = PictureStep.lend("a", in: "s"), now = Date(timeIntervalSince1970: 0)
    #expect(!putOff.holds(step, at: now))
    for wait in [4.0, 8, 16, 32, 64, 128, 256, 300, 300] {
      putOff.add(step, at: now)
      #expect(putOff.holds(step, at: now + wait - 0.1) && !putOff.holds(step, at: now + wait))
    }
    #expect(!putOff.holds(.takeBack("a", in: "s"), at: now))
    putOff.remove(step)
    putOff.add(step, at: now)
    #expect(!putOff.holds(step, at: now + 4))
  }

  @Test func filesKeepTheirKeysForAsLongAsTheyAreHere() throws {
    var file = TogetherFile()
    file.prepare(["a", "b"])
    let first = file.pictures
    file.prepare(["b", "a"])
    #expect(file.pictures == first && first?.count == 2)
    #expect(!(file.pictures ?? []).isFromOther("a"))
    file.pictures?.append(PictureFile(name: "a", key: PictureKey(), isMine: false))
    #expect((file.pictures ?? []).isFromOther("a") && !(file.pictures ?? []).isFromOther("b"))
    let came = try #require(file.pictures?.last)
    #expect(file.pictures?.came(came.key) == "a" && file.pictures?.came(PictureKey()) == nil)
    file.pictures?.append(PictureFile(name: "gone", key: PictureKey(), isMine: false))
    file.forget(allBut: ["a", "c"])
    #expect(file.pictures?.map(\.name) == ["a", "a"])
  }
}

struct PictureKeyTests {
  private let picture = Data("a picture".utf8)

  @Test func opensWithWhatWasTold() throws {
    let key = PictureKey(), sealed = try key.seal(picture)
    let told = try #require(PictureKey(key.words))
    #expect(told == key && sealed.range(of: picture) == nil)
    #expect(try told.open(sealed) == picture)
  }
  @Test func opensNothingElse() throws {
    let key = PictureKey(), sealed = try key.seal(picture)
    #expect(throws: Unreadable.self) { try PictureKey().open(sealed) }
    #expect(throws: Unreadable.self) { try key.open(sealed.dropLast()) }
    #expect(throws: Unreadable.self) { try key.open(Data()) }
    // Another picture can't be put in its place, even with the same key.
    let other = try #require(
      PictureKey(freshID() + key.words.drop { $0 != "|" }))
    #expect(throws: Unreadable.self) { try other.open(sealed) }
  }
  /// The id is asked for at the server and names a file here.
  @Test func readsOnlyWhatThisAppWrites() {
    let words = PictureKey().words, bytes = words.split(separator: "|")[1]
    for bad in [
      "", "|", "../../kept|\(bytes)", "\(String(repeating: "A", count: 32))|\(bytes)",
      "\(words)|", "\(words.prefix(33))", "\(words.prefix(33))AAAA", " \(words)",
      "\(words.prefix(31))|\(bytes)", "\(words.prefix(32))\n|\(bytes)",
    ] {
      #expect(PictureKey(bad) == nil, "\(bad)")
    }
  }
}
