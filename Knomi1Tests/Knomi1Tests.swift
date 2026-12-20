import Foundation
import Testing
@testable import Knomi1

@MainActor struct Knomi1Tests {
  @Test func launchChoicesSurviveRestart() throws {
    var p = Patient(.sarah)
    p.launchComplete = true
    p.onboarded = true
    p.readAloud = true
    p.research = false
    let restored = Workspace.initialPatient(try JSONEncoder().encode(p), person: .sarah)
    #if DEBUG
    #expect(restored.launchComplete == false)
    #else
    #expect(restored.launchComplete == true)
    #endif
    #expect(restored.readAloud == true)
    #expect(!restored.research)
    #expect(restored.onboarded)
  }

  @Test func accountAndPersonaIsolation() {
    let id = UUID()
    #expect(Workspace.key(id, .sarah) != Workspace.key(UUID(), .sarah))
    #expect(Workspace.key(id, .sarah) != Workspace.key(id, .daniel))
    #expect(Workspace.initialPatient(nil, person: .sarah).launchComplete != true)
  }
}
