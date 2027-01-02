import Kept
import SwiftUI
import UIKit

/// The companion's words, from the Markdown they are written in.
struct Prose: View {
  let words: String
  var isGrowing = false

  var body: some View {
    Passages(passages: Passage.all(in: words, isGrowing: isGrowing)).textSelection(.enabled)
  }
}

private struct Passages: View {
  let passages: [Passage]
  @Environment(\.colorScheme) private var scheme
  /// Follows the reader's own text size.
  @ScaledMetric(relativeTo: .body) private var scale = 1.0
  /// Light words on a dark ground look thinner and tighter than they are.
  private var isDark: Bool { scheme == .dark }

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      // The parts have no names of their own, and are only ever added at the end.
      ForEach(passages.indices, id: \.self) { index in
        part(passages[index]).padding(.top, index == 0 ? 0 : space(above: index))
      }
    }
  }

  private func space(above index: Int) -> Double {
    switch (passages[index - 1], passages[index]) {
    case (.item, .item): 6
    case (.heading, _): 8
    case (_, .heading): 24
    default: 16
    }
  }

  @ViewBuilder private func part(_ passage: Passage) -> some View {
    switch passage {
    case .text(let spans): text(spans)
    case .heading(let level, let spans):
      text(spans, size: level == 1 ? 21 : level == 2 ? 19 : 17, isBold: true)
        .accessibilityAddTraits(.isHeader)
    case .item(let mark, let depth, let spans):
      HStack(alignment: .firstTextBaseline, spacing: 9) {
        sign(mark)
        text(spans)
      }.padding(.leading, Double(min(depth, 4)) * 20 * scale)
        .accessibilityElement(children: .combine)
    case .quote(let inside):
      Passages(passages: inside).foregroundStyle(.primary.opacity(0.7)).padding(.leading, 15)
        .overlay(alignment: .leading) {
          Capsule().fill(.primary.opacity(0.22)).frame(width: 3)
        }
    case .code(let code):
      ScrollView(.horizontal) {
        Text(verbatim: code).font(.system(size: 14 * scale, design: .monospaced))
          .lineSpacing(4 * scale).fixedSize().padding(14)
      }.scrollIndicators(.hidden).scrollBounceBehavior(.basedOnSize, axes: .horizontal)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.primary.opacity(0.07), in: .rect(cornerRadius: 16, style: .continuous))
    case .table(let sides, let head, let rows): table(sides, head, rows)
    case .rule: Divider().padding(.vertical, 4).accessibilityHidden(true)
    }
  }

  @ViewBuilder private func sign(_ mark: Passage.Mark) -> some View {
    switch mark {
    case .dot: Text(verbatim: "・").foregroundStyle(.primary.opacity(0.5)).accessibilityHidden(true)
    case .number(let number):
      Text(verbatim: "\(number).").font(.system(size: 16.5 * scale, weight: .medium))
        .monospacedDigit().foregroundStyle(.primary.opacity(0.6))
    case .box(let isTicked):
      Image(systemName: isTicked ? "checkmark.circle.fill" : "circle")
        .font(.system(size: 16 * scale)).foregroundStyle(.primary.opacity(isTicked ? 0.8 : 0.45))
    }
  }

  private func table(_ sides: [Passage.Side], _ head: [[Span]], _ rows: [[[Span]]]) -> some View {
    ScrollView(.horizontal) {
      Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 20, verticalSpacing: 10) {
        GridRow {
          ForEach(sides.indices, id: \.self) { column in
            cell(head[column], isBold: true).gridColumnAlignment(alignment(sides[column]))
          }
        }
        ForEach(rows.indices, id: \.self) { row in
          Divider().gridCellUnsizedAxes(.horizontal)
          GridRow { ForEach(sides.indices, id: \.self) { cell(rows[row][$0]) } }
        }
      }.padding(14)
    }.scrollIndicators(.hidden).scrollBounceBehavior(.basedOnSize, axes: .horizontal)
      .background(.primary.opacity(0.05), in: .rect(cornerRadius: 16, style: .continuous))
  }
  private func cell(_ spans: [Span], isBold: Bool = false) -> some View {
    Narrowed(width: 220 * scale) {
      Text(styled(spans, size: 15, isBold: isBold)).lineSpacing(3 * scale)
    }
  }
  private func alignment(_ side: Passage.Side) -> HorizontalAlignment {
    switch side {
    case .leading: .leading
    case .center: .center
    case .trailing: .trailing
    }
  }

  private func text(_ spans: [Span], size: Double = 16.5, isBold: Bool = false) -> some View {
    Text(styled(spans, size: size, isBold: isBold)).tracking(isDark ? 0.2 : 0)
      .lineSpacing((isDark ? 9.5 : 8) * scale).fixedSize(horizontal: false, vertical: true)
  }
  private func styled(_ spans: [Span], size: Double, isBold: Bool) -> AttributedString {
    spans.reduce(into: AttributedString()) { all, span in
      var piece = AttributedString(span.text)
      piece.font = font(span.styles, size: size * scale, isBold: isBold)
      if span.styles.contains(.struck) { piece.strikethroughStyle = .single }
      if span.styles.contains(.code) { piece.backgroundColor = .primary.opacity(0.09) }
      if let link = span.link {
        piece.link = link
        piece.underlineStyle = .single
      }
      all += piece
    }
  }
  private func font(_ styles: Set<Span.Style>, size: Double, isBold: Bool) -> Font {
    let weight: UIFont.Weight =
      isBold || styles.contains(.bold) ? .bold : isDark ? .medium : .regular
    let upright =
      styles.contains(.code)
      ? UIFont.monospacedSystemFont(ofSize: size * 0.92, weight: weight)
      : UIFont.systemFont(ofSize: size, weight: weight)
    guard styles.contains(.italic) else { return Font(upright) }
    // Japanese letters have no italic of their own, so all of them are slanted.
    let slant = CGAffineTransform(a: 1, b: 0, c: 0.21, d: 1, tx: 0, ty: 0)
    return Font(
      UIFont(descriptor: upright.fontDescriptor.withMatrix(slant), size: upright.pointSize))
  }
}

/// As wide as its words on one line, up to a width where they wrap, and as tall as they then are.
private struct Narrowed: Layout {
  let width: Double

  func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
    guard let words = subviews.first else { return .zero }
    let whole = words.sizeThatFits(.unspecified)
    return whole.width <= width
      ? whole : words.sizeThatFits(ProposedViewSize(width: width, height: nil))
  }
  func placeSubviews(
    in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()
  ) {
    subviews.first?.place(at: bounds.origin, proposal: ProposedViewSize(bounds.size))
  }
}
