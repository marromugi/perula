import Assistant
import Foundation

/// What a person changed on a screen, put onto what is there by the time they keep it. Someone it is used together with
/// may have changed another part of it meanwhile, and that stays.
extension Entry {
  /// This, with what `edited` says differently from `opened`.
  public func taking(_ edited: Entry, since opened: Entry) -> Entry {
    var new = self
    for field in Set(opened.values.keys).union(edited.values.keys)
    where edited.values[field] != opened.values[field] {
      new.values[field] = edited.values[field]
    }
    if edited.project != opened.project { new.project = edited.project }
    return new
  }
}

extension Project {
  /// This, with the name and the day `edited` says differently from `opened`.
  public func taking(_ edited: Project, since opened: Project) -> Project {
    var new = self
    if edited.name != opened.name { new.name = edited.name }
    if edited.day != opened.day { new.day = edited.day }
    return new
  }
}

extension Filed {
  /// Takes the kind and the facts the person wrote differently from how they were when the screen opened.
  public mutating func take(kind: String, facts: [String: String], since opened: Filed) {
    if kind != opened.kind ?? "" {
      self.kind = kind
    }
    for name in Self.names
    where name != Self.when && (facts[name] ?? "") != (opened.text(name) ?? "") {
      set(name, facts[name], .said)
    }
  }
}

extension Value {
  /// Whether `text` is what this says already. An amount or a number is the same however its zeros are written.
  public func says(_ text: String, _ type: FieldType) -> Bool {
    switch type {
    case .money: self.text == text || Money(text).map { $0 == Money(self.text) } == true
    case .number:
      self.text == text || Decimal(string: text).map { $0 == Decimal(string: self.text) } == true
    default: self.text == text
    }
  }
}
