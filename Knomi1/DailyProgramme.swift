import Foundation

struct PlanItem: Identifiable {
  let module: Support
  let title: String
  let timing: String
  var id: Support { module }
}

struct ConversationLine: Codable, Equatable, Identifiable {
  var id = UUID()
  let fromPatient: Bool
  let text: String
}

private struct CalendarFixture {
  enum Kind { case meeting, travel }
  let kind: Kind
  let startMinute: Int
  let endMinute: Int

  static func events(for person: Person, visit: Int) -> [Self] {
    guard visit == 1 else { return [] }
    switch person {
    case .daniel: return [.init(kind: .meeting, startMinute: 690, endMinute: 780)]
    case .sarah: return [.init(kind: .travel, startMinute: 540, endMinute: 1050)]
    case .emma: return []
    }
  }
}

extension Patient {
  var priorities: [PlanItem] {
    var items: [PlanItem]
    switch person {
    case .daniel:
      items = [
        .init(module: .food, title: "Plan a workday lunch", timing: "Lunch break"),
        .init(module: .motion, title: "Take your movement break", timing: "After lunch"),
        .init(module: .health, title: "Log a home reading", timing: "At your agreed time"),
      ]
    case .sarah:
      items = [
        .init(module: .food, title: "Choose a travel lunch", timing: "Between commitments"),
        .init(module: .luma, title: "Protect a quiet moment", timing: "Evening"),
        .init(module: .health, title: "Review health evidence", timing: labNote),
        .init(module: .motion, title: "Try a movement break", timing: "Between commitments"),
        .init(module: .assistant, title: "Protect a break", timing: "When available"),
      ]
    case .emma:
      items = [
        .init(
          module: .motion,
          title: sessionHeld ? "Review session discomfort" : "Try the seated session",
          timing: sessionHeld ? "With your clinician" : "When comfortable"),
        .init(module: .luma, title: "Check in on confidence", timing: "After the session"),
        .init(
          module: .assistant, title: "Arrange a follow-up break", timing: "Next available opening"),
      ]
    }
    if (dailySignal == "lunch" && calendar) || adjustment.contains("ready-made lunch") {
      items = items.map { item in
        if item.module == .food {
          return .init(
            module: .food, title: "Choose a ready-made lunch",
            timing: lunchTime ?? "Next free break")
        }
        if item.module == .motion && person != .emma {
          return .init(module: .motion, title: item.title, timing: "Later opening")
        }
        return item
      }
    }
    if lessBurden || (dailySignal == "travel" && calendar) || adjustment.contains("one small task")
    {
      items.sort { $0.module == .luma && $1.module != .luma }
    }
    let chosen = items.filter { enabled.contains($0.module) }
    if !chosen.isEmpty { return chosen }
    return Support.allCases.filter(enabled.contains).map {
      .init(module: $0, title: $0.rawValue, timing: "At your agreed time")
    }

  }
  var eventKey: String {
    "\(plan)-\(calendar)-\(agreed)-\(personal)-\(paused)-\(quiet)-\(sessionHeld)-\(person.code)"
  }
  mutating func refreshProgramme() {
    guard onboarded else { return }
    if plan == 0 { receivePlan() }
    guard active, !quiet else { return }
    let signal: String?
    if sessionHeld {
      signal = "hold"
    } else if calendar {
      let events =
        person == .sarah && stage != .travel ? [] : CalendarFixture.events(for: person, visit: plan)
      if events.contains(where: {
        $0.kind == .meeting && $0.startMinute < 750 && $0.endMinute > 720
      }) {
        signal = "lunch"
      } else if events.contains(where: { $0.kind == .travel }) {
        signal = "travel"
      } else {
        signal = nil
      }
    } else {
      signal = nil
    }
    guard dailySignal != signal else { return }
    dailySignal = signal
    if let signal {
      programme += 1
      let reason =
        signal == "hold"
        ? "Activity held after reported discomfort"
        : signal == "lunch"
          ? "Demo calendar overlaps lunch · prepared another break"
          : "Demo travel day · prioritised recovery"
      record(reason)
    }
  }
}
