import Foundation

// Synthetic SAR-CARE-01 only. Each tick releases only that visit's evidence.
enum SarahStage: Int, Codable, CaseIterable {
  case first, travel, home1, home2, unclear, repeatBP, interim, checkpoint, sample, report,
    previsit, reviewed
  var date: Date {
    let times = [
      "10-05T09:15", "10-06T09:00", "10-08T08:00", "10-09T08:00", "10-10T08:00", "10-11T08:00",
      "10-19T09:15", "11-02T10:00", "12-21T09:00", "12-22T12:00", "12-28T08:45", "12-28T09:30",
    ]
    return Patient.clock("2026-" + times[rawValue] + ":00+11:00")
  }
  var label: String {
    [
      "5 Oct · Plan", "6 Oct · Travel", "8 Oct · Home", "9 Oct · Home", "10 Oct · Check",
      "11 Oct · Repeat", "19 Oct · GP", "2 Nov · Review", "21 Dec · Sample", "22 Dec · Report",
      "28 Dec · 08:45", "28 Dec · 09:30",
    ][rawValue]
  }
  var next: Self? { Self(rawValue: rawValue + 1) }
}
enum LabTrace: String, Codable {
  case pending = "HbA1c pending · GP team"
  case waiting = "Receipt unknown · Knomi to check"
  case received = "Delivered · awaiting clinic acceptance"
  case accepted = "Accepted · clinic to follow up"
}
extension Patient {
  var stage: SarahStage { sarahStage ?? (plan == 2 ? .reviewed : .first) }
  var homeSeries: [Reading] {
    readings.filter { $0.home && $0.method == "home-demo-A" && $0.date <= today }.sorted {
      $0.date < $1.date
    }
  }
  var homeChange: String {
    let rows = homeSeries
    guard let a = rows.first, let b = rows.last, rows.count > 1 else {
      return "Waiting for comparable readings"
    }
    return String(
      format: "%+d/%+d mmHg · %d comparable readings", b.systolic - a.systolic,
      b.diastolic - a.diastolic, rows.count)
  }
  var labNote: String {
    switch stage {
    case .reviewed: return (labTrace ?? .pending).rawValue
    case .previsit, .report: return "Report awaiting GP review · glucose still 6.1 mmol/L"
    case .sample: return "Sample collected · awaiting report"
    case .checkpoint: return "Labs aren’t due yet. No new request needed."
    case .interim: return "Interim review · clinic BP 138/86"
    default: return "Next GP review · 19 Oct"
    }
  }
  mutating func clinicBP(_ s: Int, _ d: Int) {
    readings.append(
      Reading(systolic: s, diastolic: d, date: today, home: false, method: "clinic-A"))
  }
  mutating func advanceSarah() {
    guard person == .sarah, plan == 1, let next = stage.next else { return }
    sarahStage = next
    nextCheck = nil
    switch next {
    case .interim: clinicBP(138, 86)
    case .reviewed: receivePlan()
    case .home1, .home2, .unclear, .repeatBP:
      guard active, bpAgreement == true, enabled.contains(.health) else {
        record("No active home measurement agreement")
        return
      }
      if next == .repeatBP && flaggedBP == nil { return }
      let pair =
        next == .home1
        ? (140, 88) : next == .home2 ? (138, 86) : next == .unclear ? (151, 96) : (136, 84)
      let row = Reading(
        systolic: pair.0, diastolic: pair.1, date: today, home: true, method: "home-demo-A")
      if next == .unclear {
        flaggedBP = row
        record("151/96 · unclear context · excluded · GP review open")
      } else {
        readings.append(row)
        record("Demo cuff · " + row.display)
      }
      delivery(.health, result: "Completed")
    default: break
    }
    record("Demo · " + next.label)
    refreshProgramme()
  }
  mutating func correctSarah() {
    guard person == .sarah,
      let i = readings.firstIndex(where: {
        $0.method == "home-demo-A" && $0.date == SarahStage.home2.date && $0.systolic == 138
      })
    else { return }
    supersededBP = readings[i]
    readings[i] = Reading(
      systolic: 139, diastolic: 87, date: SarahStage.home2.date, home: true, method: "home-demo-A")
    record("9 Oct · 138/86 superseded by 139/87")
  }
  var sarahPrompt: CheckIn? {
    guard person == .sarah, enabled.contains(.health) else { return nil }
    func prompt(_ message: String, _ action: String) -> CheckIn {
      .init(
        kind: .evidence, message: message, action: action, source: "Sarah · Demo · " + stage.label)
    }
    if viewedEvidence == stage && stage != .reviewed { return nil }
    switch stage {
    case .first, .travel:
      if bpAgreement == nil {
        return prompt("May I collect three morning readings from the demo cuff?", "Review schedule")
      }
    case .home1, .home2:
      if bpAgreement == true { return prompt("Your morning reading is saved.", "View trend") }
    case .unclear:
      if flaggedBP != nil {
        return prompt(
          "I kept 151/96 out of the trend. One repeat is scheduled for tomorrow. GP review stays open.",
          "View trend")
      }
    case .repeatBP:
      if homeSeries.count == 3 {
        return prompt(
          "Three comparable readings are ready. The flagged one stays separate.", "View trend")
      }
    case .reviewed:
      if labTrace == .waiting { return prompt(labNote, "Check delivery") }
      if (labTrace ?? .pending) == .pending && canFollowLab {
        return prompt(
          "HbA1c is still pending. Follow up on the existing request?", "Review follow-up")
      }
      return prompt(labNote, "View results")
    default: return prompt(labNote, "View results")
    }
    return nil
  }
}

extension Patient {
  var canFollowLab: Bool {
    person == .sarah && stage == .reviewed && active && linked && sharing
      && enabled.contains(.health)
  }
}
extension Dialogue {
  mutating func processEvidence(_ input: String, patient p: inout Patient) {
    guard p.person == .sarah else { return }
    switch input {
    case "stop measurements", "停止测量":
      p.bpAgreement = false
      p.record("MP-SAR-01 stopped")
      response = "Collection stopped. Previous readings are retained."
    case "review schedule", "测量计划":
      guard p.active, p.enabled.contains(.health), p.stage.rawValue < 2 else {
        response = "Schedule unavailable."
        return
      }
      pending = "schedule"
      response =
        "Demo cuff · 8–10 Oct, 7–10 am Sydney. Allow one repeat on 11 Oct if context is unclear?"
    case "review follow-up", "跟进化验":
      guard p.canFollowLab, p.labTrace == nil else {
        response = "Check your clinic link and sharing in Settings. No request sent."
        return
      }
      pending = "follow"
      response = "Ask the linked demo clinic about the existing HbA1c request only?"
    case "check delivery", "查看回执":
      guard p.canFollowLab, p.labTrace == .waiting else {
        response = "No receipt available."
        return
      }
      p.labTrace = .received
      p.record("Demo clinic receipt · HbA1c")
      open(.progress)
    default:
      p.viewedEvidence = p.stage
      open(.progress)
      home = input == "view trend" || input == "查看趋势"
    }
  }
}

extension Support {
  var sarahGoals: [String] {
    let keys: [String]
    switch self {
    case .food: keys = ["TG", "GLU", "WAIST"]
    case .assistant: keys = ["REC", "BUR", "A1C", "GLU"]
    case .luma: keys = ["REC", "BUR"]
    case .motion: keys = ["BP", "GLU", "WAIST"]
    case .health: keys = ["BP", "TG", "HDL", "GLU", "WAIST", "A1C"]
    }
    return keys.map { "G-SAR-" + $0 }
  }
  var goalCaption: String {
    switch self {
    case .food: "Triglycerides · glucose · waist"
    case .assistant: "Recovery · workload · lab follow-up"
    case .luma: "Recovery · workload"
    case .motion: "Blood pressure · glucose · waist"
    case .health: "Six clinical goals"
    }
  }
}

extension Patient {
  mutating func finishLaunch() {
    guard !onboarded else { return }
    onboarded = true
    if plan == 0 { receivePlan() }
    if personal { agree() }
    if person == .sarah { bpAgreement = active && bpAgreement == true }
    record("Initial preferences saved")
    refreshProgramme()
  }
  mutating func runDemoTick() {
    guard person == .sarah, active, !quiet, autoDemo != false,
      (nextCheck ?? .distantPast) <= Date(), !sessionHeld
    else { return }
    if labTrace == .waiting && canFollowLab {
      labTrace = .received
      record("Demo clinic receipt · HbA1c")
    } else if plan == 1 {
      advanceSarah()
    }
  }
}
