import Foundation

#if canImport(SQLite3)
  import SQLite3
#else
  import CSQLite
#endif

public struct VaultError: Error, CustomStringConvertible {
  public enum Kind: Sendable {
    /// Written by a newer version of the app, which alone may touch it.
    case newer
    /// No longer readable.
    case broken
    /// Not now, as with no room left or before the first unlock.
    case failed
  }
  public var kind: Kind
  /// What SQLite said. It tells nothing of what is kept.
  public var description: String
  public init(kind: Kind, description: String) {
    (self.kind, self.description) = (kind, description)
  }
}

/// One open file of SQLite. Everything goes in as a bound value and never as a part of the words of a statement.
final class Database {
  enum Cell: Equatable {
    case text(String), whole(Int), real(Double), nothing
    var text: String? { if case .text(let text) = self { text } else { nil } }
    var whole: Int? { if case .whole(let whole) = self { whole } else { nil } }
    var real: Double? { if case .real(let real) = self { real } else { nil } }
  }

  private let handle: OpaquePointer

  init(_ path: String) throws {
    var handle: OpaquePointer?
    let code = sqlite3_open_v2(
      path, &handle, SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE | SQLITE_OPEN_EXRESCODE, nil)
    guard code == SQLITE_OK, let handle else {
      let error = Self.error(code, handle)
      sqlite3_close_v2(handle)
      throw error
    }
    self.handle = handle
    sqlite3_busy_timeout(handle, 5000)
    #if canImport(SQLite3)
      // Apple's leaves an empty log beside a closed file, which looks like one that was never closed.
      var stays: Int32 = 0
      sqlite3_file_control(handle, nil, SQLITE_FCNTL_PERSIST_WAL, &stays)
    #endif
  }
  deinit { sqlite3_close_v2(handle) }

  private static func error(_ code: Int32, _ handle: OpaquePointer?) -> VaultError {
    let words = handle.flatMap { sqlite3_errmsg($0) }.map { String(cString: $0) } ?? ""
    let isBroken = [SQLITE_CORRUPT, SQLITE_NOTADB].contains(code & 0xff)
    return VaultError(kind: isBroken ? .broken : .failed, description: "SQLite \(code): \(words)")
  }

  /// All of it, or none.
  func together<T>(_ work: () throws -> T) throws -> T {
    try run("BEGIN IMMEDIATE")
    do {
      let result = try work()
      try run("COMMIT")
      return result
    } catch {
      // Some failures have rolled back by themselves, and then there is nothing left to roll back.
      _ = try? run("ROLLBACK")
      throw error
    }
  }

  @discardableResult
  func run(_ words: String, _ cells: [Cell] = []) throws -> [[Cell]] {
    var rows: [[Cell]] = []
    try each(words, [cells]) { rows.append($0) }
    return rows
  }

  /// The same statement for every list of cells.
  func each(_ words: String, _ lists: [[Cell]], _ row: ([Cell]) throws -> Void = { _ in }) throws {
    var statement: OpaquePointer?
    try check(sqlite3_prepare_v2(handle, words, -1, &statement, nil))
    defer { sqlite3_finalize(statement) }
    for cells in lists {
      for (index, cell) in cells.enumerated() { try bind(cell, Int32(index + 1), statement) }
      var code = sqlite3_step(statement)
      while code == SQLITE_ROW {
        try row((0..<sqlite3_column_count(statement)).map { Self.cell($0, statement) })
        code = sqlite3_step(statement)
      }
      guard code == SQLITE_DONE else { throw Self.error(code, handle) }
      try check(sqlite3_reset(statement))
    }
  }

  private func check(_ code: Int32) throws {
    guard code == SQLITE_OK else { throw Self.error(code, handle) }
  }
  private func bind(_ cell: Cell, _ index: Int32, _ statement: OpaquePointer?) throws {
    switch cell {
    case .whole(let whole): try check(sqlite3_bind_int64(statement, index, Int64(whole)))
    case .real(let real): try check(sqlite3_bind_double(statement, index, real))
    case .nothing: try check(sqlite3_bind_null(statement, index))
    case .text(var text):
      // SQLite makes a copy of its own.
      let copied = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
      try check(
        text.withUTF8 { bytes in
          bytes.withMemoryRebound(to: CChar.self) {
            sqlite3_bind_text(statement, index, $0.baseAddress, Int32($0.count), copied)
          }
        })
    }
  }
  private static func cell(_ index: Int32, _ statement: OpaquePointer?) -> Cell {
    switch sqlite3_column_type(statement, index) {
    case SQLITE_INTEGER: return .whole(Int(sqlite3_column_int64(statement, index)))
    case SQLITE_FLOAT: return .real(sqlite3_column_double(statement, index))
    case SQLITE_NULL: return .nothing
    default:
      let count = Int(sqlite3_column_bytes(statement, index))
      guard let bytes = sqlite3_column_text(statement, index) else { return .text("") }
      return .text(String(decoding: UnsafeBufferPointer(start: bytes, count: count), as: UTF8.self))
    }
  }
}
