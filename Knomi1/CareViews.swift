import SwiftUI
import UniformTypeIdentifiers
import UserNotifications

struct Profile: View {
  @Binding var p: Patient
  let leave: () -> Void
  private enum Card: String {
    case trends = "Health trends"
    case plan = "My care plan"
    case records = "Medical records"
  }
  @State private var expanded: Card?
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  var body: some View {
    ScrollView {
      VStack(spacing: 16) {
        VStack(spacing: 8) {
          Text(String(p.person.rawValue.prefix(1)))
            .font(.system(size: 38, design: .serif))
            .frame(width: 82, height: 82)
            .background(
              LinearGradient(
                colors: [Color(red: 0.81, green: 0.91, blue: 0.85), .white],
                startPoint: .topLeading, endPoint: .bottomTrailing), in: Circle())
          Text(p.person.rawValue).font(.system(.largeTitle, design: .serif))
          Text(p.person.detail + " · Demo").font(.subheadline).foregroundStyle(
            evergreen.opacity(0.77))
        }.padding(.vertical, 24)
        card(.trends, "waveform.path.ecg", Color(red: 0.86, green: 0.94, blue: 0.91)) {
          BloodPressureTrend(p: p)
          NavigationLink("Explore Digital Twin") { Twin(p: p) }
            .font(.subheadline.weight(.medium)).frame(minHeight: 44)
        }
        card(.plan, "heart.text.square", Color(red: 0.98, green: 0.91, blue: 0.84)) {
          Text(p.goal.isEmpty ? "What matters to you?" : p.goal)
            .font(.system(.title3, design: .serif)).multilineTextAlignment(.center).lineLimit(2)
          if p.person == .sarah && p.plan > 0 {
            SarahResults(patient: p)
          }
          NavigationLink("Goal & daily routine") {
            Form {
              Section("My goal") { TextField("Your personal goal", text: $p.goal, axis: .vertical) }
              Section("What gets in the way") {
                TextField("Daily challenges", text: $p.barrier, axis: .vertical)
              }
            }.navigationTitle("Goal & routine")
          }.font(.subheadline.weight(.medium)).frame(minHeight: 44)
        }
        card(.records, "folder", Color(red: 0.88, green: 0.92, blue: 0.96)) {
          Text(p.person == .sarah ? "Metabolic syndrome" : "Cardiometabolic risk")
            .font(.system(.title3, design: .serif))
          if !p.attachments.isEmpty {
            Text("\(p.attachments.count) awaiting review").font(.subheadline)
          }
          NavigationLink("View history") { RecordTimeline(p: p) }
            .font(.subheadline.weight(.medium)).frame(minHeight: 44)
        }
      }.padding(.horizontal, 20).padding(.bottom, 36)
    }.background(paper).foregroundStyle(evergreen)
      .navigationTitle("Profile").navigationBarTitleDisplayMode(.inline)
  }

  private func card<Content: View>(
    _ card: Card, _ icon: String, _ tint: Color,
    @ViewBuilder content: () -> Content
  ) -> some View {
    let open = expanded == card
    return VStack(spacing: 0) {
      Button {
        withAnimation(reduceMotion ? nil : .smooth(duration: 0.32)) {
          expanded = open ? nil : card
        }
      } label: {
        HStack(spacing: 14) {
          Image(systemName: icon).font(.title3).frame(width: 46, height: 46)
            .background(tint, in: Circle()).accessibilityHidden(true)
          Text(card.rawValue).font(.system(.headline, design: .rounded).weight(.medium))
            .multilineTextAlignment(.leading)
          Spacer(minLength: 4)
          Image(systemName: "chevron.down").font(.footnote.weight(.medium))
            .rotationEffect(.degrees(open ? 180 : 0)).accessibilityHidden(true)
        }.padding(18).contentShape(Rectangle())
      }.buttonStyle(.plain).accessibilityValue(open ? "Expanded" : "Collapsed")
      if open {
        VStack(spacing: 14) { content() }
          .padding(.horizontal, 18).padding(.bottom, 14)
          .frame(maxWidth: .infinity).transition(.opacity)
      }
    }.background(.white, in: RoundedRectangle(cornerRadius: 30, style: .continuous))
      .clipShape(RoundedRectangle(cornerRadius: 30, style: .continuous))
      .shadow(color: evergreen.opacity(0.045), radius: 14, y: 6)
  }
}

struct RecordTimeline: View {
  let p: Patient
  var body: some View {
    List {
      if !p.question.isEmpty || !p.concern.isEmpty {
        Section("For my next visit") {
          if !p.question.isEmpty { Text(p.question) }
          if !p.concern.isEmpty { Text(p.concern) }
        }
      }
      if !p.attachments.isEmpty {
        Section("Reports awaiting review") {
          ForEach(p.attachments, id: \.self) { name in Label(name, systemImage: "doc.text") }
        }
      }
      Section("Blood pressure") {
        ForEach(p.readings.sorted { $0.date > $1.date }) { r in
          LabeledContent(r.display, value: (r.home ? "Home · " : "Clinic · ") + r.date.careDate)
        }
        if let flag = p.flaggedBP {
          Label(flag.display + " · excluded, review open", systemImage: "exclamationmark.circle")
        }
      }
      Section("Care history") {
        ForEach(p.history) { event in
          VStack(alignment: .leading) {
            Text(event.title)
            Text(event.date.careDate).font(.caption).foregroundStyle(.secondary)
          }
        }
      }
    }.navigationTitle("Records")
  }
}
struct Preferences: View {
  @Binding var p: Patient
  let leave: () -> Void
  @State private var link = ""
  @State private var message = ""
  @State private var importing = false
  @State private var denied = false
  var startImport = false
  var body: some View {
    Form {
      Section("Voice") {
        Toggle(
          "Read replies aloud",
          isOn: Binding(get: { p.readAloud == true }, set: { p.readAloud = $0 }))
        Text("You can stop or replay any reply. Quiet mode pauses automatic reading.").font(
          .caption)
      }
      Section("Your permissions") {
        Toggle(
          "Sync demo data & chat to Supabase",
          isOn: Binding(get: { p.cloudDemo == true }, set: { p.cloudDemo = $0 }))
        if p.cloudDemo == true {
          Text(CloudStore.statusText(p.person.code)).font(.caption)
        }
        if p.person == .sarah && p.stage.rawValue < 2 && p.active {
          Toggle(
            "Demo cuff · 8–10 Oct, 7–10 am Sydney, one repeat 11 Oct",
            isOn: Binding(get: { p.bpAgreement == true }, set: { p.bpAgreement = $0 }))
        }
        Toggle("Personal support", isOn: $p.personal)
        Toggle(
          "On-device voice input",
          isOn: Binding(
            get: { p.voice },
            set: { on in
              if !on {
                p.voice = false
                return
              }
              Task {
                let allowed = await Dictation.authorize()
                p.voice = allowed
                if !allowed { message = "Allow microphone and speech recognition in iOS Settings." }
              }
            }))
        Toggle("Share a preview with my clinic", isOn: $p.sharing)
        Toggle("Demo calendar availability", isOn: $p.calendar)
        Toggle("Research participation", isOn: $p.research)
      }
      Section("Clinic connection") {
        if p.linked {
          Label("Linked to demo clinic", systemImage: "checkmark.seal")
          Button("Disconnect") {
            p.linked = false
            message = ""
          }
        } else {
          TextField("Invitation code", text: $link).textInputAutocapitalization(.characters)
          Text("Demo invitation for this profile: CARE-" + p.person.code).font(.footnote)
          Button("Check invitation") {
            p.linked =
              link.uppercased().trimmingCharacters(in: .whitespacesAndNewlines) == "CARE-"
              + p.person.code
            message =
              p.linked ? "Invitation verified." : "This invitation does not match your profile."
          }
        }
        if !message.isEmpty { Text(message).font(.footnote) }
      }
      Section("Baseline documents") {
        ForEach(p.attachments, id: \.self) { Text($0) }
        Button("Add a synthetic report") { importing = true }
        Text("Local attachment. Contents await professional review.").font(.footnote)
      }
      if p.onboarded {
        Section("Programme preferences") {
          Toggle(
            "Follow-up notifications",
            isOn: Binding(
              get: { p.reminders == true },
              set: { on in
                if !on {
                  p.reminders = false
                  Reminders.cancel()
                  return
                }
                Task {
                  let allowed =
                    (try? await UNUserNotificationCenter.current().requestAuthorization(options: [
                      .alert, .sound,
                    ])) == true
                  p.reminders = allowed
                  denied = !allowed
                }
              }))
          if denied { Text("Allow notifications in iOS Settings for reminders outside Knomi.") }
          Toggle("Pause daily support", isOn: $p.paused)
          Toggle("Quiet mode · silence check-in prompts", isOn: $p.quiet)
        }
      }
      Section("Plan preferences") {
        if p.agreed {
          Button("Withdraw agreement") {
            p.bpAgreement = nil
            p.agreed = false
            p.booking = nil
            p.step = 0
            p.record("Withdrew programme agreement")
          }
        }
        Toggle("Simplify today", isOn: $p.lessBurden)
      }
      Section("Demo controls") {
        if p.person == .sarah {
          Toggle(
            "Auto-play on Home · 25s per event",
            isOn: Binding(get: { p.autoDemo != false }, set: { p.autoDemo = $0 }))
          if let next = p.stage.next { Button("Next · " + next.label) { p.advanceSarah() } }
          if p.homeSeries.contains(where: { $0.date == SarahStage.home2.date && $0.systolic == 138 }
          ) {
            Button("Simulate correction · 9 Oct") { p.correctSarah() }
          }
          if p.labTrace == .received && p.canFollowLab {
            Button("Simulate clinic acceptance") {
              p.labTrace = .accepted
              p.record("Clinic accepted follow-up · result pending")
            }
          }
        }
        if p.plan == 1 && p.person != .sarah {
          Button("Load reviewed second visit") { p.receivePlan() }
        }
        if p.shareStatus.contains("pending") && p.linked && p.sharing {
          Button("Simulate nurse acceptance") {
            p.shareStatus = "Emily accepted · review outstanding"
            p.record(p.shareStatus)
          }
        }
      }
      Button("Review welcome choices") { p.launchComplete = false }
      Button("Sign out", action: leave)
    }.navigationTitle("Settings")
      .onAppear { if startImport { importing = true } }
      .fileImporter(isPresented: $importing, allowedContentTypes: [.pdf, .plainText, .image]) {
        result in
        do {
          let src = try result.get()
          let access = src.startAccessingSecurityScopedResource()
          defer { if access { src.stopAccessingSecurityScopedResource() } }
          let directory = URL.documentsDirectory.appending(path: p.person.code)
          try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
          let name = src.lastPathComponent
          guard !p.attachments.contains(name) else {
            message = "A report with that name is already attached."
            return
          }
          try FileManager.default.copyItem(at: src, to: directory.appending(path: name))
          p.attachments.append(name)
          p.record("Attached a baseline report")
        } catch { message = error.localizedDescription }
      }
  }
}
#if DEBUG
  #Preview("First-time setup") { NavigationStack { PreviewScreen(.setup) }.tint(evergreen) }
  #Preview("Plan") { NavigationStack { PreviewScreen(.plan) }.tint(evergreen) }
  #Preview("Progress") { NavigationStack { PreviewScreen(.progress) }.tint(evergreen) }
  #Preview("Visit preparation") { NavigationStack { PreviewScreen(.visits) }.tint(evergreen) }
  #Preview("Delivered summary") { NavigationStack { PreviewScreen(.delivered) }.tint(evergreen) }
  #Preview("Profile") { NavigationStack { PreviewScreen(.profile) }.tint(evergreen) }
#endif
