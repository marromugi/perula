import Foundation
import ServerAPI

extension PhoneLog {
  /// A picture given to iOS to carry, which no transport of the app sees.
  public func carried(isRetry: Bool) {
    add(.requestStarted(operation: Operations.ReadForNotebook.id, isRetry: isRetry))
  }
  public func came(_ result: Result<Int, any Error>, after seconds: Double) {
    let end: Event.RequestEnd =
      switch result {
      case .success(let status): .status(status)
      case .failure(let error) where (error as? URLError)?.code == .cancelled: .stopped
      case .failure(let error): .unreached(LoggedError(error))
      }
    add(
      .requestEnded(operation: Operations.ReadForNotebook.id, end: end, seconds: seconds))
  }
}
