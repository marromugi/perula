import Assistant
import BackgroundTasks
import Features
import Kept
import SwiftUI
import UserNotifications

#if TESTFLIGHT
  import PhoneLogScreens
#endif

@main
struct PerulaApp: App {
  @UIApplicationDelegateAdaptor private var delegate: Delegate
  @State private var account = Account.shared
  @Environment(\.scenePhase) private var scenePhase

  #if DEBUG
    init() {
      // A UI test says what is kept on the iPhone before the app starts: the files of a folder, or none.
      guard let folder = ProcessInfo.processInfo.environment["PERULA_FILES"] else { return }
      let files = FileManager.default, kept = URL.applicationSupportDirectory
      for key in Permits.Kind.allCases.map(\.key) + Speaking.keys + [Agent.key] {
        UserDefaults.standard.removeObject(forKey: key)
      }
      do {
        // Several people take turns on one simulator, and each finds their own things again.
        if let name = ProcessInfo.processInfo.environment["PERULA_AS"] {
          let people = URL.temporaryDirectory.appending(path: "people"),
            sign = kept.appending(path: "name")
          try files.createDirectory(at: people, withIntermediateDirectories: true)
          let last = try? String(contentsOf: sign, encoding: .utf8)
          // A file that can't be read, as after a disk that went wrong.
          defer {
            if let broken = ProcessInfo.processInfo.environment["PERULA_BREAK"] {
              let name = broken == "cards" ? "cards/kept.sqlite" : "\(broken).json"
              try? Data(repeating: 0x7b, count: 5000).write(to: kept.appending(path: name))
            }
          }
          if last == name { return }
          if let last {
            let away = people.appending(path: last)
            if files.fileExists(atPath: away.path) { try files.removeItem(at: away) }
            try files.moveItem(at: kept, to: away)
          } else if files.fileExists(atPath: kept.path) {
            try files.removeItem(at: kept)
          }
          let back = people.appending(path: name)
          if files.fileExists(atPath: back.path) {
            try files.moveItem(at: back, to: kept)
          } else {
            try files.copyItem(at: URL(filePath: folder), to: kept)
          }
          try Data(name.utf8).write(to: sign)
          return
        }
        if files.fileExists(atPath: kept.path) { try files.removeItem(at: kept) }
        if folder.isEmpty {
          try files.createDirectory(at: kept, withIntermediateDirectories: true)
        } else {
          try files.copyItem(at: URL(filePath: folder), to: kept)
        }
      } catch { preconditionFailure("what the test keeps could not be put there: \(error)") }
    }
  #endif

  var body: some Scene {
    WindowGroup {
      // The tests of the conversation go straight to it.
      if ProcessInfo.processInfo.environment["PERULA_SERVER"] != nil,
        ProcessInfo.processInfo.environment["PERULA_HOME"] == nil
      {
        Conversation(account: account)
      } else {
        StillView { Conversation(account: account) }
          .task(id: scenePhase) {
            guard scenePhase == .active else { return }
            StayLog.shared.opened()
            Watch.shared.opened()
            Notebooks.shared.load()
            Projects.shared.load()
            Diary.shared.load()
            Pockets.shared.load()
            await Now.shared.check()
            await Handing.shared.opened()
            await Bag.shared.check()
          }
          .onAppear {
            Bag.shared.reader = { account.reader }
            Sharing.shared.link = Account.link
          }
          .onChange(of: account.reader == nil) {
            Task {
              await Handing.shared.go()
              await Bag.shared.check()
            }
          }
      }
    }
    .backgroundTask(.appRefresh(Watch.refresh)) {
      await Watch.shared.refreshed()
      await Now.shared.check()
      await Handing.shared.go()
    }
  }
}

struct Conversation: View {
  let account: Account
  #if TESTFLIGHT
    @State private var isLogOpen = false
  #endif

  var body: some View {
    #if TESTFLIGHT
      RootView(account: account, signInEnded: Account.log.signInEnded) {
        LogButton { isLogOpen = true }
      }
      .sheet(isPresented: $isLogOpen) { LogView(log: Account.log) }
      .task { await Account.log.deleteOld() }
    #else
      RootView(account: account)
    #endif
  }
}

final class Delegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
  func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions options: [UIApplication.LaunchOptionsKey: Any]? = nil
  ) -> Bool {
    UNUserNotificationCenter.current().delegate = self
    Watch.shared.launched()
    return true
  }

  func application(
    _ application: UIApplication, handleEventsForBackgroundURLSession name: String,
    completionHandler: @escaping () -> Void
  ) {
    guard name == Courier.name else { return completionHandler() }
    Handing.shared.handle(completionHandler)
    Task { await Handing.shared.go() }
  }

  func userNotificationCenter(
    _ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse
  ) async {
    if response.notification.request.identifier == Handing.notice {
      await Handing.shared.responded(response)
      return
    }
    guard let id = UUID(uuidString: response.notification.request.identifier),
      response.notification.request.content.categoryIdentifier == Later.category
    else { return }
    await Now.shared.responded(id, to: response.actionIdentifier)
  }

  func userNotificationCenter(
    _ center: UNUserNotificationCenter, willPresent notification: UNNotification
  ) async -> UNNotificationPresentationOptions {
    // The screen itself brings what was asked for when it is open.
    notification.request.content.categoryIdentifier == Later.category
      || notification.request.identifier == Handing.notice ? [] : [.banner, .list]
  }
}
