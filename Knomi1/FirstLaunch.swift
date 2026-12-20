import SwiftUI
import UserNotifications

struct FirstLaunch: View {
  @Binding var patient: Patient
  let leave: () -> Void
  @State private var draft: Patient
  @State private var page = 0
  @State private var busy = false
  @State private var note = ""
  init(patient: Binding<Patient>, leave: @escaping () -> Void) {
    _patient = patient
    self.leave = leave
    var copy = patient.wrappedValue
    if copy.plan == 0 { copy.receivePlan() }
    _draft = State(initialValue: copy)
  }
  struct Choice: Identifiable {
    let id: Int
    let icon, title, detail: String
    let value: Binding<Bool>
    init(_ id: Int, _ icon: String, _ title: String, _ detail: String, _ value: Binding<Bool>) {
      self.id = id
      self.icon = icon
      self.title = title
      self.detail = detail
      self.value = value
    }
  }
  func option(_ key: WritableKeyPath<Patient, Bool?>) -> Binding<Bool> {
    Binding(get: { draft[keyPath: key] == true }, set: { draft[keyPath: key] = $0 })
  }
  var choices: [Choice] {
    var list = [
      Choice(
        0, "heart", "Your care, at your pace",
        "May I help you follow your care plan?\n" + draft.goal, $draft.personal),
      Choice(
        1, "speaker.wave.2", "Let me read to you",
        "I can read my replies aloud. Choose this when you’re comfortable being heard.",
        option(\.readAloud)),
      Choice(
        2, "mic", "Would you like to talk?",
        "Tap the mic to speak. Your device transcribes your words, then sends the text to Knomi.",
        $draft.voice),
      Choice(
        3, "calendar", "A little breathing room",
        "May I use your demo calendar to find a quiet moment for you?", $draft.calendar),
      Choice(
        4, "bell", "A gentle reminder",
        "I can remind you when it’s time to check in, even when the app is closed.",
        option(\.reminders)),
    ]
    if draft.person == .sarah && draft.personal && draft.stage.rawValue < 2 {
      list.append(
        Choice(
          5, "heart.text.square", "Let me log your readings",
          "Demo cuff · 8–10 Oct, 7–10 am Sydney. One repeat on 11 Oct if needed.",
          option(\.bpAgreement)))
    }
    list += [
      Choice(
        6, "cross.case", "Keep your clinic in the loop",
        "You’ll see what’s being shared and have the final say each time.", $draft.sharing),
      Choice(
        7, "icloud", "Keep a copy online",
        "I can save your demo records and chats to Supabase.", option(\.cloudDemo)),
      Choice(
        8, "magnifyingglass", "Help improve care",
        "Would you like to opt into demo research? Saying no won’t affect your care.",
        $draft.research),
    ]
    return list
  }
  var body: some View {
    let cards = choices
    VStack(spacing: 16) {
      HStack {
        Brand()
        Spacer()
        Button("Sign out", action: leave).font(.caption)
      }
      ProgressView(value: Double(min(page + 1, cards.count)), total: Double(cards.count)).tint(
        evergreen)
      TabView(selection: $page) {
        ForEach(Array(cards.enumerated()), id: \.element.id) { index, card in
          GeometryReader { geo in
            ScrollView {
              VStack(spacing: 24) {
                Image(systemName: card.icon).font(.system(size: 46, weight: .light)).frame(
                  width: 124, height: 124
                ).background(.white, in: Circle()).shadow(
                  color: evergreen.opacity(0.08), radius: 20)
                Text(card.title).font(.system(.title, design: .serif))
                Text(card.detail).font(.body).foregroundStyle(.secondary).fixedSize(
                  horizontal: false, vertical: true)
                Toggle("Allow", isOn: card.value).toggleStyle(.switch).frame(maxWidth: 190).padding(
                  .horizontal, 22
                ).padding(.vertical, 14).background(.white, in: Capsule())
              }.multilineTextAlignment(.center).frame(maxWidth: .infinity).frame(
                minHeight: geo.size.height)
            }.scrollBounceBehavior(.basedOnSize)
          }.tag(index)
        }
      }.tabViewStyle(.page(indexDisplayMode: .never))
      HStack(spacing: 7) {
        ForEach(cards.indices, id: \.self) { i in
          Capsule().fill(evergreen.opacity(page == i ? 1 : 0.16)).frame(
            width: page == i ? 20 : 6, height: 6)
        }
      }
      if !note.isEmpty { Text(note).font(.footnote) }
      Button {
        if page < cards.count - 1 { withAnimation { page += 1 } } else { finish() }
      } label: {
        Text(page == cards.count - 1 ? "Let’s begin" : "Next")
          .foregroundStyle(.white)
      }.buttonStyle(.borderedProminent).tint(evergreen).controlSize(.large).buttonBorderShape(.capsule)
      Button("Continue with my choices") { finish() }.font(.footnote).opacity(
        page == cards.count - 1 ? 0 : 1
      ).disabled(page == cards.count - 1)
    }.disabled(busy).padding(24).background(paper).foregroundStyle(evergreen)
  }
  func finish() {
    busy = true
    Task {
      var denied = false
      if draft.voice {
        draft.voice = await Dictation.authorize()
        denied = !draft.voice
      }
      if draft.reminders == true {
        let ok =
          (try? await UNUserNotificationCenter.current().requestAuthorization(options: [
            .alert, .sound,
          ])) == true
        draft.reminders = ok
        denied = denied || !ok
      }
      if denied {
        busy = false
        note = "That’s okay. I’ve left unavailable options off. You can continue."
        return
      }
      if !draft.personal { draft.bpAgreement = false }
      if draft.onboarded {
        if draft.personal && !draft.agreed { draft.agree() }
      } else {
        draft.finishLaunch()
      }
      draft.launchComplete = true
      patient = draft
      busy = false
    }
  }
}
