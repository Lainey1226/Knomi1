import SwiftUI

let evergreen = Color(red: 0.08, green: 0.32, blue: 0.26)
let paper = Color(red: 0.97, green: 0.97, blue: 0.94)

struct ContentView: View {
  @State private var owner: UUID?
  @State private var restoring = true
  @State private var logoutError = false
  @State private var person = Person.sarah
  var body: some View {
    Group {
      if restoring {
        ProgressView().task {
          if let id = try? await CloudStore.session().user.id {
            #if DEBUG
              person =
                Person(
                  rawValue: UserDefaults.standard.string(forKey: "knomi.demo." + id.uuidString)
                    ?? "") ?? .sarah
            #endif
            owner = id
          }
          restoring = false
        }
      } else if let owner {
        Workspace(owner: owner, person: person) {
          do {
            try CloudStore.signOut()
            Reminders.cancel()
            self.owner = nil
            person = .sarah
          } catch { logoutError = true }
        }.id(Workspace.key(owner, person))
      } else {
        EmailLogin(person: $person) { id in
          #if DEBUG
            UserDefaults.standard.set(person.rawValue, forKey: "knomi.demo." + id.uuidString)
          #endif
          owner = id
        }
      }
    }.tint(evergreen).preferredColorScheme(.light)
      .alert("Couldn’t sign out. Please try again.", isPresented: $logoutError) { Button("OK") {} }
  }
}
struct EmailLogin: View {
  @Binding var person: Person
  let signedIn: (UUID) -> Void
  @State private var email = ""
  @State private var password = ""
  @State private var creating = false
  @State private var busy = false
  @State private var note = ""
  private var address: String { email.trimmingCharacters(in: .whitespacesAndNewlines) }
  private var valid: Bool {
    address.contains("@") && !password.isEmpty && (!creating || password.count >= 8)
  }

  var body: some View {
    GeometryReader { geometry in
      ScrollView {
        VStack(spacing: 18) {
          Brand().padding(.bottom, 24)
          Text(creating ? "Create your account" : "Welcome to Knomi")
            .font(.system(.title, design: .serif)).multilineTextAlignment(.center)
          TextField("Email", text: $email).keyboardType(.emailAddress).textContentType(.username)
            .textInputAutocapitalization(.never).autocorrectionDisabled()
            .padding(18).background(.white, in: Capsule())
          SecureField(creating ? "Password · 8+ characters" : "Password", text: $password)
            .textContentType(creating ? .newPassword : .password)
            .padding(18).background(.white, in: Capsule()).onSubmit(submit)
          #if DEBUG
            Picker("Demo profile", selection: $person) {
              ForEach(Person.allCases, id: \.self) { Text("Demo · " + $0.rawValue).tag($0) }
            }.pickerStyle(.menu)
          #endif
          if !note.isEmpty { Text(note).font(.subheadline).multilineTextAlignment(.center) }
          Button(action: submit) {
            Group {
              if busy {
                ProgressView().tint(.white)
              } else {
                Text(creating ? "Create account" : "Sign in").foregroundStyle(.white)
              }
            }.frame(maxWidth: .infinity).padding(.vertical, 6)
          }.buttonStyle(.borderedProminent).controlSize(.large).buttonBorderShape(.capsule)
            .disabled(!valid)
          Button(creating ? "Back to sign in" : "Create account") {
            creating.toggle()
            password = ""
            note = ""
          }.font(.subheadline)
        }.disabled(busy).padding(28).frame(maxWidth: 460).frame(
          maxWidth: .infinity, minHeight: geometry.size.height)
      }.scrollBounceBehavior(.basedOnSize)
    }.background(paper).foregroundStyle(evergreen)
  }
  private func submit() {
    guard valid, !busy else { return }
    busy = true
    note = ""
    Task {
      defer { busy = false }
      do {
        if creating {
          _ = try await CloudStore.request(
            "/auth/v1/signup", ["email": address, "password": password])
          password = ""
          creating = false
          note = "Check your email for a confirmation link, then sign in."
        } else {
          let id = try await CloudStore.signIn(email: address, password: password)
          password = ""
          signedIn(id)
        }
      } catch let error as URLError where error.code == .userAuthenticationRequired {
        note =
          creating
          ? "Please check your email and password."
          : "Check your sign-in details and confirm your email."
      } catch {
        note = "Couldn’t connect to Knomi. Please try again."
      }
    }
  }
}
struct Brand: View {
  var body: some View {
    Label("knomi", systemImage: "leaf.fill").font(
      .system(size: 25, weight: .semibold, design: .rounded)
    ).foregroundStyle(evergreen)
  }
}
struct Workspace: View {
  @State private var patient: Patient

  @State private var notificationError = false
  let leave: () -> Void
  let owner: UUID
  static func key(_ owner: UUID, _ person: Person) -> String {
    "knomi.care." + owner.uuidString + "." + person.code
  }
  static func initialPatient(_ data: Data?, person: Person) -> Patient {
    var value =
      data.flatMap { try? JSONDecoder().decode(Patient.self, from: $0) } ?? Patient(person)
    #if DEBUG
      value.launchComplete = false
    #endif
    return value
  }
  init(owner: UUID, person: Person, leave: @escaping () -> Void) {
    self.owner = owner
    let data = UserDefaults.standard.data(forKey: Self.key(owner, person))
    _patient = State(initialValue: Self.initialPatient(data, person: person))
    self.leave = leave
  }
  var body: some View {

    NavigationStack {
      if patient.launchComplete == true {
        Companion(p: $patient, leave: leave)
      } else {
        FirstLaunch(patient: $patient, leave: leave)
      }
    }
    .tint(evergreen).preferredColorScheme(.light)
    .task(id: patient) {
      if patient.launchComplete == true { await CloudStore.sync(patient, owner: owner) }
    }
    .task(id: patient) {
      guard patient.launchComplete == true else { return }
      do { try await Reminders.update(patient) } catch {
        if !Task.isCancelled { notificationError = true }
      }
    }
    .alert(
      "Couldn’t schedule the reminder. Your check-in will appear in Knomi.",
      isPresented: $notificationError
    ) { Button("OK") {} }
    .onChange(of: patient) { _, value in
      if let data = try? JSONEncoder().encode(value) {
        UserDefaults.standard.set(
          data, forKey: Self.key(owner, value.person))
      }
    }
    .onChange(
      of: patient.eventKey + String(patient.onboarded) + String(patient.launchComplete == true),
      initial: true
    ) {
      if patient.launchComplete == true { patient.refreshProgramme() }
    }
  }
}

#if DEBUG
  #Preview("All screens") { PreviewGallery() }
  #Preview("Travel") { NavigationStack { PreviewScreen(.travel) }.tint(evergreen) }
  #Preview("Activity hold") { NavigationStack { PreviewScreen(.held) }.tint(evergreen) }
  #Preview("Follow-up") { NavigationStack { PreviewScreen(.followUp) }.tint(evergreen) }
  #Preview("Lunch") { NavigationStack { PreviewScreen(.today) }.tint(evergreen) }
  #Preview("Welcome") { NavigationStack { PreviewScreen(.welcome) }.tint(evergreen) }
#endif
