import Assistant
import Kept
import MapKit
import SwiftUI

/// Draws what the companion put together, in perula's own look.
struct PartView: View {
  typealias Part = ComposedScreen.Part
  let part: Part
  let chat: Chat
  let namespace: Namespace.ID
  /// Those drawn before this part, so that each picture flies as one.
  let path: String
  let firsts: [Int: String]
  var isNarrow = false
  let act: (ComposedScreen.Deed) -> Void

  var body: some View {
    switch part {
    case .text(let words, let size, let tone):
      Text(chat.fill(words)).font(font(size)).tracking(size == .huge ? -1 : 0).foregroundStyle(
        color(tone, size)
      ).contentTransition(.numericText())
        .minimumScaleFactor(size == .huge ? 0.6 : 0.85).fixedSize(
          horizontal: false, vertical: size != .huge)
    case .photo(let number, let shape): photo(number, shape)
    case .icon(let name, let tone):
      Image(systemName: Self.symbols[name] ?? "circle").font(.body.weight(.semibold))
        .foregroundStyle(color(tone, .body)).accessibilityHidden(true)
    case .badge(let words, let tone):
      Text(chat.fill(words)).font(.caption.weight(.semibold)).padding(.horizontal, 10).padding(
        .vertical, 5
      )
      .foregroundStyle(
        tone == .normal || tone == .quiet
          ? AnyShapeStyle(.primary.opacity(0.75)) : AnyShapeStyle(color(tone, .small))
      ).background(
        (tone == .normal || tone == .quiet ? Color.primary : tint(tone)).opacity(0.12), in: .capsule
      )
    case .meter(let value, let tone):
      Capsule().fill(.primary.opacity(0.08)).frame(height: 8).overlay(alignment: .leading) {
        GeometryReader { space in
          Capsule().fill(
            tone == .normal || tone == .quiet
              ? Color.primary.opacity(tone == .quiet ? 0.3 : 0.75) : tint(tone)
          ).frame(width: max(8, space.size.width * value))
        }
      }.accessibilityHidden(true)
    case .map(let numbers): map(numbers)
    case .line: Divider()
    case .button(let words, let deed): Button(chat.fill(words)) { act(deed) }.buttonStyle(Small())
    case .choices(let options):
      // Side by side when they fit in a line, and a list when they don't.
      ViewThatFits(in: .horizontal) {
        HStack(spacing: 8) {
          ForEach(options, id: \.self) { option in
            Button(chat.fill(option)) { act(.say(option)) }.buttonStyle(Small()).lineLimit(1)
              .fixedSize()
          }
        }
        VStack(spacing: 0) {
          ForEach(options.indices, id: \.self) { index in
            if index > 0 { Divider().padding(.leading, 18) }
            Button {
              act(.say(options[index]))
            } label: {
              HStack {
                Text(chat.fill(options[index])).fontWeight(.medium).multilineTextAlignment(
                  .leading);
                Spacer(minLength: 8);
                Image(systemName: "chevron.right").font(.footnote.weight(.semibold))
                  .foregroundStyle(.primary.opacity(0.35)).accessibilityHidden(true)
              }
              .padding(.horizontal, 18).padding(.vertical, 13).frame(minHeight: 50).contentShape(
                .rect)
            }.buttonStyle(Sinking())
          }
        }.background(.surface.opacity(0.72), in: .rect(cornerRadius: 26, style: .continuous))
      }.frame(maxWidth: .infinity, alignment: .leading)
    case .column(let gap, let parts):
      VStack(alignment: .leading, spacing: space(gap)) { each(parts) }.frame(
        maxWidth: .infinity, alignment: .leading)
    // Small buttons and badges keep their own width, and go on to the next line.
    case .row(let gap, _, _, let parts) where parts.allSatisfy(\.isSmall):
      Flow(gap: max(8, space(gap))) { each(parts) }
    case .row(let gap, let align, let shares, let parts):
      Shares(
        shares: shares, gap: space(gap), align: align == .top ? 0 : align == .middle ? 0.5 : 1,
        isLevel: parts.allSatisfy(\.isCard)
      ) { each(parts, isNarrow: parts.count > 2 && shares.filter { $0 > 0 }.count > 2) }
    case .grid(let columns, let gap, let parts):
      VStack(spacing: space(gap)) {
        ForEach(Array(stride(from: 0, to: parts.count, by: columns)), id: \.self) { start in
          Shares(
            shares: Array(repeating: 1, count: columns), gap: space(gap), align: 0,
            isLevel: parts.allSatisfy(\.isCard)
          ) {
            ForEach(start..<start + columns, id: \.self) { index in
              if index < parts.count {
                child(parts[index], index, isNarrow || columns > 2).frame(
                  maxWidth: .infinity, alignment: .leading)
              } else {
                Color.clear.frame(height: 0)
              }
            }
          }
        }
      }
    case .scroll(let parts):
      ScrollView(.horizontal) {
        HStack(alignment: .top, spacing: 12) {
          ForEach(parts.indices, id: \.self) { child(parts[$0], $0, false).frame(width: 156) }
        }.padding(.horizontal, 20)
      }.scrollIndicators(.hidden).padding(.horizontal, -20)
    case .card(let id, let look, let state, let deed, let parts): card(id, look, state, deed, parts)
    }
  }

  private func each(_ parts: [Part], isNarrow: Bool? = nil) -> some View {
    ForEach(parts.indices, id: \.self) { child(parts[$0], $0, isNarrow ?? self.isNarrow) }
  }
  private func child(_ part: Part, _ index: Int, _ isNarrow: Bool) -> AnyView {
    // Parts hold parts, so the kind of view cannot be spelled out.
    AnyView(
      PartView(
        part: part, chat: chat, namespace: namespace, path: "\(path).\(index)", firsts: firsts,
        isNarrow: isNarrow, act: act))
  }

  // MARK: Pictures

  @ViewBuilder private func photo(_ number: Int, _ shape: ComposedScreen.Shape) -> some View {
    let round: CGFloat =
      switch shape {
      case .hero: 36;
      case .wide: 26;
      case .square: isNarrow ? 22 : 26;
      case .tiny: 0
      }
    let face = Face(number: number, chat: chat, isSmall: shape == .tiny).clipShape(
      Soft(round: shape == .tiny ? nil : round))
    let sized = Group {
      switch shape {
      case .hero: face.frame(height: 220).frame(maxWidth: .infinity)
      case .wide: Color.clear.aspectRatio(1.7, contentMode: .fit).overlay { face }
      case .square: Color.clear.aspectRatio(0.92, contentMode: .fit).overlay { face }
      case .tiny:
        Color.clear.aspectRatio(1, contentMode: .fit).frame(
          minWidth: 28, idealWidth: 44, maxWidth: 44
        ).overlay { face }
      }
    }.shadow(
      color: .black.opacity(shape == .tiny ? 0.08 : 0.16), radius: shape == .tiny ? 4 : 14,
      y: shape == .tiny ? 2 : 8)
    if firsts[number] == path {
      sized.matchedGeometryEffect(id: "photo\(number)", in: namespace)
        .onGeometryChange(for: CGRect.self) {
          $0.frame(in: .global)
        } action: {
          spot(number, $0)
        }
    } else {
      sized
    }
  }
  private func spot(_ number: Int, _ frame: CGRect) {
    guard
      let screen = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first?
        .screen.bounds, screen.width > 0
    else { return }
    let new = UnitPoint(x: frame.midX / screen.width, y: frame.midY / screen.height)
    if let old = chat.spots[number], abs(old.x - new.x) + abs(old.y - new.y) < 0.03 { return }
    chat.spots[number] = new
  }

  @ViewBuilder private func map(_ numbers: [Int]) -> some View {
    let shops = numbers.compactMap { number in
      chat.item(number).flatMap { item in
        item.shops.first { $0.center != nil }.map { (number, item.title, $0) }
      }
    }
    if !shops.isEmpty {
      Map(interactionModes: []) {
        ForEach(shops, id: \.0) { shop in
          if let at = shop.2.center { Marker(shop.1, coordinate: at).tint(.orange) }
        }
      }
      .frame(height: 176).clipShape(.rect(cornerRadius: 26, style: .continuous))
    }
  }

  // MARK: Cards

  @ViewBuilder private func card(
    _ id: String, _ look: ComposedScreen.Look, _ state: ComposedScreen.State,
    _ deed: ComposedScreen.Deed?, _ parts: [Part]
  ) -> some View {
    let shape = RoundedRectangle(cornerRadius: isNarrow ? 24 : 28, style: .continuous)
    let face = VStack(alignment: .leading, spacing: 8) { each(parts) }
      .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
      .padding(isNarrow ? 5 : 14)
      .background {
        if !isNarrow {
          shape.fill(.surface.opacity(look == .picked ? 0.95 : look == .quiet ? 0.45 : 0.72))
            .shadow(
              color: .black.opacity(look == .picked ? 0.1 : 0.04), radius: look == .picked ? 18 : 8,
              y: 6)
        }
      }
      .overlay {
        if state == .tentative, !isNarrow {
          shape.strokeBorder(.primary.opacity(0.28), style: .init(lineWidth: 1.3, dash: [5, 5]))
        }
      }
      .overlay(alignment: .topTrailing) {
        if state == .done {
          Image(systemName: "checkmark.circle.fill").font(.title3).foregroundStyle(.green).padding(
            10
          ).accessibilityLabel(.partDone)
        }
      }
      .opacity(state == .done ? 0.55 : look == .quiet ? 0.78 : 1)
      .contentShape(shape)
    Group {
      if let deed {
        Button {
          act(deed)
        } label: {
          face
        }.buttonStyle(Sinking())
      } else {
        face
      }
    }.matchedGeometryEffect(id: "card\(id)", in: namespace, properties: .position)
  }

  // MARK: Values

  private func font(_ size: ComposedScreen.Size) -> Font {
    switch size {
    case .huge: isNarrow ? .title3.bold() : .system(size: 40, weight: .bold)
    case .title: isNarrow ? .subheadline.weight(.semibold) : .title3.weight(.semibold)
    case .body: isNarrow ? .subheadline : .body
    case .small: isNarrow ? .caption : .subheadline
    }
  }
  private func tint(_ tone: ComposedScreen.Tone) -> Color { tone == .warn ? .red : .orange }
  private func color(_ tone: ComposedScreen.Tone, _ size: ComposedScreen.Size) -> AnyShapeStyle {
    switch tone {
    case .normal: AnyShapeStyle(.primary)
    case .quiet: AnyShapeStyle(.primary.opacity(0.66))
    // Plain orange is too light to read when small on white.
    case .accent: AnyShapeStyle(size == .huge ? Color.orange : .deepOrange)
    case .warn: AnyShapeStyle(Color.red)
    }
  }
  private func space(_ gap: ComposedScreen.Gap) -> CGFloat {
    switch gap {
    case .none: 0;
    case .small: 7;
    case .medium: 14;
    case .large: 24
    }
  }

  private static let symbols = [
    "clock": "clock.fill", "pin": "mappin", "calendar": "calendar", "check": "checkmark",
    "yen": "yensign", "train": "tram.fill", "walk": "figure.walk", "gift": "gift.fill",
    "home": "house.fill", "heart": "heart.fill", "star": "star.fill", "cart": "cart.fill",
    "book": "book.fill", "alert": "exclamationmark.triangle.fill", "person": "person.fill",
    "sun": "sun.max.fill",
  ]

  /// Which part shows each picture first.
  static func firsts(_ part: Part?) -> [Int: String] {
    var found: [Int: String] = [:]
    func walk(_ part: Part, _ path: String) {
      let inside: [Part]
      switch part {
      case .photo(let number, _): if found[number] == nil { found[number] = path }; return
      case .column(_, let parts), .row(_, _, _, let parts), .grid(_, _, let parts),
        .scroll(let parts), .card(_, _, _, _, let parts):
        inside = parts
      default: return
      }
      for (index, part) in inside.enumerated() { walk(part, "\(path).\(index)") }
    }
    if let part { walk(part, "0") }
    return found
  }
}

private extension ComposedScreen.Part {
  var isCard: Bool { if case .card = self { true } else { false } }
  var isSmall: Bool {
    switch self {
    case .button, .badge: true;
    default: false
    }
  }
}

/// A thing's picture, or a sign of its kind on a plain tile.
private struct Face: View {
  let number: Int
  let chat: Chat
  let isSmall: Bool
  var body: some View {
    if let item = chat.item(number), let picture = chat.bag.picture(item, wide: !isSmall) {
      Color.clear.overlay { Image(uiImage: picture).resizable().scaledToFill() }.clipped()
        .accessibilityHidden(true)
    } else {
      let colors = chat.colors(number)
      GeometryReader { space in
        ZStack {
          Color.surface
          LinearGradient(
            colors: colors.prefix(2).map { Color(rgb: $0).opacity(0.5) }, startPoint: .topLeading,
            endPoint: .bottomTrailing)
          Image(systemName: chat.item(number)?.symbol ?? "questionmark").font(
            .system(size: min(space.size.width, space.size.height) * 0.36, weight: .medium)
          ).foregroundStyle(.primary.opacity(0.7))
        }
      }.accessibilityHidden(true)
    }
  }
}

/// Rounded like an app's icon when no radius is given, whatever its size.
private nonisolated struct Soft: Shape {
  let round: CGFloat?
  func path(in rect: CGRect) -> Path {
    Path(
      roundedRect: rect, cornerRadius: round ?? min(rect.width, rect.height) * 0.27,
      style: .continuous)
  }
}

struct Small: ButtonStyle {
  func makeBody(configuration: Configuration) -> some View {
    configuration.label.font(.subheadline.weight(.semibold)).multilineTextAlignment(.leading)
      .padding(.horizontal, 16).padding(.vertical, 8).frame(minHeight: 44)
      .background(.primary.opacity(0.08), in: .capsule).scaleEffect(
        configuration.isPressed ? 0.94 : 1
      ).animation(.snappy, value: configuration.isPressed)
  }
}
struct Sinking: ButtonStyle {
  func makeBody(configuration: Configuration) -> some View {
    configuration.label.scaleEffect(configuration.isPressed ? 0.97 : 1).animation(
      .snappy, value: configuration.isPressed)
  }
}

/// Shares the width by weight. A share of 0 takes only what it needs.
struct Shares: Layout {
  let shares: [Double]
  let gap: CGFloat
  let align: Double
  /// Cards beside each other are as high as the highest.
  var isLevel = false

  func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
    let width = proposal.width ?? 350
    return CGSize(
      width: width,
      height: zip(subviews, widths(subviews, width)).map {
        $0.sizeThatFits(.init(width: $1, height: nil)).height
      }.max() ?? 0)
  }
  func placeSubviews(
    in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()
  ) {
    var x = bounds.minX
    for (view, width) in zip(subviews, widths(subviews, bounds.width)) {
      if isLevel {
        view.place(
          at: CGPoint(x: x, y: bounds.minY), proposal: .init(width: width, height: bounds.height))
        x += width + gap
        continue
      }
      let size = view.sizeThatFits(.init(width: width, height: nil))
      view.place(
        at: CGPoint(x: x, y: bounds.minY + (bounds.height - size.height) * align),
        proposal: .init(width: width, height: size.height))
      x += width + gap
    }
  }
  private func widths(_ subviews: Subviews, _ width: CGFloat) -> [CGFloat] {
    let weights = subviews.indices.map { $0 < shares.count ? shares[$0] : 1 }
    let own = zip(subviews, weights).map {
      $1 > 0 ? 0 : min($0.sizeThatFits(.unspecified).width, width * 0.5)
    }
    let rest = max(0, width - gap * CGFloat(max(0, subviews.count - 1)) - own.reduce(0, +)),
      all = weights.reduce(0, +)
    return zip(own, weights).map { $1 > 0 ? rest * $1 / all : $0 }
  }
}

/// Lays things out like words, onto the next line when one is full.
struct Flow: Layout {
  let gap: CGFloat
  func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
    let frames = frames(subviews, proposal.width ?? 350)
    return CGSize(width: proposal.width ?? 350, height: frames.map(\.maxY).max() ?? 0)
  }
  func placeSubviews(
    in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()
  ) {
    for (view, frame) in zip(subviews, frames(subviews, bounds.width)) {
      view.place(
        at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY),
        proposal: .init(frame.size))
    }
  }
  private func frames(_ subviews: Subviews, _ width: CGFloat) -> [CGRect] {
    var x: CGFloat = 0, y: CGFloat = 0, tall: CGFloat = 0
    return subviews.map { view in
      let size = view.sizeThatFits(.init(width: width, height: nil))
      if x > 0, x + size.width > width { (x, y, tall) = (0, y + tall + gap, 0) }
      defer { x += size.width + gap; tall = max(tall, size.height) }
      return CGRect(origin: CGPoint(x: x, y: y), size: size)
    }
  }
}

extension ShapeStyle where Self == Color {
  static var surface: Color {
    Color(
      uiColor: UIColor { @Sendable in
        $0.userInterfaceStyle == .dark ? UIColor(white: 0.16, alpha: 1) : .white
      })
  }
  static var deepOrange: Color {
    Color(
      uiColor: UIColor { @Sendable in
        $0.userInterfaceStyle == .dark
          ? .systemOrange : UIColor(red: 0.76, green: 0.33, blue: 0, alpha: 1)
      })
  }
}
extension Color {
  nonisolated init(rgb: UInt32) {
    self.init(
      red: Double(rgb >> 16 & 255) / 255, green: Double(rgb >> 8 & 255) / 255,
      blue: Double(rgb & 255) / 255)
  }
}
