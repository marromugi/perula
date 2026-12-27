import Kept
import SwiftUI
import UniformTypeIdentifiers

/// Takes in what was shared and lets go of the person at once. Nothing is asked and nothing is sent.
final class ShareController: UIViewController {
  private let intake = Intake()

  override func viewDidLoad() {
    super.viewDidLoad()
    view.backgroundColor = UIColor(.ground)
    // No taller than it needs, where iOS lets the extension say so.
    sheetPresentationController?.detents = [.medium()]
    let sheet = UIHostingController(
      rootView: ShareView(intake: intake) { [weak self] in
        self?.intake.close()
        self?.extensionContext?.completeRequest(returningItems: nil)
      })
    sheet.view.backgroundColor = .clear
    addChild(sheet)
    view.addSubview(sheet.view)
    sheet.view.frame = view.bounds
    sheet.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
    sheet.didMove(toParent: self)
    let sources = (extensionContext?.inputItems as? [NSExtensionItem] ?? [])
    Task { await intake.take(sources) }
  }

  override func viewDidDisappear(_ animated: Bool) {
    super.viewDidDisappear(animated)
    intake.close()
  }
}

@Observable final class Intake {
  enum State { case taking, kept, failed }
  private(set) var state = State.taking
  private(set) var picture: UIImage?
  var note = ""
  var project: UUID?
  let projects = Drop.offered()
  @ObservationIgnored private var drop = Drop()

  func take(_ items: [NSExtensionItem]) async {
    var words: [String] = []
    do {
      for item in items {
        if let text = item.attributedContentText?.string { words.append(text) }
        for source in item.attachments ?? [] {
          if source.hasItemConformingToTypeIdentifier(UTType.image.identifier) {
            if let data = await PagePreview.load(source) {
              try drop.add(data); if picture == nil { picture = UIImage(data: data) }
            }
          } else if source.hasItemConformingToTypeIdentifier(UTType.url.identifier) {
            if let url = try? await source.loadItem(forTypeIdentifier: UTType.url.identifier)
              as? URL, !url.isFileURL
            {
              drop.link = drop.link ?? url
            }
          } else if source.hasItemConformingToTypeIdentifier(UTType.plainText.identifier) {
            if let text = try? await source.loadItem(forTypeIdentifier: UTType.plainText.identifier)
              as? String
            {
              words.append(text)
            }
          }
        }
      }
      let text = words.reduce(into: [String]()) {
        if !$1.isEmpty, !$0.contains($1) { $0.append($1) }
      }.joined(separator: "\n")
      // Many apps share the link inside the words.
      if drop.link == nil,
        let found = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue)
          .firstMatch(in: text, range: NSRange(text.startIndex..., in: text))?.url,
        found.scheme?.hasPrefix("http") == true
      {
        drop.link = found
      }
      drop.text = text.isEmpty || text == drop.link?.absoluteString ? nil : text
      guard drop.link != nil || drop.text != nil || !drop.pictures.isEmpty else {
        state = .failed; return
      }
      try drop.write()
      state = .kept
    } catch {
      drop.remove()
      state = .failed
      return
    }
    // The picture is a kindness while the sheet is up; the app gets it again when it is missing.
    guard drop.pictures.isEmpty, let link = drop.link,
      let (preview, data) = await PagePreview.fetch(link), !drop.isClosed
    else { return }
    drop.preview = preview
    if let data { try? drop.add(data); picture = UIImage(data: data) }
    try? drop.write()
  }

  func close() {
    guard state == .kept, !drop.isClosed else { return }
    drop.isClosed = true
    drop.project = project
    let words = note.trimmingCharacters(in: .whitespacesAndNewlines)
    drop.note = words.isEmpty ? nil : words
    try? drop.write()
  }
}

private struct ShareView: View {
  @Bindable var intake: Intake
  let close: () -> Void
  @FocusState private var isWriting: Bool
  @State private var isStaying = false

  var body: some View {
    VStack {
      VStack(alignment: .leading, spacing: 20) {
        HStack(spacing: 18) {
          ZStack {
            RoundedRectangle(cornerRadius: 18).fill(.ink.opacity(0.08))
            if let picture = intake.picture {
              Image(uiImage: picture).resizable().scaledToFill()
            } else {
              Image(systemName: intake.state == .failed ? "xmark" : "bag.fill").font(.title)
            }
          }
          .frame(width: 76, height: 76).clipShape(.rect(cornerRadius: 18)).accessibilityHidden(true)
          VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.title2.bold())
            Text(
              intake.state == .failed
                ? String(localized: .sharedScreenshot) : String(localized: .sharedLater)
            ).font(.subheadline)
              .foregroundStyle(.secondary)
          }
        }
        if intake.state != .failed {
          TextField(.sharedNote, text: $intake.note).focused($isWriting).submitLabel(
            .done
          ).onSubmit(close)
            .padding(.horizontal, 20).frame(height: 54).overlay {
              Capsule().stroke(.ink, lineWidth: 1.5)
            }
        }
        if intake.state != .failed, !intake.projects.isEmpty {
          ScrollView(.horizontal) {
            HStack(spacing: 8) {
              ForEach(intake.projects) { project in
                let isChosen = intake.project == project.id
                Button(project.name) { intake.project = isChosen ? nil : project.id }.font(
                  .subheadline.weight(.semibold)
                ).padding(.horizontal, 16).frame(height: 44)
                  .foregroundStyle(isChosen ? .ground : .ink).background(
                    isChosen ? Color.ink : .ink.opacity(0.08), in: .capsule
                  ).accessibilityAddTraits(isChosen ? .isSelected : [])
              }
            }
          }.scrollIndicators(.hidden)
        }
        Button(.notebookClose, action: close).buttonStyle(Pill(isFilled: true)).disabled(
          intake.state == .taking)
        Text(isStaying ? " " : String(localized: .sharedCloses)).font(.footnote).foregroundStyle(
          .secondary
        )
        .frame(maxWidth: .infinity)
      }
      .padding(26).padding(.top, 10)
      Spacer(minLength: 0)
    }
    .background(.ground)
    .foregroundStyle(.ink).tint(.ink)
    // Any touch means the person is still here.
    .simultaneousGesture(DragGesture(minimumDistance: 0).onChanged { _ in isStaying = true })
    .onChange(of: isWriting) { if $1 { isStaying = true } }
    .task(id: intake.state) {
      guard intake.state == .kept else { return }
      try? await Task.sleep(for: .seconds(3))
      if !Task.isCancelled, !isStaying { close() }
    }
  }

  private var title: String {
    switch intake.state {
    case .taking: String(localized: .sharedSaving);
    case .kept: String(localized: .sharedSaved);
    case .failed: String(localized: .sharedFailed)
    }
  }
}
