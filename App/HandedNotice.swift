import Kept
import SwiftUI
import UserNotifications

extension HandedPicture {
  /// What can be pressed, on the screen and on a notification.
  enum Choice: String {
    case yes, fix, no, fields, words, notebook, reply, retake, write
  }
  /// What the person wants to do with one that takes more than a press.
  struct Wish: Equatable, Identifiable {
    enum Does { case change, write, reply, retake }
    let picture: UUID, does: Does
    var id: String { "\(picture) \(does)" }
  }
}

extension HandedPicture {
  /// What can be done with one whose answers depend on what there is.
  var hasWords: Bool { words?.isEmpty == false }
  static var hasNotebook: Bool { !Notebooks.shared.books.isEmpty }

  /// The buttons of its notification: those the screen would show.
  var category: String {
    guard case .asking(let question) = state else {
      return Self.hasNotebook ? "handed.unread.book" : "handed.unread"
    }
    switch question {
    case .isAmount, .isDay: return "handed.right"
    case .amount: return "handed.amount"
    case .isSame: return "handed.same"
    case .makeNotebook: return isMade ? "handed.add" : "handed.make"
    case .isSeen: return "handed.seen"
    case .what:
      return "handed.what" + (hasWords ? ".words" : "") + (Self.hasNotebook ? ".book" : "")
    }
  }
}

extension Money {
  /// As it is said in a sentence.
  var spoken: String {
    Locale.current.isJapanese
      ? amount.formatted(
        .currency(code: currency).presentation(.fullName).precision(.fractionLength(0...2))) : said
  }
}

extension HandedPicture {
  private var book: Notebook? {
    proposed ?? entry.flatMap { entry in Notebooks.shared.books.first { $0.id == entry.notebook } }
  }
  /// The notebook it would make is there already, by the answer about another picture.
  var isMade: Bool {
    state == .asking(.makeNotebook)
      && Notebooks.shared.books.contains { $0.name == proposed?.name }
  }
  /// Who else sees the notebook it goes into.
  var seers: String? { book.flatMap { Sharing.shared.partner(of: $0.id) } }
  private func value(_ field: Field.ID) -> String? { entry?.values[field]?.text }

  /// What is asked, or said of one that could not be read.
  var title: String {
    guard case .asking(let question) = state else {
      return state == .waiting
        ? String(localized: .handedPictureWhat) : String(localized: .handedUnread)
    }
    switch question {
    case .isAmount(let field):
      return value(field).flatMap(Money.init).map { String(localized: .handedIsAmount($0.spoken)) }
        ?? String(localized: .handedAmount)
    case .amount: return String(localized: .handedAmount)
    case .isDay(let field):
      let day = KeptItem.day(value(field))?.date ?? at
      // The year is said when it may be what is wrong.
      let isThisYear = Calendar.current.isDate(day, equalTo: at, toGranularity: .year)
      let way = Date.FormatStyle.dateTime.month(.wide).day()
      return String(localized: .handedIsDay(day.formatted(isThisYear ? way : way.year())))
    case .isSame: return String(localized: .handedIsSame)
    case .makeNotebook:
      let name = proposed?.name ?? ""
      return String(localized: isMade ? .handedAddTo(name) : .handedMakeOne(name))
    case .isSeen: return String(localized: .handedKeepThis)
    case .what: return String(localized: .handedPictureWhat)
    }
  }
  /// Why it is asked, with what is known of it.
  var note: String {
    guard case .asking(let question) = state else {
      return state == .waiting
        ? String(localized: Self.hasNotebook ? .handedNotSent : .handedNotSentOnly)
        : String(localized: .handedStillThere)
    }
    let known = book.flatMap { entry?.name($0) }
    let day = book.flatMap { entry?.moment($0) }.map { KeptItem.say($0.date, $0.hasTime) }
    let sum = book.flatMap { entry?.money($0)?.said }
    switch question {
    case .isAmount: return Self.lines([known, day].dotted, String(localized: .handedNotInWords))
    case .amount: return Self.lines([known, day].dotted, String(localized: .handedAmountUnread))
    case .isDay: return Self.lines([known, sum].dotted, String(localized: .handedDayNotYet))
    case .isSame:
      return Self.lines([known, day, sum].dotted, String(localized: .handedTwin))
    case .isSeen: return Self.lines(seen, audience, alsoSent)
    case .makeNotebook where isMade: return known ?? ""
    case .makeNotebook:
      return Self.lines(
        known,
        String(
          localized: .handedMakeFields(
            (proposed?.shown.map(\.name) ?? []).formatted(.list(type: .and, width: .narrow)))))
    case .what(let said): return said ?? String(localized: .handedUnclear)
    }
  }
  /// All that the others will see beside the picture, of which `alsoSent` tells.
  private var seen: String {
    let all = (book?.shown ?? []).map { field in entry?.values[field.id].map { said(field, $0) } }
    let currency = book.flatMap { entry?.money($0)?.currency } ?? "JPY"
    let items = entry?.items?.map {
      "\($0.name) \(Money(amount: $0.price, currency: currency).said)"
    }
    return Self.lines(all.dotted, items?.formatted(.list(type: .and, width: .narrow)))
  }
  /// Who will see it.
  private var audience: String? {
    Sharing.shared.isHidden(id, in: book?.id)
      ? String(localized: .entryOnlyYou) : seers.map { String(localized: .tileSeenToo($0)) }
  }
  /// Who gets the picture itself. Receipts go only to the one a notebook is used with.
  private var alsoSent: String? {
    guard let book, !Sharing.shared.isHidden(id, in: book.id),
      Sharing.shared.stored.givesPictures(in: book.id, isMoney: book.isMoney)
    else { return nil }
    return String(localized: book.isMoney ? .handedPictureWith : .handedPictureToo)
  }
  /// What its notification says under the title. A banner cuts off what comes last, so who will see
  /// it comes first.
  var told: (subtitle: String, body: String) {
    state == .asking(.isSeen) ? (audience ?? "", Self.lines(alsoSent, seen)) : ("", note)
  }
  /// What a yes given on the notification holds for.
  var reach: String { Self.lines(audience, alsoSent) }
  private static func lines(_ parts: String?...) -> String {
    parts.compactMap(\.self).filter { !$0.isEmpty }.joined(separator: "\n")
  }
}

extension Handing.Word {
  var words: String {
    switch kind {
    case .taken: String(localized: .handedTaken)
    case .offline: String(localized: .handedOffline)
    case .silent: String(localized: .handedSilent)
    case .usedUp: String(localized: .handedRest)
    case .signedOut: String(localized: .handedSignIn)
    }
  }
}

extension Entry {
  /// Its name and its amount, side by side.
  func brief(_ book: Notebook) -> String { [name(book), money(book)?.said].dotted }
}

extension Handing {
  /// One notification stands for all, so a later one takes its place.
  static let notice = "handed"

  static var categories: [UNNotificationCategory] {
    func button(
      _ choice: HandedPicture.Choice, _ title: String,
      _ options: UNNotificationActionOptions = []
    ) -> UNNotificationAction {
      .init(identifier: choice.rawValue, title: title, options: options)
    }
    let drop = button(.no, String(localized: .handedLeaveOut), .destructive)
    let none = button(.no, String(localized: .handedDiscard), .destructive)
    let retake = button(.retake, String(localized: .handedRetake), .foreground)
    let write = button(.write, String(localized: .handedByHand), .foreground)
    let copy = button(.words, String(localized: .handedKeepWords))
    let putIn = button(.notebook, String(localized: .handedPutIn), .foreground)
    let nothing = button(.no, String(localized: .handedNothing), .destructive)
    let reply = UNTextInputNotificationAction(
      identifier: HandedPicture.Choice.reply.rawValue,
      title: String(localized: .handedWriteBack), options: [],
      textInputButtonTitle: String(localized: .actionSend), textInputPlaceholder: "")
    let all: [(String, [UNNotificationAction])] = [
      (
        "handed.right",
        [
          button(.yes, String(localized: .handedYes)),
          button(.fix, String(localized: .handedFix), .foreground), drop,
        ]
      ),
      (
        "handed.seen",
        [
          button(.yes, String(localized: .handedKeep)),
          button(.fix, String(localized: .handedFix), .foreground), drop,
        ]
      ),
      ("handed.amount", [button(.fix, String(localized: .handedEnter), .foreground), drop]),
      (
        "handed.same",
        [
          button(.no, String(localized: .handedSame)),
          button(.yes, String(localized: .handedOther)),
        ]
      ),
      (
        "handed.make",
        [
          button(.yes, String(localized: .handedMakeIt)),
          button(.fields, String(localized: .handedChangeFields), .foreground),
          button(.no, String(localized: .handedNoThanks), .destructive),
        ]
      ),
      (
        "handed.add",
        [
          button(.yes, String(localized: .handedKeep)),
          button(.no, String(localized: .handedNoThanks), .destructive),
        ]
      ),
      ("handed.what", [nothing, reply]),
      ("handed.what.words", [copy, nothing, reply]),
      ("handed.what.book", [putIn, nothing, reply]),
      ("handed.what.words.book", [copy, putIn, nothing, reply]),
      ("handed.unread", [retake, none]),
      ("handed.unread.book", [retake, write, none]),
    ]
    return all.map { .init(identifier: $0.0, actions: $0.1, intentIdentifiers: []) }
  }

  func request(for notice: HandedPictures.Notice) -> UNNotificationRequest {
    let content = UNMutableNotificationContent()
    content.categoryIdentifier = Self.notice
    if notice.hasSound { content.sound = .default }
    func ask(_ id: UUID) {
      guard let picture = picture(id) else { return }
      content.title = picture.title
      (content.subtitle, content.body) = picture.told
      content.categoryIdentifier = picture.category
    }
    func about(_ id: UUID, _ question: HandedPicture.Question? = nil) {
      var info = ["picture": id.uuidString] as [String: Any]
      info["question"] = question.flatMap { try? JSONEncoder().encode($0) }
      info["reach"] = question == .isSeen ? picture(id)?.reach : nil
      content.userInfo = info
      // A picture takes the place of the words when the notification is opened, and all that the
      // others will see has to be read before it is kept.
      if question != .isSeen, let picture = attachment(id) { content.attachments = [picture] }
    }
    switch notice.about {
    case .kept(let id):
      if let entry = Notebooks.shared.entry(id), let book = Notebooks.shared.book(entry.notebook) {
        content.title = String(localized: .handedKeptIn(book.name))
        content.body = entry.brief(book)
      }
      about(id)
    case .question(let id, let question):
      ask(id)
      about(id, question)
    case .unread(let id):
      ask(id)
      about(id)
    case .several(let read, let questions, let unread):
      content.title = Self.several(read: read, questions: questions, unread: unread)
    }
    return .init(identifier: Self.notice, content: content, trigger: nil)
  }

  static func several(read: Int, questions: Int, unread: Int) -> String {
    switch (read, questions, unread) {
    case (0, _, 2): String(localized: .handedSeveralNeither)
    case (0, _, _): String(localized: .handedSeveralNone(unread))
    case (_, 0, 0): String(localized: .handedSeveralKept(n: read))
    case (_, _, 0): String(localized: .handedSeveralAsk(n: read, q: questions))
    case (_, 0, _): String(localized: .handedSeveralUnread(n: read, unread))
    default: String(localized: .handedSeveralBoth(n: read, q: questions, unread))
    }
  }

  /// iOS takes the file away, so it is given a copy.
  private func attachment(_ id: UUID) -> UNNotificationAttachment? {
    let file = URL.temporaryDirectory.appending(path: "\(UUID()).jpg")
    let image = image(id) ?? Notebooks.shared.entry(id).flatMap(Notebooks.shared.picture)
    guard let data = image?.jpegData(compressionQuality: 0.8), (try? data.write(to: file)) != nil
    else { return nil }
    return try? UNNotificationAttachment(identifier: "picture", url: file)
  }
}
