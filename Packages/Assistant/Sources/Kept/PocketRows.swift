/// Lays cells of different widths in rows that reach both sides. The last row stays as wide as it is.
public nonisolated enum PocketRows {
  /// The rows, each with the widths of its cells. `grow` is how much of the rest of a row a cell takes.
  public static func widths(
    _ cells: [(width: Double, grow: Double)], in whole: Double, gap: Double
  ) -> [[Double]] {
    var rows: [[(width: Double, grow: Double)]] = [], used = 0.0
    for cell in cells {
      let width = min(cell.width, whole)
      if rows.isEmpty || used + gap + width > whole {
        rows.append([(width, cell.grow)])
        used = width
      } else {
        rows[rows.count - 1].append((width, cell.grow))
        used += gap + width
      }
    }
    return rows.enumerated().map { index, row in
      let all = row.reduce(0) { $0 + $1.grow }
      guard index < rows.count - 1, all > 0 else { return row.map(\.width) }
      let rest = whole - row.reduce(0) { $0 + $1.width } - gap * Double(row.count - 1)
      return row.map { $0.width + rest * $0.grow / all }
    }
  }
}
