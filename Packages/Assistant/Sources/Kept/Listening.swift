/// Whether iOS is asked to tell of stops and places without the person pressing anything.
public enum Listening {
  /// What the person said to being told where they are.
  public enum Permission: CaseIterable { case unasked, always, less }

  /// `keepsStays` is nothing until the person says whether stays are kept.
  public static func isDue(hasPlaces: Bool, keepsStays: Bool?, permission: Permission) -> Bool {
    switch permission {
    // Listening would ask, and only a button may.
    case .unasked: false
    case .always: hasPlaces || keepsStays != false
    case .less: hasPlaces || keepsStays == true
    }
  }
}
