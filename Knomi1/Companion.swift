import SwiftUI

struct Companion: View {
  @Binding var p: Patient
  let leave: () -> Void
  @StateObject private var mic = Dictation()
  @StateObject private var reader = ReplyVoice()
  enum Page: Hashable { case twin, profile }
  @State private var page: Page?
  @State private var draft = ""
  @State private var answer = ""
  @State private var chatError = ""
  @State private var notice = ""
  @State private var waiting = false
  @State private var panel: Panel?
  @State private var flow = Dialogue()
  @FocusState private var typing: Bool
  @Environment(\.scenePhase) var phase
  enum Panel: String, Identifiable {
    case settings, history, plan, action
    var id: String { rawValue }
  }
  var idle: Bool {
    phase == .active && !reader.speaking && page == nil && panel == nil && !typing && draft.isEmpty
      && !mic.active && !waiting
      && p.active && !p.quiet
  }
  func prepareToNavigate() {
    mic.stop()
    typing = false
    notice = ""
    reader.stop()
  }
  func openPage(_ target: Page) {
    prepareToNavigate()
    page = target
  }
  func show(_ target: Panel) {
    prepareToNavigate()
    panel = target
  }
  func send() {
    let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !text.isEmpty && !waiting else { return }
    reader.stop()
    mic.stop()
    typing = false
    draft = ""
    notice = ""
    answer = ""
    chatError = ""
    let q = text.lowercased().trimmingCharacters(in: .punctuationCharacters)
    if ["profile", "my profile", "health profile", "档案", "健康档案", "我的档案", "个人资料", "病历", "我的病历", "my records"].contains(q) {
      openPage(.profile)
      return
    }
    if ["设置", "settings"].contains(q) {
      show(.settings)
      return
    }
    if ["我的健康", "健康数据", "数字孪生", "digital twin", "my health", "查看趋势", "趋势", "血压趋势"].contains(q) {
      openPage(.twin)
      return
    }
    if ["计划", "我的计划", "my plan", "my care", "show my plan"].contains(q) {
      show(.plan)
      return
    }
    if ["历史", "history", "聊天记录"].contains(q) {
      show(.history)
      return
    }
    if [
      "暂停支持", "pause support", "恢复支持", "resume support", "quiet", "静音", "恢复提醒", "unmute", "下一阶段",
      "next demo", "接受计划", "accept plan", "review follow-up", "跟进化验", "连接诊所", "connect clinic",
      "停止测量", "stop measurements",
    ].contains(q) || q.range(of: #"\d{2,3}(/| over )\d{2,3}"#, options: .regularExpression) != nil {
      flow = Dialogue()
      flow.measured = p.today
      flow.send(q == "接受计划" ? "accept plan" : q, patient: &p)
      if !flow.pending.isEmpty || !flow.editing.isEmpty {
        show(.action)
      } else {
        answer = flow.response.isEmpty ? "✓" : flow.response
      }
      return
    }
    var log = p.conversation ?? []
    log.append(.init(fromPatient: true, text: text))
    waiting = true
    var snapshot = p
    snapshot.conversation = log
    Task {
      defer { waiting = false }
      do {
        let result = try await LocalChat.reply(snapshot)
        guard p.person == snapshot.person else { return }
        answer = result
        var history = p.conversation ?? []
        history.append(.init(fromPatient:true,text:text))
        history.append(.init(fromPatient:false,text:result))
        p.conversation = history
      } catch {
        switch (error as? URLError)?.code {
        case .unsupportedURL: chatError = "This demo needs the Mac simulator for chat."
        case .cannotConnectToHost: chatError = "Knomi is offline. Run the app again in Xcode."
        case .resourceUnavailable: chatError = "I’m still getting ready. Please try again shortly."
        case .timedOut: chatError = "That took too long. Your message is still here."
        default: chatError = "I couldn’t reply just now. Your message is still here."
        }
        draft = text
      }
    }
  }
  var body: some View {
    VStack(spacing: 16) {
      HStack {
        Button {
          show(.settings)
        } label: {
          Image(systemName: "gearshape").frame(width: 44, height: 44)
        }.accessibilityLabel("Settings")
        Spacer()
        Button {
          openPage(.twin)
        } label: {
          Label("Digital Twin", systemImage: "figure.stand").font(.subheadline.weight(.medium))
            .padding(.horizontal, 15).frame(height: 44).background(
              .white.opacity(0.8), in: Capsule())
        }
        Spacer()
        Button {
          openPage(.profile)
        } label: {
          Image(systemName: "person.crop.circle").frame(width: 44, height: 44)
        }.accessibilityLabel("Health profile")
      }.font(.title2)
      GeometryReader { proxy in
        ScrollView {
          VStack(spacing: 16) {
            Menu {
              Button("My care") { show(.plan) }
              Button("History") { show(.history) }
            } label: {
              KnomiBloom(listening: mic.active || waiting || reader.speaking).frame(
                height: answer.isEmpty ? 174 : 100)
            }
            .accessibilityLabel("Care plan and conversations")
            if waiting { ProgressView() }
            if !answer.isEmpty {
              Text(answer).font(.title3).multilineTextAlignment(.center).fixedSize(
                horizontal: false, vertical: true
              ).textSelection(.enabled)
              Button {
                if reader.speaking {
                  reader.stop()
                } else {
                  mic.stop()
                  reader.play(answer)
                }
              } label: {
                Image(systemName: reader.speaking ? "stop.fill" : "speaker.wave.2.fill").frame(
                  width: 44, height: 44
                ).background(.white, in: Circle())
              }.accessibilityLabel(reader.speaking ? "Stop reading" : "Read aloud")
            }
          }.frame(maxWidth: .infinity).frame(minHeight: proxy.size.height)
        }.scrollBounceBehavior(.basedOnSize)
      }
      if !notice.isEmpty {
        HStack {
          Button {
            if p.stage == .travel {
              draft = "Help me unwind after travel."
              notice = ""
              send()
            } else {
              if p.agreed { openPage(.twin) } else { show(.plan) }
            }
          } label: {
            Label(notice, systemImage: "bell.badge").lineLimit(2)
          }
          Spacer()
          Button {
            notice = ""
            p.nextCheck = Date().addingTimeInterval(900)
          } label: {
            Image(systemName: "xmark.circle.fill")
          }.accessibilityLabel("Later")
        }.padding().background(.white, in: RoundedRectangle(cornerRadius: 24))
      }
      if !chatError.isEmpty && !waiting { Text(chatError).font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center) }
      if !mic.status.isEmpty { Text(mic.status).lineLimit(2).font(.caption) }
      HStack {
        if p.voice {
          Button {
            if mic.active {
              mic.stop()
            } else {
              reader.stop()
              Task {
                await mic.start(onFinal: {
                  draft = $0
                  send()
                }) { draft = $0 }
              }
            }
          } label: {
            Image(systemName: mic.active ? "stop.fill" : "mic.fill").frame(width: 40, height: 44)
          }.accessibilityLabel("Voice")
        }
        TextField("Message Knomi", text: $draft, axis: .vertical).focused($typing).lineLimit(1...2)
        Button(action: send) { Image(systemName: "arrow.up.circle.fill").font(.largeTitle) }
          .accessibilityLabel("Send").disabled(draft.isEmpty)
      }.disabled(waiting).padding(12).background(.white, in: Capsule()).shadow(
        color: evergreen.opacity(0.07), radius: 18, y: 6)
    }.padding(22).foregroundStyle(evergreen).background(paper)
      .navigationDestination(item: $page) { destination in
        switch destination {
        case .twin: Twin(p: p)
        case .profile: Profile(p: $p, leave: leave)
        }
      }
      .onChange(of: answer) { _, value in
        if p.readAloud == true && !p.quiet && phase == .active && panel == nil && page == nil
          && !mic.active
        {
          reader.play(value)
        }
      }
      .sheet(item: $panel) { item in
        NavigationStack {
          Group {
            switch item {
            case .settings: Preferences(p: $p, leave: leave)
            case .history:
              ScrollView {
                LazyVStack(spacing: 16) {
                  ForEach(p.conversation ?? []) { line in
                    Text(line.text).padding(12).background(
                      line.fromPatient ? evergreen : .white, in: RoundedRectangle(cornerRadius: 20)
                    ).foregroundStyle(line.fromPatient ? Color.white : evergreen).frame(
                      maxWidth: .infinity, alignment: line.fromPatient ? .trailing : .leading)
                  }
                }.padding()
              }.defaultScrollAnchor(.bottom).background(paper)
            case .plan:
              VStack(spacing: 28) {
                Text(p.goal).font(.title2).lineLimit(2).multilineTextAlignment(.center)
                if p.person == .sarah {
                  SarahResults(patient: p)
                } else {
                  Text("GP demo · v" + String(p.plan))
                }
                if !p.agreed {
                  Button("Accept plan & support") {
                    p.personal = true
                    p.agree()
                    p.refreshProgramme()
                    panel = nil
                  }.buttonStyle(.borderedProminent)
                }
                Button("Prepare for a visit") {
                  flow = Dialogue(topic: .visits)
                  panel = .action
                }
              }.padding().frame(maxWidth: .infinity, maxHeight: .infinity).background(paper)
            case .action: Conversation(p: $p, topic: flow.topic, leave: leave, initial: flow)
            }
          }.toolbar {
            ToolbarItem(placement: .confirmationAction) { Button("Done") { panel = nil } }
          }
        }.tint(evergreen)
      }
      .task(id: idle) {
        guard idle else { return }
        while !Task.isCancelled {
          do { try await Task.sleep(for: .seconds(25)) } catch { return }
          guard idle, !Task.isCancelled else { return }
          if let due = p.nextCheck, due > Date() { continue }
          let before = p.stage
          p.runDemoTick()
          if !p.agreed {
            notice = "Your updated plan is ready."
            return
          }
          guard p.person == .sarah, p.stage != before else { continue }
          switch p.stage {
          case .travel: notice = "Sarah, take a moment to unwind?"
          case .unclear:
            if p.flaggedBP != nil { notice = "Sarah, shall we try that reading again tomorrow?" }
          case .report: notice = "Your report is here. I’ll wait for your GP’s review."
          default: continue
          }
          let current = notice
          try? await Task.sleep(for: .seconds(7))
          if notice == current { notice = "" }
        }
      }
      .onChange(of: idle) { _, ok in if !ok { notice = "" } }
      .onChange(of: phase) { _, s in
        if s != .active {
          mic.stop()
          reader.stop()
        }
      }
      .onDisappear {
        mic.stop()
        reader.stop()
      }
  }
}
