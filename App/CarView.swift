import Kept
import SwiftUI

/// How to have Shortcuts tell perula of the car, and whether it has.
struct CarView: View {
  let log: DriveLog
  @Environment(\.dismiss) private var dismiss
  @Environment(\.openURL) private var openURL

  private var steps: [LocalizedStringResource] {
    // Since iOS 27 an automation is made inside a shortcut, and runs without asking.
    if #available(iOS 27, *) {
      [.carStepNew, .carStepConnected, .carStepAddStarted, .carStepDisconnected]
    } else {
      [.carStepAdd, .carStepChoose, .carStepRun, .carStepStarted, .carStepStopped]
    }
  }

  var body: some View {
    NavigationStack {
      ScrollView {
        VStack(alignment: .leading, spacing: 24) {
          Text(.carConnectAbout)
          VStack(alignment: .leading, spacing: 14) {
            ForEach(Array(steps.enumerated()), id: \.offset) { index, step in
              HStack(alignment: .firstTextBaseline, spacing: 14) {
                Text((index + 1).formatted()).font(.headline).monospacedDigit()
                Text(step)
              }.accessibilityElement(children: .combine)
            }
          }
          Button(.carOpenShortcuts) {
            if let url = URL(string: "shortcuts://") { openURL(url) }
          }.buttonStyle(Pill(isFilled: true))
          VStack(alignment: .leading, spacing: 4) {
            Text(.carSignal).font(.footnote).foregroundStyle(.secondary)
            Text(log.signal?.words ?? String(localized: .carSignalNone)).font(.headline)
          }.accessibilityElement(children: .combine)
        }.frame(maxWidth: .infinity, alignment: .leading).padding(26)
      }
      .navigationTitle(.carConnect).navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) { Button(.actionClose) { dismiss() } }
      }
    }
    .foregroundStyle(.ink).tint(.ink).presentationBackground(.ground)
  }
}

extension CarSignal {
  fileprivate var words: String {
    let name =
      switch kind {
      case .started: String(localized: .driveStarted)
      case .stopped: String(localized: .driveStopped)
      }
    return String(localized: .carSignalValue(Arrival.say(at), name))
  }
}
