import Cards
import Foundation

nonisolated extension PocketLook {
  /// The icons as they are laid out to pick from.
  public enum Group: String, CaseIterable, Sendable {
    case travel, food, shopping, work, living, fun, more

    public var icons: [Icon] {
      switch self {
      case .travel:
        [
          .inn, .travel, .flight, .train, .car, .boat, .bicycle, .tent, .mountain, .sea, .bath,
          .place, .map, .world,
        ]
      case .food:
        [
          .meal, .noodles, .fish, .burger, .pizza, .cafe, .cake, .ice, .bread, .wine, .beer,
          .cooking,
        ]
      case .shopping:
        [.bag, .cart, .shop, .clothes, .shoes, .handbag, .gift, .jewel, .parcel, .furniture]
      case .work:
        [.paper, .wallet, .savings, .bank, .work, .laptop, .calendar, .idea, .chart, .letter]
      case .living:
        [
          .home, .room, .laundry, .tools, .health, .hospital, .tooth, .hair, .baby, .people, .dog,
          .cat, .leaf, .key,
        ]
      case .fun:
        [.book, .film, .music, .live, .ticket, .art, .photo, .game, .gym, .sport, .swim, .study]
      case .more: [.wedding, .party, .flower, .tree, .snow, .sun, .heart, .pencil, .goal, .star]
      }
    }
  }

  /// What a pocket of this name has until the person or Claude picks another. It is the same each time.
  public static func usual(_ name: String) -> PocketLook {
    if let look = named(name) { return look }
    // Swift's own hash changes each time the app starts.
    let sum = name.unicodeScalars.reduce(0) { ($0 * 31 + Int($1.value)) % 9973 }
    return PocketLook(hue: sum % hues.count, icon: .star)
  }

  /// What the name alone says plainly. Nothing for one that could be of several things, which is Claude's to tell.
  public static func named(_ name: String) -> PocketLook? {
    let all = NSRange(name.startIndex..., in: name)
    return words.first { $0.pattern.firstMatch(in: name, range: all) != nil }?.look
  }

  /// The first that fits counts, so what is told more closely stands above: 自転車 before 車, 家計 before 家.
  private static let words = [
    ("ホテル|宿|旅館|民泊|泊まり|\\b(hotels?|inns?|hostels?|stays?)\\b", .inn, 6),
    ("結婚|挙式|披露宴|wedding", .wedding, 1),
    ("プレゼント|誕生日|贈|ギフト|gift|birthday", .gift, 7),
    ("温泉|銭湯|サウナ|風呂|\\b(spa|sauna|bath)", .bath, 5),
    ("キャンプ|camping", .tent, 3),
    ("登山|山登り|ハイキング|hiking", .mountain, 4),
    ("飛行機|空港|flight", .flight, 5),
    ("旅|trip|travel", .travel, 6),
    ("自転車|サイクリング|bicycle|cycling", .bicycle, 5),
    ("電車|鉄道|\\btrains?\\b", .train, 4),
    ("ドライブ|くるま|車検|^車$|\\b(cars?|driving)\\b", .car, 6),
    ("レシート|会計|費|支払|明細|receipt|expense", .paper, 4),
    ("家計|お金|予算|budget|money", .wallet, 4),
    ("貯金|貯蓄|savings", .savings, 1),
    ("カフェ|喫茶|コーヒー|珈琲|\\b(cafes?|coffee)\\b", .cafe, 2),
    ("ケーキ|スイーツ|甘いもの|\\b(cakes?|sweets|desserts?)\\b", .cake, 1),
    ("ラーメン|そば屋|蕎麦|うどん|ramen|noodle", .noodles, 0),
    ("寿司|鮨|sushi", .fish, 5),
    ("パン屋|ベーカリー|^パン$|bakery", .bread, 2),
    ("居酒屋|ビール|飲み会|\\bbeers?\\b", .beer, 2),
    ("ワイン|\\bwines?\\b", .wine, 1),
    ("レシピ|料理|献立|recipe|cooking", .cooking, 0),
    ("レストラン|ごはん|ご飯|食べ|食事|外食|ランチ|ディナー|restaurant|food|lunch|dinner", .meal, 2),
    ("家具|インテリア|furniture", .furniture, 0),
    ("家電|家事|掃除|洗濯|chores", .laundry, 5),
    ("部屋|模様替え|\\brooms?\\b", .room, 5),
    ("引っ越|引越|住まい|住宅|^家$|\\b(home|house|moving)\\b", .home, 2),
    ("病院|通院|hospital", .hospital, 1),
    ("歯医者|歯科|dentist", .tooth, 5),
    ("美容院|美容室|髪|haircut|hair salon", .hair, 7),
    ("子ども|子供|こども|育児|赤ちゃん|\\b(kids|baby)\\b", .baby, 2),
    ("日用品|買い足|スーパー|groceries", .cart, 4),
    ("靴|スニーカー|shoes|sneakers", .shoes, 0),
    ("服|コーデ|ファッション|clothes|fashion", .clothes, 0),
    ("欲し|買|wish|shopping", .bag, 1),
    ("映画|ドラマ|アニメ|\\b(films?|movies?)\\b", .film, 7),
    ("ライブ|コンサート|フェス|concert|festival", .live, 7),
    ("音楽|music", .music, 7),
    ("美術|展覧会|アート|museum|\\bart\\b", .art, 7),
    ("ゲーム|\\bgames?\\b", .game, 7),
    ("筋トレ|ジム|運動|workout|\\bgym\\b", .gym, 4),
    ("勉強|学習|習い事|習いごと|study", .study, 6),
    ("仕事|\\bwork\\b", .work, 6),
    ("植物|観葉|ガーデニング|園芸|garden|plants", .leaf, 4),
    ("花屋|ブーケ|^花$|flowers?", .flower, 1),
    ("読書|書籍|小説|漫画|本棚|(?<!日)本(?![当気社日人])|\\b(books?|reading)\\b", .book, 5),
    ("メモ|日記|memo|notes?\\b", .pencil, 3),
    ("行きたい|場所|お店|places?\\b|visit", .place, 0),
  ].map { (pattern: String, icon: Icon, hue: Int) in
    // Each is written above, so it can't be malformed.
    // swift-format-ignore: NeverUseForceTry
    (
      pattern: try! NSRegularExpression(pattern: pattern, options: .caseInsensitive),
      look: PocketLook(hue: hue, icon: icon)
    )
  }
}

nonisolated extension CardEdits {
  /// What a script would have a pocket told by.
  public struct Dressing: Equatable, Sendable {
    /// The note, or a loose thing in the pocket.
    public var id: Card.ID
    /// Each is nothing where it stays.
    public var icon: PocketLook.Icon?
    public var hue: Int?
    public init(id: Card.ID, icon: PocketLook.Icon? = nil, hue: Int? = nil) {
      (self.id, self.icon, self.hue) = (id, icon, hue)
    }
  }
}

nonisolated extension PocketLook {
  public func taking(_ new: CardEdits.Dressing) -> PocketLook {
    PocketLook(hue: new.hue ?? hue, icon: new.icon ?? icon)
  }
  /// As the server or a script names it. One that this version has no picture of is the star.
  public init(icon: String, color: String) {
    self.init(hue: Self.colors.firstIndex(of: color) ?? 0, icon: Icon(rawValue: icon) ?? .star)
  }
}
