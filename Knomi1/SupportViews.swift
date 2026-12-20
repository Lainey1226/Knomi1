import Charts
import SwiftUI

struct Conversation: View {
  @Binding var p: Patient
  let leave: () -> Void
  @State private var flow: Dialogue
  @Environment(\.scenePhase) private var scenePhase
  @State private var draft = ""
  @StateObject private var dictation = Dictation()
  @FocusState private var typing: Bool
  var canAdvance: Bool {
    p.person == .sarah && p.active && p.autoDemo != false && !p.quiet && scenePhase == .active
      && flow.topic == .today && !typing && draft.isEmpty && !dictation.active && !flow.settings && !flow.profileOpen
      && !flow.showArchive && flow.pending.isEmpty && flow.editing.isEmpty
      && (p.plan == 1 || p.labTrace == .waiting)
  }
  init(
    p: Binding<Patient>, topic: Topic = .today, leave: @escaping () -> Void = {},
    initial: Dialogue? = nil
  ) {
    _p = p
    self.leave = leave
    var start = Dialogue(topic: topic)
    start.measured = p.wrappedValue.today
    start.snapshot = p.wrappedValue.sharedBundles.last ?? ""
    _flow = State(initialValue: initial ?? start)
  }
  func send(_ text: String) {
    dictation.stop()
    typing = false
    var patient = p
    withAnimation(.easeInOut(duration: 0.25)) {
      flow.send(text, patient: &patient)
      if patient.plan != p.plan { flow.measured = patient.today }
      p = patient
      draft = ""
    }
    if flow.switchPerson { leave() }
  }
  func choice(_ label: String, _ command: String? = nil) -> some View {
    Button(label) { send(command ?? label) }.buttonStyle(.bordered).buttonBorderShape(.capsule)
  }
  var space: Topic {
    switch flow.topic {
    case .progress, .history: .progress
    case .plan, .visits, .summary: .plan
    default: .today
    }
  }
  func spaceButton(_ destination: Topic, _ name: String, _ symbol: String) -> some View {
    Button {
      dictation.stop()
      typing = false
      withAnimation { flow.open(destination) }
    } label: {
      VStack(spacing: 5) {
        Image(systemName: symbol).font(.title3)
        Text(name).font(.caption.weight(.medium))
      }.foregroundStyle(space == destination ? evergreen : Color.secondary)
        .frame(maxWidth: .infinity, minHeight: 52).contentShape(Rectangle())
    }
  }
  @ViewBuilder func greeting(_ now: Date) -> some View {
    if !p.personal {
      title("What’s on your mind?")
    } else if !p.agreed {
      title("Your care plan is ready, " + p.person.rawValue + ".")
      choice("Review plan")
    } else if !p.active {
      title("Support paused")
      choice(p.paused ? "Resume support" : "Settings")
    } else if p.person == .sarah, let event = p.checkIn(at: now), event.kind == .evidence,
      ["View trend", "View results"].contains(event.action)
    {
      Pulse(p: p)
    } else if let prompt = p.checkIn(at: now) {
      if prompt.kind != .evidence { Text(prompt.source).font(.caption).foregroundStyle(.secondary) }
      title(prompt.message)
      Button(prompt.action) { send(prompt.action) }.buttonStyle(.borderedProminent).controlSize(
        .large
      ).buttonBorderShape(.capsule)
      HStack(spacing: 20) {
        if prompt.kind == .lunch { Button("Another option") { send("Another option") } }
        if prompt.kind != .review { Button("Later") { send("Later") } }
        Button("No thanks") { send("No thanks") }
      }.font(.subheadline)
    } else if let due = p.nextCheck, due > now {
      title(flow.response.isEmpty ? "We’ll catch up later." : flow.response)
      Text("Next check-in " + due.formatted(date: .abbreviated, time: .shortened)).font(.caption)
    } else if flow.response.isEmpty {
      title("What’s on your mind?")
      if p.quiet { choice("Unmute") }

    }
  }
  var body: some View {
    VStack(spacing: 8) {
      HStack {
        Button {
          flow.open(p.onboarded ? .today : .setup)
        } label: {
          Brand()
        }
        Spacer()
        if p.person == .sarah {
          Label(
            "Demo · " + p.stage.label, systemImage: p.autoDemo == false ? "pause.circle" : "clock"
          ).font(.caption2)
        }
        if p.onboarded {
          Button {
            flow.showArchive = true
          } label: {
            Image(systemName: "clock.arrow.circlepath").frame(width: 44, height: 44)
          }.accessibilityLabel("Conversation history")
        }
        Button {
          dictation.stop()
          flow.profileOpen = true
        } label: {
          Image(systemName: "person.crop.circle").font(.title2).frame(width: 44, height: 44)
        }.accessibilityLabel("Health profile")
      }.padding(.horizontal, 22)
      ScrollView {
        VStack(spacing: 18) {
          if flow.topic == .chat || flow.topic == .today || flow.topic == .setup {
            KnomiBloom(listening: dictation.active).frame(height: 150)
          } else if flow.topic != .progress && flow.topic != .plan {
            Image(systemName: flow.topic.symbol).font(.system(size: 46, weight: .light))
              .foregroundStyle(evergreen)
              .frame(width: 116, height: 116).background(.white.opacity(0.66), in: Circle())
              .overlay { Circle().stroke(evergreen.opacity(0.14)).padding(-10) }.padding(14)
          }
          if !flow.lastMessage.isEmpty {
            Text(flow.lastMessage).padding().background(
              .white, in: RoundedRectangle(cornerRadius: 22))
          }
          if !flow.response.isEmpty
            && !(flow.topic == .today && p.nextCheck != nil && flow.pending.isEmpty)
          {
            Text(flow.response).font(.title3).foregroundStyle(evergreen)
          }
          if !flow.pending.isEmpty {
            if flow.pending == "reading" {
              DatePicker("Measured", selection: $flow.measured, in: ...p.today).labelsHidden()
                .onChange(of: flow.measured) {
                  if let reading = flow.reading {
                    flow.reading = Reading(
                      systolic: reading.systolic, diastolic: reading.diastolic, date: flow.measured,
                      home: true, method: reading.method)
                  }
                }
            }
            if flow.pending == "share" {
              Text("Send to demo clinic?").bold()
              Text(flow.snapshot).font(.callout)
            }
            HStack {
              choice("Cancel")
              choice("Confirm")
            }
          } else if !flow.editing.isEmpty {
            choice("Cancel")
          } else {
            focus
          }
        }.multilineTextAlignment(.center).padding(.horizontal, 22).padding(.vertical, 26).frame(
          maxWidth: .infinity)
      }.scrollDismissesKeyboard(.interactively)
      if p.onboarded && !typing && flow.pending.isEmpty && flow.editing.isEmpty {
        HStack {
          spaceButton(.today, "Knomi", "waveform")
          spaceButton(.progress, "My Health", "heart")
          spaceButton(.plan, "My Care", "calendar")
        }
      }
      if !dictation.status.isEmpty {
        Text(dictation.status).font(.caption).foregroundStyle(.secondary)
      }
      HStack(spacing: 10) {
        if p.voice {
          Button {
            if dictation.active {
              dictation.stop()
            } else {
              Task {
                await dictation.start(onFinal: { words in
                  let command = words.lowercased().trimmingCharacters(
                    in: .punctuationCharacters.union(.whitespacesAndNewlines))
                  if flow.pending.isEmpty && flow.editing.isEmpty
                    && [
                      "my health", "my care", "my plan", "show my plan", "home readings",
                      "clinic readings", "today", "我的健康", "我的照护", "我的计划", "今天", "查看趋势",
                    ].contains(command)
                  {
                    send(command)
                    draft = ""
                  }
                }) { draft = $0 }
              }
            }
          } label: {
            Image(systemName: dictation.active ? "stop.fill" : "mic.fill").frame(
              width: 38, height: 44)
          }
          .accessibilityLabel(dictation.active ? "Stop listening" : "Dictate message")
        }
        TextField("Message Knomi", text: $draft, axis: .vertical).focused($typing).lineLimit(1...4)
        Button {
          dictation.stop()
          send(draft)
          draft = ""
          typing = false
        } label: {
          Image(systemName: "arrow.up.circle.fill").font(.title).frame(minWidth: 44, minHeight: 44)
        }
        .accessibilityLabel("Send").disabled(
          draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
      }.padding(.horizontal, 12).padding(.vertical, 4).background(.white, in: Capsule()).padding()
    }.background(
      LinearGradient(
        colors: [paper, Color.mint.opacity(0.14), paper], startPoint: .top, endPoint: .bottom)
    )
    .navigationBarTitleDisplayMode(.inline)
    .sheet(isPresented: $flow.showArchive) {
      NavigationStack {
        ScrollView {
          VStack(spacing: 16) {
            ForEach(p.conversation ?? []) { line in
              Text(line.text).padding(14).background(
                line.fromPatient ? evergreen : Color.white, in: RoundedRectangle(cornerRadius: 20)
              ).foregroundStyle(line.fromPatient ? .white : evergreen).frame(
                maxWidth: .infinity, alignment: line.fromPatient ? .trailing : .leading)
            }
          }.padding()
        }.background(paper).navigationTitle("Conversation").toolbar {
          Button("Done") { flow.showArchive = false }
        }
      }
    }
    .navigationDestination(isPresented: $flow.profileOpen) {
      Profile(p: $p, leave: leave)
    }
    .sheet(isPresented: $flow.settings, onDismiss: { flow.importReport = false }) {
      NavigationStack {
        Preferences(p: $p, leave: leave, startImport: flow.importReport).toolbar {
          Button("Done") { flow.settings = false }
        }
      }
    }
    .task(id: p.booking?.id) {
      guard p.booking?.confirmed == false else { return }
      do { try await Task.sleep(for: .seconds(2)) } catch { return }
      guard !Task.isCancelled, p.calendar, p.active else { return }
      p.reconcileCalendar()
      if p.booking?.confirmed == true && flow.topic == .today && flow.pending.isEmpty {
        flow.response = "Your break is booked."
      }
    }
    .task(id: canAdvance) {
      guard canAdvance else { return }
      while !Task.isCancelled {
        do { try await Task.sleep(for: .seconds(25)) } catch { return }
        guard canAdvance && !Task.isCancelled else { return }
        p.runDemoTick()
        flow.measured = p.today
      }
    }
    .onChange(of: p.voice) { _, allowed in if !allowed { dictation.stop() } }
    .onChange(of: flow.settings || flow.profileOpen) { _, show in if show { dictation.stop() } }
    .onChange(of: p.plan) { _, _ in
      flow.measured = p.today
      flow.open(.plan)
    }
    .onChange(of: scenePhase) { _, phase in
      if phase == .background { dictation.stop() }
      if phase == .active, let due = p.nextCheck, due <= Date(), p.checkIn(at: .now) != nil,
        flow.editing.isEmpty, flow.pending.isEmpty, draft.isEmpty, !flow.settings && !flow.profileOpen
      {
        flow.open(.today)
      }
    }
    .onDisappear { dictation.stop() }
  }
  func title(_ value: String) -> some View {
    Text(value).font(.system(.title, design: .serif)).foregroundStyle(evergreen)
  }
  @ViewBuilder var focus: some View {
    if let module = flow.topic.module, !p.active || !p.enabled.contains(module) {
      title("Support is paused")
      choice("My plan")
    } else {
      switch flow.topic {
      case .setup:
        title("What matters to you?")
        choice(p.goal, "continue")
        if !p.calendar { choice("Enable calendar") }
        Button("Sign out", action: leave)
      case .today, .chat:
        if flow.response.isEmpty || flow.topic == .today {
          TimelineView(.periodic(from: .now, by: 10)) { context in greeting(context.date) }
        }
      case .plan:
        title(p.goal)
        if p.person == .sarah {
          SarahResults(patient: p)
        } else {
          Text("Dr Priya · Demo v" + String(p.plan)).font(.caption)
        }
        if !p.agreed { choice("Accept plan") }
        Button {
          flow.open(.visits)
        } label: {
          Label("Prepare for a visit", systemImage: "stethoscope")
        }
        if p.agreed { careProgress }
      case .health:
        title("Home blood pressure")
        Text("Enter a reading like 128/82").foregroundStyle(.secondary)
        HStack {
          choice("Skip measurement")
          choice("GP question")
        }
      case .food:
        title(p.meal.isEmpty ? "What’s for lunch?" : p.meal)
        if !p.allergyReviewed {
          choice("Check restrictions", "allergy")
        } else if p.meal.isEmpty {
          HStack {
            choice(p.person == .sarah ? "Travel box" : "Packed bowl")
            choice("Takeaway")
          }
        } else {
          HStack {
            choice("I ate it")
            choice("Decline")
          }
        }
      case .motion:
        if p.sessionHeld {
          title("On hold for review")
          choice("Visit")
        } else if p.step == 0 {
          title(p.person == .emma ? "Seated session" : "Movement break")
          Text(p.person == .emma ? "3 min · chair · indoors" : "5 min · clear space")
          Text("Stop if uncomfortable.").font(.caption)
          choice("Start session")
        } else {
          ProgressView(value: Double(p.step), total: 3).padding(.horizontal)
          title(
            p.activityPaused
              ? "Paused"
              : p.step == 1
                ? (p.person == .emma ? "Take your seat" : "Find a clear space")
                : p.step == 2 ? "Follow your agreed movement" : "How did it feel?")
          if p.activityPaused {
            choice("Resume")
          } else if p.step < 3 {
            HStack {
              choice("Pause")
              choice("Next")
            }
          } else {
            HStack {
              choice("Comfortable")
              choice("Tiring")
            }
          }
          HStack {
            choice("Stop")
            choice("Discomfort")
          }
        }
      case .luma:
        title("What can wait until tomorrow?")
        HStack {
          choice("Journal")
          choice("I tried it")
        }
        if !p.journal.isEmpty { choice("Read journal") }
        choice(p.lessBurden ? "Restore schedule" : "Simplify today")
      case .assistant:
        if let booking = p.booking {
          title(booking.slot)
          if booking.confirmed {
            Text("Confirmed · " + booking.id.uuidString.prefix(8))
          } else {
            choice("Check receipt")
          }
        } else {
          title("Find a moment")
          if p.calendar {
            HStack {
              ForEach(["12:30", "15:00", "17:30"], id: \.self) { time in
                choice(time, "Book " + time)
              }
            }
          } else {
            choice("Enable calendar")
          }
        }
      case .progress: progress
      case .history:
        title("Care timeline")
        TabView {
          ForEach(p.history) { event in
            VStack {
              Text(event.date.careDate).font(.caption)
              Text(event.title)
            }.padding(.bottom, 24)
          }
        }
        .tabViewStyle(.page).indexViewStyle(.page(backgroundDisplayMode: .always)).frame(
          height: 180)
      case .visits:
        title("Your next visit")
        if !p.shareStatus.isEmpty { Text(p.shareStatus) }
        if !p.question.isEmpty { Text(p.question).font(.callout) }
        if !p.concern.isEmpty { Text(p.concern).font(.callout) }
        HStack {
          choice("Question")
          choice("Concern")
        }
        Text("Include in summary").font(.caption)
        HStack {
          scope("Goal", "target", $flow.includeGoal)
          scope("Blood pressure", "heart", $flow.includeBP)
          scope("Visit notes", "note.text", $flow.includeQuestions)
          scope("Participation", "figure.walk", $flow.includeResponses)
        }
        choice("Review summary")
        if p.linked && p.sharing { choice("Export") }
        if !p.sharedBundles.isEmpty { choice("Delivered summary") }
        Button("Back to my care") { flow.open(.plan) }
      case .summary:
        title("Visit summary")
        Text(flow.snapshot)
        Button("Back to visit") { flow.open(.visits) }
        ShareLink(item: flow.snapshot) { Label("Export", systemImage: "square.and.arrow.up") }
      }
    }
  }
  func scope(_ name: String, _ symbol: String, _ binding: Binding<Bool>) -> some View {
    Button {
      binding.wrappedValue.toggle()
    } label: {
      Image(systemName: symbol).frame(width: 44, height: 44).foregroundStyle(
        binding.wrappedValue ? .white : evergreen
      ).background(binding.wrappedValue ? evergreen : .white, in: Circle())
    }.accessibilityLabel(name).accessibilityValue(binding.wrappedValue ? "Included" : "Excluded")
  }
  var careProgress: some View {
    let current = p.episodes.filter { $0.version == p.plan }
    let done = current.filter { $0.result == "Completed" }.count
    let delivered = current.filter(\.delivered).count
    let unknown = current.filter { $0.delivered && $0.result == nil }.count
    return VStack(spacing: 18) {
      ZStack {
        Circle().stroke(.white, lineWidth: 10)
        Circle().trim(from: 0, to: CGFloat(done) / CGFloat(max(1, current.count))).stroke(
          evergreen, style: StrokeStyle(lineWidth: 10, lineCap: .round)
        ).rotationEffect(.degrees(-90))
        VStack {
          title("\(done) / \(current.count)")
          Text("Completed").font(.caption)
        }
      }.frame(width: 128, height: 128)
      Text("\(delivered) delivered · \(unknown) awaiting feedback").font(.caption)
    }
  }
  var progress: some View {
    let rows =
      p.person == .sarah && flow.home
      ? p.homeSeries : p.readings.filter { $0.home == flow.home }.sorted { $0.date < $1.date }
    return VStack(spacing: 18) {
      if p.person == .sarah { SarahResults(patient: p) }
      title("Blood pressure")
      Picker("Readings", selection: $flow.home) {
        Text("Home").tag(true)
        Text("Clinic").tag(false)
      }.pickerStyle(.segmented)
      if p.person == .sarah && flow.home {
        if rows.count > 1 { Text(p.homeChange).font(.caption) }
        if let flag = p.flaggedBP {
          Label(
            flag.display + " · unclear context, excluded · GP review open",
            systemImage: "exclamationmark.circle"
          ).font(.caption)
        }
        if let old = p.supersededBP {
          Text("9 Oct · " + old.display + " superseded").font(.caption)
        }
        let manual = p.readings.filter { $0.home && $0.method != "home-demo-A" }
        if !manual.isEmpty {
          DisclosureGroup("Other methods · " + String(manual.count)) {
            ForEach(manual) { row in
              Text(row.display + " · " + row.date.careDate + " · separate method").font(.caption)
            }
          }
        }
      }
      if rows.isEmpty {
        Text("No comparable readings yet")
      } else {
        if p.person != .sarah, rows.count > 1, let latest = rows.last,
          latest.method == rows[rows.count - 2].method
        {
          let previous = rows[rows.count - 2]
          Text(
            String(
              format: "%+d/%+d mmHg since previous", latest.systolic - previous.systolic,
              latest.diastolic - previous.diastolic)
          ).font(.caption)
        }
        Chart(rows) { row in
          LineMark(
            x: .value("Date", row.date), y: .value("Pressure", row.systolic),
            series: .value("Type", "Systolic")
          ).symbol(.circle).foregroundStyle(evergreen)
          LineMark(
            x: .value("Date", row.date), y: .value("Pressure", row.diastolic),
            series: .value("Type", "Diastolic")
          ).symbol(.circle).foregroundStyle(.orange)
        }.frame(height: 125)
        TabView {
          ForEach(rows.reversed()) { row in
            VStack {
              Text(row.display).bold()
              Text(row.date.careDate + " · " + row.method).font(.caption)
            }.padding(.bottom, 26)
          }
        }.tabViewStyle(.page).indexViewStyle(.page(backgroundDisplayMode: .always)).frame(
          height: 98)
      }
      HStack {
        choice("Log BP")
        choice("History")
      }
    }
  }
}
#if DEBUG
  #Preview("Coordinator") { NavigationStack { PreviewScreen(.context) }.tint(evergreen) }
  #Preview("Health support") { NavigationStack { PreviewScreen(.health) }.tint(evergreen) }
  #Preview("Nutrition") { NavigationStack { PreviewScreen(.food) }.tint(evergreen) }
  #Preview("Activity") { NavigationStack { PreviewScreen(.activity) }.tint(evergreen) }
  #Preview("Luma") { NavigationStack { PreviewScreen(.luma) }.tint(evergreen) }
  #Preview("Personal assistant") { NavigationStack { PreviewScreen(.assistant) }.tint(evergreen) }
#endif
