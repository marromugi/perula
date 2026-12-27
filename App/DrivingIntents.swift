import AppIntents

// Shortcuts reads the titles while the app is built, and only from the key itself.

/// What an automation in Shortcuts runs when the iPhone connects to the car. The app is not opened.
nonisolated struct StartedDriving: AppIntent {
  static let title: LocalizedStringResource = "drive.started"

  @MainActor func perform() async throws -> some IntentResult {
    await DriveLog.shared.told(.started)
    return .result()
  }
}

/// And when it disconnects.
nonisolated struct StoppedDriving: AppIntent {
  static let title: LocalizedStringResource = "drive.stopped"

  @MainActor func perform() async throws -> some IntentResult {
    await DriveLog.shared.told(.stopped)
    return .result()
  }
}
