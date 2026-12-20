import UserNotifications

@MainActor
enum Reminders {
  static let identifier = "knomi.next"
  static func cancel() {
    let center = UNUserNotificationCenter.current()
    center.removePendingNotificationRequests(withIdentifiers: [identifier])
    center.removeDeliveredNotifications(withIdentifiers: [identifier])
  }
  static func update(_ patient: Patient) async throws {
    cancel()
    guard patient.reminders == true, let date = patient.nextCheck, date.timeIntervalSinceNow > 1,
      patient.checkIn(at: date) != nil
    else { return }
    let content = UNMutableNotificationContent()
    content.title = "Knomi"
    content.body = "Ready to check in?"
    let trigger = UNTimeIntervalNotificationTrigger(
      timeInterval: max(1, date.timeIntervalSinceNow), repeats: false)
    try Task.checkCancellation()
    try await UNUserNotificationCenter.current().add(
      UNNotificationRequest(identifier: identifier, content: content, trigger: trigger))
  }
}
