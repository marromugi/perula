import Kept
import SwiftUI
import UIKit

/// Puts the keyboard away when anything but a text field is touched. Whatever was touched still does what it does.
struct TapEndsTyping: UIGestureRecognizerRepresentable {
  func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator { Coordinator() }
  func makeUIGestureRecognizer(context: Context) -> UITapGestureRecognizer {
    let tap = UITapGestureRecognizer()
    tap.cancelsTouchesInView = false
    tap.delegate = context.coordinator
    return tap
  }
  func handleUIGestureRecognizerAction(_ tap: UITapGestureRecognizer, context: Context) {
    tap.view?.window?.endEditing(true)
  }

  final class Coordinator: NSObject, UIGestureRecognizerDelegate {
    func gestureRecognizer(_ tap: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
      !sequence(first: touch.view, next: { $0?.superview }).contains { $0 is UITextInput }
    }
    func gestureRecognizer(
      _ tap: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer
    ) -> Bool { true }
  }
}

extension View {
  func endsTypingOnTap() -> some View { gesture(TapEndsTyping()) }
}
