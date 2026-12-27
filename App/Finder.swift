import Foundation
import Kept
import NaturalLanguage
import SwiftUI

/// Looks through everything kept here. Nothing leaves the iPhone.
enum Finder {
  /// What asks rather than names, and so finds nothing.
  private static let asking: Set<String> = [
    "見せ", "見せて", "探し", "探す", "教え", "教えて", "予定", "全部", "ぜんぶ", "今日", "明日", "今度", "次の", "一番", "いつ",
    "どこ", "どれ", "なに", "何", "いくら", "誰", "話", "事", "物", "所", "店", "人", "件", "分", "中", "方", "時",
  ]
  /// Told to do something with a thing, the person is not looking for one.
  static func isAsking(_ said: String) -> Bool {
    !said.contains(/(?:入れ|移し|出し|分け|まとめ|消し|変え|足し)(?:て|といて|たい|よう|る)/)
  }

  static func words(in said: String) -> [String] {
    let cutter = NLTokenizer(unit: .word)
    cutter.string = said
    cutter.setLanguage(.japanese)
    var found: [String] = []
    cutter.enumerateTokens(in: said.startIndex..<said.endIndex) { range, _ in
      let word = String(said[range])
      let isParticle = word.unicodeScalars.allSatisfy { 0x3040...0x309F ~= $0.value }
      if !isParticle, !asking.contains(word),
        word.count > 1 || word.unicodeScalars.allSatisfy({ 0x4E00...0x9FFF ~= $0.value }),
        !found.contains(word)
      {
        found.append(word)
      }
      return true
    }
    return found
  }

  /// The best first. What holds less than half of what the best one does is left out.
  static func find(_ said: String, _ date: Date = .now) -> [Found] {
    let sought = words(in: said)
    guard !sought.isEmpty else { return [] }
    func weight(_ text: String, _ project: UUID?) -> Int {
      let text = "\(text) \(project.flatMap(Projects.shared.project)?.name ?? "")"
      return sought.filter {
        text.range(of: $0, options: [.caseInsensitive, .widthInsensitive]) != nil
      }.reduce(0) { $0 + $1.count }
    }
    let arrivals = Now.shared.arrivals
    var all: [(what: Found, weight: Int)] = Bag.shared.items.map {
      (.kept($0.id), weight($0.words, $0.filed?.project))
    }
    all += arrivals.map { (.arrival($0.id), weight($0.title, $0.project)) }
    all += Now.shared.coming(date, days: 90).filter { plan in
      !arrivals.contains { $0.title == plan.title && $0.starts == plan.at }
    }.map {
      (
        .event($0.title, $0.at),
        weight([$0.title, $0.place].compactMap(\.self).joined(separator: " "), nil)
      )
    }
    for book in Notebooks.shared.books {
      all += Notebooks.shared.entries(book).map {
        (.entry($0.id), weight("\(book.name) \($0.words(book))", $0.project))
      }
    }
    let most = all.map(\.weight).max() ?? 0
    guard most > 0 else { return [] }
    return all.enumerated().filter { $0.element.weight * 2 >= most }.sorted {
      ($1.element.weight, $0.offset) < ($0.element.weight, $1.offset)
    }.map(\.element.what)
  }
}

/// What the iPhone found by itself, each to be opened where it stands.
struct FoundView: View {
  let found: [Found]
  let open: (Found) -> Void

  var body: some View {
    let rows = found.compactMap { each in Self.row(each).map { (each, $0) } }
    if !rows.isEmpty {
      VStack(alignment: .leading, spacing: 4) {
        Label(.finderFound, systemImage: "iphone").font(.footnote.weight(.semibold))
          .foregroundStyle(.primary.opacity(0.66)).padding(.bottom, 4)
        ForEach(rows, id: \.0) { each, row in
          Button {
            open(each)
          } label: {
            HStack(spacing: 12) {
              Image(systemName: row.symbol).frame(width: 26).foregroundStyle(.primary.opacity(0.6))
              VStack(alignment: .leading, spacing: 2) {
                Text(row.title).font(.headline).lineLimit(2)
                Text(row.note).font(.footnote).foregroundStyle(.primary.opacity(0.66)).lineLimit(2)
              }.multilineTextAlignment(.leading)
              Spacer(minLength: 0)
            }.frame(minHeight: 48).contentShape(.rect)
          }.buttonStyle(.plain).accessibilityElement(children: .combine).accessibilityIdentifier(
            "found")
        }
      }
      .padding(16).frame(maxWidth: .infinity, alignment: .leading)
      .background(.surface.opacity(0.6), in: .rect(cornerRadius: 24, style: .continuous))
      .transition(.blurReplace)
    }
  }

  /// Nothing once it was removed.
  private static func row(_ found: Found) -> (title: String, note: String, symbol: String)? {
    func said(_ parts: String?...) -> String {
      parts.dotted
    }
    func project(_ id: UUID?) -> String? { id.flatMap(Projects.shared.project)?.name }
    switch found {
    case .kept(let id):
      return Bag.shared.items.first { $0.id == id }.map {
        (
          $0.title, said(project($0.filed?.project), $0.filed?.kind.map(Filed.title) ?? $0.group),
          $0.symbol
        )
      }
    case .arrival(let id):
      return Now.shared.arrivals.first { $0.id == id }.map {
        (
          $0.title,
          said(
            project($0.project),
            ($0.starts ?? $0.at).map(Arrival.say) ?? String(localized: .todoTitle),
            $0.answer == nil ? nil : String(localized: .todoDone)),
          $0.starts == nil ? "checklist" : "calendar"
        )
      }
    case .entry(let id):
      guard let entry = Notebooks.shared.entry(id), let book = Notebooks.shared.book(entry.notebook)
      else { return nil }
      return (
        entry.title(book),
        said(book.name, KeptItem.say(entry.day(book), false), entry.money(book)?.said), book.symbol
      )
    case .event(let title, let at): return (title, Arrival.say(at), "calendar")
    }
  }
}
