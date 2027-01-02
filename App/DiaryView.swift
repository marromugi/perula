import Kept
import SwiftUI

/// The agent's face: a ball of glass with two eyes.
struct AgentFace: View {
  let size: Double
  var body: some View {
    ZStack {
      Circle().fill(
        RadialGradient(
          colors: [
            Color.both(0xFFB37A, 0xFFB37A).opacity(0.8),
            Color.both(0xF7B7C9, 0xF7B7C9).opacity(0.6),
          ],
          center: .init(x: 0.74, y: 0.82), startRadius: 0, endRadius: size * 0.6))
      Circle().fill(
        RadialGradient(
          colors: [.white, .white.opacity(0.7), .white.opacity(0)],
          center: .init(x: 0.32, y: 0.22), startRadius: 0, endRadius: size * 0.56))
      HStack(spacing: size * 0.13) {
        ForEach(0..<2, id: \.self) { _ in
          Capsule().fill(Color.both(0x3A1A1C, 0x3A1A1C)).frame(
            width: size * 0.077, height: size * 0.19)
        }
      }.offset(y: -size * 0.04)
    }
    .frame(width: size, height: size).glassEffect(.regular, in: .circle).accessibilityHidden(true)
  }
}

/// A day to a page, with the days above to pick from.
struct DiaryView: View {
  /// Where what a page needs can be set right.
  enum Way { case sending, signIn }
  let close: () -> Void
  let go: (Way) -> Void
  @State private var diary = Diary.shared
  @State private var weeks: [DiaryWeek] = []
  @State private var yesterday = ""
  @State private var chosen = ""
  @State private var isAsking = false
  @State private var isNaming = false
  @Environment(\.scenePhase) private var scenePhase

  var body: some View {
    VStack(spacing: 0) {
      // Laid over the pages, it misses presses while they still scroll.
      head
      ScrollView {
        VStack(alignment: .leading, spacing: 0) {
          days.dynamicTypeSize(...DynamicTypeSize.xLarge)
          Group {
            if let page = diary.page(chosen) {
              PageView(page: page, date: date) { isNaming = true }.id(page.day)
            } else {
              unwritten
            }
          }.padding(.horizontal, 32).padding(.top, 32).padding(.bottom, 64)
        }
      }
    }
    .background { ground }
    .foregroundStyle(.ink).tint(.ink)
    .onChange(of: scenePhase, initial: true) { if $1 == .active { look() } }
    .onChange(of: diary.pages.map(\.day)) { gather() }
    .sheet(isPresented: $isAsking) {
      SendingConsent(kinds: [.days]) { _ in
        isAsking = false
        gather()
        diary.write(yesterday)
      }.presentationBackground(.ground).interactiveDismissDisabled()
    }
    .fullScreenCover(isPresented: $isNaming) { NamingView { isNaming = false } }
  }

  /// Opens at the day before, and has it written the first time.
  private func look() {
    diary.load()
    let new = DiaryWeek.yesterday(.now)
    if new != yesterday { (yesterday, chosen) = (new, new) }
    gather()
    guard diary.page(yesterday) == nil else { return }
    if Sending.shared.may(.days) == nil { isAsking = true } else { diary.write(yesterday) }
  }
  private func gather() {
    weeks = DiaryWeek.all(.now, pages: diary.pages) { !diary.gathering($0).all.isEmpty }
  }
  private var date: Date { KeptItem.day(chosen)?.date ?? .now }

  private var head: some View {
    ZStack {
      Text(date, format: .dateTime.month(.wide)).font(.title3.bold())
      HStack {
        Button(.actionBack, systemImage: "chevron.left", action: close).labelStyle(.iconOnly)
          .font(.body.weight(.semibold)).frame(width: 44, height: 44)
          .glassEffect(.regular.interactive(), in: .circle)
        Spacer()
      }
    }.padding(.horizontal, 16).padding(.vertical, 8)
  }
  private var ground: some View {
    ZStack {
      LivingGround(Pool.bento, isResting: true)
      Color.behind.opacity(0.69).mask(
        LinearGradient(
          stops: [.init(color: .clear, location: 0.05), .init(color: .black, location: 0.3)],
          startPoint: .top, endPoint: .bottom))
    }.background(.behind).ignoresSafeArea()
  }

  private var days: some View {
    ScrollView(.horizontal) {
      LazyHStack(spacing: 0) {
        ForEach(weeks) { week in
          HStack(spacing: 0) { ForEach(week.days) { day($0) } }.containerRelativeFrame(.horizontal)
        }
      }.scrollTargetLayout()
    }
    .scrollTargetBehavior(.paging).scrollIndicators(.hidden).defaultScrollAnchor(.trailing)
    .padding(.horizontal, 16).padding(.top, 8)
  }
  private func day(_ day: DiaryWeek.Day) -> some View {
    let isChosen = day.id == chosen
    return Button {
      guard day.isOver else { return }
      withAnimation(.smooth(duration: 0.3)) { chosen = day.id }
    } label: {
      VStack(spacing: 8) {
        Text(day.date, format: .dateTime.weekday(.narrow)).font(.footnote)
        Text(Calendar.current.component(.day, from: day.date), format: .number)
          .font(.callout.weight(.semibold)).monospacedDigit()
          .frame(minWidth: 42, minHeight: 42)
          .foregroundStyle(isChosen ? AnyShapeStyle(.ground) : AnyShapeStyle(.ink))
          .background { if isChosen { Circle().fill(.ink) } }
          .overlay { if day.isToday { Circle().strokeBorder(.ink, lineWidth: 2) } }
        Circle().fill(Color.live).frame(width: 6, height: 6).opacity(day.isTheirs ? 1 : 0)
      }
      .frame(maxWidth: .infinity, minHeight: 86).contentShape(.rect)
      .opacity(day.isOver || day.isToday ? 1 : 0.35)
    }
    .buttonStyle(.plain).allowsHitTesting(day.isOver)
    .accessibilityRemoveTraits(day.isOver ? [] : .isButton)
    .accessibilityLabel(
      day.isToday
        ? String(localized: .diaryToday(Self.said(day.date))) : Self.said(day.date)
    )
    .accessibilityAddTraits(isChosen ? .isSelected : [])
  }
  static func said(_ date: Date) -> String {
    date.formatted(.dateTime.month().day().weekday(.wide))
  }

  /// A day without a page: it is being written, could not be, or was never looked for.
  @ViewBuilder private var unwritten: some View {
    if diary.writing.contains(chosen) {
      HStack(spacing: 16) {
        AgentFace(size: 44)
        Text(.diaryWriting).font(.title3.bold())
        Spacer(minLength: 0)
        ProgressView()
      }.accessibilityElement(children: .combine)
    } else {
      VStack(alignment: .leading, spacing: 16) {
        switch diary.troubles[chosen] {
        case .notAllowed:
          say(.diaryOff, .diaryOffNote)
          Button(.sendingTitle) { go(.sending) }.buttonStyle(Choice(isFilled: true))
        case .signedOut:
          say(.diaryNeedsSignIn, nil)
          Button(.handedSignInDo) { go(.signIn) }.buttonStyle(Choice(isFilled: true))
        case .usedUp: say(.diaryUsedUp, .diaryUsedUpNote)
        case .failed:
          say(.diaryFailed, .diaryFailedNote)
          Button(.actionAgain) { diary.write(chosen) }.buttonStyle(Choice(isFilled: true))
        case nil:
          // Something found is only for the day that has just passed.
          if chosen == yesterday || isTheirs {
            say(.diaryUnwritten, nil)
            Button(.diaryWrite) { ask() }.buttonStyle(Choice(isFilled: true))
          } else {
            say(.diaryNone, nil)
          }
        }
      }
    }
  }
  private var isTheirs: Bool {
    weeks.lazy.flatMap(\.days).first { $0.id == chosen }?.isTheirs == true
  }
  private func ask() {
    if Sending.shared.may(.days) == nil { isAsking = true } else { diary.write(chosen) }
  }
  private func say(_ title: LocalizedStringResource, _ note: LocalizedStringResource?) -> some View
  {
    VStack(alignment: .leading, spacing: 8) {
      Text(title).font(.title3.bold())
      if let note { Text(note).lineSpacing(5).foregroundStyle(.secondary) }
    }
  }
}

/// One day, read like a short article.
private struct PageView: View {
  let page: DayPage
  let date: Date
  let rename: () -> Void
  @State private var agent = Agent.shared
  /// The first above the words, and the others with their part.
  @State private var pictures: [Int: UIImage] = [:]

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      Text(page.isQuiet ? .diaryQuiet(agent.name.words) : .diaryReview)
        .font(.footnote.weight(.semibold)).foregroundStyle(Color.live)
      Text(page.title).font(.title.bold()).lineSpacing(6).padding(.top, 4)
        .accessibilityAddTraits(.isHeader)
      Button(action: rename) {
        HStack(spacing: 12) {
          AgentFace(size: 28)
          Text(by).font(.footnote).foregroundStyle(Color.faint).multilineTextAlignment(.leading)
        }.frame(minHeight: 44).contentShape(.rect)
      }.buttonStyle(.plain).padding(.top, 4).accessibilityHint(.nameChange(agent.name.words))
      if let first { picture(first.value, 220).padding(.top, 12) }
      ForEach(page.parts.indices, id: \.self) { index in part(index) }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .textSelection(.enabled)
    .task {
      for index in page.parts.indices {
        if let picture = Diary.shared.picture(page.parts[index]) { pictures[index] = picture }
      }
      Diary.shared.read(page.day)
    }
  }
  private var first: (key: Int, value: UIImage)? { pictures.min { $0.key < $1.key } }
  private var by: String {
    let day = DiaryView.said(date)
    return page.isQuiet
      ? String(localized: .diaryLength(day, page.minutes))
      : String(localized: .diaryBy(agent.name.words, day, page.minutes))
  }

  @ViewBuilder private func part(_ index: Int) -> some View {
    let part = page.parts[index]
    if let heading = part.heading {
      Text(heading).font(.title3.bold()).padding(.top, 32).accessibilityAddTraits(.isHeader)
    }
    Text(part.words).font(.callout).lineSpacing(11).padding(.top, part.heading == nil ? 26 : 14)
    if let own = pictures[index], index != first?.key { picture(own, 200).padding(.top, 16) }
    ForEach(Array((part.sources ?? []).enumerated()), id: \.offset) { _, source in
      SwiftUI.Link(destination: source.link) {
        HStack(spacing: 7) {
          Text(source.title).multilineTextAlignment(.leading)
          Image(systemName: "arrow.up.right").font(.caption.weight(.bold))
        }.font(.footnote.weight(.semibold)).foregroundStyle(Color.faint).frame(minHeight: 44)
          .contentShape(.rect)
      }
    }
  }
  /// A little wider than the words.
  private func picture(_ image: UIImage, _ height: Double) -> some View {
    Color.clear.frame(height: height).overlay {
      Image(uiImage: image).resizable().scaledToFill()
    }
    .clipShape(.rect(cornerRadius: 28, style: .continuous)).padding(.horizontal, -16)
    // What is clipped away would still take the presses meant for what lies there.
    .allowsHitTesting(false).accessibilityHidden(true)
  }
}

/// Gives the agent a name, or its usual one back.
struct NamingView: View {
  let close: () -> Void
  @State private var written = ""
  @FocusState private var isTyping: Bool
  private var isBlank: Bool {
    written.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
  }
  private var note: LocalizedStringResource {
    if let name { .nameNote(name.words) } else { .nameWrong(AgentName.longest) }
  }
  private var name: AgentName? { isBlank ? .usual : AgentName(written) }

  var body: some View {
    ScrollView {
      VStack(spacing: isTyping ? 16 : 32) {
        AgentFace(size: isTyping ? 72 : 112).padding(.top, isTyping ? 0 : 24)
        Text(.nameTitle).font(.title.bold()).multilineTextAlignment(.center)
        TextField(.fieldName, text: $written, prompt: Text(verbatim: AgentName.usual.words))
          .font(.title.bold()).multilineTextAlignment(.center).focused($isTyping)
          .accessibilityLabel(.fieldName)
          .submitLabel(.done).onSubmit { done() }
          .padding(.horizontal, 16).frame(minHeight: 64)
          .background(Color.sunk, in: .rect(cornerRadius: 28, style: .continuous))
        Text(note)
          .font(.callout).lineSpacing(6).multilineTextAlignment(.center)
      }.padding(.horizontal, 32).padding(.bottom, 16)
    }
    .scrollBounceBehavior(.basedOnSize)
    .safeAreaInset(edge: .top, spacing: 0) {
      HStack {
        Button(.actionBack, systemImage: "chevron.left", action: close).labelStyle(.iconOnly)
          .font(.body.weight(.semibold)).frame(width: 44, height: 44)
          .glassEffect(.regular.interactive(), in: .circle)
        Spacer()
      }.padding(.horizontal, 16).padding(.vertical, 8)
    }
    .safeAreaInset(edge: .bottom, spacing: 0) {
      Button(isBlank ? .nameUsual(AgentName.usual.words) : .nameDo) { done() }
        .buttonStyle(Choice(isFilled: true, isWide: true)).disabled(name == nil)
        .opacity(name == nil ? 0.4 : 1).padding(.horizontal, 32).padding(.vertical, 12)
        .background(.ground)
    }
    .foregroundStyle(.ink).tint(.ink).background(.ground)
    .onAppear {
      let now = Agent.shared.name
      written = now == .usual ? "" : now.words
      isTyping = true
    }
  }
  private func done() {
    guard let name else { return }
    Agent.shared.name = name
    close()
  }
}
