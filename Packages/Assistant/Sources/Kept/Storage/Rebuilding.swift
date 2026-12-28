import Assistant
import Cards
import Foundation

extension Carried {
  /// The files again, made from the book alone. A card that lacks what a file asks for is left out.
  public nonisolated func files() -> KeptFiles { Rebuilding(self).files }
}

private nonisolated struct Rebuilding {
  let now: Book.Reading
  let from: Carried
  /// The cards of each kind, in the order they are kept.
  let kinds: [Cards.Value: [Card]]

  init(_ from: Carried) {
    (self.from, now) = (from, from.book.reading())
    kinds = Dictionary(grouping: now.cards.values) { $0[.kind] ?? .text("") }.mapValues {
      $0.map { (Self.number($0["order"]) ?? -1, $0) }.sorted { ($0.0, $0.1.id) < ($1.0, $1.1.id) }
        .map(\.1)
    }
  }

  var files: KeptFiles {
    KeptFiles(
      items: ofKind("もの").compactMap(item),
      projects: ProjectsFile(projects: ofKind("ノート").compactMap(project), deeds: from.deeds),
      notebooks: NotebooksFile(
        books: ofKind("ノート").compactMap(notebook), entries: ofKind("記録").compactMap(entry)),
      arrivals: ofKind("やること", "予定").compactMap(arrival),
      places: ofKind("場所").compactMap(place))
  }

  private func ofKind(_ names: String...) -> [Card] {
    let all = names.flatMap { kinds[.text($0)] ?? [] }
    guard names.count > 1 else { return all }
    return all.sorted {
      (Self.number($0["order"]) ?? -1, $0.id) < (Self.number($1["order"]) ?? -1, $1.id)
    }
  }

  // MARK: One of each

  private func place(_ card: Card) -> Place? {
    guard let name = card.name, let spot = spot(card["位置"]) else { return nil }
    return Place(
      id: place(card.id), name: name, latitude: spot.0, longitude: spot.1,
      inside: from.isInside[card.id])
  }
  /// The id as the files have it, where everyone's home is `home`.
  private func place(_ id: Card.ID) -> String {
    [Place.home, Place.car].first { id == Carried.card(ofPlace: $0, of: from.book.me) } ?? id
  }

  private func project(_ card: Card) -> Project? {
    guard let isPutAway = flag(card["しまった"]), let id = UUID(uuidString: card.id),
      let at = date(card["作った時"]), let name = card.name
    else { return nil }
    return Project(
      id: id, at: at, name: name, day: words(card["日付"]).flatMap { KeptItem.day($0)?.date },
      isPutAway: isPutAway)
  }

  private func notebook(_ card: Card) -> Notebook? {
    guard let isMoney = flag(card["お金"]), let id = UUID(uuidString: card.id),
      let at = date(card["作った時"]), let name = card.name
    else { return nil }
    let fields = now.columns(in: card.id).compactMap { column -> Field? in
      guard let id = UUID(uuidString: column.id), let type = FieldType(rawValue: column.type) else {
        return nil
      }
      return Field(id: id, name: column.name, type: type, isHidden: column.isHidden)
    }
    return Notebook(id: id, at: at, name: name, isMoney: isMoney, fields: fields)
  }

  private func item(_ card: Card) -> KeptItem? {
    guard let id = UUID(uuidString: card.id), let at = date(card["作った時"]),
      let look = from.looks[card.id]
    else { return nil }
    var item = KeptItem(
      id: id, at: at, link: link(card["リンク"]), text: words(card["本文"]), note: words(card["メモ"]),
      preview: look.preview, pictures: pictures(card), state: look.state, finding: look.finding,
      shops: now.cards(in: card.id).filter { $0[.kind] == .text("店") }.compactMap(shop))
    if let project = self.id(card[.home]) {
      item.filed = Filed(project: project, kind: words(card["分類"]), facts: facts(card))
    }
    (item.isPictured, item.shape) = (look.isPictured, look.shape)
    (item.wordsInPicture, item.tries, item.next) = (look.wordsInPicture, look.tries, look.next)
    (item.shelf, item.wasThere) = (words(card["棚"]), flag(card["行った"]))
    (item.said, item.went) = (date(card["行ったと言った時"]), date(card["行った時"]))
    return item
  }
  private func shop(_ card: Card) -> KeptItem.Shop? {
    guard let id = UUID(uuidString: card.id), let name = card.name, let isSure = flag(card["確か"])
    else { return nil }
    let spot = spot(card["位置"])
    return KeptItem.Shop(
      id: id, name: name, area: words(card["地域"]), address: words(card["住所"]),
      station: words(card["駅"]), latitude: spot?.0, longitude: spot?.1, isSure: isSure)
  }
  /// The app's own names come first and in their order, and after them those of the person's own.
  private func facts(_ card: Card) -> [Fact] {
    let own = card.all("こと").keys.sorted {
      (Self.number(card[Slot("ことの順", $0)]) ?? -1, $0)
        < (Self.number(card[Slot("ことの順", $1)]) ?? -1, $1)
    }
    return (Filed.names + own).compactMap { name in
      let slot = Carried.slot(ofFact: name)
      guard let text = words(card[slot]),
        let source = words(card[.source(of: slot)]).flatMap(Fact.Source.init)
      else { return nil }
      return Fact(name: name, text: text, source: source)
    }
  }

  private func entry(_ card: Card) -> Entry? {
    guard let id = UUID(uuidString: card.id), let at = date(card["作った時"]),
      let notebook = self.id(card[.home])
    else { return nil }
    var values: [Field.ID: Kept.Value] = [:]
    for (written, source) in card.all("source") {
      guard let field = UUID(uuidString: written), let text = words(card[written]),
        let source = words(source).flatMap(Kept.Value.Source.init)
      else { continue }
      values[field] = Kept.Value(text: text, source: source)
    }
    let names = card.all("明細の名前"), prices = card.all("明細の額")
    let items = card.all("明細の番号").sorted { $0.key < $1.key }.compactMap { key, id in
      if let id = words(id), let name = words(names[key]), let price = Self.number(prices[key]) {
        Entry.Item(id: id, name: name, price: price)
      } else {
        nil
      }
    }
    let amounts = card.all("分担の額")
    let split = card.all("分担の人").sorted { $0.key < $1.key }.compactMap { key, name in
      if let name = words(name), let amount = Self.number(amounts[key]) {
        Entry.Share(name: name, amount: amount)
      } else {
        nil
      }
    }
    return Entry(
      id: id, at: at, notebook: notebook, values: values, picture: pictures(card).first,
      wordsInPicture: words(card["写真の文字"]), request: words(card["頼んだ言葉"]),
      items: items.isEmpty ? nil : items, split: split.isEmpty ? nil : split,
      project: card.all("shown").keys.min().flatMap { UUID(uuidString: $0) })
  }

  private func arrival(_ card: Card) -> Arrival? {
    guard let id = UUID(uuidString: card.id), let title = card.name, let call = from.calls[card.id]
    else { return nil }
    return Arrival(
      id: id, title: title, cue: call.cue, place: call.place.map(place), at: call.at,
      event: call.event, starts: date(card["始まる時"]),
      answer: words(card["答え"]).flatMap(Arrival.Answer.init), answered: date(card["答えた時"]),
      kept: self.id(card["について"]), wish: call.wish, wishAt: call.wishAt,
      project: self.id(card[.home]))
  }

  // MARK: One value

  private func words(_ value: Cards.Value?) -> String? { value.flatMap(Carried.words) }
  private func date(_ value: Cards.Value?) -> Date? {
    if case .instant(let date) = value { date } else { nil }
  }
  private func flag(_ value: Cards.Value?) -> Bool? {
    if case .flag(let isOn) = value { isOn } else { nil }
  }
  private func link(_ value: Cards.Value?) -> URL? {
    if case .link(let link) = value { link } else { nil }
  }
  private func id(_ value: Cards.Value?) -> UUID? {
    if case .card(let id) = value { UUID(uuidString: id) } else { nil }
  }
  private func spot(_ value: Cards.Value?) -> (Double, Double)? {
    if case .place(let latitude, let longitude) = value { (latitude, longitude) } else { nil }
  }
  private static func number(_ value: Cards.Value?) -> Decimal? {
    if case .number(let number, _) = value { number } else { nil }
  }
  private func pictures(_ card: Card) -> [String] {
    card.all("写真").sorted { $0.key < $1.key }.compactMap {
      if case .picture(let file) = $0.value { file } else { nil }
    }
  }
}
