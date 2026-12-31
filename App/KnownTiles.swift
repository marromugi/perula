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
  /// Read first, and larger than the rest.
  var isTop = false
  /// Half the width holds seven Japanese letters beside the sign, or twice as many Latin ones.
  fileprivate var isWide: Bool {
    isTop || (text ?? "").reduce(0) { $0 + ($1.isASCII ? 1 : 2) } > 14
      || text?.contains("\n") == true
  }
}

/// What is known, each in a tile with its sign. Pressed, it is changed where it stands.
struct KnownTiles: View {
  let known: [Known]
  /// The one that is being changed.
  let opened: Known.ID?
  @Binding var draft: Kept.Value?
  let open: (Known) -> Void
  let done: () -> Void

  var body: some View {
    ForEach(rows, id: \.first?.id) { row in
      HStack(spacing: 9) {
        ForEach(row) { tile($0) }
      }.fixedSize(horizontal: false, vertical: true)
    }
  }
  /// Two short ones share a row. The one that is being changed has a row of its own.
  private var rows: [[Known]] {
    var rows: [[Known]] = []
    var isOpen = false
    for one in known {
      let isWide = one.isWide || one.id == opened
      if isOpen, !isWide {
        rows[rows.count - 1].append(one)
        isOpen = false
      } else {
        rows.append([one])
        isOpen = !isWide
      }
    }
    return rows
  }
  @ViewBuilder private func tile(_ one: Known) -> some View {
    if one.id == opened, let field = one.field {
      VStack(alignment: .leading, spacing: 0) {
        // Above the value: the keyboard hides what is below, and the top of the page may have gone up.
        HStack(spacing: 8) {
          Text([one.name, one.source ?? ""].dotted).font(.footnote).foregroundStyle(.secondary)
          Spacer(minLength: 0)
          Button(.pocketChanged, action: done).font(.body.weight(.semibold))
            .frame(minWidth: 44, minHeight: 44).contentShape(.rect).buttonStyle(.plain)
        }
        HStack(spacing: 8) {
          ValueEditor(field: field, value: $draft, isOpened: true)
          SignMark(sign: one.sign)
        }.padding(.bottom, 8)
      }.modifier(Sheeted())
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
    HStack(spacing: 8) {
      VStack(alignment: .leading, spacing: 3) {
        Text(one.name).font(.footnote).foregroundStyle(.secondary)
        if let text = one.text {
          Text(text).font(one.isTop ? .title2.bold() : .headline)
        } else {
          Text(.cardNotYet).font(.headline).foregroundStyle(.secondary)
        }
        if one.isGuessed {
          Text(.cardToCheck).font(.caption.weight(.semibold)).padding(.horizontal, 8)
            .padding(.vertical, 3).overlay { Capsule().stroke(.secondary) }
        }
      }.multilineTextAlignment(.leading)
      Spacer(minLength: 0)
      SignMark(sign: one.sign)
    }.frame(maxWidth: .infinity, minHeight: 56, maxHeight: .infinity).contentShape(.rect)
      .modifier(Sheeted())
  }
}

/// The sign of a value, at its right end.
struct SignMark: View {
  let sign: ValueSign
  var body: some View {
    Image(systemName: sign.symbol).font(.title3).opacity(0.62).frame(minWidth: 26)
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
