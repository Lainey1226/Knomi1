#if DEBUG
  import SwiftUI

  enum PreviewPage: String, CaseIterable, Identifiable {
    case welcome = "Welcome"
    case setup = "First-time setup"
    case today = "Knomi · Chat"
    case followUp = "Lunch follow-up"
    case quality = "Sarah · Flagged BP"
    case repeatBP = "Sarah · Home trend"
    case report = "Sarah · Awaiting review"
    case finalReview = "Sarah · New plan"
    case travel = "Travel day"
    case held = "Activity on hold"
    case plan = "Care plan"
    case sarahPlan = "Sarah’s plan"
    case emmaPlan = "Emma’s plan"
    case context = "Coordinator"
    case health = "Health support"
    case food = "Nutrition"
    case activity = "Activity"
    case luma = "Luma"
    case assistant = "Personal assistant"
    case progress = "Digital twin"
    case visits = "Visit preparation"
    case delivered = "Delivered summary"
    case profile = "My profile"
    case settings = "Settings"
    case voice = "Voice input"
    var id: Self { self }
    var symbol: String {
      switch self {
      case .activity: "figure.walk"
      case .emmaPlan, .sarahPlan, .plan: "calendar.circle"
      case .profile, .setup, .welcome: "person.circle"
      case .voice, .context: "waveform"
      case .delivered: "envelope"
      default: Topic(rawValue: rawValue.lowercased())?.symbol ?? "heart"
      }
    }
  }

  struct PreviewGallery: View {
    var body: some View {
      NavigationStack {
        ScrollView {
          LazyVGrid(columns: [GridItem(.adaptive(minimum: 135))], spacing: 14) {
            ForEach([
              PreviewPage.setup, .today, .progress, .travel, .quality, .finalReview, .profile,
              .settings,
            ]) { page in
              NavigationLink {
                PreviewScreen(page)
              } label: {
                VStack(spacing: 12) {
                  Image(systemName: page.symbol).font(.title)
                  Text(page.rawValue).font(.subheadline)
                }.frame(maxWidth: .infinity, minHeight: 112).background(
                  .white, in: RoundedRectangle(cornerRadius: 24))
              }
            }
          }.padding()
        }.background(paper).navigationTitle("Knomi screens")
      }.tint(evergreen)
    }
  }

  struct PreviewScreen: View {
    let page: PreviewPage
    @State private var patient: Patient
    @State private var text = ""
    init(_ page: PreviewPage) {
      self.page = page
      let milestones: [PreviewPage: SarahStage] = [
        .travel: .travel, .quality: .unclear, .repeatBP: .repeatBP, .report: .report,
        .finalReview: .reviewed,
      ]
      var sample = Patient(
        page == .held || page == .activity || page == .emmaPlan
          ? .emma
          : milestones[page] != nil || page == .today || page == .progress || page == .luma
            || page == .sarahPlan ? .sarah : .daniel)
      if page != .setup {
        sample.onboarded = true
        sample.personal = true
        sample.voice = true
        sample.calendar = true
        sample.linked = true
        sample.sharing = true
        sample.receivePlan()
        if page != .plan { sample.agree() }
        sample.allergyReviewed = true
        sample.question = "How should I prepare for my next review?"
        sample.delivery(.health, result: "Completed")
        sample.delivery(.food)
        if page == .delivered {
          sample.shareStatus = "Received by demo clinic · staff acceptance pending"
          sample.sharedBundles = [
            "Daniel · Synthetic visit summary\nHome BP: 132/82 mmHg · 4 Oct 2026\nQuestion: "
              + sample.question
          ]
        }
      }
      if page == .followUp {
        sample.meal = "Packed grain bowl"
        sample.nextCheck = Date.distantPast
      }
      if page == .held {
        sample.sessionHeld = true
        sample.question = "Please review my discomfort during activity."
      }
      if let target = milestones[page] {
        sample.bpAgreement = true
        for _ in 0..<target.rawValue { sample.advanceSarah() }
      }
      sample.refreshProgramme()
      _patient = State(initialValue: sample)
    }
    @ViewBuilder var body: some View {
      switch page {
      case .welcome:
        ContentView().defaultAppStorage(UserDefaults(suiteName: "knomi.canvas.welcome")!)
      case .setup: FirstLaunch(patient: $patient, leave: {})
      case .today: Companion(p: $patient, leave: {})
      case .progress: Twin(p: patient)
      case .settings: Preferences(p: $patient, leave: {})
      case .profile: Profile(p: $patient, leave: {})
      default: Conversation(p: $patient, topic: topic)
      }
    }
    private var topic: Topic {
      switch page {
      case .plan, .sarahPlan, .emmaPlan, .finalReview: .plan
      case .setup: .setup
      case .quality, .report, .today, .held, .followUp, .travel: .today
      case .health: .health
      case .food: .food
      case .activity: .motion
      case .luma: .luma
      case .assistant: .assistant
      case .progress, .repeatBP: .progress
      case .visits: .visits
      case .delivered: .summary
      default: .chat
      }
    }
  }
#endif
