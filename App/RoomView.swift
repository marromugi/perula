import Kept
import SwiftUI

/// The first letter of a name, in a colour of its own.
struct Initial: View {
  let name: String
  var size = 32.0
  private static let grounds: [Color] = [
    .both(0xCFE3DF, 0x3C5A54), .both(0xFFD9A8, 0x6B4A20), .both(0xD9D3F2, 0x4B4374),
    .both(0xF7CFD6, 0x6E3A44), .both(0xCFE0F5, 0x35506F),
  ]
  var body: some View {
    Text(name.prefix(1)).font(.system(size: size * 0.44, weight: .bold)).foregroundStyle(.ink)
      .frame(width: size, height: size)
      .background(
        Self.grounds[name.unicodeScalars.reduce(0) { $0 + Int($1.value) } % Self.grounds.count],
        in: .circle
      ).accessibilityHidden(true)
  }
}

/// A conversation with others. The agent is there too, and says nothing until it is called.
struct RoomView: View {
  let id: KeptRoom.ID
  let close: () -> Void
  /// To someone the person is not connected with yet.
  let meet: () -> Void
  private let rooms = Rooms.shared
  @State private var words = ""
  @State private var isInviting = false
  @State private var isLeaving = false
  @FocusState private var isTyping: Bool

  var body: some View {
    ZStack {
      LivingGround(Pool.quiet, isResting: false)
      if let room = rooms.room(id) {
        switch room.state {
        case .invited: invited(room)
        case .coming, .here, .leaving, .over: talk(room)
        }
      }
    }
    .foregroundStyle(.ink).tint(.ink)
    .onAppear { rooms.look(at: id) }
    .sheet(isPresented: $isInviting) {
      InviteView(room: rooms.room(id), canShowEarlier: false) {
        isInviting = false; meet()
      } done: { people, _, _ in
        isInviting = false
        rooms.ask(people, into: id)
      }
    }
    .sheet(
      isPresented: Binding {
        !rooms.unasked.isEmpty
      } set: { _ in
      }
    ) {
      SendingConsent(kinds: rooms.unasked) { _ in rooms.allowed() }
        .presentationBackground(.ground).interactiveDismissDisabled()
    }
    .confirmationDialog(.roomLeaveAsk, isPresented: $isLeaving, titleVisibility: .visible) {
      Button(.roomLeave, role: .destructive) {
        rooms.leave(id); close()
      }
    } message: {
      Text(.roomLeaveNote)
    }
  }

  // MARK: Being asked in

  private func invited(_ room: KeptRoom) -> some View {
    VStack(spacing: 14) {
      Spacer()
      Initial(name: room.host ?? "", size: 96)
      Text(.roomInvited(room.host ?? "")).font(.title2.bold()).multilineTextAlignment(.center)
        .padding(.top, 10)
      if !room.title.isEmpty { Text(room.title).foregroundStyle(.secondary) }
      Text(.roomInvitedNote).font(.subheadline).foregroundStyle(.secondary)
        .multilineTextAlignment(.center).lineSpacing(4)
      Spacer()
      Button(.roomCome) { withAnimation(.smooth) { rooms.come(id) } }
        .buttonStyle(Pill(isFilled: true))
      Button(.roomNotNow) {
        rooms.putOff(id); close()
      }.frame(minHeight: 44)
    }.padding(.horizontal, 32).padding(.bottom, 20)
  }

  // MARK: Talking

  private func talk(_ room: KeptRoom) -> some View {
    ScrollViewReader { scroll in
      ScrollView {
        LazyVStack(alignment: .leading, spacing: 14) {
          ForEach(room.messages) { said($0) }
          if !asked(room).isEmpty {
            aside(Text(.roomAsked(asked(room))))
          }
          if let answering = rooms.answering[id] {
            agent(Agent.shared.name.words, answering).id("answering")
          }
          if let refusal = rooms.refusals[id] {
            aside(Text(refusal))
          }
          if room.state == .over { aside(Text(.roomOver)) }
          Color.clear.frame(height: 1).id("end")
        }.padding(.horizontal, 20).padding(.vertical, 12)
      }
      .defaultScrollAnchor(.bottom)
      .scrollDismissesKeyboard(.interactively)
      .onChange(of: room.messages.last?.id) {
        withAnimation(.smooth) { scroll.scrollTo("end", anchor: .bottom) }
      }
      .onChange(of: rooms.answering[id]) { scroll.scrollTo("end", anchor: .bottom) }
    }
    .safeAreaInset(edge: .top, spacing: 0) { head(room) }
    .safeAreaInset(edge: .bottom, spacing: 0) {
      if room.state != .over { field(room) }
    }
  }
  /// Those who were asked in and have not come.
  private func asked(_ room: KeptRoom) -> String {
    let isAwaited = !room.asking.isEmpty || room.members.contains { $0.state == .invited }
    let names = (room.asking + (isAwaited ? room.known : [])).compactMap {
      Sharing.shared.companion($0)?.name
    }.filter { !room.names.values.contains($0) }
    return names.formatted(.list(type: .and))
  }
  private func aside(_ words: Text) -> some View {
    words.font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center)
      .frame(maxWidth: .infinity)
  }
  @ViewBuilder private func said(_ said: KeptRoom.Said) -> some View {
    if let words = said.word.words {
      if let name = said.word.agent {
        agent(name, words, of: said.isMine ? nil : said.word.name)
      } else if said.isMine {
        Text(words).padding(.horizontal, 16).padding(.vertical, 10)
          .foregroundStyle(.ground).background(.ink, in: .rect(cornerRadius: 21))
          .textSelection(.enabled)
          .opacity(said.seq == nil ? 0.6 : 1)
          .frame(maxWidth: .infinity, alignment: .trailing).padding(.leading, 48)
          .accessibilityLabel(.chatYou(words))
      } else {
        HStack(alignment: .bottom, spacing: 8) {
          Initial(name: said.word.name)
          VStack(alignment: .leading, spacing: 4) {
            Text(said.word.name).font(.caption).foregroundStyle(.secondary).padding(.leading, 4)
            Text(words).padding(.horizontal, 16).padding(.vertical, 10)
              .background(.surface, in: .rect(cornerRadius: 21)).textSelection(.enabled)
          }
        }.frame(maxWidth: .infinity, alignment: .leading).padding(.trailing, 40)
          .accessibilityElement(children: .combine)
      }
    } else {
      aside(Text(.roomCame(said.word.name)))
    }
  }
  private func agent(_ name: String, _ words: String, of person: String? = nil) -> some View {
    HStack(alignment: .top, spacing: 12) {
      AgentFace(size: 32)
      VStack(alignment: .leading, spacing: 4) {
        if let person {
          Text(.roomAgentOf(person, name)).font(.caption).foregroundStyle(.secondary)
        }
        if words.isEmpty {
          Text(.chatThinking).foregroundStyle(.secondary)
        } else {
          Prose(words: words)
        }
      }.padding(.top, 4)
    }.frame(maxWidth: .infinity, alignment: .leading)
  }

  private func head(_ room: KeptRoom) -> some View {
    HStack(spacing: 4) {
      Button(.actionBack, systemImage: "chevron.left", action: close).labelStyle(.iconOnly)
        .font(.body.weight(.semibold)).frame(width: 44, height: 44)
      VStack(alignment: .leading, spacing: 1) {
        Text(rooms.title(room)).font(.headline).lineLimit(1)
        if !room.others.isEmpty {
          Text(
            (room.others + [Agent.shared.name.words]).formatted(.list(type: .and))
          ).font(.caption).foregroundStyle(.secondary).lineLimit(1)
        }
      }
      Spacer(minLength: 8)
      Menu(.roomMore, systemImage: "ellipsis") {
        Button(.roomInvite, systemImage: "person.badge.plus") { isInviting = true }
        Button(.roomLeave, systemImage: "rectangle.portrait.and.arrow.right", role: .destructive) {
          isLeaving = true
        }
      }.labelStyle(.iconOnly).frame(width: 44, height: 44)
    }
    .padding(4).glassEffect(.regular, in: .rect(cornerRadius: 28))
    .padding(.horizontal, 14).padding(.top, 4)
  }
  private func field(_ room: KeptRoom) -> some View {
    VStack(alignment: .leading, spacing: 8) {
      if words.isEmpty, isTyping, rooms.answering[id] == nil {
        Button(.roomCall(Agent.shared.name.words)) { words = "@\(Agent.shared.name.words) " }
          .buttonStyle(Choice(isSmall: true))
      }
      HStack(alignment: .bottom, spacing: 4) {
        TextField(.roomField, text: $words, axis: .vertical).lineLimit(1...6).focused($isTyping)
          .padding(.vertical, 14)
        if !words.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
          Button(.actionSend, systemImage: "arrow.up.circle.fill") {
            rooms.say(words, in: id)
            words = ""
          }.labelStyle(.iconOnly).font(.title).frame(width: 44, height: 48)
        }
      }
      .padding(.leading, 20).padding(.trailing, 5)
      .glassEffect(.regular.interactive(), in: .rect(cornerRadius: 26))
    }.padding(.horizontal, 14).padding(.bottom, 8)
  }
}

/// Whom to ask into a conversation, and whether they read what was said before.
struct InviteView: View {
  /// Nothing when it is about to begin.
  let room: KeptRoom?
  let canShowEarlier: Bool
  let meet: () -> Void
  let done: ([Companion.ID], Bool, String) -> Void
  private let sharing = Sharing.shared
  @State private var chosen: Set<Companion.ID> = []
  @State private var showsEarlier = false
  @State private var title = ""
  @Environment(\.dismiss) private var dismiss

  private var people: [Companion] {
    sharing.people.filter { !(room?.known.contains($0.id) ?? false) }
  }
  var body: some View {
    NavigationStack {
      ScrollView {
        VStack(alignment: .leading, spacing: 22) {
          Text(.roomWhom).font(.title2.bold())
          VStack(spacing: 0) {
            ForEach(people) { person in
              let isOn = chosen.contains(person.id)
              Button {
                chosen.formSymmetricDifference([person.id])
              } label: {
                HStack(spacing: 12) {
                  Initial(name: person.name, size: 36)
                  Text(person.name).font(.headline)
                  Spacer()
                  Image(systemName: isOn ? "checkmark.circle.fill" : "circle").font(.title2)
                }.frame(minHeight: 56).contentShape(.rect)
              }.buttonStyle(.plain).accessibilityAddTraits(isOn ? .isSelected : [])
            }
            Button(action: meet) {
              Label(.roomMeet, systemImage: "plus").font(.headline)
                .frame(maxWidth: .infinity, minHeight: 56, alignment: .leading)
            }
          }
          if room == nil {
            TextField(.roomName, text: $title).padding(.horizontal, 18).frame(minHeight: 52)
              .background(.surface, in: .rect(cornerRadius: 18))
          }
          if canShowEarlier {
            VStack(alignment: .leading, spacing: 8) {
              Text(.roomEarlier).font(.headline)
              Picker(.roomEarlier, selection: $showsEarlier) {
                Text(.roomEarlierHide).tag(false)
                Text(.roomEarlierShow).tag(true)
              }.pickerStyle(.segmented)
              if showsEarlier {
                Text(.roomEarlierNote).font(.footnote).foregroundStyle(.secondary)
              }
            }
          }
          Text(.roomNote(Agent.shared.name.words)).font(.subheadline).foregroundStyle(.secondary)
            .lineSpacing(4)
        }.padding(26).frame(maxWidth: .infinity, alignment: .leading)
      }
      .safeAreaInset(edge: .bottom) {
        Button(.roomInviteDo) {
          done(
            people.map(\.id).filter(chosen.contains), canShowEarlier && showsEarlier,
            String(title.trimmingCharacters(in: .whitespacesAndNewlines).prefix(30)))
        }.buttonStyle(Pill(isFilled: true)).disabled(chosen.isEmpty)
          .opacity(chosen.isEmpty ? 0.3 : 1).padding(.horizontal, 26).padding(.vertical, 10)
      }
      .toolbar {
        ToolbarItem(placement: .cancellationAction) { Button(.actionClose) { dismiss() } }
      }
      .background(.ground)
    }.foregroundStyle(.ink).tint(.ink).presentationBackground(.ground)
  }
}

/// Leads to the conversations there are. Nothing while there is none.
struct RoomsButton: View {
  private let rooms = Rooms.shared
  var body: some View {
    let shown = rooms.shown
    if shown.count == 1 {
      Button(.roomTitle, systemImage: symbol) { rooms.opened = .init(id: shown[0].id) }
        .labelStyle(.iconOnly).frame(width: 44, height: 44)
    } else if !shown.isEmpty {
      Menu(.roomTitle, systemImage: symbol) {
        ForEach(shown) { room in
          Button(rooms.title(room)) { rooms.opened = .init(id: room.id) }
        }
      }.labelStyle(.iconOnly).frame(width: 44, height: 44)
    }
  }
  private var symbol: String { "bubble.left.and.bubble.right.fill" }
}

/// The screens of the conversations, over whatever they were opened from.
struct RoomScreens: ViewModifier {
  let chat: Chat
  @Binding var isInviting: Bool
  let meet: () -> Void
  private let rooms = Rooms.shared

  func body(content: Content) -> some View {
    @Bindable var rooms = rooms
    content
      .fullScreenCover(item: $rooms.opened) { opened in
        RoomView(id: opened.id) {
          rooms.opened = nil
        } meet: {
          rooms.opened = nil
          later(meet)
        }
      }
      .sheet(isPresented: $isInviting) {
        InviteView(room: nil, canShowEarlier: !chat.told.isEmpty) {
          isInviting = false
          later(meet)
        } done: { people, showsEarlier, title in
          let id = rooms.begin(
            with: people, title: title, earlier: showsEarlier ? chat.told : nil)
          isInviting = false
          chat.close()
          later { rooms.opened = id.map { .init(id: $0) } }
        }
      }
  }
  /// One screen can only come up once the one before it is gone.
  private func later(_ show: @escaping () -> Void) {
    Task {
      try? await Task.sleep(for: .milliseconds(600)); show()
    }
  }
}
