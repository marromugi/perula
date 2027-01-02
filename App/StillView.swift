import Assistant
import Kept
import MapKit
import PhotosUI
import SwiftUI
import Together

/// Its face, one line, and a field. Everything else comes when it is asked for; what has been put away comes up from below.
struct StillView<Conversation: View>: View {
  private enum Tool: String, Identifiable {
    case sending, calendars, places, stays, conversation, people, speaking, diary;
    var id: Self { self }
  }
  @ViewBuilder let conversation: () -> Conversation
  @State private var still = Still()
  /// 0 is the quiet screen, 1 the bento.
  @State private var pull = 0.0
  @State private var words = ""
  @State private var tool: Tool?
  @State private var isInviting = false
  @State private var isCameraOpen = false
  @State private var isAlbumOpen = false
  @State private var picked: PhotosPickerItem?
  /// What the companion offered to remove, until the person says so.
  @State private var removing: [Int] = []
  /// The picture to put another in place of.
  @State private var retaking: UUID?
  /// The sheet that follows the one that is closing.
  @State private var next: Still.Sheet?
  @State private var naming: Still.Place?
  @State private var newName = ""
  @State private var joining: Still.Place?
  @State private var isNaming = false
  @State private var looking: Pocket?
  /// The talk that led to what is open. Going back leads there.
  @State private var talked: (place: Still.Place, isWide: Bool)?
  /// The list of all pockets is only there when it was pulled up or asked for in the menu.
  @State private var isListed = false
  @State private var telling: Still.Telling?
  @Namespace private var glass
  @FocusState private var isAsking: Bool
  @Environment(\.openURL) private var openURL
  @Environment(\.scenePhase) private var scenePhase

  var body: some View {
    whole
      .alert(
        String(localized: .stayRename),
        isPresented: Binding {
          naming != nil
        } set: {
          if !$0 { naming = nil }
        }, presenting: naming
      ) { place in
        TextField(.fieldName, text: $newName)
        Button(.actionCancel, role: .cancel) {}
        Button(.actionChange) { rename(place) }
      }
      .confirmationDialog(
        .joinTitle(plainName),
        isPresented: Binding {
          joining != nil
        } set: {
          if !$0 { joining = nil }
        }, titleVisibility: .visible, presenting: joining
      ) { place in
        Button(.joinDo) { withAnimation(.smooth) { still.rename(place, to: plainName) } }
      } message: { _ in
        Text(.joinNote)
      }
  }
  /// The screens, with what they do as time passes and links come in.
  private var attentive: some View {
    TimelineView(.periodic(from: .now, by: 20)) { context in screens(context.date) }
      .safeAreaInset(edge: .bottom, spacing: 0) {
        if pull == 1, !chat.isOpen, still.isSeenOnly {
          if let only = still.seenOnly {
            Text(only).font(.subheadline).foregroundStyle(.secondary).frame(maxWidth: .infinity)
              .padding(.horizontal, 26).padding(.top, 36).padding(.bottom, 12)
              .background { fade }
          }
        } else {
          asking
        }
      }
      .foregroundStyle(.ink).tint(.ink)
      .dynamicTypeSize(...DynamicTypeSize.xLarge)
      .task(id: still.passing) {
        guard still.passing != nil else { return }
        try? await Task.sleep(for: .seconds(2.6))
        if !Task.isCancelled { withAnimation(.smooth) { still.passing = nil } }
      }
      .task(id: still.done?.id) {
        guard still.done != nil else { return }
        try? await Task.sleep(for: .seconds(8))
        if !Task.isCancelled { withAnimation(.smooth) { still.forget() } }
      }
      .onChange(of: scenePhase, initial: true) { if $1 == .active { still.look() } }
      .onOpenURL { link in
        tool = nil;
        if let code = AgentCode(link: link) {
          still.sheet = .agent(code)
        } else {
          still.sheet = .meet; Task { await still.sharing.opened(link) }
        }
      }
      .task(id: scenePhase) {
        while scenePhase == .active, !Task.isCancelled {
          if still.sharing.isMeeting { await still.sharing.meet() }
          Diary.shared.writeAhead(.now)
          await Rooms.shared.sync()
          await still.sharing.sync()
          let isQuick = still.sharing.isMeeting || Rooms.shared.opened != nil
          try? await Task.sleep(for: .seconds(isQuick ? 1.5 : 4))
        }
      }
      .onChange(of: still.projects.all) { still.settle() }
      .onChange(of: still.books.books.map(\.id)) { still.settle() }
      .onChange(of: still.bag.items.count) { still.settle() }
      .onChange(of: still.sharing.fromOthers.map(\.id)) { still.settle() }
      .onChange(of: chat.isOpen) {
        telling = nil
        if !$1 { still.settle() }
      }
      .onChange(of: pull == 1) { if $1 { telling = nil } }
      .onChange(of: still.handing.asking.map(\.id)) { old, new in
        // Handed over just now, it is asked about at once. What waited from before has its line.
        let isFree = pull == 0 && !chat.isOpen && !isAsking && tool == nil && still.sheet == nil
        if isFree, scenePhase == .active,
          !still.handing.fresh.intersection(new).isSubset(of: old)
        {
          tell(.handed)
        }
      }
      .onChange(of: still.handing.word) { _, word in
        guard let word else { return withAnimation(.smooth) { still.untell() } }
        withAnimation(.smooth) {
          still.tell(word) {
            if let url = URL(string: UIApplication.openNotificationSettingsURLString) {
              openURL(url)
            }
          }
        }
      }
      .onChange(of: still.handing.calls, initial: true) { if $1 > 0 { showHanded() } }
      .onChange(of: still.handing.wish, initial: true) { _, wish in
        guard let wish else { return }
        still.handing.wish = nil
        showHanded()
        afterAlert { act(on: wish) }
      }
  }
  /// One sheet can only come up once the one before it is gone.
  private func follow() {
    guard let next else { return }
    self.next = nil
    still.sheet = next
  }
  private var whole: some View {
    attentive
      .sheet(item: $still.sheet, onDismiss: follow) { sheet in
        Group {
          switch sheet {
          case .project(let project): ProjectView(project: project) { open(.project($0.id)) }
          case .item(let id):
            KeptView(kept: still.bag, now: still.now, id: id) { still.put(id, in: $0) }
          case .fields(let id):
            if let book = still.books.book(id) {
              ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                  RoundButton(.actionClose, "xmark") { still.sheet = nil }.padding(.horizontal, 4)
                  FieldsEditor(
                    book: Binding {
                      still.books.book(id) ?? book
                    } set: {
                      still.books.change($0)
                    })
                }.padding(.horizontal, 14).padding(.vertical, 16)
              }.scrollDismissesKeyboard(.immediately)
                .foregroundStyle(.ink).tint(.ink).presentationBackground(.page)
            }
          case .entry(let entry): EntryView(entry: entry)
          case .ask(let arrival, let said): AskView(now: still.now, draft: arrival, said: said)
          case .hand(let request):
            NavigationStack { HandedView(request: request) { still.sheet = nil } }
              .tint(.ink).presentationBackground(.page).interactiveDismissDisabled()
          case .handed(let wish): HandedSheet(wish: wish)
          case .sorting(let id): SortingView(id: id)
          case .agent(let code): AgentView(code: code)
          case .share(let thing):
            ShareView(thing: thing) {
              next = .meet
            } done: {
              still.shared(thing.id, $0, $1)
            }
          case .meet:
            MeetView {
              if let project = still.project {
                next = .share(.init(project))
              } else if case .notebook(let id) = still.place, let book = still.books.book(id) {
                next = .share(.init(book))
              } else {
                afterAlert { open(.all) }
              }
            }
          }
        }.endsTypingOnTap().environment(\.split) { id in
          still.sheet = nil
          afterAlert {
            isAsking = false; chat.split(id)
          }
        }.environment(\.openNotebook) { id in
          still.sheet = nil
          afterAlert { open(.notebook(id)) }
        }
      }
      .sheet(
        isPresented: Binding {
          !unasked.isEmpty && still.sheet == nil && tool == nil
        } set: { _ in
        }
      ) {
        SendingConsent(kinds: unasked) { isAllowed in
          Task { await still.handing.permitted() }
          if isAllowed { Task { await still.bag.lookUp() } }
          if chat.isAsking { chat.allowed() }
        }.id(unasked).presentationBackground(.ground).interactiveDismissDisabled()
      }
      .confirmationDialog(
        .removeAsk(removing.count),
        isPresented: Binding {
          !removing.isEmpty
        } set: {
          if !$0 { removing = [] }
        }, titleVisibility: .visible
      ) {
        Button(.actionDelete, role: .destructive) { [removing] in chat.remove(removing) }
      } message: {
        Text(
          removing.compactMap { chat.item($0)?.title }.formatted(.list(type: .and)) + "\n"
            + String(localized: .deleteFinal))
      }
      .onChange(of: isAsking) {
        if !$1, words.isEmpty {
          withAnimation(.spring(duration: 0.6)) { (chat.about, chat.from) = (nil, nil) }
        }
      }
      .fullScreenCover(isPresented: $isCameraOpen) {
        Camera { data in
          if let data { take(data) } else { retaking = nil }
          isCameraOpen = false
        }.ignoresSafeArea()
      }
      .photosPicker(isPresented: $isAlbumOpen, selection: $picked, matching: .images)
      .onChange(of: picked) { _, new in
        guard let new else { return }
        picked = nil
        Task {
          if let data = try? await new.loadTransferable(type: Data.self) {
            take(data)
          } else {
            still.bag.trouble = String(localized: .askPictureFailed)
          }
        }
      }
      .fullScreenCover(item: $tool) { tool in
        Group {
          switch tool {
          case .sending: SendingView()
          case .calendars: CalendarsView()
          case .places: PlacesView(watch: .shared)
          case .stays: StaysView(log: .shared, watch: .shared)
          case .conversation: conversation()
          case .people: PeopleView()
          case .speaking: SpeakingView()
          case .diary:
            DiaryView {
              self.tool = nil
            } go: { way in
              self.tool = way == .sending ? .sending : .conversation
            }
          }
        }.endsTypingOnTap().safeAreaInset(edge: .top) {
          if tool != .diary {
            Button(.actionBack) { self.tool = nil }.buttonStyle(.glass).padding(.top, 4)
          }
        }
      }
      .modifier(RoomScreens(chat: chat, isInviting: $isInviting) { still.sheet = .meet })
      .fullScreenCover(isPresented: $isNaming) { NamingView { isNaming = false } }
      .sheet(item: $looking) { pocket in PocketLookView(pocket: pocket) { looking = nil } }
      .alert(
        String(localized: .stillFailed),
        isPresented: Binding {
          trouble != nil
        } set: {
          if !$0 {
            (still.bag.trouble, still.now.trouble, still.projects.trouble, still.books.trouble) = (
              nil, nil, nil, nil
            )
            still.handing.trouble = nil
            Calendars.shared.trouble = nil
            still.sharing.trouble = nil
          }
        }
      ) {
      } message: {
        Text(trouble ?? "")
      }
  }
  private var chat: Chat { still.chat }
  private var plainName: String {
    String(newName.trimmingCharacters(in: .whitespacesAndNewlines).prefix(30))
  }
  private func beginNaming(_ place: Still.Place) {
    (newName, naming) = (still.name(of: place) ?? "", place); isAsking = false
  }
  private func rename(_ place: Still.Place) {
    guard !plainName.isEmpty else { return }
    switch still.naming(place, plainName) {
    case .free: withAnimation(.smooth) { still.rename(place, to: plainName) }
    case .joins: afterAlert { joining = place }
    case .taken: afterAlert { still.bag.trouble = String(localized: .renameTaken(plainName)) }
    }
  }
  /// Nothing can be shown until the alert that led to it is gone.
  private func afterAlert(_ show: @escaping () -> Void) {
    Task {
      try? await Task.sleep(for: .milliseconds(500)); show()
    }
  }
  private var unasked: [Sending.Kind] {
    let needed =
      still.bag.unasked + still.handing.unasked + (chat.isAsking ? chat.unasked : [])
    return Sending.Kind.allCases.filter(needed.contains)
  }
  private var trouble: String? {
    still.bag.trouble ?? still.now.trouble ?? still.projects.trouble ?? still.books.trouble
      ?? Calendars.shared.trouble ?? still.handing.trouble
      ?? still.sharing.trouble
  }

  private func screens(_ date: Date) -> some View {
    GeometryReader { screen in
      let high = screen.size.height
      ZStack(alignment: .top) {
        LivingGround(
          pools(date),
          isResting: scenePhase != .active || still.sheet != nil || pull == 1 && isOnPage
        ).animation(.spring(duration: 1.6, bounce: 0.1), value: pools(date))
        if isOnPage {
          Color.page.ignoresSafeArea().opacity(pull).allowsHitTesting(false).transition(.opacity)
        }
        if !chat.isOpen {
          quiet(date)
            .offset(y: -pull * high * 0.3)
            .opacity(1 - pull * 1.8)
            .allowsHitTesting(pull == 0)
            .accessibilityHidden(pull > 0)
            .transition(.opacity)
          Bento(
            still: still, date: date, pull: pull, act: act, rename: beginNaming,
            renamed: {
              newName = $1; rename($0)
            },
            paint: { looking = $0 }, say: ask, back: back, close: close
          )
          .offset(y: (1 - pull) * high * 0.8)
          .opacity(min(1, pull * 2.2))
          .allowsHitTesting(pull == 1)
          .accessibilityHidden(pull < 1)
          .transition(.opacity)
        }
        if chat.isOpen {
          // Words are read on a plain ground; the colour stays above them and around the pictures.
          Color.ground.opacity(0.69).mask(
            LinearGradient(
              stops: [.init(color: .clear, location: 0.05), .init(color: .black, location: 0.22)],
              startPoint: .top, endPoint: .bottom)
          ).ignoresSafeArea().opacity(chat.isThinking || chat.receipt != nil ? 0 : 1).animation(
            .smooth(duration: 0.8), value: chat.isThinking
          ).allowsHitTesting(false)
          VStack(spacing: 0) {
            HStack(spacing: 8) {
              Text(chat.title).font(.headline).lineLimit(1).contentTransition(.opacity).padding(
                .leading, 4)
              Spacer()
              if chat.receipt == nil {
                Button(.roomInvite, systemImage: "person.badge.plus") { isInviting = true }
                  .labelStyle(.iconOnly).font(.body.weight(.medium)).frame(width: 44, height: 44)
                  .glassEffect(.regular.interactive(), in: .circle)
              }
              if chat.messages.count > 1 {
                Button(.chatNew, systemImage: "square.and.pencil") { chat.startAnew() }.labelStyle(
                  .iconOnly
                ).font(.body.weight(.medium)).frame(width: 44, height: 44).glassEffect(
                  .regular.interactive(), in: .circle)
              }
              Button(.chatClose, systemImage: "xmark") { leave() }.labelStyle(.iconOnly).font(
                .body.weight(.medium)
              ).frame(width: 44, height: 44).glassEffect(.regular.interactive(), in: .circle)
            }.padding(.horizontal, 20)
            ChatView(
              chat: chat, act: perform, write: { reply(chat.subject ?? "", at: nil) }, find: show,
              open: show, say: ask
            ) { place in
              show(place)
            }
          }.transition(.opacity)
        }
      }
      .contentShape(.rect)
      .gesture(
        DragGesture(minimumDistance: 12)
          // It is only open once let go: at 1 the gesture would end itself, and never say so.
          .onChanged { pull = min(0.99, max(0, -$0.translation.height / high * 1.7)) }
          .onEnded { drag in
            if -drag.predictedEndTranslation.height > high * 0.25 {
              open(.all)
            } else {
              withAnimation(.spring(duration: 0.55, bounce: 0.18)) { pull = 0 }
            }
          },
        isEnabled: pull < 1 && !chat.isOpen && !isAsking
      )
      // A button does its own; anywhere else only puts the keyboard away.
      .gesture(TapGesture().onEnded { isAsking = false }, isEnabled: isAsking)
      .sensoryFeedback(.impact(weight: .light), trigger: pull == 1)
    }
    .ignoresSafeArea(.keyboard)
  }

  private var isOnPage: Bool { !chat.isOpen && still.isOnPage }

  /// Where the colour lies: by whatever is being looked at.
  @Environment(\.colorScheme) private var scheme
  private func pools(_ date: Date) -> [Pool] {
    let focus = chat.isOpen ? chat.focus : nil
    if isAsking { return Pool.writing(chat.colors(focus)) }
    if chat.isThinking { return Pool.thinking }
    if chat.receipt != nil { return Pool.tool(isDark: scheme == .dark) }
    if chat.isOpen {
      return focus.flatMap { chat.spots[$0] }.map { Pool.about($0, chat.colors(focus), 0.8) }
        ?? Pool.bento
    }
    guard pull > 0.5 else { return Pool.quiet }
    return still.pocket.map { Pockets.shared.look($0).pools } ?? Pool.bento
  }

  private func quiet(_ date: Date) -> some View {
    let moments = telling.map { still.moments(date, $0) } ?? []
    return VStack(alignment: .leading, spacing: 0) {
      HStack(spacing: 12) {
        Button(.diaryTitle, systemImage: "book.fill") { tool = .diary }.labelStyle(.iconOnly)
          .font(.body.weight(.medium)).frame(width: 44, height: 44)
          .glassEffect(.regular.interactive(), in: .circle)
        Spacer()
        Menu {
          more(date)
        } label: {
          Image(systemName: "ellipsis").font(.body.weight(.medium)).frame(width: 44, height: 44)
            .contentShape(.circle)
        }.accessibilityLabel(.menuTitle).glassEffect(.regular, in: .circle)
      }
      Spacer()
      Group {
        if let moment = moments.first {
          saying(moment, date).id(moment.id).transition(
            .asymmetric(
              insertion: .opacity.combined(with: .offset(y: 26)),
              removal: .opacity.combined(with: .scale(scale: 0.92, anchor: .leading))))
        } else {
          resting(date)
        }
      }.frame(maxWidth: .infinity, alignment: .leading)
      Spacer()
      if !moments.isEmpty {
        HStack {
          if moments.count > 1 {
            Button(.momentMore(moments.count - 1)) {
              withAnimation(.spring(duration: 0.5)) { still.turned += 1 }
            }.frame(minHeight: 44)
          }
          Spacer()
          Button(.actionClose) { tell(nil) }.frame(minWidth: 44, minHeight: 44)
        }.font(.subheadline).foregroundStyle(.secondary)
      }
    }
    .animation(.spring(duration: 0.5), value: moments.first?.id)
    .onChange(of: moments.isEmpty) { if $1 { telling = nil } }
    .padding(.horizontal, 26)
    .padding(.bottom, 18)
  }

  private func tell(_ what: Still.Telling?) {
    still.turned = 0
    withAnimation(.spring(duration: 0.5)) { telling = what }
  }
  private func resting(_ date: Date) -> some View {
    VStack(spacing: 12) {
      Button {
        isNaming = true
      } label: {
        AgentFace(size: 112)
      }.buttonStyle(Sinks()).accessibilityLabel(.nameChange(Agent.shared.name.words))
      line(date).font(.callout.weight(.semibold)).multilineTextAlignment(.center)
        .frame(minHeight: 44)
    }.frame(maxWidth: .infinity).transition(.opacity)
  }
  /// Never more than one: what passes, what waits for the person's word, or the page of the day before until it is read.
  @ViewBuilder private func line(_ date: Date) -> some View {
    if let passing = still.passing {
      Text(passing)
    } else if let (words, room) = Rooms.shared.line {
      Button(words) { Rooms.shared.opened = .init(id: room) }
    } else if let handed = still.handedLine {
      Button(handed) { tell(.handed) }.accessibilityIdentifier("handed line")
    } else if still.isEmpty {
      Text(.emptyTitle)
    } else if let page = Diary.shared.page(DiaryWeek.yesterday(date)) {
      if !page.isRead { Button(.diaryWritten) { tool = .diary } }
    } else if Sending.shared.may(.days) == nil {
      Button(.diaryYesterday) { tool = .diary }
    }
  }
  /// All that is not shown until it is wanted. The pockets are here too, for when nothing can be asked.
  @ViewBuilder private func more(_ date: Date) -> some View {
    Button(.pocketAll, systemImage: "square.grid.2x2") { open(.all) }
    ForEach(still.besides(date), id: \.self) { place in
      Button(still.title(of: place), systemImage: sign(of: place)) { open(place) }
    }
    RoomsMenu()
    Divider()
    let count = still.moments(date).count
    if count > 0 {
      Button(.noticesTitle(count), systemImage: "bell") { tell(.all) }
    }
    Button(.peopleTitle, systemImage: "person.2") { tool = .people }
    Button(.staysTitle, systemImage: "point.topleft.down.to.point.bottomright.curvepath") {
      tool = .stays
    }
    Button(.menuPlaces, systemImage: "map") { tool = .places }
    Button(.voiceTitle, systemImage: "quote.bubble") { tool = .speaking }
    Button(.calendarsTitle, systemImage: "calendar") { tool = .calendars }
    Button(.sendingTitle, systemImage: "paperplane") { tool = .sending }
    Button(.menuConversation, systemImage: "bubble.left.and.bubble.right") {
      tool = .conversation
    }
  }

  private func sign(of place: Still.Place) -> String {
    switch place {
    case .plans: "calendar.day.timeline.left"
    case .todos: "checklist"
    default: "archivebox"
    }
  }

  @ViewBuilder private func saying(_ moment: Still.Moment, _ date: Date) -> some View {
    switch moment {
    case .kept(let entries): keptNow(entries)
    case .handed(let picture):
      HandedCard(picture: picture) {
        act(on: $0)
      } dropped: {
        withAnimation(.smooth) { still.passing = String(localized: .handedDropped) }
      }
    case .stopped(let hold):
      Saying(
        title: hold == .signedOut
          ? String(localized: .handedSignIn) : String(localized: .handedRest),
        note: ""
      ) {
        if hold == .signedOut {
          Button(.handedSignInDo) { tool = .conversation }.buttonStyle(Choice(isFilled: true))
        } else {
          Button(.arrivalGotIt) { withAnimation(.smooth) { still.handing.rest() } }.buttonStyle(
            Choice(isFilled: true))
        }
      }
    case .news(let deeds):
      let item = deeds.count == 1 ? deeds[0].item.flatMap(still.item) : nil
      let project = still.projects.project(deeds[0].project)
      Saying(
        title: told(deeds, project),
        note: deeds.count == 1
          ? deeds[0].told
          : deeds.contains { $0.by != nil }
            ? deeds.suffix(4).reversed().map { deed in
              deed.isGift == true
                ? deed.item.flatMap(still.item).map { String(localized: .newsItemAdded($0.title)) }
                  ?? deed.words.replacing("\n", with: "") : deed.words.replacing("\n", with: "")
            }.joined(separator: "\n")
            : deeds.compactMap { $0.item.flatMap(still.item)?.title }.joined(separator: "\n"),
        item: item, sign: deeds.last?.sign ?? .added, day: deeds.last?.day
      ) {
        Button(.actionSee) {
          still.projects.see(deeds); open(item.map { .item($0.id) } ?? .project(deeds[0].project))
        }.buttonStyle(Choice(isFilled: true))
        if deeds.allSatisfy({ $0.undo != nil }) {
          Button(.actionUndo) {
            withAnimation(.spring(duration: 0.5)) {
              still.sharing.undo(deeds); still.passing = String(localized: .undoDone)
            }
          }.buttonStyle(Choice())
        } else if deeds.count == 1, deeds[0].isGift == true, let item, let project {
          Button(.tileLike) {
            still.projects.see(deeds);
            withAnimation(.spring(duration: 0.5)) {
              if !still.sharing.likes(item.id, in: project.id).mine {
                still.like(item.id, project.id)
              }; still.passing = String(localized: .momentWillTell(deeds[0].by ?? ""))
            }
          }.buttonStyle(Choice())
        } else if deeds.count == 1, let plan = deeds[0].plan,
          still.now.arrivals.contains(where: { $0.id == plan && $0.event == nil })
        {
          Button(.momentToCalendar) {
            Task {
              await still.now.book(plan);
              if still.now.trouble == nil {
                withAnimation(.smooth) {
                  still.projects.see(deeds); still.passing = String(localized: .planAdded)
                }
              }
            }
          }.buttonStyle(Choice())
        } else if let item, deeds[0].by == nil {
          Button(.actionEdit) {
            still.projects.see(deeds); still.sheet = .sorting(item.id)
          }.buttonStyle(Choice())
        }
        Button(.arrivalGotIt) {
          withAnimation(.spring(duration: 0.5)) { still.projects.see(deeds) }
        }
        .buttonStyle(Choice())
        write(
          item?.title ?? project?.name ?? "",
          at: item.map { .item($0.id) } ?? .project(deeds[0].project))
      }
    case .due(let arrival):
      Saying(
        title: arrival.title, note: arrival.note, sign: arrival.starts == nil ? .time : .day,
        day: arrival.starts
      ) {
        Button(arrival.yes) {
          withAnimation(.spring(duration: 0.5)) {
            still.now.answer(arrival, .yes);
            still.passing = arrival.event == nil ? String(localized: .momentWellDone) : nil
          }
        }.buttonStyle(Choice(isFilled: true))
        Menu(.actionLater) {
          ForEach(Later.allCases, id: \.self) { later in
            Button(later.title) { Task { await still.now.putOff(arrival, later) } }
          }
        }.menuOrder(.fixed).buttonStyle(Choice())
        write(arrival.title, at: arrival.project.map { .project($0) } ?? .all)
      }
    case .plan(let title, let at, let place):
      let item = still.now.shop(of: title, at: place)
      Saying(
        title: String(localized: .momentPlan(at.formatted(.dateTime.hour().minute()), title)),
        note: [place, item?.shops.first?.station].compactMap(\.self).joined(separator: "\n"),
        item: item, sign: .day, day: at
      ) { if let item { write(item.title, at: .item(item.id)) } }
    case .near(let item, let meters):
      Saying(
        title: String(localized: .momentNear(item.title, n: max(1, Int(meters / 70)))),
        note: String(localized: .momentNearNote(KeptItem.say(item.at, false))), item: item,
        sign: .near
      ) {
        Button(.actionSee) { still.sheet = .item(item.id) }.buttonStyle(Choice(isFilled: true))
        Button(.momentNotToday) { withAnimation(.spring(duration: 0.5)) { still.decline(item) } }
          .buttonStyle(Choice())
        write(item.title, at: .item(item.id))
      }
    }
  }
  @ViewBuilder private func keptNow(_ entries: [Entry]) -> some View {
    let book = entries.first.flatMap { still.books.book($0.notebook) }
    let isOne = entries.count == 1
    Saying(
      title: isOne
        ? String(localized: .handedKeptIn(book?.name ?? ""))
        : String(localized: .handedSeveralKept(n: entries.count)),
      note: isOne ? book.map(entries[0].brief) ?? "" : ""
    ) {
      Button(.arrivalGotIt) { withAnimation(.smooth) { still.handing.seeKept() } }.buttonStyle(
        Choice(isFilled: true))
      if isOne {
        if let book, entries[0].splittable(book) != nil {
          Button(.handedSplit) {
            still.handing.seeKept(); isAsking = false; chat.split(entries[0].id)
          }.buttonStyle(Choice())
        }
        Button(.handedUndo) {
          withAnimation(.smooth) { still.handing.takeBack(entries[0]) }
        }.buttonStyle(Choice())
      }
    }
  }
  /// Goes back to the first screen, where what was handed over is asked about.
  private func showHanded() {
    (tool, still.sheet, isAsking) = (nil, nil, false)
    tell(.handed)
    withAnimation(.spring(duration: 0.5)) {
      if chat.isOpen { chat.close() }
      pull = 0
      still.go(.all)
    }
    (talked, isListed) = (nil, false)
  }
  private func act(on wish: HandedPicture.Wish) {
    guard wish.does == .retake else { still.sheet = .handed(wish); return }
    retaking = wish.picture
    if Camera.isThere { isCameraOpen = true } else { openAlbum() }
  }
  private func told(_ deeds: [Deed], _ project: Project?) -> String {
    if deeds.count == 1 { return deeds[0].words }
    // Several at once are not all things put in.
    if let by = deeds[0].by, deeds.allSatisfy({ $0.by == by }) {
      return String(localized: .momentCame(by, n: deeds.count))
    }
    return deeds.contains { $0.by != nil }
      ? String(localized: .momentHappened(project?.name ?? "", n: deeds.count))
      : String(localized: .momentPutIn(project?.name ?? "", n: deeds.count))
  }
  /// The app puts this beside every proposal; it is not left to the companion.
  private func write(_ about: String, at place: Still.Place? = nil) -> some View {
    Button(.actionWrite, systemImage: "pencil") { reply(about, at: place) }.labelStyle(
      .titleAndIcon
    )
    .buttonStyle(Choice())
  }
  private func reply(_ about: String, at place: Still.Place?) {
    withAnimation(.spring(duration: 0.6, bounce: 0.16)) {
      (chat.about, chat.from) = (about.isEmpty ? nil : about, place)
    }
    isAsking = true
  }

  private var asking: some View {
    GlassEffectContainer(spacing: 10) {
      VStack(spacing: 10) {
        if let done = still.done {
          HStack(spacing: 14) {
            if let picture = done.picture.flatMap({ still.handing.image($0) }) {
              Image(uiImage: picture).resizable().scaledToFill().frame(width: 44, height: 44)
                .clipShape(.rect(cornerRadius: 12)).accessibilityLabel(.handedPicture)
            }
            Text(done.words).fixedSize(horizontal: false, vertical: true)
              .frame(maxWidth: .infinity, alignment: .leading)
            if done.asMemo != nil {
              Button(.momentAsMemo) { withAnimation(.smooth) { still.asMemo(done) } }
            }
            if let more = done.more { Button(more.title, action: more.act) }
            if done.undo != nil {
              Button(done.picture == nil ? .handedTakeBack : .handedUndo) {
                withAnimation(.smooth) { still.undo(done) }
              }
            }
          }
          .font(.subheadline.weight(.semibold)).padding(.horizontal, 20).padding(.vertical, 14)
          .glassEffect(.regular, in: .rect(cornerRadius: 24, style: .continuous)).padding(
            .horizontal, 16
          ).transition(.opacity.combined(with: .offset(y: 10)))
        }
        if !chat.isOpen, chat.about == nil, isAsking, words.isEmpty,
          pull == 1 && !still.suggestions.isEmpty || chat.hasTalk(at: still.place)
        {
          ScrollView(.horizontal) {
            HStack(spacing: 8) {
              if chat.hasTalk(at: still.place) {
                Button(.talkResume, systemImage: "bubble.left") {
                  isAsking = false;
                  withAnimation(.spring(duration: 0.6, bounce: 0.14)) { chat.open(at: still.place) }
                }.labelStyle(.titleAndIcon).buttonStyle(Choice(isSmall: true))
              }
              ForEach(pull == 1 ? still.suggestions : [], id: \.self) { example in
                Button(example) { pick(example) }.buttonStyle(Choice(isSmall: true))
              }
            }.padding(.horizontal, 16)
          }.scrollIndicators(.hidden).scrollClipDisabled().transition(
            .opacity.combined(with: .offset(y: 10)))
        }
        // Nothing covers a name or a value that is being changed, or what a search finds.
        let isWriting = Articles.shared.isWriting && !chat.isOpen
        if !isWriting, !chat.isOpen, !isAsking, pull == 1, isOnPage, chat.about == nil,
          case .item(let id) = still.place, let item = still.item(id)
        {
          MemoBar(item: item, desk: still.memos).padding(.horizontal, 16)
        }
        if !isWriting { field.padding(.horizontal, 16) }
        if !chat.isOpen, pull == 1, !isWriting {
          Button(action: close) {
            Capsule().fill(.ink.opacity(0.28)).frame(width: 42, height: 5).frame(
              maxWidth: .infinity, minHeight: 26
            ).contentShape(.rect)
          }.accessibilityLabel(.talkPutAway)
        }
      }
    }
    .padding(.top, 8).padding(.bottom, chat.isOpen || pull < 1 ? 8 : 0)
    .background { fade.opacity(isAsking || pull == 0 && !chat.isOpen ? 0 : 1) }
    .animation(.smooth, value: isAsking)
  }
  private var fade: some View { Fade(color: isOnPage ? .page : .ground) }

  /// Its glass does not follow the finger, or it would take the presses meant for the menu that opens over it.
  private var field: some View {
    VStack(alignment: .leading, spacing: 0) {
      if let about = chat.about {
        HStack(spacing: 6) {
          Label(.talkAbout(about), systemImage: "arrowshape.turn.up.left.fill").lineLimit(1)
          Spacer(minLength: 4)
          Button(.actionCancel, systemImage: "xmark") {
            withAnimation(.spring(duration: 0.5)) { (chat.about, chat.from) = (nil, nil) }
          }.labelStyle(.iconOnly).frame(width: 34, height: 34)
        }.font(.footnote.weight(.semibold)).foregroundStyle(.primary.opacity(0.66)).padding(.top, 6)
          .padding(.leading, 18).padding(.trailing, 8).transition(.opacity)
      }
      if chat.about == nil,
        let tag = chat.isOpen
          ? chat.receipt == nil ? chat.openTag : nil
          : !isSlim && (isAsking || pull == 1) ? chat.tag(still.place) : nil
      {
        HStack(spacing: 6) {
          Label(tag, systemImage: "square.grid.2x2").lineLimit(1).accessibilityIdentifier("place")
          Spacer(minLength: 4)
          if chat.isOpen {
            Button(.talkWhole, systemImage: "xmark") { chat.widen() }.labelStyle(.iconOnly)
              .frame(width: 34, height: 34)
          }
        }.font(.footnote.weight(.semibold)).foregroundStyle(.primary.opacity(0.66)).frame(
          height: 34
        ).padding(.top, 6).padding(.leading, 18).padding(.trailing, 8).transition(.opacity)
      }
      WordField(
        title: .talkField, prompt: prompt, words: $words, isWriting: $isAsking,
        isSlim: isSlim, send: ask
      ) {
        Menu(.talkPicture, systemImage: "plus") {
          if Camera.isThere {
            Button(.askPictureTake, systemImage: "camera") {
              retaking = nil; isCameraOpen = true
            }
          }
          Button(.askPictureChoose, systemImage: "photo") {
            retaking = nil
            openAlbum()
          }
          Button(.talkPaste, systemImage: "doc.on.clipboard") {
            if let copied = UIPasteboard.general.string { ask(copied) }
          }
        }.frame(width: 44, height: 44).contentShape(.circle)
        if words.isEmpty, still.asked != nil, !chat.isOpen {
          Button(.talkClear, systemImage: "xmark") {
            withAnimation(.spring(duration: 0.5)) { still.back() }
          }.frame(width: 44, height: 44)
        }
      }
    }
    .glassEffect(
      isOnPage ? .regular.tint(.surface.opacity(0.85)) : .regular,
      in: .rect(cornerRadius: 28, style: .continuous))
  }
  /// Under a page it takes as little as it can until something is written.
  private var isSlim: Bool {
    isOnPage && pull == 1 && !isAsking && words.isEmpty && chat.about == nil
      && still.asked == nil
  }
  private var prompt: String {
    if chat.isOpen { return String(localized: .talkGoOn) }
    if chat.about != nil { return String(localized: .talkWhatNow) }
    return still.asked
      ?? (still.place == .all
        ? String(localized: .talkField) : String(localized: .talkFieldAbout))
  }

  private func ask(_ said: String) {
    guard !said.trimmingCharacters(in: .whitespaces).isEmpty else { return }
    withAnimation(.spring(duration: 0.65, bounce: 0.16)) {
      still.talk(said)
      if still.place != .all, !chat.isOpen { pull = 1 }
    }
    isAsking = false
    words = ""
  }

  /// One of the ready questions. The iPhone answers those it can by itself.
  private func pick(_ example: String) {
    isAsking = false
    withAnimation(.spring(duration: 0.65, bounce: 0.16)) {
      still.say(example); if still.place != .all, !chat.isOpen { pull = 1 }
    }
  }

  /// Does what a button of a piece stands for.
  private func perform(_ deed: ComposedScreen.Deed) {
    switch deed {
    case .say(let words): ask(chat.fill(words))
    case .open(let number): if let item = chat.item(number) { still.sheet = .item(item.id) }
    case .page(let number): if let link = chat.item(number)?.link { openURL(link) }
    case .route(let numbers):
      let stops = numbers.compactMap { chat.item($0)?.shops.first { $0.center != nil } }.compactMap
      { shop in
        shop.center.map { center in
          let stop = MKMapItem(
            location: CLLocation(latitude: center.latitude, longitude: center.longitude),
            address: nil)
          stop.name = shop.name
          return stop
        }
      }
      if !stops.isEmpty {
        MKMapItem.openMaps(
          with: stops,
          launchOptions: stops.count == 1
            ? [MKLaunchOptionsDirectionsModeKey: MKLaunchOptionsDirectionsModeDefault] : nil)
      }
    case .move(let groups): chat.move(groups.map { (chat.fill($0.to), $0.things) })
    case .remove(let numbers): removing = numbers.filter { chat.item($0) != nil }
    case .plan(let title, let at, let thing):
      let title = chat.fill(title)
      if let date = Self.moment(at) {
        Task { await chat.plan(title, at: date, thing) }
      } else {
        // Only a day was said, so the person chooses the hour.
        let day = KeptItem.day(at)?.date
        if Locale.current.isJapanese, let day {
          let words = day.formatted(.dateTime.month().day().locale(.init(identifier: "ja_JP")))
          still.sheet = .ask(Arrival(), "\(words) \(title)")
        } else {
          // Nine in the morning, as a day said in Japanese is read.
          let starts = day.flatMap {
            Calendar.current.date(bySettingHour: 9, minute: 0, second: 0, of: $0)
          }
          still.sheet = .ask(Arrival(starts: starts), title)
        }
      }
    case .todo(let title, let thing): chat.todo(chat.fill(title), thing)
    }
  }
  private func show(_ card: String) {
    switch Behind(card) {
    case .kept(let item)?: show(.kept(item.id))
    case .entry(let entry, _)?: show(.entry(entry.id))
    case .arrival(let arrival)?: show(.arrival(arrival.id))
    case .project(let project)?: show(.project(project.id))
    case .book(let book)?: show(.notebook(book.id))
    case nil:
      if let shelf = Pocket.shelf(in: card) {
        show(.shelf(shelf))
      } else if still.sharing.fromOthers.contains(where: { $0.id == card }) {
        show(.seen(card))
      }
    }
  }
  /// Opens what an answer showed, from where one comes back to the answer.
  private func show(_ place: Still.Place) {
    let from = (place: chat.place, isWide: chat.isWide)
    leave()
    open(place)
    talked = from
  }
  private func show(_ found: Found) {
    switch found {
    case .kept(let id):
      if still.item(id)?.filed == nil { still.sheet = .item(id) } else { show(.item(id)) }
    case .arrival(let id):
      if let arrival = still.now.arrivals.first(where: { $0.id == id }) {
        still.sheet = .ask(arrival, "")
      }
    case .entry(let id): if let entry = still.books.entry(id) { still.sheet = .entry(entry) }
    case .event: show(.plans)
    }
  }
  private static func moment(_ words: String) -> Date? {
    guard words.contains("T") else { return nil }
    let form = DateFormatter()
    (form.locale, form.dateFormat) = (Locale(identifier: "en_US_POSIX"), "yyyy-MM-dd'T'HH:mm")
    return form.date(from: String(words.prefix(16)))
  }
  private func leave() {
    isAsking = false
    withAnimation(.spring(duration: 0.6, bounce: 0.12)) { chat.close() }
  }
  private func openAlbum() {
    #if DEBUG
      // A UI test brings its own picture, as the album is another app's screen.
      if let path = ProcessInfo.processInfo.environment["PERULA_PICTURE"],
        let picture = try? Data(contentsOf: URL(filePath: path))
      {
        return take(picture)
      }
    #endif
    isAlbumOpen = true
  }
  private func take(_ picture: Data) {
    if let old = retaking {
      retaking = nil
      Task { await still.handing.hand(picture, insteadOf: old) }
      return
    }
    if let small = PagePreview.shrink(picture, to: 2400) {
      withAnimation(.smooth) { still.keep(small) }
    } else {
      still.bag.trouble = String(localized: .askPictureFailed)
    }
  }

  private func act(_ act: Still.Tile.Act) {
    isAsking = false
    switch act {
    case .go(let place): withAnimation(.spring(duration: 0.65, bounce: 0.16)) { still.go(place) }
    case .open(let sheet): still.sheet = sheet
    case .read(let deed):
      still.projects.see([deed]);
      if let item = deed.item {
        withAnimation(.spring(duration: 0.65, bounce: 0.16)) { still.go(.item(item)) }
      }
    case .like(let item, let project): withAnimation(.smooth) { still.like(item, project) }
    case .hide(let item, let project): withAnimation(.smooth) { still.hide(item, project) }
    case .write: reply("", at: nil)
    case .toggle(let id): withAnimation(.smooth) { still.now.toggle(id) }
    case .link(let link): openURL(link)
    case .map(let shop):
      var way = URLComponents(string: "maps://")
      way?.queryItems =
        [.init(name: "q", value: shop.name)]
        + (shop.center.map { [.init(name: "ll", value: "\($0.latitude),\($0.longitude)")] } ?? [])
      if let url = way?.url { openURL(url) }
    }
  }
  private func open(_ place: Still.Place) {
    if case .item(let id) = place, let project = still.item(id)?.filed?.project {
      still.go(.all); still.go(.project(project))
    }
    still.go(place)
    talked = nil
    if place == .all { isListed = true }
    withAnimation(.spring(duration: 0.6, bounce: 0.15)) { pull = 1 }
  }

  /// One step back. The list only comes where one came from it.
  private func back() {
    guard still.isOutermost, !isListed else {
      return withAnimation(.spring(duration: 0.6, bounce: 0.16)) { still.back() }
    }
    guard let talked else { return close() }
    self.talked = nil
    still.go(.all)
    withAnimation(.spring(duration: 0.6, bounce: 0.14)) {
      pull = 0
      chat.open(at: talked.place)
      if talked.isWide { chat.widen() }
    }
  }
  private func close() {
    (talked, isListed) = (nil, false)
    withAnimation(.spring(duration: 0.5, bounce: 0.1)) {
      pull = 0
    } completion: {
      if pull == 0 { still.go(.all) }
    }
  }
}

private struct Saying<Choices: View>: View {
  let title: String
  let note: String
  var item: KeptItem?
  var sign: Deed.Sign?
  var day: Date?
  @ViewBuilder var choices: Choices

  var body: some View {
    VStack(alignment: .leading, spacing: 14) {
      if let item, !item.pictures.isEmpty {
        KeptPicture(kept: .shared, item: item).frame(width: 128, height: 128).clipShape(
          .rect(cornerRadius: 30)
        )
        .overlay(alignment: .bottomTrailing) {
          if let sign { Sticker(sign: sign, size: 100, day: day).offset(x: 40, y: 24) }
        }
        .padding(.bottom, 16)
      } else if let sign {
        Sticker(sign: sign, size: 176, day: day).padding(.leading, -8)
      }
      Text(title).font(.pageTitle).lineSpacing(3)
      Text(note).font(.subheadline).lineSpacing(4).foregroundStyle(.quiet)
      Flow(gap: 10) { choices }.padding(.top, 14)
    }
  }
}

struct Choice: ButtonStyle {
  var isFilled = false
  var isSmall = false
  var isWide = false
  func makeBody(configuration: Configuration) -> some View {
    configuration.label
      .font(isSmall ? .subheadline : .body.weight(.semibold))
      .padding(.horizontal, isSmall ? 16 : 20)
      .multilineTextAlignment(.center)
      .padding(.vertical, 8)
      .frame(maxWidth: isWide ? .infinity : nil, minHeight: isSmall ? 44 : 48)
      .foregroundStyle(isFilled ? AnyShapeStyle(.ground) : AnyShapeStyle(.ink))
      .contentShape(.rect(cornerRadius: 24))
      .glassEffect(
        isFilled ? .regular.tint(.ink).interactive() : .regular.interactive(),
        in: .rect(cornerRadius: 24, style: .continuous)
      )
      .scaleEffect(configuration.isPressed ? 0.95 : 1)
      .animation(.snappy, value: configuration.isPressed)
  }
}

/// Pictures fade out under what is at the bottom, or the words there cannot be read.
private struct Fade: View {
  let color: Color
  var body: some View {
    color.mask(
      LinearGradient(
        stops: [
          .init(color: .clear, location: 0), .init(color: .black, location: 0.55),
        ], startPoint: .top, endPoint: .bottom)
    ).ignoresSafeArea().allowsHitTesting(false)
  }
}

/// The same tiles stay as the place or the question changes, so they move and grow instead of being swapped.
private struct Bento: View {
  let still: Still
  let date: Date
  let pull: Double
  let act: (Still.Tile.Act) -> Void
  /// Asks for another name, or takes the one that was written.
  let rename: (Still.Place) -> Void
  let renamed: (Still.Place, String) -> Void
  /// Picks another colour and sign.
  let paint: (Pocket) -> Void
  /// Says what a button of a laid screen says.
  let say: (String) -> Void
  let back: () -> Void
  let close: () -> Void
  @State private var over = 0.0
  @State private var isLaying = false
  @State private var position = ScrollPosition()
  /// How far each place was gone through, to come back to.
  @State private var gone: [Still.Place: Double] = [:]
  @State private var offset = 0.0

  var body: some View {
    ScrollViewReader { reader in
      // The keyboard leaves room for the field alone, and what is found lies under it.
      page.onChange(of: still.sought) {
        guard Articles.shared.isWriting else { return }
        withAnimation(.smooth) { reader.scrollTo(PocketInside.records, anchor: .top) }
      }
    }
  }
  private var page: some View {
    let inside = still.inside(date), all = inside == nil ? still.tiles(date) : []
    let isOnPage = still.isOnPage
    return ScrollView {
      VStack(alignment: .leading, spacing: 12) {
        if let inside, let pocket = still.pocket, isOnPage {
          PocketHead(
            pocket: pocket, still: still, inside: inside, isLaying: $isLaying,
            act: act, rename: renamed, paint: paint, back: back, close: close
          ).id(pocket.id).padding(.bottom, 12)
        } else if case .item(let id) = still.place, let item = still.item(id), isOnPage {
          CardPage(
            item: item, still: still, act: act, back: back, close: close
          ).id(id)
        } else if still.place == .all {
          top(all)
        } else {
          bar
        }
        if let whose = still.whose, !isOnPage {
          Text(whose).font(.subheadline).foregroundStyle(.secondary).padding(.horizontal, 10)
            .padding(.top, -12)
        }
        if let answer = still.answer {
          Text(answer).font(isOnPage ? .headline : .title3.bold())
            .padding(.horizontal, isOnPage ? 0 : 10)
            .modifier(Sheeted(isOn: isOnPage)).id(answer).transition(.opacity)
        }
        if let notice = still.bag.notice {
          Text(notice).font(.footnote.weight(.semibold))
            .foregroundStyle(isOnPage ? AnyShapeStyle(.primary) : AnyShapeStyle(.secondary))
            .padding(.horizontal, isOnPage ? 0 : 10).modifier(Sheeted(isOn: isOnPage))
            .padding(.bottom, isOnPage ? 16 : 0)
        }
        if let inside, let pocket = still.pocket {
          PocketInside(
            inside: inside, pocket: pocket, still: still, isLaying: $isLaying, act: act,
            turn: still.sheet == nil ? 0 : 1, say: say
          ).id(pocket.id)
        }
        pockets(all.filter { $0.pocket != nil })
        BentoLayout(gap: 9, row: 66) {
          ForEach(Array(all.filter { $0.pocket == nil }.enumerated()), id: \.element.id) {
            index, tile in
            TileView(tile: tile, act: act)
              .contextMenu {
                if case .go(let place)? = tile.act, still.name(of: place) != nil {
                  Button(.stayRename, systemImage: "pencil") { rename(place) }
                }
              }
              .layoutValue(key: Span.self, value: Span.Size(isWide: tile.wide, rows: tile.rows))
              .offset(y: (1 - pull) * Double(index) * 34)
              .transition(.scale(0.6).combined(with: .opacity))
          }
        }
      }
      .padding(.horizontal, 14)
      .padding(.bottom, 24)
    }
    .scrollPosition($position)
    .onChange(of: still.place) { old, new in
      isLaying = false
      still.memos.reset()
      gone[old] = offset
      // A card begins at its top. What one comes back to is where one left it.
      if case .item = new {
        position.scrollTo(edge: .top)
      } else if case .item = old {
        position.scrollTo(y: gone[new] ?? 0)
      }
    }
    .scrollIndicators(.hidden)
    .scrollDismissesKeyboard(.immediately)
    .scrollBounceBehavior(.always)
    .onScrollGeometryChange(for: Double.self) {
      -($0.contentOffset.y + $0.contentInsets.top)
    } action: {
      over = max(over, $1)
      offset = max(-$1, 0)
    }
    .onScrollPhaseChange { _, new in
      if new == .tracking || new == .interacting {
        over = 0
      } else if over > 70 {
        over = 0; close()
      }
    }
  }

  /// The name of the list, and what makes another pocket.
  private func top(_ all: [Still.Tile]) -> some View {
    VStack(alignment: .leading, spacing: 20) {
      HStack {
        Button(.talkPutAway, systemImage: "chevron.left", action: close).labelStyle(.iconOnly)
          .font(.body.weight(.medium)).frame(width: 44, height: 44)
          .glassEffect(.regular.interactive(), in: .circle)
        Spacer()
        if all.contains(where: { $0.pocket != nil }) {
          Button(.pocketMake, systemImage: "plus") { act(.open(.project(Project(name: "")))) }
            .labelStyle(.iconOnly).font(.body.weight(.medium)).frame(width: 44, height: 44)
            .glassEffect(.regular.interactive(), in: .circle)
        }
      }
      Text(still.title).font(.title.bold()).padding(.horizontal, 8)
        .accessibilityAddTraits(.isHeader)
    }.padding(.horizontal, 2)
  }
  private func pockets(_ tiles: [Still.Tile]) -> some View {
    VStack(alignment: .leading, spacing: 0) {
      ForEach(tiles) { row($0) }
    }
  }
  @ViewBuilder private func row(_ tile: Still.Tile) -> some View {
    if let pocket = tile.pocket, let does = tile.act {
      PocketRow(pocket: pocket, note: [tile.big, tile.note, tile.badge].dotted) { act(does) }
        .contextMenu {
          if case .go(let place) = does, still.name(of: place) != nil {
            Button(.stayRename, systemImage: "pencil") { rename(place) }
          }
          Button(.pocketLook, systemImage: "paintpalette") { paint(pocket) }
        }
        .transition(.opacity)
    }
  }
  /// The name of the place that is open, with what can be done to it.
  private var bar: some View {
    HStack(spacing: 4) {
      Button(.actionBack, systemImage: "chevron.left", action: back).labelStyle(.iconOnly).frame(
        width: 44, height: 44
      ).padding(.leading, -12)
      if still.name(of: still.place) != nil {
        Menu {
          Button(.stayRename, systemImage: "pencil") { rename(still.place) }
          if let pocket = still.pocket {
            Button(.pocketLook, systemImage: "paintpalette") { paint(pocket) }
          }
        } label: {
          HStack(spacing: 8) {
            if let pocket = still.pocket {
              let look = Pockets.shared.look(pocket)
              Image(systemName: look.icon.symbol).foregroundStyle(look.ink)
            }
            Text(still.title).font(.headline).contentTransition(.opacity).lineLimit(1);
            Image(systemName: "chevron.down.circle.fill").font(.footnote).foregroundStyle(
              .secondary)
          }.frame(minHeight: 44).contentShape(.rect)
        }.accessibilityLabel(.talkRename(still.title)).accessibilityIdentifier("name")
      } else {
        Text(still.title).font(.headline).contentTransition(.opacity)
      }
      Spacer()
      Button(.talkPutAway, systemImage: "chevron.down", action: close).labelStyle(.iconOnly)
        .frame(
          width: 44, height: 44
        ).foregroundStyle(.secondary)
    }.frame(height: 44).padding(.horizontal, 10)
  }
}

private struct TileView: View {
  let tile: Still.Tile
  let act: (Still.Tile.Act) -> Void

  var body: some View {
    if let does = tile.act {
      Button {
        act(does)
      } label: {
        face
      }.buttonStyle(Pressed())
    } else {
      face.accessibilityElement(children: .combine)
    }
  }

  private var face: some View {
    ZStack(alignment: isPicture ? .bottomLeading : .topLeading) {
      ground
      VStack(alignment: .leading, spacing: 2) {
        if let big = tile.big {
          Text(big).font(.system(size: 29, weight: .bold)).contentTransition(.numericText())
        }
        Text(tile.title).font(.system(size: 16, weight: .bold)).strikethrough(tile.isDone)
        if !tile.note.isEmpty {
          Text(tile.note).font(.system(size: 13)).lineSpacing(3).opacity(0.75)
        }
        ForEach(tile.late, id: \.self) {
          Label($0, systemImage: "clock").font(.system(size: 14, weight: .semibold))
            .foregroundStyle(.deepOrange)
        }
      }
      .minimumScaleFactor(0.75)
      .multilineTextAlignment(.leading)
      .padding(.horizontal, 15).padding(.vertical, 12)
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .overlay(alignment: .topTrailing) {
      if let badge = tile.badge {
        Text(badge).font(.system(size: 12, weight: .bold)).foregroundStyle(.ink).padding(
          .horizontal, 10
        ).padding(.vertical, 5).background(.thinMaterial, in: .capsule).padding(10)
      }
    }
    .foregroundStyle(ink)
    .clipShape(.rect(cornerRadius: 24, style: .continuous))
    .background {
      RoundedRectangle(cornerRadius: 24, style: .continuous).fill(Color.surface).shadow(
        color: .black.opacity(0.08), radius: 9, y: 4)
    }
    .overlay {
      if tile.isFramed {
        RoundedRectangle(cornerRadius: 24, style: .continuous).stroke(.ink, lineWidth: 1.5)
      }
    }
    .opacity(tile.isDone ? 0.45 : 1)
    .contentShape(.rect(cornerRadius: 24))
  }

  private var isPicture: Bool {
    switch tile.look {
    case .picture, .seen: true
    case .tint, .map, .coming: false
    }
  }
  private var ink: Color {
    switch tile.look {
    case .picture, .seen: .white
    case .tint, .coming: .ink
    case .map: .night
    }
  }
  /// Words are read on it.
  private var shade: some View {
    LinearGradient(
      colors: [.clear, .black.opacity(0.62), .black.opacity(0.8)],
      startPoint: UnitPoint(x: 0.5, y: 0.2), endPoint: .bottom)
  }
  @ViewBuilder private var ground: some View {
    switch tile.look {
    case .picture(let item):
      KeptPicture(kept: .shared, item: item, wide: true).overlay { shade }
    case .seen(let key):
      Color.ink.opacity(0.07).overlay {
        if let picture = Sharing.shared.carrier.picture(key) {
          Image(uiImage: picture).resizable().scaledToFill()
        }
      }.clipped().overlay { shade }.accessibilityHidden(true)
    case .coming:
      Color.surface.overlay(alignment: .bottomTrailing) { Coming().padding(12) }
    case .map: Scenery(kind: .map)
    case .tint: Color.surface
    }
  }

  private struct Pressed: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
      configuration.label.scaleEffect(configuration.isPressed ? 0.96 : 1).animation(
        .snappy, value: configuration.isPressed)
    }
  }
}

private nonisolated struct Span: LayoutValueKey {
  struct Size { var isWide = false, rows = 1 }
  nonisolated static let defaultValue = Size()
}

/// Two columns. Each tile takes the highest free place it fits.
private struct BentoLayout: Layout {
  let gap: Double
  let row: Double

  func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
    let width = proposal.width ?? 360
    return CGSize(width: width, height: frames(subviews, width).map(\.maxY).max() ?? 0)
  }
  func placeSubviews(
    in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()
  ) {
    for (view, frame) in zip(subviews, frames(subviews, bounds.width)) {
      view.place(
        at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY),
        proposal: ProposedViewSize(frame.size))
    }
  }
  private func frames(_ subviews: Subviews, _ width: Double) -> [CGRect] {
    var next = [0, 0]
    let half = (width - gap) / 2
    return subviews.map { view in
      let size = view[Span.self]
      let column = size.isWide || next[0] <= next[1] ? 0 : 1
      let top = size.isWide ? max(next[0], next[1]) : next[column]
      if size.isWide {
        next = [top + size.rows, top + size.rows]
      } else {
        next[column] = top + size.rows
      }
      return CGRect(
        x: Double(column) * (half + gap), y: Double(top) * (row + gap),
        width: size.isWide ? width : half, height: Double(size.rows) * (row + gap) - gap)
    }
  }
}

/// Stands in for photographs.
struct Scenery: View {
  enum Kind { case hill, river, wood, sea, curry, map }
  let kind: Kind

  var body: some View {
    Canvas { context, size in
      let scale = max(size.width / 200, size.height / 150)
      context.translateBy(x: (size.width - 200 * scale) / 2, y: (size.height - 150 * scale) / 2)
      context.scaleBy(x: scale, y: scale)
      func fill(_ hex: UInt32, _ path: Path) { context.fill(path, with: .color(Color(hex: hex))) }
      func land(_ hex: UInt32, _ from: Double, _ mid: Double, _ to: Double) {
        fill(
          hex,
          Path {
            $0.move(to: CGPoint(x: -200, y: from)); $0.addLine(to: CGPoint(x: 0, y: from));
            $0.addQuadCurve(to: CGPoint(x: 200, y: to), control: CGPoint(x: 90, y: mid));
            $0.addLine(to: CGPoint(x: 400, y: to)); $0.addLine(to: CGPoint(x: 400, y: 400));
            $0.addLine(to: CGPoint(x: -200, y: 400)); $0.closeSubpath()
          })
      }
      func shape(_ hex: UInt32, _ points: [(Double, Double)]) {
        fill(
          hex,
          Path {
            $0.addLines(points.map { CGPoint(x: $0.0, y: $0.1) }); $0.closeSubpath()
          })
      }
      func dot(_ hex: UInt32, _ x: Double, _ y: Double, _ r: Double) {
        fill(hex, Path(ellipseIn: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2)))
      }
      let all = Path(CGRect(x: -200, y: -200, width: 600, height: 600))
      switch kind {
      case .hill:
        fill(0xE9B48C, all); land(0xA9786A, 88, 44, 78)
        shape(0xFFF6E6, [(92, 74), (142, 74), (142, 112), (92, 112)]);
        shape(0xFFFBF2, [(86, 76), (117, 53), (148, 76)])
        land(0x6F5A5C, 110, 88, 108)
      case .river:
        fill(0x8FB3C4, all); land(0x55808F, 90, 56, 84)
        shape(0xF4EADB, [(60, 70), (152, 70), (152, 102), (60, 102)]);
        shape(0x7C98A3, [(68, 78), (144, 78), (144, 94), (68, 94)])
        shape(0xB9D6DF, [(-200, 102), (400, 102), (400, 112), (-200, 112)]);
        land(0x33596A, 114, 104, 112)
      case .wood:
        fill(0xA9BF94, all); land(0x6C8A62, 84, 54, 80)
        shape(0xF7EAD2, [(88, 66), (106, 38), (124, 66), (124, 110), (88, 110)]);
        shape(0x2F4A36, [(36, 112), (54, 50), (72, 112)]);
        shape(0x2F4A36, [(140, 112), (159, 42), (178, 112)])
        land(0x3F5D45, 110, 92, 108)
      case .sea:
        fill(0x8EC6CF, all); dot(0xFBE3B0, 148, 40, 16); land(0x4C97A6, 84, 76, 82);
        land(0x2D6F82, 110, 90, 104)
      case .curry:
        fill(0xE7C3AE, all); dot(0xFFFDF8, 100, 76, 54); dot(0xB5602A, 100, 76, 43)
        fill(
          0xFFF6E0,
          Path {
            $0.move(to: CGPoint(x: 100, y: 33));
            $0.addArc(
              center: CGPoint(x: 100, y: 76), radius: 43, startAngle: .degrees(-90),
              endAngle: .degrees(90), clockwise: false);
            $0.addQuadCurve(to: CGPoint(x: 100, y: 33), control: CGPoint(x: 78, y: 76))
          })
        dot(0x6D8F4E, 78, 68, 5); dot(0x6D8F4E, 84, 90, 5); dot(0xD98A3D, 72, 84, 6)
      case .map:
        fill(0xCFDBC6, all)
        let roads = Path {
          $0.move(to: CGPoint(x: -20, y: 96));
          $0.addCurve(
            to: CGPoint(x: 220, y: 70), control1: CGPoint(x: 60, y: 70),
            control2: CGPoint(x: 120, y: 126));
          $0.move(to: CGPoint(x: 74, y: -20));
          $0.addQuadCurve(to: CGPoint(x: 84, y: 180), control: CGPoint(x: 92, y: 80));
          $0.move(to: CGPoint(x: 140, y: -20));
          $0.addQuadCurve(to: CGPoint(x: 132, y: 180), control: CGPoint(x: 122, y: 80))
        }
        context.stroke(roads, with: .color(Color(hex: 0xE9F0E3)), lineWidth: 8)
        for (x, y) in [(58.0, 104.0), (106, 78), (150, 104), (116, 124)] { dot(0x1D2340, x, y, 5) }
      }
    }.accessibilityHidden(true)
  }
}

private extension Color {
  static let night = Color(hex: 0x1D2340)
  nonisolated init(hex: UInt32) {
    self.init(
      red: Double(hex >> 16 & 255) / 255, green: Double(hex >> 8 & 255) / 255,
      blue: Double(hex & 255) / 255)
  }
}
