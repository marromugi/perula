import Foundation
import Kept
import Observation

/// What the automations of the car tell, and the drives that come of it. All of it stays on this phone.
@Observable final class DriveLog {
  static let shared = DriveLog()
  private(set) var drives = Drives()
  /// Kept also while drives are not: it says whether the car is connected to perula.
  private(set) var signal: CarSignal?

  @ObservationIgnored private var isLoaded = false
  @ObservationIgnored private var early = EarlyDrives()

  private init() { load() }

  private func load() {
    guard !isLoaded else { return }
    StayLog.shared.opened()
    guard StayLog.shared.isSettingRead, isOpen("drives"), isOpen("car") else { return }
    drives = stored("drives") ?? Drives()
    isLoaded = true
    if signal == nil { signal = stored("car") } else { save(signal, "car") }
    guard !early.isEmpty else { return }
    early.move(into: &drives, isOn: StayLog.shared.isOn)
    save(drives, "drives")
  }

  private func change(_ make: @escaping (inout Drives) -> Void) {
    load()
    guard isLoaded else { early.add(make); return }
    make(&drives)
    save(drives, "drives")
  }

  /// Takes up what could not be read at launch.
  func opened() { load() }

  /// Returns once what waited for the car is on the screen: iOS may stop the app as soon as the automation is done.
  func told(_ kind: CarSignal.Kind, at date: Date = .now) async {
    load()
    signal = CarSignal(kind: kind, at: date)
    if isLoaded { save(signal, "car") }
    if StayLog.shared.isOn {
      change { drives in
        switch kind {
        case .started: drives.connected(at: date)
        case .stopped: drives.disconnected(at: date)
        }
      }
    }
    await Now.shared.crossed(kind == .started ? .home : .leaving, at: Place.car)?.value
  }

  func hear(_ visit: Visit) { change { $0.hear(visit) } }
  func switchedOff() { change { $0.switchedOff(at: .now) } }

  func on(_ day: DateInterval) -> [Drive] {
    drives.on(day, stays: StayLog.shared.stays, now: .now)
  }
  /// The stays go with the drives, as each says what is left of the other.
  func forget(on day: DateInterval, _ stays: inout Stays) {
    load()
    drives.remove(on: day, stays: &stays, now: .now)
    if isLoaded { save(drives, "drives") }
  }
}
