import Foundation

struct CheckIn: Equatable {
  enum Kind: String {
    case evidence, lunch, recovery, movement, measure, arrange, review, mealResponse, receipt
  }
  let kind: Kind
  let message: String
  let action: String
  let source: String
}

extension Patient {
  // The fictional clinic dates stay fixed. Follow-up delays use elapsed wall time.
  func checkIn(at now: Date) -> CheckIn? {
    guard active, !quiet else { return nil }
    if sessionHeld && reviewSeen != true {
      return CheckIn(
        kind: .review, message: "I paused movement and saved a question for your GP.",
        action: "Review question", source: "Your activity feedback")
    }
    if let due = nextCheck, now < due { return nil }
    if let prompt = sarahPrompt { return prompt }
    if calendar, enabled.contains(.assistant), let booking, !booking.confirmed {
      return CheckIn(
        kind: .receipt, message: "Your break is still pending. Shall I check the receipt?",
        action: "Check receipt", source: "Demo calendar")
    }
    if !meal.isEmpty && enabled.contains(.food) {
      return CheckIn(
        kind: .mealResponse, message: "Did you get a chance to eat your \(meal.lowercased())?",
        action: "I ate it", source: "Lunch follow-up")
    }
    let remaining = priorities.filter { item in
      !(sessionHeld && item.module == .motion)
        && episodes.contains { $0.module == item.module && $0.version == plan && $0.result == nil }
    }
    guard let item = remaining.first else {
      if !question.isEmpty && reviewSeen != true {
        return CheckIn(
          kind: .review, message: "You have a question waiting for your next visit.",
          action: "Review question", source: "Visit preparation")
      }
      return nil
    }
    if lessBurden && item.module != .luma { return nil }
    switch item.module {
    case .food:
      if calendar && dailySignal == "lunch" {
        return CheckIn(
          kind: .lunch, message: "Your meeting runs until 1. Shall we move lunch to 1:30?",
          action: "Plan for 1:30", source: "Demo calendar · 11:30–13:00")
      }
      return CheckIn(
        kind: .lunch, message: "Want to plan a quick lunch before your day fills up?",
        action: "Choose lunch", source: "Your care plan")
    case .motion:
      return CheckIn(
        kind: .movement,
        message: step > 0
          ? "Shall we pick up where you left off?"
          : person == .emma
            ? "Have three minutes for your seated session?" : "Ready for your movement break?",
        action: step > 0 ? "Continue" : "Start", source: "Your care plan")
    case .luma:
      return CheckIn(
        kind: .recovery,
        message: calendar && dailySignal == "travel"
          ? "It’s a travel day. Want a quieter evening?" : "Would a moment to unwind help?",
        action: "Take a moment",
        source: calendar && dailySignal == "travel" ? "Demo calendar · Travel" : "Your care plan")
    case .health:
      if person == .sarah {
        return reviewSeen == true
          ? nil
          : CheckIn(
            kind: .review, message: "Anything about your medicines you’d like to ask your GP?",
            action: "Add a question", source: "Next review")
      }
      return CheckIn(
        kind: .measure, message: "Have a home reading to record?", action: "Log reading",
        source: "Your care plan")
    case .assistant:
      return CheckIn(
        kind: .arrange, message: "Shall we find time for a break?", action: "Find a time",
        source: "Your care plan")
    }
  }
}

extension Dialogue {
  mutating func respondToPrompt(_ words: String, patient p: inout Patient) -> Bool {
    guard topic == .today || topic == .chat, let prompt = p.checkIn(at: .now) else { return false }
    if ["later", "remind me later", "稍后", "等会"].contains(words) {
      p.nextCheck = Date().addingTimeInterval(900)
      response = "Let’s come back to this in 15 minutes."
      return true
    }
    if ["no thanks", "不用了", "skip today", "今天不用"].contains(words) {
      if prompt.action == "Review schedule" && words != "skip today" && words != "今天不用" {
        p.bpAgreement = false
        p.record("Declined MP-SAR-01")
        response = "Home collection is off."
        return true
      }
      if prompt.kind == .review {
        p.reviewSeen = true
      } else {
        p.nextCheck = Calendar.current.startOfDay(for: Date().addingTimeInterval(86400))
          .addingTimeInterval(9 * 3600)
      }
      response = "I’ll leave it here for today."
      return true
    }
    let another = ["another option", "换一个", "something else"].contains(words)
    guard
      ["yes", "sure", "okay", "ok", "好", "可以", "好的", prompt.action.lowercased()].contains(words)
        || (another && prompt.kind == .lunch)
    else { return false }
    switch prompt.kind {
    case .evidence:
      processEvidence(prompt.action.lowercased(), patient: &p)
    case .lunch:
      open(.food)
      if !another && p.calendar && p.dailySignal == "lunch" {
        p.lunchTime = "13:30"
        p.record("Lunch moved to 13:30 · personal plan only")
        response = "I’ve moved lunch to 1:30 in your plan."
      }
      if !p.allergyReviewed {
        pending = "allergy"
        response =
          (p.lunchTime != nil ? "Lunch is in your plan for 1:30. " : "")
          + "Have you reviewed allergies and dietary restrictions for the demo meals?"
      }
    case .mealResponse:
      open(.food)
      process("I ate it", patient: &p)
    case .receipt:
      open(.assistant)
      process("Check receipt", patient: &p)
    case .recovery: open(.luma)
    case .movement:
      open(.motion)
      if p.step == 0 {
        process("Start session", patient: &p)
      } else if p.activityPaused {
        process("Resume", patient: &p)
      }
    case .review:
      open(.visits)
      p.reviewSeen = true
      if p.question.isEmpty {
        editing = "question"
        response = "What would you like to ask?"
      }
    case .measure: open(.health)
    case .arrange: open(.assistant)
    }
    return true
  }
}
