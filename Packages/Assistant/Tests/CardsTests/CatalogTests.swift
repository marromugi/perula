import Foundation
import Testing
import Together

@testable import Cards

struct Listing {
  private var (a, b) = (Catalog(me: "a"), Catalog(me: "b"))

  private mutating func both(
    _ first: (inout Catalog) -> [Change], _ second: (inout Catalog) -> [Change]
  ) {
    let (one, two) = (first(&a), second(&b))
    b.take(one)
    a.take(two)
  }

  @Test mutating func everythingComesBackTheSame() throws {
    let label = CardLabel(id: "l", name: "金額", kind: .money, otherNames: ["値段/税込", "a#b%"])
    let person = Person(id: "p", name: "ひと", otherNames: ["あだ名"], user: "u", isHidden: true)
    let template = CardTemplate(
      id: "t", name: "会計", instruction: "洗剤は1人に付ける。",
      fields: [
        CardField(
          .init("l"), order: 1, first: .money(0, currency: "JPY"),
          rules: FieldRules(
            isRequired: true, most: 1, from: .money(0, currency: "JPY"),
            to: .money(10000, currency: "JPY"))),
        CardField(
          .init("a/b", "c#%"), order: 2, isHidden: true, rules: FieldRules(choices: ["乙/2", "甲"])),
      ])
    b.take(a.set(label) + a.set(person) + a.set(template))
    let now = try JSONDecoder().decode(Catalog.self, from: JSONEncoder().encode(b)).reading()
    #expect(now.labels == ["l": label] && now.people == ["p": person])
    #expect(now.templates == ["t": template])
  }
  /// What is written down is read by every later version, so it stays as it is here.
  @Test mutating func itIsWrittenAsBefore() {
    #expect(
      a.set(CardLabel(id: "l", name: "金額", kind: .money, otherNames: ["値段"])).map(\.fields)
        == [["what": "label", "name": "text|金額", "kind": "text|money", "also#値段": "flag|1"]])
    #expect(
      a.set(Person(id: "p", name: "ひと", user: "u")).map(\.fields)
        == [["what": "person", "name": "text|ひと", "user": "text|u", "hidden": "flag|0"]])
    let field = CardField(
      .init("x", "y"), order: 1, first: .text("甲"),
      rules: FieldRules(
        most: 2, from: .number(1, unit: nil), to: .number(3, unit: nil), choices: ["甲"]))
    #expect(
      a.set(CardTemplate(id: "t", name: "会計", fields: [field])).map(\.fields)
        == [
          [
            "what": "template", "name": "text|会計", "instruction": "text|",
            "field.order#x/y": "number|1|", "field.hidden#x/y": "flag|0",
            "field.required#x/y": "flag|0", "field.first#x/y": "text|甲",
            "field.most#x/y": "number|2|", "field.from#x/y": "number|1|",
            "field.to#x/y": "number|3|", "field.choice#x%2Fy/甲": "number|0|",
          ]
        ])
    #expect(
      CardTable.written(
        .init(id: "r", order: 1, cells: ["y": ["": .text("甲")], "z": ["p": .person("p")]]),
        under: "x"
      ).map { "\($0.key.written)=\($0.value.written)" }.sorted()
        == ["x#r/y=text|甲", "x#r/z/p=person|p", "x#r=number|1|"].sorted())
    #expect(
      ValueKind.allCases.map(\.rawValue).joined(separator: " ")
        == "text number money when place picture link flag person card table")
  }
  @Test mutating func whatIsTakenOutIsGoneAndWhatIsNotKnownStays() {
    var template = CardTemplate(
      id: "t", name: "会計", fields: [CardField(.init("x")), CardField(.init("y"))])
    a.set(template)
    a.take([
      Change(item: "t", fields: ["tune": "la|1"], stamp: .init(count: 9, by: "c"), at: .now)
    ])
    template.fields.removeLast()
    #expect(
      a.set(template).map(\.fields)
        == [["field.order#y": nil, "field.hidden#y": nil, "field.required#y": nil]])
    #expect(a.reading().templates["t"] == template)
  }
  @Test mutating func twoChangeDifferentPartsOfATemplate() {
    let old = CardTemplate(id: "t", name: "会計", fields: [CardField(.init("x"))])
    b.take(a.set(old))
    var (one, two) = (old, old)
    one.instruction = "1人に付ける。"
    two.fields[0].rules.most = 2
    both({ $0.set(one) }, { $0.set(two) })
    one.fields[0].rules.most = 2
    #expect(a.reading().templates["t"] == one && b.reading().templates["t"] == one)
  }
  @Test mutating func aMergedLabelKeepsItsValuesAndItsName() {
    b.take(
      a.set(CardLabel(id: "1", name: "費用", kind: .money))
        + a.set(CardLabel(id: "2", name: "予算", kind: .money)))
    both({ $0.merge("1", into: "2") }, { $0.merge("2", into: "1") })
    let now = a.reading()
    #expect(now.labels == b.reading().labels && now.labels.count == 1)
    #expect(now.label("1") == now.label("2"))
    #expect(now.labels(named: " 費用").count == 1 && now.labels(named: "予算").count == 1)
    let card = Card(
      id: "c", values: [Slot("1"): .text("a"), Slot("2"): .text("b"), .name: .text("")])
    #expect(now.values(of: "2", on: card).count == 2)
  }
  @Test mutating func onlyWhatIsAlikeIsMerged() {
    a.set(CardLabel(id: "1", name: "費用", kind: .money))
    a.set(CardLabel(id: "2", name: "費用", kind: .number))
    a.set(Person(id: "3", name: "甲", user: "u"))
    a.set(Person(id: "4", name: "乙", user: "v"))
    a.set(Person(id: "5", name: "丙"))
    #expect(a.merge("1", into: "2").isEmpty && a.merge("3", into: "4").isEmpty)
    #expect(a.merge("1", into: "3").isEmpty && a.merge("1", into: "1").isEmpty)
    #expect(a.merge("3", into: "5").count == 1)
    #expect(a.reading().person("3")?.user == "u" && a.reading().person("3")?.id == "5")
  }
  @Test mutating func aMergeIntoWhatIsNotHeardOfYetWaits() {
    b.take(a.set(CardLabel(id: "1", name: "費用", kind: .money)))
    let later = a.set(CardLabel(id: "2", name: "予算", kind: .money))
    b.take(a.merge("1", into: "2"))
    #expect(b.reading().label("1")?.name == "費用")
    b.take(later)
    #expect(b.reading().label("1")?.name == "予算")
  }
  @Test mutating func aNameIsFoundHoweverItIsTyped() {
    a.set(Person(id: "1", name: "Ａｎｎ"))
    a.set(Person(id: "2", name: "別", otherNames: ["ann"]))
    a.set(Person(id: "3", name: "ann", isHidden: true))
    #expect(a.reading().people(named: "ANN ").map(\.id) == ["1", "2"])
    #expect(a.reading().people(named: "an").isEmpty)
  }
}

struct Rowed {
  @Test func twoChangeTwoCellsOfARowAndNothingIsLost() {
    var (a, b) = (Book(me: "a"), Book(me: "b"))
    for index in 0..<200 {
      let row = CardTable.Row(
        id: "r\(index)", order: Decimal(index), cells: ["値段": ["": .text("1")]])
      b.take(a.set("1", CardTable.written(row, under: "品目")))
    }
    let one = a.set("1", [CardTable.cell("品目", row: "r7", column: "値段"): .text("2")])
    let two = b.set("1", [CardTable.cell("品目", row: "r7", column: "人", "p"): .person("p")])
    a.take(two)
    b.take(one)
    #expect(a.reading().cards == b.reading().cards)
    let rows = a.reading().card("1")?.table("品目").rows ?? []
    #expect(rows.count == 200 && rows.map(\.order) == rows.map(\.order).sorted())
    #expect(rows[7].cells == ["値段": ["": .text("2")], "人": ["p": .person("p")]])
  }
  @Test func aRowTakenOffIsGoneAndALaterCellOfItIsNotLost() throws {
    var (a, b) = (Book(me: "a"), Book(me: "b"))
    let rows = ["r", "r/2"].map { CardTable.Row(id: $0, cells: ["値段": ["": .text("1")]]) }
    for row in rows { b.take(a.set("1", CardTable.written(row, under: "品目"))) }
    let card = try #require(a.reading().card("1"))
    let off = a.set("1", CardTable.removing("r", under: "品目", on: card))
    #expect(a.reading().card("1")?.table("品目").rows == [rows[1]])
    a.take(b.set("1", [CardTable.cell("品目", row: "r", column: "人"): .person("p")]))
    b.take(off)
    #expect(a.reading().card("1")?.table("品目").rows.map(\.id) == ["r", "r/2"])
    #expect(a.reading().cards == b.reading().cards)
  }
}

struct Checking {
  private var catalog = Catalog(me: "a")
  private let tokyo = TimeZone(identifier: "Asia/Tokyo") ?? .gmt

  init() {
    for (name, kind) in [
      ("額", .money), ("人", .person), ("分類", .text), ("日", .when), ("数", .number), ("品目", .table),
    ] as [(String, ValueKind)] {
      catalog.set(CardLabel(id: name, name: name, kind: kind))
    }
  }
  private mutating func reasons(
    _ rules: FieldRules, _ values: [Slot: Value], _ path: CardField.Path
  ) -> [CardMark.Reason] {
    catalog.set(CardTemplate(id: "t", name: "会計", fields: [CardField(path, rules: rules)]))
    return catalog.reading().marks(on: Card(id: "1", values: values), by: "t", zone: tokyo)
      .map(\.reason)
  }

  @Test mutating func whatShouldBeThereAndIsNot() {
    let rules = FieldRules(isRequired: true)
    #expect(reasons(rules, [:], .init("額")) == [.missing])
    #expect(reasons(rules, [Slot("分類"): .text("")], .init("分類")) == [.missing])
    #expect(reasons(rules, [Slot("分類"): .text("甲")], .init("分類")) == [])
    #expect(reasons(rules, [:], .init("品目")) == [.missing])
  }
  @Test mutating func morePeopleThanThereMayBe() {
    let three = Dictionary(
      uniqueKeysWithValues: ["p", "q", "r"].map { (Slot("人", $0), Value.person($0)) })
    #expect(reasons(FieldRules(most: 2), three, .init("人")) == [.tooMany(most: 2)])
    #expect(reasons(FieldRules(most: 3), three, .init("人")) == [])
    for who in ["p", "q"] { catalog.set(Person(id: who, name: who)) }
    catalog.merge("p", into: "q")
    #expect(reasons(FieldRules(most: 2), three, .init("人")) == [])
    let same = [Slot("数", "1"): Value.number(1, unit: nil), Slot("数", "2"): .number(1, unit: nil)]
    #expect(reasons(FieldRules(most: 1), same, .init("数")) == [.tooMany(most: 1)])
  }
  @Test(
    arguments: [
      (Value.number(0, unit: nil), Value.number(0, unit: nil), nil, true),
      (.number(-1, unit: nil), .number(0, unit: nil), nil, false),
      (.number(5, unit: "kg"), nil, .number(4, unit: nil), false),
      (.number(5, unit: "kg"), .number(1, unit: "g"), nil, false),
      (.money(5, currency: "JPY"), nil, .money(5, currency: "JPY"), true),
      (.money(5, currency: "USD"), nil, .money(9, currency: "JPY"), false),
      (.clock("09:00"), .clock("10:00"), nil, false),
      (.clock("10:00"), .clock("10:00"), .clock("10:00"), true),
      (.day("2027-01-03"), .day("2027-01-03"), .day("2027-01-05"), true),
      (.day("2027-01-06"), .day("2027-01-03"), .day("2027-01-05"), false),
      (.day("2027-01"), .day("2027-01-03"), .day("2027-01-05"), true),
      (.day("2027-02"), .day("2027-01-03"), .day("2027-01-05"), false),
      (.moment("2027-01-05T23:59", zone: nil), nil, .day("2027-01-05"), true),
      (.moment("2027-01-06T00:00", zone: nil), nil, .day("2027-01-05"), false),
      (
        .span(from: "2027-01-03", to: "2027-01-05", zone: nil), .day("2027-01-03"),
        .day("2027-01-05"), true
      ),
      (
        .span(from: "2027-01-03", to: "2027-01-06", zone: nil), .day("2027-01-03"),
        .day("2027-01-05"), false
      ),
      (.span(from: "2027-01-02", to: "2027-01-05", zone: nil), .day("2027-01-03"), nil, false),
      // The first minute of the year in Tokyo.
      (.instant(Date(timeIntervalSince1970: 1_798_729_200)), .day("2027-01-01"), nil, true),
      (.instant(Date(timeIntervalSince1970: 1_798_729_199)), .day("2027-01-01"), nil, false),
    ] as [(Value, Value?, Value?, Bool)])
  func whatIsOutOfRange(_ value: Value, _ from: Value?, _ to: Value?, _ isWithin: Bool) {
    #expect(value.isWithin(from, to, tokyo) == isWithin)
  }
  @Test mutating func whatIsNotAmongTheChoices() {
    let rules = FieldRules(choices: ["食", "住"])
    #expect(reasons(rules, [Slot("分類"): .text("衣")], .init("分類")) == [.notAChoice])
    #expect(reasons(rules, [Slot("分類"): .text("住")], .init("分類")) == [])
    #expect(reasons(rules, [Slot("分類"): .number(1, unit: nil)], .init("分類")) == [.otherKind])
    #expect(reasons(rules, [Slot("分類"): .unknown("tune|la")], .init("分類")) == [])
  }
  @Test mutating func aCellIsMarkedByItsRow() {
    catalog.set(
      CardTemplate(
        id: "t", name: "会計",
        fields: [CardField(.init("品目", "人"), rules: FieldRules(isRequired: true, most: 1))]))
    let card = Card(
      id: "1",
      values: ["r1": ["p"], "r2": [], "r3": ["p", "q"]].reduce(into: [:]) { all, row in
        let cells = Dictionary(uniqueKeysWithValues: row.value.map { ($0, Value.person($0)) })
        all.merge(CardTable.written(.init(id: row.key, cells: ["人": cells]), under: "品目")) { a, _ in
          a
        }
      })
    let path = CardField.Path("品目", "人")
    #expect(
      catalog.reading().marks(on: card, by: "t", zone: tokyo) == [
        CardMark(path: path, row: "r2", reason: .missing),
        CardMark(path: path, row: "r3", reason: .tooMany(most: 1)),
      ])
  }
  @Test func aCardWithoutATemplateHasRulesOfItsOwn() {
    let field = CardField(.init("額"), rules: FieldRules(isRequired: true))
    let card = Card(id: "1", values: field.written)
    let now = catalog.reading()
    #expect(now.marks(on: card, by: nil, zone: tokyo).map(\.reason) == [.missing])
    #expect(now.fields(of: card, by: nil) == [field])
  }
  @Test func onlyAnotherKindIsRefused() {
    let now = catalog.reading()
    #expect(now.takes(.person("p"), at: Slot("人", "p")))
    #expect(!now.takes(.text("p"), at: Slot("人", "p")) && !now.takes(.text("p"), at: Slot("無い")))
    #expect(now.takes(.person("p"), at: CardTable.cell("品目", row: "r", column: "人", "p")))
    #expect(!now.takes(.text("p"), at: CardTable.cell("品目", row: "r", column: "人")))
    #expect(!now.takes(.text("p"), at: CardTable.cell("品目", row: "r", column: "品目")))
    #expect(now.takes(.number(1, unit: nil), at: CardTable.place("品目", row: "r")))
    #expect(!now.takes(.number(1, unit: nil), at: Slot("品目")))
  }
  /// What a card says of itself counts before what its template says, and is of that card alone.
  @Test func aCardAddsToItsTemplate() {
    var catalog = catalog
    var need = CardField(.init("金額"), rules: .init(isRequired: true))
    catalog.set(
      CardTemplate(id: "t", name: "見本", fields: [need], look: .init(form: "a", order: ["金額"])))
    need.rules.isRequired = false
    let more = CardField(.init("人"))
    let look = CardLook(top: "人", shown: ["金額": false])
    let card = Card(
      id: "1",
      values: [need, more].reduce(into: look.written) { $0.merge($1.written) { $1 } }
        .merging([.template: .text("t")]) { $1 })
    let now = catalog.reading()
    #expect(now.fields(of: card, by: "t") == [need, more])
    #expect(now.fields(of: Card(id: "2", values: [:]), by: "t").map(\.path.label) == ["金額"])
    #expect(
      now.look(of: card)
        == CardLook(form: "a", top: "人", order: ["金額"], shown: ["金額": false]))
    let written = CardLook(form: "b").written(over: look).compactMapValues(\.self)
    #expect(CardLook(in: written) == CardLook(form: "b"))
  }
}
