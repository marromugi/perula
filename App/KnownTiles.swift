import Assistant
import Cards
import Kept
import SwiftUI

/// One thing known of a card or a record. Without a field it can't be changed here.
struct Known: Identifiable {
  let id: String
  let name: String
  var text: String?
  let sign: ValueSign
  var isGuessed = false
  var source: String?
  var field: Field?
  /// Pressed, the map opens there instead of it being changed.
  var spot: KeptItem.Shop?
  var remark: String?
  /// Stands above the card, and larger than the rest.
  var isTop = false
}

/// What is known, a line for each with its sign. Pressed, it is changed where it stands, and an address opens the map.
struct KnownTiles: View {
  let known: [Known]
  /// The one that is being changed.
  let opened: Known.ID?
  @Binding var draft: Kept.Value?
  let open: (Known) -> Void
  let done: () -> Void

  var body: some View {
    ForEach(known.filter(stands)) { one in
      Button {
        open(one)
      } label: {
        HStack(spacing: 8) {
          if let text = one.text {
            Text(text).font(.title.bold()).monospacedDigit().lineLimit(1).minimumScaleFactor(0.5)
          }
          if one.isGuessed { doubt }
        }.frame(minHeight: 44).contentShape(.rect)
      }.buttonStyle(.plain).padding(.horizontal, 4)
        .accessibilityElement(children: .combine)
        .accessibilityLabel([one.name, one.text ?? ""].dotted)
        .accessibilityValue(one.isGuessed ? Text(.cardToCheck) : Text(verbatim: ""))
    }
    let lines = known.filter { !stands($0) }
    if !lines.isEmpty {
      VStack(alignment: .leading, spacing: 0) {
        ForEach(lines) { one in
          if one.id != lines.first?.id { Divider() }
          line(one)
        }
      }.modifier(Sheeted(vertical: 2))
    }
  }
  /// The one that is being changed comes into the card.
  private func stands(_ one: Known) -> Bool { one.isTop && one.field != nil && one.id != opened }

  @ViewBuilder private func line(_ one: Known) -> some View {
    if one.id == opened, let field = one.field {
      VStack(alignment: .leading, spacing: 0) {
        // Above the value: the keyboard hides what is below, and the top of the page may have gone up.
        HStack(spacing: 8) {
          Text([one.name, one.source ?? ""].dotted).font(.footnote).foregroundStyle(.quiet)
          Spacer(minLength: 0)
          Button(.pocketChanged, action: done).font(.amount)
            .frame(minWidth: 44, minHeight: 44).contentShape(.rect).buttonStyle(.plain)
        }
        HStack(spacing: 8) {
          ValueEditor(field: field, value: $draft, isOpened: true)
          SignMark(sign: one.sign)
        }.padding(.bottom, 12)
      }
    } else if one.spot != nil {
      Button {
        open(one)
      } label: {
        face(one)
      }.buttonStyle(.plain).accessibilityHint(.keptOpenMaps).accessibilityIdentifier(one.id)
    } else if one.field != nil {
      Button {
        open(one)
      } label: {
        face(one)
      }.buttonStyle(.plain)
    } else {
      face(one).accessibilityElement(children: .combine)
    }
  }
  private func face(_ one: Known) -> some View {
    HStack(spacing: 12) {
      VStack(alignment: .leading, spacing: 1) {
        Text(one.name).font(.footnote).foregroundStyle(.quiet)
        if let text = one.text {
          Text(text).font(.line)
        } else {
          Text(.cardNotYet).font(.line).foregroundStyle(.quiet)
        }
        if let remark = one.remark {
          Text(remark).font(.footnote).foregroundStyle(.quiet)
        }
        if one.isGuessed { doubt.padding(.top, 3) }
      }.multilineTextAlignment(.leading)
      Spacer(minLength: 0)
      if one.spot == nil {
        SignMark(sign: one.sign)
      } else {
        Image(systemName: "arrow.up.right").foregroundStyle(.quiet).frame(minWidth: 26)
          .accessibilityHidden(true)
      }
    }.padding(.vertical, 11).frame(maxWidth: .infinity, minHeight: 44).contentShape(.rect)
  }
  private var doubt: some View {
    Text(.cardToCheck).font(.caption.weight(.semibold)).padding(.horizontal, 8)
      .padding(.vertical, 3).overlay { Capsule().stroke(.secondary) }
  }
}

/// The sign of a value, at its right end.
struct SignMark: View {
  let sign: ValueSign
  var body: some View {
    Image(systemName: sign.symbol).foregroundStyle(.quiet).frame(minWidth: 26)
      .accessibilityHidden(true)
  }
}

extension ValueSign {
  var symbol: String {
    switch self {
    case .text: "text.alignleft"
    case .number: "number"
    case .money: "yensign"
    case .when: "calendar"
    case .place: "mappin.and.ellipse"
    case .picture: "photo"
    case .link: "link"
    case .flag: "checkmark.circle"
    case .person: "person"
    case .card: "rectangle.on.rectangle"
    case .table: "list.bullet.rectangle"
    case .hours: "clock"
    case .closed: "moon.zzz"
    case .walk: "figure.walk"
    case .train: "tram"
    case .car: "car"
    case .phone: "phone"
    case .payment: "creditcard"
    case .sort: "tag"
    case .people: "person.2"
    case .shop: "storefront"
    case .meal: "fork.knife"
    case .stay: "bed.double"
    case .rating: "star"
    case .belongings: "bag"
    }
  }
}

extension FieldType {
  func sign(called name: String) -> ValueSign {
    let kind: ValueKind =
      switch self {
      case .text: .text
      case .number: .number
      case .money: .money
      case .moment: .when
      case .place: .place
      case .person: .person
      }
    return ValueSign(kind, called: name)
  }
}

extension ValueSign {
  /// For what is known of a card in a pocket, by the name it is kept under.
  init(fact name: String) {
    self =
      switch name {
      case Filed.cost: .money
      case Filed.people: .people
      case Filed.when: .when
      case Filed.place: .place
      default: .text
      }
  }
}
