import Foundation

enum Person: String, CaseIterable, Codable {
  case sarah = "Sarah"
  case daniel = "Daniel"
  case emma = "Emma"
  var code: String { String(rawValue.prefix(3)).uppercased() }
  var detail: String {
    switch self {
    case .daniel: "39 · Project manager"
    case .sarah: "43 · Travelling executive"
    case .emma: "47 · Accountant"
    }
  }
  var goal: String {
    switch self {
    case .daniel: "Have more energy for my family"
    case .sarah: "Make time to unwind when travelling"
    case .emma: "Feel confident with agreed movement"
    }
  }
  var barrier: String {
    switch self {
    case .daniel: "Meetings often run into lunch"
    case .sarah: "Travel and irregular sleep"
    case .emma: "Assessed knee limitation"
    }
  }
}

enum Support: String, CaseIterable, Codable, Identifiable {
  case health = "Health support"
  case food = "Nutrition"
  case motion = "Activity"
  case luma = "Luma"
  case assistant = "Personal assistant"
  var id: Self { self }
  var icon: String {
    switch self {
    case .health: "heart.text.square"
    case .food: "carrot"
    case .motion: "figure.walk"
    case .luma: "moon.stars"
    case .assistant: "calendar"
    }
  }
}

struct Reading: Identifiable, Codable, Equatable {
  var id = UUID()
  let systolic: Int, diastolic: Int
  let date: Date, home: Bool, method: String
  var display: String { "\(systolic)/\(diastolic) mmHg" }
}

struct Episode: Identifiable, Codable, Equatable {
  var id = UUID()
  let module: Support
  let version: Int
  let date: Date
  var goalIDs: [String]?
  var delivered = false
  var result: String?
}
struct Entry: Identifiable, Codable, Equatable {
  var id = UUID()
  let date: Date, title: String
}
struct Booking: Codable, Equatable {
  let id: UUID, version: Int, slot: String
  var confirmed = false
}

struct Patient: Codable, Equatable {
  var viewedEvidence: SarahStage?
  var readAloud: Bool?
  var launchComplete: Bool?
  var cloudDemo: Bool?
  var autoDemo: Bool?
  var sarahStage: SarahStage?
  var bpAgreement: Bool?
  var flaggedBP, supersededBP: Reading?
  var labTrace: LabTrace?
  var nextCheck: Date?
  var reviewSeen: Bool?
  var lunchTime: String?
  var reminders: Bool?
  var dailySignal: String?
  var conversation: [ConversationLine]?
  var person: Person
  var goal: String, barrier: String
  var onboarded = false, personal = false, voice = false, sharing = false, calendar = false,
    research = false
  var linked = false, paused = false, quiet = false
  var plan = 0, agreed = false, programme = 0
  var enabled = Set(Support.allCases), episodes = [Episode](), history = [Entry]()
  var readings = [Reading](), concern = "", question = "", context = "", adjustment = ""
  var allergyReviewed = false, meal = "", eaten = "", journal = "", lessBurden = false
  var step = 0, activityPaused = false, booking: Booking?, receipt = ""
  var calendarReceipts = [UUID: String]()
  var sharedBundles = [String]()
  var sessionHeld = false, shareStatus = "", attachments = [String]()
  static func clock(_ day: String) -> Date {
    ISO8601DateFormatter().date(from: day)!
  }
  var today: Date {
    if person == .sarah && plan > 0 { return stage.date }
    return Self.clock(
      plan == 2
        ? "2026-11-02T09:15:00+11:00"
        : plan == 1 ? "2026-10-05T09:15:00+11:00" : "2026-10-05T08:45:00+11:00")
  }
  init(_ person: Person) {
    self.person = person
    goal = person.goal
    barrier = person.barrier
    if person == .daniel {
      for (s, d, time, home) in [
        (144, 90, "2026-08-10T09:00:00+10:00", false),
        (146, 92, "2026-09-07T09:00:00+10:00", false), (132, 82, "2026-10-04T08:00:00+11:00", true),
      ] {
        readings.append(
          Reading(
            systolic: s, diastolic: d, date: Self.clock(time), home: home,
            method: home ? "Home cuff · patient reported" : "Method A · reviewed clinic fixture"))
      }
    }
  }
  var active: Bool { personal && agreed && !paused }
  mutating func submitCalendar(slot: String) {
    guard active, enabled.contains(.assistant), calendar, booking == nil else { return }
    let intent = Booking(id: UUID(), version: plan, slot: slot)
    calendarReceipts[intent.id] = slot
    booking = intent
    delivery(.assistant)
    record("Mock provider submitted · awaiting receipt")
  }
  mutating func reconcileCalendar() {
    guard active, calendar, let intent = booking, intent.version == plan, !intent.confirmed,
      calendarReceipts[intent.id] == intent.slot
    else { return }
    booking?.confirmed = true
    if meal.isEmpty { nextCheck = nil }
    delivery(.assistant, result: "Completed")
    record("Mock calendar receipt confirmed for " + intent.slot)
  }
  mutating func record(_ title: String) { history.insert(Entry(date: today, title: title), at: 0) }
  mutating func receivePlan() {
    guard plan < 2 else { return }
    if person == .sarah && plan == 1 && stage != .reviewed { return }
    plan += 1
    if person == .sarah {
      bpAgreement = nil
      clinicBP(plan == 1 ? 142 : 134, plan == 1 ? 90 : 84)
    }
    dailySignal = nil
    nextCheck = nil
    reviewSeen = nil
    lunchTime = nil
    agreed = false
    booking = nil
    meal = ""
    step = 0
    activityPaused = false
    sessionHeld = false
    adjustment = ""
    if person == .daniel {
      readings.append(
        Reading(
          systolic: plan == 1 ? 138 : 136, diastolic: plan == 1 ? 86 : 84, date: today, home: false,
          method: "Method A · reviewed clinic fixture"))
    }
    record("Received reviewed fixture plan v\(plan)")
  }
  mutating func agree() {
    guard personal, plan > 0, !agreed, !enabled.isEmpty else { return }
    agreed = true
    programme += 1
    for m in Support.allCases where enabled.contains(m) {
      episodes.append(
        Episode(
          module: m, version: plan, date: today, goalIDs: person == .sarah ? m.sarahGoals : nil))
    }
    record("Agreed to plan v\(plan) · programme \(programme)")
  }
  mutating func delivery(_ m: Support, result: String? = nil) {
    guard active, enabled.contains(m) else { return }
    if let i = episodes.lastIndex(where: {
      $0.module == m && $0.version == plan && $0.result == nil
    }) {
      episodes[i].delivered = true
      episodes[i].result = result
    } else {
      episodes.append(
        Episode(
          module: m, version: plan, date: today, goalIDs: person == .sarah ? m.sarahGoals : nil,
          delivered: true, result: result))
    }
  }
  mutating func revise(_ event: String) {
    context = event
    let lower = event.lowercased()
    if ["meeting", "late", "lunch", "会议", "加班"].contains(where: lower.contains) {
      adjustment = "Choose a ready-made lunch. Move the activity break to a later opening."
    } else if ["sleep", "stress", "tired", "累", "睡"].contains(where: lower.contains) {
      adjustment = "Keep one small task today and offer a private Luma check-in."
    } else {
      adjustment = "Keep the current schedule and bring this update to the next review."
    }
    programme += 1
    record("Confirmed schedule update · programme \(programme)")
  }
}

extension Date {
  var careDate: String {
    var style = Date.FormatStyle().day().month(.abbreviated).year()
    style.timeZone = TimeZone(identifier: "Australia/Sydney")!
    return formatted(style)
  }
}
