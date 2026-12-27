import SwiftUI

// The parts a person changes things with, by themselves on a plain ground. White and grey; colour only on what is on.
let settle = Animation.spring(duration: 0.34, bounce: 0.24)
extension Color {
  nonisolated static func both(_ light: UInt32, _ dark: UInt32) -> Color {
    Color(
      uiColor: UIColor { @Sendable in
        let h = $0.userInterfaceStyle == .dark ? dark : light;
        return UIColor(
          red: CGFloat(h >> 16 & 255) / 255, green: CGFloat(h >> 8 & 255) / 255,
          blue: CGFloat(h & 255) / 255, alpha: 1)
      })
  }
  static let live = both(0xE85F14, 0xF06C22), faint = both(0x635F64, 0xA9A6AE)
  /// Sunk into whatever is under it, so that it takes on its colour.
  static let sunk = Color(
    uiColor: UIColor { @Sendable in
      $0.userInterfaceStyle == .dark
        ? UIColor(white: 1, alpha: 0.12) : UIColor(red: 0.2, green: 0.12, blue: 0.14, alpha: 0.075)
    })
}
extension View {
  /// Glass that floats a little off the ground. On a sheet, which is glass itself, it lies flat: glass is one layer thick.
  func raised(_ shape: some Shape, flat: Color = .sunk) -> some View {
    modifier(Raised(shape: shape, flat: flat))
  }
}
extension EnvironmentValues { @Entry var isOnSheet = false }
struct Raised<S: Shape>: ViewModifier {
  let shape: S, flat: Color
  @Environment(\.isOnSheet) private var isOnSheet
  func body(content: Content) -> some View {
    if isOnSheet {
      content.background(flat, in: shape)
    } else {
      content.glassEffect(.regular.interactive(), in: shape).shadow(
        color: .black.opacity(0.055), radius: 9, y: 4)
    }
  }
}
struct Sinks: ButtonStyle {
  func makeBody(configuration: Configuration) -> some View {
    configuration.label.scaleEffect(configuration.isPressed ? 0.94 : 1).animation(
      .snappy(duration: 0.16), value: configuration.isPressed)
  }
}

// MARK: Who

struct Person: Identifiable {
  let id: String, name: String, colors: [Color]
  init(id: String, name: String? = nil, at: Int?) {
    self.id = id; self.name = name ?? id;
    colors = at.map { Self.hues[$0 % Self.hues.count] } ?? [.live, .live]
  }
  static let hues: [[Color]] = [
    (0xFF9A6B, 0xF2604B), (0x6FB4FF, 0x3D7BF0), (0xB79BFF, 0x7F5BE8), (0x6FD6B0, 0x2FA583),
    (0xFFC861, 0xEE9A1F),
  ].map { [.both($0.0, $0.0), .both($0.1, $0.1)] }
  static let all = ["自分", "ゆき", "ミオ", "ケン"].enumerated().map { Person(id: $1, at: $0) }
}
/// Those it is for are in colour. Each keeps its place, whoever is chosen.
struct People: View {
  let people: [Person]
  var isOne = false
  @Environment(\.isOnSheet) private var isOnSheet
  @Binding var on: Set<String>
  var body: some View {
    HStack(spacing: 0) {
      ForEach(people) { one in
        let isOn = on.contains(one.id)
        Button {
          withAnimation(settle) {
            if isOne {
              on = [one.id]
            } else if isOn {
              if on.count > 1 { on.remove(one.id) }
            } else {
              on.insert(one.id)
            }
          }
        } label: {
          Text(one.name).font(.system(size: 12, weight: .semibold)).lineLimit(1).minimumScaleFactor(
            0.7
          ).padding(.horizontal, 3).foregroundStyle(isOn ? .white : Color.faint)
            .frame(width: 38, height: 38)
            .background {
              Circle().fill(Color.sunk);
              Circle().fill(
                LinearGradient(
                  colors: one.colors, startPoint: .topLeading, endPoint: .bottomTrailing)
              ).opacity(isOn ? 1 : 0)
            }
            .overlay { Circle().strokeBorder(.white.opacity(isOn ? 0.35 : 0), lineWidth: 0.7) }
            .frame(width: 44, height: 48).contentShape(.rect)
        }.buttonStyle(Sinks())
          .accessibilityAddTraits(isOn ? .isSelected : [])
      }
    }.padding(.horizontal, isOnSheet ? -3 : 3).frame(height: 48).raised(.capsule, flat: .clear)
      .sensoryFeedback(.selection, trigger: on)
  }
}

// MARK: Choosing

struct Chip: View {
  let name: String
  @Binding var isOn: Bool
  var body: some View {
    Button {
      withAnimation(settle) { isOn.toggle() }
    } label: {
      HStack(spacing: 5) {
        if isOn {
          Image(systemName: "checkmark").font(.system(size: 11, weight: .bold)).foregroundStyle(
            Color.live
          ).transition(.scale.combined(with: .opacity))
        }
        Text(name).font(.subheadline.weight(.medium)).foregroundStyle(isOn ? Color.ink : .faint)
      }.padding(.horizontal, 14).frame(height: 36).modifier(Lifted(isUp: isOn)).frame(height: 44)
        .contentShape(.rect)
    }.buttonStyle(Sinks()).sensoryFeedback(.selection, trigger: isOn).accessibilityAddTraits(
      isOn ? .isSelected : [])
  }
}
struct Lifted: ViewModifier {
  let isUp: Bool
  func body(content: Content) -> some View {
    if isUp {
      content.raised(.capsule, flat: .live.opacity(0.14))
    } else {
      content.background(Color.sunk, in: .capsule)
    }
  }
}
struct Check: View {
  let name: String
  @Binding var isOn: Bool
  var body: some View {
    Button {
      withAnimation(settle) { isOn.toggle() }
    } label: {
      HStack(spacing: 10) {
        ZStack {
          Circle().fill(Color.both(0xFFFFFF, 0x1C1C1F));
          Circle().strokeBorder(Color.both(0xC9C9CE, 0x55555C), lineWidth: 1.5)
          Circle().fill(Color.live).scaleEffect(isOn ? 1 : 0.2).opacity(isOn ? 1 : 0)
          Image(systemName: "checkmark").font(.system(size: 11, weight: .heavy)).foregroundStyle(
            .white
          ).scaleEffect(isOn ? 1 : 0.3).opacity(isOn ? 1 : 0)
        }.frame(width: 24, height: 24)
        Text(name).font(.body).foregroundStyle(Color.ink)
      }.frame(height: 44).contentShape(.rect)
    }.buttonStyle(Sinks()).sensoryFeedback(.selection, trigger: isOn).accessibilityAddTraits(
      isOn ? .isSelected : [])
  }
}

// MARK: How much

/// Less, the number, and more in one capsule. The number can be typed: what is typed takes its place.
struct Count: View {
  @Binding var number: Int
  var by = 1, unit = "", least = 0, most = Int.max, width: CGFloat? = nil
  @State private var typed = ""
  @Environment(\.isOnSheet) private var isOnSheet
  @FocusState private var isTyping: Bool
  var body: some View {
    HStack(spacing: 0) {
      step("minus", -by)
      Button {
        isTyping = true
      } label: {
        Text(isTyping ? typed.isEmpty ? " " : typed : number.formatted() + unit).contentTransition(
          .numericText(value: Double(number))
        ).lineLimit(1).fixedSize()
          .overlay(alignment: .trailing) {
            if isTyping { Capsule().fill(Color.live).frame(width: 2, height: 20).offset(x: 3) }
          }
          .frame(minWidth: 34).frame(width: width).frame(height: 48).contentShape(.rect)
      }.buttonStyle(.plain).font(.system(size: 17, weight: .semibold)).monospacedDigit()
        .foregroundStyle(Color.ink).accessibilityLabel(.fieldNumber).accessibilityValue(
          number.formatted() + unit
        ).accessibilityHint(String(localized: .toolType))
        .background {
          TextField(String(), text: $typed).keyboardType(.numberPad).focused($isTyping).opacity(
            0.02
          )
          .frame(width: 1, height: 1).allowsHitTesting(false).accessibilityHidden(true)
        }
      step("plus", by)
    }.frame(height: isOnSheet ? 40 : 48).raised(.capsule).sensoryFeedback(
      .selection, trigger: number
    )
    .onChange(of: isTyping) { typed = "" }
    .onChange(of: typed) {
      if let to = Int(typed.filter(\.isNumber)) { number = min(most, max(least, to)) }
    }
    .toolbar {
      if isTyping {
        ToolbarItemGroup(placement: .keyboard) {
          Spacer(); Button(.actionDone) { isTyping = false }.tint(.live)
        }
      }
    }
  }
  private func step(_ icon: String, _ by: Int) -> some View {
    let isPast = by < 0 ? number <= least : number >= most
    return Button {
      withAnimation(.snappy(duration: 0.24)) { number = min(most, max(least, number + by)) }
    } label: {
      Image(systemName: icon).font(.system(size: isOnSheet ? 13 : 14, weight: .semibold))
        .foregroundStyle(Color.ink.opacity(isPast ? 0.25 : 1)).frame(width: 36, height: 36)
        .background(isOnSheet ? .clear : Color.sunk, in: .circle).frame(
          width: isOnSheet ? 40 : 46, height: 48
        ).contentShape(.rect)
    }.buttonStyle(Sinks()).buttonRepeatBehavior(.enabled).disabled(isPast).accessibilityLabel(
      by < 0 ? String(localized: .toolLess) : String(localized: .toolMore))
  }
}
struct Slide: View {
  let name: String
  @Binding var value: Double
  var body: some View {
    VStack(spacing: 2) {
      HStack {
        Text(name).foregroundStyle(Color.ink); Spacer();
        Text(value.formatted(.percent.precision(.fractionLength(0)))).monospacedDigit()
          .foregroundStyle(Color.faint)
          .contentTransition(.numericText(value: value))
      }.font(.subheadline.weight(.medium))
      Slider(value: $value).tint(.live).accessibilityLabel(name)
    }
  }
}
struct WriteIn: View {
  let name: String
  var isNumber = false
  @Binding var text: String
  @FocusState private var isTyping: Bool
  var body: some View {
    VStack(alignment: .leading, spacing: 1) {
      Text(name).font(.caption.weight(.medium)).foregroundStyle(isTyping ? Color.live : .faint)
      TextField(String(), text: $text).keyboardType(isNumber ? .numberPad : .default).font(
        .body.weight(.medium)
      ).foregroundStyle(Color.ink).focused($isTyping).tint(.live).accessibilityLabel(name)
    }.padding(.horizontal, 20).frame(height: 58).contentShape(.capsule).onTapGesture {
      isTyping = true
    }
    .raised(.capsule).overlay {
      Capsule().strokeBorder(Color.live, lineWidth: 1.5).opacity(isTyping ? 1 : 0)
    }.animation(.snappy(duration: 0.2), value: isTyping)
  }
}
