import Foundation

#if !STANDALONE
  import Testing
  @testable import Knomi1
  @MainActor @Test func sarahDemo() throws { try verifyJourney() }
#else
  @main struct Runner {
    static func main() throws {
      try verifyJourney()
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
