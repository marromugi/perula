import Cards

/// The templates the app has from the start. The ids are written down, so they stay as they are. What is in them is the
/// person's to change.
enum OwnTemplate: String, CaseIterable {
  case receipt, shop, link, plan, article, todo

  /// Labels and templates are in one list, so no two of them may have the same id.
  var id: CardTemplate.ID { "app/template/\(rawValue)" }
  var value: Cards.Value { .text(id) }

  var template: CardTemplate {
    let (name, needed, others): (String, [AppLabel], [AppLabel]) =
      switch self {
      case .receipt:
        (
          "レシート", [.day, .money],
          [.shop, .payer, .sort, .items, .off, .tax, .picture, .note]
        )
      case .shop:
        (
          "お店", [],
          [
            .shop, .place, .area, .address, .station, .hours, .closed, .budget, .picture, .link,
            .went, .note,
          ]
        )
      case .link: ("リンク", [.link], [.picture, .summary, .place, .note])
      case .plan: ("予定", [.starts], [.place, .with, .about, .note])
      case .article: ("記事", [.body], [.day, .about])
      case .todo: ("やること", [.done], [.due, .doer, .about, .note])
      }
    let columns: [AppLabel] =
      switch self {
      case .receipt: [.item, .price, .count, .who]
      case .article: [.heading, .text, .picture, .about]
      default: []
      }
    let table = self == .receipt ? AppLabel.items : .body
    let paths =
      (needed + others).map { CardField.Path($0.id) }
      + columns.map { CardField.Path(table.id, $0.id) }
    return CardTemplate(
      id: id, name: name,
      fields: paths.enumerated().map { index, path in
        CardField(
          path, order: .init(index), rules: FieldRules(isRequired: index < needed.count))
      }, look: look)
  }
  private var look: CardLook {
    let (form, top): (CardLook.Form, AppLabel) =
      switch self {
      case .receipt: (.row, .money)
      case .shop, .link: (.picture, .picture)
      case .plan: (.row, .starts)
      case .article: (.picture, .body)
      case .todo: (.check, .done)
      }
    return CardLook(form: form.rawValue, top: top.id)
  }

  /// The template of something kept, by what is in it.
  static func of(_ item: KeptItem) -> OwnTemplate? {
    item.shops.count == 1 ? .shop : item.link != nil ? .link : nil
  }
}
