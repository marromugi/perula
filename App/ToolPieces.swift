import JavaScriptCore
import Kept
import SwiftUI

// Draws a screen Claude composed with the parts. The sums are the server's own engine, run as it is.

enum Held: Decodable, Hashable {
  case text(String), number(Double), flag(Bool), many([String]), none
  init(from decoder: Decoder) throws {
    let box = try decoder.singleValueContainer()
    if box.decodeNil() {
      self = .none
    } else if let it = try? box.decode(Bool.self) {
      self = .flag(it)
    } else if let it = try? box.decode(Double.self) {
      self = .number(it)
    } else if let it = try? box.decode([String].self) {
      self = .many(it)
    } else {
      self = .text(try box.decode(String.self))
    }
  }
  var raw: Any {
    switch self {
    case .text(let it): it;
    case .number(let it): it;
    case .flag(let it): it;
    case .many(let it): it;
    case .none: NSNull()
    }
  }
  var number: Double { if case .number(let it) = self { it } else { 0 } }
  var flag: Bool { self == .flag(true) }
  var text: String {
    switch self {
    case .text(let it): it;
    case .number(let it): it == 0 ? "" : it.formatted();
    default: ""
    }
  }
  var ids: [String] {
    switch self {
    case .many(let it): it;
    case .text(let it): [it];
    default: []
    }
  }
}
struct Node: Decodable {
  struct Bind: Decodable { let name, key: String }
  struct Option: Decodable, Identifiable { let id, name: String }
  struct Item: Decodable { let label: String, value: Double }
  struct Place: Decodable, Equatable {
    let name, address: String
    let area: String?
  }
  let t: String
  let tone, size, gap, align, look, layout, text, hint, kind, unit, left, right, id, why,
    key, title, label, name, shape, by, page: String?
  let grow, value, min, max, step: Double?
  let picked, many, ready, fill, card, huge, strong: Bool?
  let items: [Item]?, ids: [String]?, places: [Place]?
  let children: [Node]?, options: [Option]?, bind: Bind?, now: Held?, does: [String: String]?
  var isShown: Bool { bind == nil && t != "button" && (children ?? []).allSatisfy(\.isShown) }
  var isMain: Bool { t == "button" && look != "quiet" }
  /// Close within a group, and at least two steps wider between groups.
  func space(after last: Node) -> CGFloat {
    func isWords(_ it: Node) -> Bool { ["text", "badge", "meter"].contains(it.t) }
    func isSlide(_ it: Node) -> Bool { it.t != "each" && it.first("slider") != nil }
    if isWords(self), isWords(last) {
      return t == "meter" || last.t == "meter" ? 12 : last.size == "huge" ? 8 : 4
    }
    if isSlide(self), isSlide(last) { return 20 }
    if isSlide(self), isWords(last) { return 12 }
    return 32
  }
  func first(_ kind: String) -> Node? {
    t == kind ? self : children?.lazy.compactMap { $0.first(kind) }.first
  }
}
extension [Node] {
  /// A part stays the same part when words before it come and go; otherwise what is being typed would be cut off.
  var named: [(id: String, node: Node)] {
    var seen: [String: Int] = [:]
    return map { node in
      let count = seen[node.t, default: 0] + 1
      seen[node.t] = count
      return (node.key ?? "\(node.t)\(count)", node)
    }
  }
}
struct Drawn: Decodable {
  let said, say: String?, view: Node?, people: [String]?, names: [String: String]?, failed: String?
}

@Observable final class Composed {
  private let js: JSContext
  private(set) var drawn: Drawn?
  private(set) var pressed = 0
  /// The script knows how to open what the arguments name, and draws it again at every press.
  init(script: String, _ arguments: [String]) {
    guard let js = JSContext() else { preconditionFailure("no room for a script") }
    self.js = js
    js.evaluateScript(script)
    take(js.objectForKeyedSubscript("open").call(withArguments: arguments))
  }
  /// What the script says of it by that name.
  func told(_ name: String) -> String? {
    js.objectForKeyedSubscript(name)?.call(withArguments: [])?.toString()
  }
  func set(_ bind: Node.Bind, _ to: Held) {
    pressed += 1;
    take(js.objectForKeyedSubscript("press").call(withArguments: [bind.name, bind.key, to.raw]))
  }
  private func take(_ it: JSValue?) {
    drawn = try? JSONDecoder().decode(Drawn.self, from: Data((it?.toString() ?? "").utf8))
  }
}

extension EnvironmentValues {
  private struct Keep: EnvironmentKey {
    static let defaultValue: ([String: String]) -> Void = { _ in }
  }
  var keep: ([String: String]) -> Void {
    get { self[Keep.self] }
    set { self[Keep.self] = newValue }
  }
  @Entry var isInRow = false
}

struct Piece: View {
  let node: Node
  @Environment(Composed.self) private var world
  @Environment(\.keep) private var keep
  @Environment(\.isInRow) private var isInRow
  @Environment(\.isOnSheet) private var isOnSheet

  var body: some View {
    switch node.t {
    case "text": words
    case "badge":
      Text(node.text ?? "").font(.caption.weight(.semibold)).foregroundStyle(tone).padding(
        .horizontal, 9
      ).padding(.vertical, 4).background(
        (node.tone == nil || node.tone == "normal" ? Color.ink : tone).opacity(0.1), in: .capsule
      ).fixedSize()
    case "meter":
      Capsule().fill(Color.sunk).frame(height: 8).overlay {
        GeometryReader {
          Capsule().fill(node.tone == "quiet" ? Color.faint : node.tone == "warn" ? .red : .live)
            .frame(width: max(8, $0.size.width * (node.value ?? 0)))
        }
      }.animation(settle, value: node.value).accessibilityElement().accessibilityLabel(.toolShare)
        .accessibilityValue(
          Text((node.value ?? 0).formatted(.percent.precision(.fractionLength(0)))))
    case "line": Rectangle().fill(Color.ink.opacity(0.08)).frame(height: 0.5)
    case "column":
      if let (words, whose) = named {
        tucked(words, whose)
      } else {
        VStack(alignment: .leading, spacing: gap) { pieces }.frame(
          maxWidth: node.grow == 0 ? nil : .infinity, alignment: .leading)
      }
    case "card":
      VStack(alignment: .leading, spacing: 8) { pieces }.padding(20).frame(
        maxWidth: .infinity, alignment: .leading
      ).modifier(Frosted()).overlay {
        RoundedRectangle(cornerRadius: 26, style: .continuous).strokeBorder(
          Color.live, lineWidth: 1.5
        ).opacity(node.picked == true ? 1 : 0)
      }.environment(\.isOnSheet, true)
    case "row": row
    case "each": each
    case "button": button
    default: input
    }
  }
  private var tone: Color {
    switch node.tone {
    case "quiet": .faint;
    case "accent": .live;
    case "warn": .both(0xCF2F3B, 0xFF6B72);
    default: .ink
    }
  }
  private var gap: CGFloat {
    switch node.gap {
    case "none": 4;
    case "small": 8;
    case "large": 24;
    default: 12
    }
  }
  private var pieces: some View {
    ForEach((node.children ?? []).named, id: \.id) { Piece(node: $0.node) }
  }

  private var words: some View {
    let font: Font =
      switch node.size {
      case "huge": .system(size: 46, weight: .bold);
      case "title": .title3.weight(.semibold);
      case "small": .footnote;
      default: .body
      }
    return Text(node.text ?? "").font(node.strong == true ? font.bold() : font).monospacedDigit()
      .foregroundStyle(tone)
      .contentTransition(.numericText()).animation(.snappy(duration: 0.25), value: node.text)
      .lineLimit(isInRow && node.grow == 0 ? 1 : node.size == "huge" ? 2 : nil).minimumScaleFactor(
        node.size == "huge" ? 0.7 : 1
      ).fixedSize(horizontal: false, vertical: true)
  }

  // Side by side while everything fits on one line, and under each other when it doesn't.
  private var row: some View {
    // What stands at the end keeps its column: a badge goes before it, not after.
    var all = node.children ?? []
    if all.count > 2, all.last?.t == "badge", all[all.count - 2].grow == 0 {
      all.swapAt(all.count - 1, all.count - 2)
    }
    let kids = all.named, end = kids.last?.id, isSliding = all.contains { $0.t == "slider" }
    let side = HStack(
      alignment: node.align == "top" ? .top : node.align == "bottom" ? .bottom : .center,
      spacing: 12
    ) {
      ForEach(kids, id: \.id) { id, kid in
        if kid.grow == 0 {
          Piece(node: kid).fixedSize().frame(
            minWidth: kid.t == "text" && isSliding ? 52 : nil, alignment: .leading)
        } else {
          Piece(node: kid).frame(
            maxWidth: .infinity,
            alignment: kid.bind == nil || kid.t == "slider" || kid.t == "check" || id != end
              ? .leading : .trailing)
        }
      }
    }
    // Words alone can wrap; only something to press needs its full width.
    let words = Array(kids.prefix { $0.node.isShown })
    return Group {
      if all.allSatisfy(\.isShown) {
        side
      } else {
        ViewThatFits(in: .horizontal) {
          if words.count > 1, words.count + 1 == kids.count, kids.last?.node.bind != nil {
            tucked(words, kids[kids.count - 1].node)
          } else {
            side
          };
          VStack(alignment: .leading, spacing: 8) {
            ForEach(kids, id: \.id) { Piece(node: $0.node) }
          }.frame(maxWidth: .infinity, alignment: .leading)
        }
      }
    }.environment(\.isInRow, true)
  }

  /// A few people are always picked as circles, and stand at the end of what they are picked for, however Claude laid it out.
  private func isPeople(_ it: Node) -> Bool {
    let known = Set(world.drawn?.people ?? []), options = it.options ?? []
    return it.t == "pick" && (1...5).contains(options.count)
      && options.allSatisfy { known.contains($0.id) }
  }
  private var named: ([(id: String, node: Node)], Node)? {
    guard let kids = node.children, kids.count > 1, let whose = kids.last, isPeople(whose),
      kids.dropLast().allSatisfy(\.isShown)
    else { return nil }
    let words = kids.dropLast().flatMap {
      $0.t == "row" || $0.t == "column" ? $0.children ?? [] : [$0]
    }
    return words.allSatisfy { $0.t == "text" } ? (words.named, whose) : nil
  }

  /// The words under each other, so that what is pressed keeps its place at the end.
  private func tucked(_ words: [(id: String, node: Node)], _ pressed: Node) -> some View {
    HStack(spacing: 12) {
      VStack(alignment: .leading, spacing: 4) { ForEach(words, id: \.id) { Piece(node: $0.node) } }
        .fixedSize()
      Spacer(minLength: 0)
      Piece(node: pressed).fixedSize()
    }
  }

  @ViewBuilder private var each: some View {
    let kids = node.children ?? []
    switch node.layout {
    case "row":
      HStack(alignment: .top, spacing: 10) {
        ForEach(kids.named, id: \.id) {
          Piece(node: $0.node).frame(maxWidth: .infinity, alignment: .leading)
        }
      }
    case "grid":
      LazyVGrid(columns: [GridItem(spacing: 10), GridItem()], alignment: .leading, spacing: 10) {
        ForEach(kids.named, id: \.id) { Piece(node: $0.node) }
      }
    default:
      if isOnSheet || kids.contains(where: { $0.t == "card" }) {
        VStack(alignment: .leading, spacing: isOnSheet ? 8 : 12) {
          ForEach(kids, id: \.key) { Piece(node: $0) }
        }
      } else if let mover = kids.first?.first("mover"), let bind = mover.bind {
        Rows(kids: kids, order: mover.now?.ids) { world.set(bind, .many($0)) }
      } else {
        Rows(kids: kids)
      }
    }
  }

  private var button: some View {
    VStack(spacing: 8) {
      if node.ready == false, let why = node.why, !why.isEmpty {
        Text(why).font(.footnote).foregroundStyle(Color.faint)
      }
      let label = Text(node.text ?? "").font(.body.weight(.semibold)).lineLimit(1).frame(
        maxWidth: .infinity
      ).frame(height: 54)
      if node.isMain, node.ready != false {
        Button {
          keep(node.does ?? [:])
        } label: {
          label.foregroundStyle(.white)
        }.buttonStyle(.plain).glassEffect(.regular.tint(.live).interactive(), in: .capsule).shadow(
          color: .live.opacity(0.28), radius: 11, y: 5)
      } else {
        Button {
          keep(node.does ?? [:])
        } label: {
          label.foregroundStyle(node.ready == false ? Color.faint.opacity(0.7) : .ink).background(
            Color.sunk, in: .capsule)
        }.buttonStyle(Sinks()).disabled(node.ready == false)
      }
    }
  }

  // MARK: What is pressed

  private func put(_ to: Held) { if let bind = node.bind { world.set(bind, to) } }
  @ViewBuilder private var input: some View {
    let now = node.now ?? .none
    switch node.t {
    case "check":
      if let name = node.text, !name.isEmpty {
        Check(name: name, isOn: flag)
      } else {
        Check(name: "", isOn: flag).accessibilityLabel(.toolChoose)
      }
    case "stepper":
      Count(
        number: Binding {
          Int(now.number)
        } set: {
          put(.number(Double($0)))
        }, by: Int(node.step ?? 1), unit: node.unit ?? "", least: Int(node.min ?? 0),
        most: Int(node.max ?? 99))
    case "slider":
      VStack(spacing: 0) {
        Slider(
          value: Binding {
            now.number
          } set: {
            put(.number(($0 / (node.step ?? 1)).rounded() * (node.step ?? 1)))
          }, in: (node.min ?? 0)...max(node.max ?? 1, (node.min ?? 0) + 0.01)
        ).tint(.live).accessibilityLabel(node.text ?? node.left ?? String(localized: .toolAmount))
          .frame(minWidth: 150)
        if node.left != nil || node.right != nil {
          HStack {
            Text(node.left ?? ""); Spacer(); Text(node.right ?? "")
          }.font(.caption).foregroundStyle(Color.faint)
        }
      }
    case "field":
      WriteIn(
        name: node.hint ?? String(localized: .toolInput), isNumber: node.kind == "number",
        text: Binding {
          now.text
        } set: {
          put(
            node.kind == "number"
              ? .number(Double($0.filter { $0.isNumber || $0 == "." }) ?? 0) : .text($0))
        })
    case "pick": pick(now.ids)
    default: EmptyView()
    }
  }
  private var flag: Binding<Bool> {
    Binding {
      node.now?.flag == true
    } set: {
      put(.flag($0))
    }
  }
  @ViewBuilder private func pick(_ now: [String]) -> some View {
    let options = node.options ?? [], isMany = node.many == true,
      one = Binding {
        now.first ?? ""
      } set: {
        put(.text($0))
      }
    if node.look == "circles" || isPeople(node) {
      let known = world.drawn?.people ?? []
      People(
        people: options.map {
          Person(id: $0.id, name: $0.name, at: known.isEmpty ? nil : known.firstIndex(of: $0.id))
        }, isOne: !isMany,
        on: Binding {
          Set(now)
        } set: { on in
          put(isMany ? .many(options.map(\.id).filter(on.contains)) : .text(on.first ?? ""))
        })
    } else if node.look == "menu", !isMany {
      Menu {
        Picker(String(localized: .toolChoose), selection: one) {
          ForEach(options) { Text($0.name).tag($0.id) }
        }
      } label: {
        HStack(spacing: 6) {
          Text(options.first { $0.id == now.first }?.name ?? String(localized: .toolChoose))
            .foregroundStyle(Color.ink);
          Image(systemName: "chevron.up.chevron.down").font(.system(size: 11, weight: .semibold))
            .foregroundStyle(Color.faint)
        }.font(.subheadline.weight(.medium)).lineLimit(1).padding(.horizontal, 15).frame(height: 44)
          .raised(.capsule)
      }.fixedSize()
    } else if !isMany, !isInRow, options.count < 5 {
      Picker(String(localized: .toolChoose), selection: one.animation(settle)) {
        ForEach(options) { Text($0.name).tag($0.id) }
      }.pickerStyle(.segmented).controlSize(.large).labelsHidden()
    } else {
      Wrap {
        ForEach(options) { option in
          Chip(
            name: option.name,
            isOn: Binding {
              now.contains(option.id)
            } set: { isOn in
              put(
                isMany
                  ? .many(isOn ? now + [option.id] : now.filter { $0 != option.id })
                  : .text(option.id))
            })
        }
      }
    }
  }
}

struct Frosted: ViewModifier {
  @Environment(\.colorScheme) private var scheme
  func body(content: Content) -> some View {
    let shape = RoundedRectangle(cornerRadius: 28, style: .continuous)
    content.background(
      LinearGradient(
        colors: [
          .both(0xFFFFFF, 0xFFFFFF).opacity(scheme == .dark ? 0.1 : 0.72),
          .both(0xFFFFFF, 0xFFFFFF).opacity(scheme == .dark ? 0.06 : 0.56),
        ], startPoint: .top, endPoint: .bottom), in: shape
    ).overlay {
      shape.strokeBorder(
        LinearGradient(
          colors: [
            .white.opacity(scheme == .dark ? 0.22 : 0.95),
            .white.opacity(scheme == .dark ? 0.05 : 0.4),
          ], startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 1)
    }
  }
}
/// One row for each, on one sheet. With an order, a row is held by its mark and moved.
struct Rows: View {
  let kids: [Node]
  var order: [String]?
  var move: ([String]) -> Void = { _ in }
  @State private var held: String?
  @State private var moved: CGFloat = 0
  @State private var from = 0
  @State private var high: CGFloat = 64
  var body: some View {
    VStack(spacing: 0) {
      ForEach(Array(kids.enumerated()), id: \.element.key) { i, kid in
        let key = kid.key ?? "", isHeld = held == key
        HStack(spacing: 4) {
          Piece(node: kid)
          if order != nil {
            Image(systemName: "line.3.horizontal").font(.system(size: 14, weight: .medium))
              .foregroundStyle(Color.faint.opacity(0.7)).frame(width: 38, height: 44).contentShape(
                .rect
              ).gesture(drag(key)).accessibilityLabel(.toolMove).accessibilityAdjustableAction {
                shift(key, $0 == .increment ? -1 : 1)
              }
          }
        }.padding(.leading, 20).padding(.trailing, order == nil ? 20 : 8).padding(.vertical, 12)
          .frame(maxWidth: .infinity, minHeight: 68, alignment: .leading)
          .onGeometryChange(for: CGFloat.self) {
            $0.size.height
          } action: {
            high = $0
          }
          .background {
            if isHeld {
              RoundedRectangle(cornerRadius: 24, style: .continuous).fill(
                Color.both(0xFFFFFF, 0x34343A)
              ).shadow(color: .black.opacity(0.14), radius: 14, y: 7).padding(.horizontal, -4)
            }
          }
          .overlay(alignment: .top) {
            if i > 0, !isHeld, held != kids[i - 1].key {
              Rectangle().fill(Color.ink.opacity(0.08)).frame(height: 0.5).padding(.horizontal, 20)
            }
          }
          .scaleEffect(isHeld ? 1.02 : 1).offset(y: isHeld ? moved - CGFloat(i - from) * high : 0)
          .zIndex(isHeld ? 1 : 0)
      }
    }.padding(.vertical, 4).modifier(Frosted()).environment(\.isOnSheet, true).animation(
      settle, value: kids.map(\.key)
    ).sensoryFeedback(.selection, trigger: order)
  }
  private func shift(_ key: String, _ by: Int) {
    guard var all = order, let at = all.firstIndex(of: key), all.indices.contains(at + by) else {
      return
    }; all.swapAt(at, at + by); move(all)
  }
  private func drag(_ key: String) -> some Gesture {
    DragGesture(minimumDistance: 1, coordinateSpace: .global).onChanged { it in
      guard var all = order, let at = all.firstIndex(of: key) else { return }
      if held == nil { from = at; withAnimation(settle) { held = key } }
      moved = it.translation.height
      let to = min(all.count - 1, max(0, from + Int((moved / high).rounded())))
      if to != at {
        all.remove(at: at); all.insert(key, at: to); withAnimation(settle) { move(all) }
      }
    }.onEnded { _ in
      withAnimation(settle) {
        held = nil; moved = 0
      }
    }
  }
}
/// Goes on to the next line when a line is full.
nonisolated struct Wrap: Layout {
  var gap: CGFloat = 8
  func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
    place(proposal.width ?? .infinity, subviews).size
  }
  func placeSubviews(
    in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()
  ) {
    for (view, at) in zip(subviews, place(bounds.width, subviews).at) {
      view.place(at: CGPoint(x: bounds.minX + at.x, y: bounds.minY + at.y), proposal: .unspecified)
    }
  }
  private func place(_ width: CGFloat, _ views: Subviews) -> (size: CGSize, at: [CGPoint]) {
    var at: [CGPoint] = [], x: CGFloat = 0, y: CGFloat = 0, high: CGFloat = 0, wide: CGFloat = 0
    for size in views.map({ $0.sizeThatFits(.unspecified) }) {
      if x > 0, x + size.width > width { x = 0; y += high; high = 0 };
      at.append(CGPoint(x: x, y: y)); x += size.width + gap; wide = max(wide, x - gap);
      high = max(high, size.height)
    }
    return (CGSize(width: wide, height: y + high), at)
  }
}

extension Pool {
  /// What a tool lies on. At night the same amount would glare, and drown the small words.
  static func tool(isDark: Bool) -> [Pool] {
    let k = isDark ? 0.32 : 1
    return [
      Pool(x: 0.08, y: 0.04, size: 0.7, hex: 0xF7B7C9, amount: 0.95 * k),
      Pool(x: 0.98, y: 0.16, size: 0.72, hex: 0xFFB37A, amount: 0.85 * k),
      Pool(x: 0.3, y: 0.62, size: 0.62, hex: 0xFFD98A, amount: 0.45 * k * k),
      Pool(x: 0.9, y: 0.98, size: 0.5, hex: 0xF7B7C9, amount: 0.4 * k),
    ]
  }
}
