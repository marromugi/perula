import Assistant
import Foundation
import Testing
import Together

@testable import Kept

/// Only what was chosen may leave the iPhone.
struct OutgoingTests {
  private let wedding = Project(name: "春の結婚式", day: KeptItem.day("2027-05-16")?.date)
  private func item(_ name: String, _ note: String? = nil) -> KeptItem {
    KeptItem(
      link: URL(string: "https://example.com/hall"), note: note, state: .settled,
      finding: .init(
        kind: .place, name: name, summary: "川のそば", places: [], starts: nil, ends: nil, hours: nil),
      filed: .init(project: wedding.id, kind: "式場"))
  }
  private func plan(_ title: String, _ kept: UUID? = nil) -> Arrival {
    var plan = Arrival(title: title, at: Date(timeIntervalSince1970: 1_798_000_000))
    (plan.project, plan.kept) = (wedding.id, kept)
    return plan
  }
  private func space(_ access: Access = .edit, isHosted: Bool = true) -> SharedProject {
    SharedProject(
      id: "s", companion: "yuki", project: wedding.id, isMade: true, isHosted: isHosted,
      isViewing: access == .view ? true : nil)
  }
  private func tell(
    _ items: [KeptItem], _ plans: [Arrival] = [], _ space: inout SharedProject,
    isForAgent: Bool = false, others: [String] = []
  ) {
    Outgoing(wedding, items, plans, to: space, isForAgent: isForAgent, nameless: "写真")
      .tell(&space, others: others)
  }
  /// Every word that waits to be sent.
  private func words(_ space: SharedProject) -> String {
    space.outbox.flatMap { $0.change.fields.values }.compactMap(\.self).joined(separator: "\n")
  }

  @Test(arguments: [Access.view, .edit]) func whatIsHiddenGoesNowhere(_ access: Access) {
    let hall = item("川辺のホール"), secret = item("ないしょの店", "だれにも言わない")
    let visit = plan("下見"), gift = plan("贈り物を買う"), ofSecret = plan("ないしょの予約", secret.id)
    var space = space(access)
    space.hidden = [secret.id, gift.id]
    tell([hall, secret], [visit, gift, ofSecret], &space)
    #expect(words(space).contains("川辺のホール") && words(space).contains("下見"))
    let all = Outgoing(
      wedding, [hall, secret], [visit, gift, ofSecret], to: space, isForAgent: false,
      nameless: "写真")
    #expect(all.count == 2)
    for own in ["ないしょ", "だれにも", "贈り物"] { #expect(!words(space).contains(own)) }
    #expect(
      Set(space.outbox.map(\.change.item)) == ["project", "item:\(hall.id)", "plan:\(visit.id)"])
  }

  @Test func whatIsHiddenLaterIsTakenBack() {
    let hall = item("川辺のホール"), visit = plan("下見", hall.id)
    var space = space()
    tell([hall], [visit], &space)
    space.outbox = []
    tell([hall], [visit], &space)
    #expect(space.outbox.isEmpty)
    space.hidden = [hall.id]
    tell([hall], [visit], &space)
    #expect(space.replica.isGone("item:\(hall.id)") && space.replica.isGone("plan:\(visit.id)"))
    #expect(words(space) == "withheld\nwithheld")
    space.hidden = []
    tell([hall], [visit], &space)
    #expect(!space.replica.isGone("item:\(hall.id)") && !space.replica.isGone("plan:\(visit.id)"))
  }
  /// Offline, it was written down to be sent, and then hidden.
  @Test(arguments: [Access.view, .edit]) func whatWaitsToBeSentStaysHereOnceItIsHidden(
    _ access: Access
  ) {
    var hall = item("川辺のホール"), space = space(access)
    let visit = plan("下見", hall.id)
    tell([hall], [visit], &space)
    space.hidden = [hall.id]
    tell([hall], [visit], &space)
    #expect(!words(space).contains("川辺") && !words(space).contains("下見"))
    #expect(space.replica.isGone("item:\(hall.id)"))
    // Shown again, all of it goes out.
    space.hidden = []
    space.outbox = []
    tell([hall], [visit], &space)
    #expect(words(space).contains("川辺のホール") && words(space).contains("川のそば"))
    #expect(!space.replica.isGone("item:\(hall.id)"))
    // Known there already, it is taken back, and what was changed since is not told.
    space.outbox = []
    hall.note = "ないしょの感想"
    tell([hall], [visit], &space)
    #expect(words(space).contains("ないしょ"))
    space.hidden = [hall.id]
    tell([hall], [visit], &space)
    #expect(!words(space).contains("ないしょ") && space.replica.isGone("item:\(hall.id)"))
  }
  /// Deleted is one thing, and kept to oneself another: the second takes nothing of the other's own.
  @Test func whatIsDeletedIsToldApartFromWhatIsHidden() {
    let hall = item("川辺のホール"), dress = item("ドレス")
    var space = space()
    tell([hall, dress], [], &space)
    space.hidden = [dress.id]
    tell([], [], &space)
    #expect(space.replica.text("item:\(hall.id)", Replica.gone) == "1")
    #expect(space.replica.text("item:\(dress.id)", Replica.gone) == Replica.withheld)
  }
  @Test func onlyWhoItIsUsedWithIsToldThatItIsHidden() {
    let hall = item("川辺のホール")
    for (access, isForAgent) in [(Access.view, false), (.edit, true)] {
      var space = space(access)
      tell([hall], [], &space, isForAgent: isForAgent)
      space.hidden = [hall.id]
      tell([hall], [], &space, isForAgent: isForAgent)
      #expect(space.replica.text("item:\(hall.id)", Replica.gone) == "1")
    }
  }
  @Test func aLikeTakenBackBeforeItWasHiddenStaysTakenBack() throws {
    let hall = item("川辺のホール"), name = "item:\(hall.id)"
    var space = space(), hers = Replica(me: "yuki")
    func send() {
      for post in space.outbox { hers.take(post.change) }
      space.outbox = []
    }
    tell([hall], [], &space)
    let like = space.replica.set(name, ["like.me": "1"])
    space.outbox.append(.init(change: try #require(like)))
    send()
    let back = space.replica.set(name, ["like.me": nil])
    space.outbox.append(.init(change: try #require(back)))
    space.hidden = [hall.id]
    tell([hall], [], &space)
    send()
    space.hidden = []
    tell([hall], [], &space)
    send()
    #expect(!hers.isGone(name) && hers.text(name, "like.me") == nil)
  }
  @Test func aLikeThatWaitedIsThereOnceItIsShownAgain() throws {
    let hall = item("川辺のホール"), name = "item:\(hall.id)"
    var space = space(), hers = Replica(me: "yuki")
    func send() {
      for post in space.outbox { hers.take(post.change) }
      space.outbox = []
    }
    tell([hall], [], &space)
    send()
    let like = space.replica.set(name, ["like.me": "1"])
    space.outbox.append(.init(change: try #require(like)))
    space.hidden = [hall.id]
    tell([hall], [], &space)
    send()
    #expect(hers.isGone(name) && hers.text(name, "like.me") == nil)
    space.hidden = []
    tell([hall], [], &space)
    send()
    #expect(!hers.isGone(name) && hers.text(name, "like.me") == "1")
    tell([hall], [], &space)
    #expect(space.outbox.isEmpty)
  }

  /// To be told when leaving is each person's own, and takes the to-do from nobody.
  @Test(arguments: [Cue.leaving, .home]) func aToDoToldWhenLeavingStaysWithTheOther(_ cue: Cue)
    throws
  {
    var todo = plan("傘を買う")
    (todo.at, todo.cue) = (nil, .undecided)
    let name = "plan:\(todo.id)"
    var space = space()
    tell([], [todo], &space)
    space.outbox = []
    (todo.cue, todo.place, todo.at) = (cue, "ジム", Date(timeIntervalSince1970: 1_798_100_000))
    tell([], [todo], &space)
    #expect(space.outbox.isEmpty && !space.replica.isGone(name))
    todo.title = "大きい傘を買う"
    tell([], [todo], &space)
    #expect(words(space) == "大きい傘を買う")
    // Hidden before that was sent, and shown again: where and when it is told goes nowhere.
    space.hidden = [todo.id]
    tell([], [todo], &space)
    #expect(space.replica.isGone(name))
    space.hidden = []
    space.outbox = []
    tell([], [todo], &space)
    #expect(!space.replica.isGone(name) && words(space) == "大きい傘を買う")
    // What the other does with it leaves the cue alone, until they set a day.
    var fields = space.replica.fields(name)
    fields["done"] = "1"
    todo.become(fields, in: wedding.id, isNew: false)
    #expect(todo.cue == cue && todo.place == "ジム" && todo.answer == .yes)
    fields["starts"] = "2027-01-10T03:00:00Z"
    todo.become(fields, in: wedding.id, isNew: false)
    #expect(todo.cue == .time && todo.answer == nil)
  }

  /// When it was told is when the person left or came home.
  @Test(arguments: [Cue.leaving, .home]) func whenOneLeftGoesNowhere(_ cue: Cue) throws {
    var todo = plan("傘を買う"), space = space(), hers = Replica(me: "yuki")
    let name = "plan:\(todo.id)"
    tell([], [todo], &space)
    space.hidden = [todo.id]
    tell([], [todo], &space)
    #expect(space.replica.unsaid(name).contains("at"))
    space.hidden = []
    (todo.cue, todo.at) = (cue, Date(timeIntervalSince1970: 1_798_100_000))
    tell([], [todo], &space)
    for post in space.outbox { hers.take(post.change) }
    #expect(!hers.isGone(name) && hers.text(name, "title") == "傘を買う")
    #expect(hers.text(name, "at") == nil && hers.text(name, "by") == space.replica.me)
  }

  /// Taken away before, by an older version or by the person, it does not come back by itself.
  @Test func aToDoToldWhenLeavingThatIsGoneStaysGone() throws {
    var todo = plan("傘を買う"), space = space()
    (todo.at, todo.cue) = (nil, .undecided)
    tell([], [todo], &space)
    tell([], [], &space)
    space.outbox = []
    (todo.cue, todo.title) = (.leaving, "ないしょの傘を買う")
    tell([], [todo], &space)
    #expect(space.outbox.isEmpty && space.replica.isGone("plan:\(todo.id)"))
    todo.cue = .undecided
    tell([], [todo], &space)
    #expect(!space.replica.isGone("plan:\(todo.id)"))
  }

  /// A day the two agreed on is not emptied for the other without a word. They hear that the plan is gone.
  @Test func aPlanWithADayIsGoneOnceItIsToldWhenLeaving() {
    var visit = plan("下見"), space = space()
    visit.starts = Date(timeIntervalSince1970: 1_798_100_000)
    tell([], [visit], &space)
    space.outbox = []
    (visit.cue, visit.starts, visit.at) = (.leaving, nil, nil)
    tell([], [visit], &space)
    #expect(words(space) == "1" && space.replica.isGone("plan:\(visit.id)"))
    space.outbox = []
    tell([], [visit], &space)
    #expect(space.outbox.isEmpty)
  }

  /// One word waits and one takes its place, so counting them would tell nothing.
  @Test(arguments: [Access.view, .edit]) func saysThatSomethingWasTakenBack(_ access: Access) {
    let hall = item("川辺のホール")
    var space = space(access)
    func isTold() -> Bool {
      Outgoing(wedding, [hall], [], to: space, isForAgent: false, nameless: "写真")
        .tell(&space, others: [])
    }
    let first = isTold(), again = isTold()
    #expect(first && !again)
    space.outbox.removeAll { $0.change.item == "project" }
    space.hidden = [hall.id]
    let waiting = space.outbox.count, hidden = isTold(), after = isTold()
    #expect(space.outbox.count == waiting && hidden && !after && !words(space).contains("川辺"))
  }
  /// They have the old note, and were never told that it is gone.
  @Test func aNoteTakenOutBeforeItWasHiddenDoesNotComeBack() throws {
    var hall = item("川辺のホール"), space = space()
    hall.note = "前の感想"
    var hers = Replica(me: "yuki")
    func send() {
      for post in space.outbox { hers.take(post.change) }
      space.outbox = []
    }
    tell([hall], [], &space)
    send()
    let name = "item:\(hall.id)"
    let field = try #require(hers.fields(name).first { $0.value.contains("前の感想") }?.key)
    hall.note = nil
    tell([hall], [], &space)
    space.hidden = [hall.id]
    tell([hall], [], &space)
    send()
    #expect(hers.isGone(name) && hers.text(name, field) != nil)
    space.hidden = []
    tell([hall], [], &space)
    send()
    #expect(!hers.isGone(name) && hers.text(name, field) == nil)
    tell([hall], [], &space)
    #expect(space.outbox.isEmpty)
  }
  /// It is on their own iPhone, and would be taken off it.
  @Test func aPlanTheOtherMadeStaysWithThem() throws {
    let hall = item("川辺のホール"), visit = plan("下見", hall.id)
    var space = space(), hers = Replica(me: "yuki")
    let word = hers.set("plan:\(visit.id)", ["title": "下見", "by": "yuki"])
    space.replica.take(try #require(word))
    space.hidden = [hall.id]
    tell([hall], [visit], &space)
    #expect(!space.replica.isGone("plan:\(visit.id)"))
  }

  @Test func whatIsStillReadIsNeitherToldNorGone() {
    var hall = item("川辺のホール")
    var space = space()
    tell([hall], [], &space)
    space.outbox = []
    hall.state = .waiting
    tell([hall], [], &space)
    #expect(space.outbox.isEmpty)
    hall.state = .settled
    hall.filed?.kind = nil
    tell([hall], [], &space)
    #expect(space.outbox.isEmpty)
    tell([], [], &space)
    #expect(space.replica.isGone("item:\(hall.id)"))
  }

  @Test(arguments: [Cue.leaving, .home]) func onlyWhatIsInItAndHasATimeOrNoneIsTold(_ cue: Cue) {
    var elsewhere = plan("よその用事"), leaving = plan("家を出る時")
    elsewhere.project = UUID()
    leaving.cue = cue
    var space = space()
    tell([], [elsewhere, leaving], &space)
    #expect(space.outbox.map(\.change.item) == ["project"])
  }

  @Test func anAgentIsNotGivenPlansNorWhatItIsNotSaidToSee() {
    let hall = item("川辺のホール")
    var space = space()
    tell([hall], [plan("下見")], &space, isForAgent: true, others: ["あお"])
    #expect(words(space).contains("川辺のホール"))
    for own in ["下見", "2027-05-16", "川のそば", "あお"] { #expect(!words(space).contains(own)) }
  }

  @Test func onlyTheOneItIsUsedWithIsToldWhoElseSeesIt() {
    var space = space()
    tell([], [], &space, others: ["あお", "ケン"])
    #expect(space.replica.text("project", Outgoing.audience) == "あお\nケン")
    tell([], [], &space)
    #expect(space.replica.text("project", Outgoing.audience) == nil)
    var viewer = self.space(.view)
    tell([], [], &viewer, others: ["ゆき"])
    #expect(!words(viewer).contains("ゆき"))
    var guest = self.space(isHosted: false)
    _ = guest.replica.set("project", ["name": "春の結婚式"])
    tell([], [], &guest, others: ["ゆき"])
    #expect(!words(guest).contains("ゆき"))
  }

  @Test func whoOnlySeesItIsNotToldWhoPutItIn() {
    let hall = item("川辺のホール")
    var editor = space(), viewer = space(.view)
    tell([hall], [], &editor)
    tell([hall], [], &viewer)
    #expect(editor.replica.text("item:\(hall.id)", "by") == editor.replica.me)
    #expect(viewer.replica.text("item:\(hall.id)", "by") == nil)
  }

  @Test func invitedOneDoesNotNameIt() {
    var guest = space(isHosted: false)
    tell([item("川辺のホール")], [], &guest)
    #expect(!guest.outbox.contains { $0.change.item == "project" } && guest.outbox.count == 1)
  }

  @Test func theDayOfAnErrandIsToldOnce() {
    var errand = plan("電話"), space = space()
    tell([], [errand], &space)
    #expect(space.replica.text("plan:\(errand.id)", "at") != nil)
    space.outbox = []
    errand.at = errand.at?.addingTimeInterval(3600)
    tell([], [errand], &space)
    #expect(space.outbox.isEmpty)
    var visit = plan("下見")
    visit.starts = visit.at
    tell([], [visit], &space)
    #expect(space.replica.text("plan:\(visit.id)", "at") == nil)
  }

  @Test func onlyTheEntriesShownLeaveANotebook() {
    let shop = Field(name: "店", type: .place)
    let book = Notebook(name: "会計", isMoney: true, fields: [shop])
    func entry(_ name: String, _ book: UUID) -> Entry {
      Entry(notebook: book, values: [shop.id: .init(text: name, source: .written)])
    }
    let shown = entry("みどりスーパー", book.id), hidden = entry("ないしょの店", book.id),
      other = entry("よその店", UUID())
    var space = SharedProject(
      id: "s", companion: "yuki", project: book.id, hidden: [hidden.id], isMade: true,
      isHosted: true, isViewing: true, isBook: true)
    Outgoing(book, [shown, hidden, other], to: space, mine: ["自分"], name: "あおい")
      .tell(&space, others: [])
    #expect(Set(space.outbox.map(\.change.item)) == ["book", "entry:\(shown.id)"])
    #expect(words(space).contains("みどりスーパー"))
    #expect(!words(space).contains("ないしょ") && !words(space).contains("よその"))
    // Put away by someone it is used with, a field stays with the others.
    var put = book
    put.fields[0].isHidden = true
    var guest = space
    (guest.isHosted, guest.isViewing) = (false, nil)
    Outgoing(put, [shown], to: guest, mine: [], name: "").tell(&guest, others: [])
    #expect(guest.replica.text("book", "field.\(shop.id)") != nil)
    #expect(guest.replica.text("entry:\(shown.id)", "value.\(shop.id)") != nil)
    // A field that was taken off is told to be gone.
    var less = book
    less.fields = []
    Outgoing(less, [shown], to: space, mine: [], name: "").tell(&space, others: [])
    #expect(space.replica.text("book", "field.\(shop.id)") == nil)
    #expect(space.replica.text("entry:\(shown.id)", "value.\(shop.id)") == nil)
  }
}
