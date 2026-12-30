import Kept
import SwiftUI

extension EnvironmentValues {
  /// Begins to split a receipt, where that can be done.
  var split: ((Entry.ID) -> Void)? {
    get { self[Split.self] }
    set { self[Split.self] = newValue }
  }
  /// Goes to the page of a notebook, away from what is open over it.
  var openNotebook: ((Notebook.ID) -> Void)? {
    get { self[Open.self] }
    set { self[Open.self] = newValue }
  }
  private struct Open: EnvironmentKey { static let defaultValue: ((Notebook.ID) -> Void)? = nil }
  private struct Split: EnvironmentKey { static let defaultValue: ((Entry.ID) -> Void)? = nil }
}

/// A screen Claude put together, among the words of a talk.
struct ToolView: View {
  let tool: Chat.Tool
  let chat: Chat
  @State private var world: Composed?

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      if let world, let drawn = world.drawn, drawn.failed == nil {
        // Among the words of an ordinary talk it has no heading of its own.
        let say = drawn.say ?? ""
        if !say.isEmpty {
          Text(say).font(.title2.weight(.semibold)).fixedSize(
            horizontal: false, vertical: true
          ).accessibilityAddTraits(.isHeader)
        }
        let all = drawn.view.map { $0.t == "column" ? $0.children ?? [] : [$0] } ?? []
        ForEach(Array(all.named.enumerated()), id: \.element.id) { index, one in
          Piece(node: one.node).padding(
            .top, index == 0 ? (say.isEmpty ? 0 : 24) : one.node.space(after: all[index - 1]))
        }
        let others = chat.addable(to: tool)
        if !others.isEmpty {
          VStack(alignment: .leading, spacing: 8) {
            Text(.splitViewers).font(.footnote).foregroundStyle(.secondary)
            Flow(gap: 8) {
              ForEach(others, id: \.self) { name in
                Button(.splitAdd(name)) { chat.add(name) }.buttonStyle(Small())
              }
            }
          }.padding(.top, 20)
        }
      } else if world != nil {
        Text(.chatCannotShow).font(.footnote).foregroundStyle(.primary.opacity(0.6))
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading).padding(.bottom, 12)
    .environment(world)
    .environment(\.keep) { chat.settle($0, people: world?.drawn?.names ?? [:]) }
    .onAppear {
      if world == nil {
        world = Composed(
          script: Self.script, [tool.made, tool.data] + (tool.state.map { [$0] } ?? []))
      }
    }
    .onChange(of: tool.data) {
      world = Composed(
        script: Self.script, [tool.made, tool.data] + (tool.state.map { [$0] } ?? []))
    }
    .onChange(of: world?.pressed) {
      if let world, world.pressed > 0 { chat.press(world.told("state"), world.told("stands")) }
    }
  }

  /// The engine as the server has it, and how the iPhone opens a tool with it. JavaScriptCore has no structuredClone.
  private static let script: String = {
    guard let file = Bundle.main.url(forResource: "engine", withExtension: "mjs"),
      let engine = try? String(contentsOf: file, encoding: .utf8)
    else { preconditionFailure("The engine is part of the app") }
    return engine.replacing(#/(?m)^export[ ]/#, with: "") + """

      const structuredClone = (x) => JSON.parse(JSON.stringify(x));
      let one, world;
      const draw = () => { try { return JSON.stringify({ say: fill(one.say ?? "", world, {}), view: one.view ? work(one.view, world) : null, people: (world.data.people ?? []).map((p) => p.id), names: Object.fromEntries((world.data.people ?? []).map((p) => [p.id, p.name])) }); } catch (e) { return JSON.stringify({ failed: e.message }); } };
      var open = (tool, tables, state) => {
        try {
          one = JSON.parse(tool); const data = JSON.parse(tables), there = data.people ?? [];
          data.people = [...there, ...(one.people ?? []).filter((p) => !there.some((q) => q.id === p.id))];
          world = { data, state: state ? JSON.parse(state) : begin(one.state, data) };
        } catch (e) { return JSON.stringify({ failed: e.message }); }
        return draw();
      };
      var press = (name, key, now) => { world = set(world, { name, key }, now); return draw(); };
      var state = () => JSON.stringify(world.state);
      var stands = () => JSON.stringify(Object.fromEntries(Object.entries(world.state).map(([name, { depth, all }]) => [name, depth ? all : all[""]])));
      """
  }()
}
