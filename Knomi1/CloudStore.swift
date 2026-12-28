import Foundation
import Security

// Synthetic profiles only. No privileged key, raw audio, documents or private journal.
@MainActor enum CloudStore {
  static let base = "https://cklibkagqvodljbmralx.supabase.co"
  static let key = "sb_publishable_jUX8vMojazlLdW5wrjEgoQ_JDLq19Lc"
  static func statusText(_ code: String) -> String {
    UserDefaults.standard.string(forKey: "cloud." + code) ?? "Local only"
  }
  struct Session: Codable {
    struct User: Codable { let id: UUID }
    let user: User
    let access_token: String
    let refresh_token: String
    let expires_at: Double
  }
  private enum EvidenceRPCError: Error { case migrationMissing }
  static func request(_ path: String, _ object: Any, _ jwt: String? = nil) async throws -> Data {
    var r = URLRequest(url: URL(string: base + path)!)
    r.httpMethod = "POST"
    r.timeoutInterval = 20
    r.cachePolicy = .reloadIgnoringLocalCacheData
    r.setValue(key, forHTTPHeaderField: "apikey")
    r.setValue("application/json", forHTTPHeaderField: "Content-Type")
    if let jwt {
      r.setValue("Bearer " + jwt, forHTTPHeaderField: "Authorization")
      r.setValue("resolution=merge-duplicates,return=minimal", forHTTPHeaderField: "Prefer")
    }
    r.httpBody = try JSONSerialization.data(withJSONObject: object)
    let (data, resp) = try await client.data(for: r)
    if let http = resp as? HTTPURLResponse, [400, 401, 403, 422].contains(http.statusCode),
      path.hasPrefix("/auth/")
    {
      throw URLError(.userAuthenticationRequired)
    }
    if path == "/rest/v1/rpc/knomi_demo_record_evidence",
      let http = resp as? HTTPURLResponse, http.statusCode == 404,
      let error = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
      error["code"] as? String == "PGRST202" {
      throw EvidenceRPCError.migrationMissing
    }
    guard let http = resp as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
      throw URLError(.badServerResponse)
    }
    return data
  }
  private static let client = URLSession(configuration: .ephemeral)
  private static var query: [String: Any] {
    [
      kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: base,
      kSecAttrAccount as String: "knomi.active",
    ]
  }
  private static func savedSession() throws -> Session {
    var item: CFTypeRef?
    var read = query
    read[kSecReturnData as String] = true
    guard SecItemCopyMatching(read as CFDictionary, &item) == errSecSuccess,
      let bytes = item as? Data
    else { throw URLError(.userAuthenticationRequired) }
    return try JSONDecoder().decode(Session.self, from: bytes)
  }
  private static func save(_ session: Session) throws {
    let fields: [String: Any] = [
      kSecValueData as String: try JSONEncoder().encode(session),
      kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly,
    ]
    var status = SecItemUpdate(query as CFDictionary, fields as CFDictionary)
    if status == errSecItemNotFound {
      status = SecItemAdd(query.merging(fields) { _, new in new } as CFDictionary, nil)
    }
    guard status == errSecSuccess else { throw URLError(.cannotWriteToFile) }
  }
  static func signIn(email: String, password: String) async throws -> UUID {
    let data = try await request(
      "/auth/v1/token?grant_type=password", ["email": email, "password": password])
    let session = try JSONDecoder().decode(Session.self, from: data)
    try save(session)
    return session.user.id
  }
  private static var refresh: Task<Session, Error>?
  static func session() async throws -> Session {
    let current = try savedSession()
    if current.expires_at > Date().timeIntervalSince1970 + 60 { return current }
    if let refresh { return try await refresh.value }
    let work = Task {
      let data = try await request(
        "/auth/v1/token?grant_type=refresh_token",
        ["refresh_token": current.refresh_token])
      let next = try JSONDecoder().decode(Session.self, from: data)
      try Task.checkCancellation()
      guard next.user.id == current.user.id,
        try savedSession().refresh_token == current.refresh_token
      else { throw URLError(.userAuthenticationRequired) }
      try save(next)
      return next
    }
    refresh = work
    defer { refresh = nil }
    return try await work.value
  }
  static func signOut() throws {
    refresh?.cancel()
    let old = try? savedSession()
    let result = SecItemDelete(query as CFDictionary)
    guard result == errSecSuccess || result == errSecItemNotFound else {
      throw URLError(.cannotWriteToFile)
    }
    if let old {
      Task {
        _ = try? await request(
          "/auth/v1/logout?scope=local", [:] as [String: String], old.access_token)
      }
    }
  }
  static func sync(_ p: Patient, owner: UUID) async {
    let code = p.person.code
    func status(_ s: String) { UserDefaults.standard.set(s, forKey: "cloud." + code) }
    guard p.cloudDemo == true, p.launchComplete == true else {
      status("Local only")
      return
    }
    do {
      try await Task.sleep(for: .milliseconds(600))
      let active = try await session()
      guard active.user.id == owner else { return }
      let jwt = active.access_token
      let formatter = ISO8601DateFormatter()
      func write(_ table: String, _ rows: [[String: Any]]) async throws {
        try Task.checkCancellation()
        guard try savedSession().user.id == owner else { throw URLError(.userAuthenticationRequired) }
        if rows.isEmpty { return }
        _ = try await request(
          "/rest/v1/" + table, rows.map { $0.merging(["patient": code]) { _, v in v } }, jwt)
      }
      try await write(
        "patients",
        [["goal": p.goal, "barrier": p.barrier, "as_of": formatter.string(from: p.today)]])
      try await write(
        "consents",
        [
          [
            "id": "current",
            "scopes": [
              "personal": p.personal, "voice": p.voice, "read_aloud": p.readAloud == true,
              "calendar": p.calendar, "clinic": p.sharing,
              "research": p.research, "cuff": p.bpAgreement == true,
              "notifications": p.reminders == true, "sync": true,
            ],
          ]
        ])
      try await write(
        "care_plans",
        [
          [
            "id": "v" + String(p.plan), "version": p.plan, "agreed": p.agreed,
            "programme": p.programme,
            "state": [
              "stage": p.person == .sarah ? p.stage.label : "visit", "paused": p.paused,
              "goal": p.goal, "lab": p.person == .sarah ? p.labNote : "",
            ],
          ]
        ])
      let rows = p.readings + [p.flaggedBP, p.supersededBP].compactMap { $0 }
      var obs = [[String: Any]]()
      for r in rows {
        let quality =
          r.id == p.flaggedBP?.id
          ? "excluded" : r.id == p.supersededBP?.id ? "superseded" : "recorded"
        obs.append([
          "id": r.id.uuidString, "metric": "BP", "unit": "mmHg", "source": r.method,
          "quality": quality, "observed_at": formatter.string(from: r.date),
          "measurement": ["systolic": r.systolic, "diastolic": r.diastolic, "home": r.home],
        ])
      }
      if p.person == .sarah {
        for (name, unit, first, last) in [
          ("TG", "mmol/L", 2.5, 1.9), ("HDL", "mmol/L", 1.0, 1.0), ("glucose", "mmol/L", 6.1, 6.3),
          ("waist", "cm", 102.0, 98.0), ("HbA1c", "%", 5.9, 0.0),
        ] {
          for final in [false, true] where !final || (p.stage == .reviewed && name != "HbA1c") {
            obs.append([
              "id": name + (final ? "-final" : "-base"), "metric": name, "unit": unit,
              "source": "GP demo", "quality": "reviewed",
              "observed_at": formatter.string(
                from: final ? SarahStage.reviewed.date : SarahStage.first.date),
              "measurement": ["value": final ? last : first],
            ])
          }
        }
      }
      try await write("observations", obs)
      // Keep legacy uploads usable on projects that have not applied the additive migration.
      // An RPC rejection other than an absent function must not appear as a successful ledger sync.
      var evidenceMigrationMissing = false
      try Task.checkCancellation()
      guard try savedSession().user.id == owner else { throw URLError(.userAuthenticationRequired) }
      do {
        _ = try await request("/rest/v1/rpc/knomi_demo_record_evidence",
          DemoEvidence.requestBody(for: p), jwt)
      } catch EvidenceRPCError.migrationMissing {
        evidenceMigrationMissing = true
      }
      try await write(
        "messages",
        (p.conversation ?? []).enumerated().map { index, line in
          [
            "id": line.id.uuidString, "ordinal": index,
            "sender": line.fromPatient ? "patient" : "assistant", "body": line.text,
          ]
        })
      try await write(
        "episodes",
        try p.episodes.map { e in
          [
            "id": e.id.uuidString, "plan_version": e.version,
            "detail": try JSONSerialization.jsonObject(with: JSONEncoder().encode(e)),
          ]
        })
      try Task.checkCancellation()
      guard try savedSession().user.id == owner else { return }
      status(evidenceMigrationMissing
        ? "Legacy sync · evidence migration required"
        : "Synced · " + Date().formatted(date: .omitted, time: .shortened))
    } catch {
      if !Task.isCancelled {
        status(
          (error as? URLError)?.code == .userAuthenticationRequired
            ? "Local only · please sign in again" : "Saved locally · sync pending")
      }
    }
  }
}
