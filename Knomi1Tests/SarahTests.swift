import Foundation

#if !STANDALONE
  import Testing
  @testable import Knomi1
  @MainActor @Test func sarahDemo() throws { try verifyJourney(); try verifyEvidence() }
#else
  @main struct Runner {
    static func main() throws {
      try verifyJourney()
      try verifyEvidence()
      print("Sarah journey and regression checks passed")
    }
  }
#endif

@MainActor private func verifyJourney() throws {
  var first = Patient(.sarah)
  first.receivePlan()
  first.personal = true
  first.bpAgreement = true
  first.finishLaunch()
  first.finishLaunch()
  precondition(first.active && first.episodes.count == 5)
  first.paused = true
  first.runDemoTick()
  precondition(first.stage == .first)
  first.paused = false
  first.runDemoTick()
  first.runDemoTick()
  precondition(first.homeSeries.count == 1)
  first.bpAgreement = false
  first.runDemoTick()
  precondition(first.homeSeries.count == 1)
  first.autoDemo = false
  first.runDemoTick()
  precondition(first.stage == .home2)
  var optOut = Patient(.sarah)
  optOut.finishLaunch()
  optOut.runDemoTick()
  precondition(!optOut.active && optOut.stage == .first && optOut.checkIn(at: .now) == nil)
  var p = Patient(.sarah)
  var d = Dialogue(topic: .setup)
  func say(_ input: String) { d.send(input, patient: &p) }
  say("continue")
  precondition(p.plan == 1 && !p.active)
  say("Accept plan")
  say("Confirm")
  precondition(p.active && p.bpAgreement == nil)
  var declined = p
  for _ in 0..<5 { declined.advanceSarah() }
  precondition(declined.homeSeries.isEmpty && declined.flaggedBP == nil)
  say("Review schedule")
  say("Confirm")
  precondition(p.bpAgreement == true)
  for _ in 0..<4 { say("Next demo") }
  precondition(p.flaggedBP?.systolic == 151 && p.homeSeries.count == 2)
  say("Next demo")
  precondition(p.homeChange.hasPrefix("-4/-4") && p.homeSeries.count == 3)
  p.correctSarah()
  p.correctSarah()
  precondition(p.homeSeries[1].diastolic == 87 && p.supersededBP?.diastolic == 86)
  for _ in 0..<5 { say("Next demo") }
  precondition(p.stage == .previsit && p.plan == 1 && p.labNote.contains("6.1"))
  say("Next demo")
  precondition(p.plan == 2 && !p.active && p.readings.last?.systolic == 134)
  say("Accept plan")
  say("Confirm")
  p.linked = true
  p.sharing = true
  say("Review follow-up")
  p.sharing = false
  say("Confirm")
  precondition(p.labTrace == nil)
  p.sharing = true
  say("Review follow-up")
  say("Confirm")
  precondition(p.labTrace == .waiting)
  say("Check delivery")
  precondition(p.labTrace == .received)
  let restored = try JSONDecoder().decode(Patient.self, from: JSONEncoder().encode(p))
  precondition(restored == p)
  for person in [Person.daniel, .emma] {
    var other = Patient(person)
    other.receivePlan()
    other.advanceSarah()
    precondition(other.plan == 1 && other.sarahPrompt == nil)
    other.receivePlan()
    precondition(other.plan == 2)
  }
}


@MainActor private func verifyEvidence() throws {
  var p = Patient(.sarah)
  p.receivePlan()
  p.personal = true
  p.agree()
  p.bpAgreement = true
  for _ in 0..<5 { p.advanceSarah() }
  let originals = try DemoEvidence.rows(for: p)
  precondition(originals.contains { $0.status == "excluded" })
  let old = p.homeSeries[1]
  p.correctSarah()
  let corrected = try DemoEvidence.rows(for: p)
  let lineage = corrected.filter { $0.observation_id == old.id.uuidString }
  precondition(lineage.map(\.revision) == [1, 2])
  precondition(lineage[0].components["diastolic"] == 86 && lineage[1].components["diastolic"] == 87)
  precondition(lineage[0].source_event_id != lineage[1].source_event_id)
  let knownBeforeCorrection = DemoEvidence.reviewed(at: SarahStage.home2.date, from: corrected)
  precondition(knownBeforeCorrection.contains { $0.observation_id == old.id.uuidString && $0.revision == 1 })
  let knownAfterCorrection = DemoEvidence.reviewed(at: p.today, from: corrected)
  precondition(knownAfterCorrection.contains { $0.observation_id == old.id.uuidString && $0.revision == 2 })
  precondition(!knownAfterCorrection.contains { $0.status == "excluded" })
  while p.stage != .previsit { p.advanceSarah() }
  let before = try DemoEvidence.rows(for: p)
  precondition(!before.contains { $0.source_event_id == "glucose-final" })
  let pre = DemoEvidence.resultRows(for: p)
  precondition(pre.first { $0[0] == "Fasting glucose" }?[2] == "")
  p.advanceSarah()
  let after = try DemoEvidence.rows(for: p)
  let historical = DemoEvidence.reviewed(at: SarahStage.previsit.date, from: after)
  precondition(!historical.contains { $0.source_event_id == "glucose-final" })
  precondition(after.contains { $0.source_event_id == "glucose-final" && $0.components["value"] == 6.3 })
  precondition(!after.contains { $0.source_event_id == "HbA1c-final" })
  let final = DemoEvidence.resultRows(for: p)
  precondition(final.first { $0[0] == "Clinic BP" }?[1] == "142/90")
  precondition(final.first { $0[0] == "Clinic BP" }?[2] == "134/84")
  precondition(final.first { $0[0] == "HbA1c" }?[2] == "Pending")
  precondition(final.first { $0[0] == "Fasting glucose" }?[2] == "6.3")
  let restored = try JSONDecoder().decode(Patient.self, from: JSONEncoder().encode(p))
  let replay = try DemoEvidence.rows(for: restored)
  precondition(after == replay)
  let payload = try DemoEvidence.requestBody(for: p)
  precondition(payload["p_patient"] as? String == "SAR")
  let encoded = payload["p_rows"] as! [[String: Any]]
  precondition(encoded.allSatisfy { $0["owner_id"] == nil && $0["recorded_at"] == nil })
  var daniel = Patient(.daniel)
  let danBefore = try DemoEvidence.rows(for: daniel)
  precondition(danBefore.count == 3 && danBefore.filter { $0.status == "patient_reported" }.count == 1)
  daniel.receivePlan()
  let danAfter = try DemoEvidence.rows(for: daniel)
  let danHistorical = DemoEvidence.reviewed(at: Patient.clock("2026-10-05T08:45:00+11:00"), from: danAfter)
  precondition(danHistorical.count == 2 && danHistorical.allSatisfy { $0.setting == "clinic" })
  print("Evidence: revision lineage, exclusion, cutoff, final fixtures, pending HbA1c, idempotent serialization and Daniel regression passed")
}
