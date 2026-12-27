import OSLog
import PhoneLog
import SwiftUI

/// What opens the log, as an item of a menu.
public struct LogButton: View {
  private let open: () -> Void

  public init(open: @escaping () -> Void) { self.open = open }

  public var body: some View {
    Button(action: open) {
      Label {
        Text(.logOpen)
      } icon: {
        Image(systemName: "list.bullet.rectangle")
      }
    }
  }
}

/// Everything in the log, newest first.
public struct LogView: View {
  private enum Shown {
    case reading
    case entries([Entry])
    case unreadable
  }

  private static let logger = Logger(subsystem: "com.marromugi.perula", category: "log")

  private let log: PhoneLog
  @Environment(\.dismiss) private var dismiss
  @State private var shown = Shown.reading
  @State private var isAskingToShare = false
  @State private var hasFailedToDelete = false
  @State private var shared: SharedText?

  public init(log: PhoneLog) { self.log = log }

  public var body: some View {
    NavigationStack {
      content
        .navigationTitle(Text(.logTitle))
        .navigationBarTitleDisplayMode(.inline)
        .navigationDestination(for: Entry.ID.self) { id in
          if let entry = entries.first(where: { $0.id == id }) { EntryView(entry: entry) }
        }
        .toolbar {
          ToolbarItem(placement: .topBarTrailing) { Button(role: .close) { dismiss() } }
          ToolbarItem(placement: .bottomBar) {
            Button {
              isAskingToShare = true
            } label: {
              Text(.logShare)
            }.disabled(entries.isEmpty)
          }
          ToolbarSpacer(.flexible, placement: .bottomBar)
          ToolbarItem(placement: .bottomBar) {
            Button(role: .destructive, action: deleteAll) { Text(.logDelete) }
              .disabled(entries.isEmpty)
          }
        }
    }
    .task { await read() }
    .alert(Text(.logShareWarning), isPresented: $isAskingToShare) {
      Button {
        share(entries)
      } label: {
        Text(.logShare)
      }
      Button(role: .cancel) {
      } label: {
        Text(.logShareCancel)
      }
    }
    .alert(Text(.logDeleteFailed), isPresented: $hasFailedToDelete) {}
    .sheet(item: $shared) { ShareSheet(text: $0.text).presentationDetents([.medium, .large]) }
  }

  @ViewBuilder private var content: some View {
    switch shown {
    case .reading: ProgressView()
    case .unreadable: Text(.logUnreadable).foregroundStyle(.secondary)
    case .entries([]): Text(.logEmpty).foregroundStyle(.secondary)
    case .entries(let entries):
      List(entries) { entry in
        NavigationLink(value: entry.id) {
          VStack(alignment: .leading, spacing: 3) {
            Text(entry.at, format: LogText.time)
              .font(.caption).foregroundStyle(.secondary).monospacedDigit()
            Text(LogText.summary(of: entry.event)).font(.callout).lineLimit(1)
          }
        }
      }
      .listStyle(.plain)
    }
  }

  private var entries: [Entry] {
    if case .entries(let entries) = shown { entries } else { [] }
  }

  private func read() async {
    do {
      shown = .entries(try await log.entries())
    } catch {
      Self.logger.error("could not be read: \(error)")
      shown = .unreadable
    }
  }

  private func share(_ entries: [Entry]) {
    Task { shared = SharedText(text: await LogText.of(entries)) }
  }

  private func deleteAll() {
    Task {
      do {
        try await log.deleteAll()
      } catch {
        Self.logger.error("could not be deleted: \(error)")
        hasFailedToDelete = true
      }
      await read()
    }
  }
}

/// One entry with all it holds.
private struct EntryView: View {
  let entry: Entry

  var body: some View {
    ScrollView {
      Text(LogText.full(entry))
        .font(.callout)
        .textSelection(.enabled)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(20)
    }
    .navigationTitle(Text(entry.at, format: LogText.time))
    .navigationBarTitleDisplayMode(.inline)
  }
}

private struct SharedText: Identifiable {
  let id = UUID()
  let text: String
}

private struct ShareSheet: UIViewControllerRepresentable {
  let text: String

  func makeUIViewController(context: Context) -> UIActivityViewController {
    UIActivityViewController(activityItems: [text], applicationActivities: nil)
  }

  func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}
