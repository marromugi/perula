/// What was told of drives before the files could be read, as before the first unlock after a restart.
public struct EarlyDrives {
  private var told: [(inout Drives) -> Void] = []
  public var isEmpty: Bool { told.isEmpty }

  public init() {}

  public mutating func add(_ change: @escaping (inout Drives) -> Void) { told.append(change) }

  /// Whether drives are kept could not be read either when these came, so it is asked only here.
  public mutating func move(into drives: inout Drives, isOn: Bool) {
    if isOn { for change in told { change(&drives) } }
    told = []
  }
}
