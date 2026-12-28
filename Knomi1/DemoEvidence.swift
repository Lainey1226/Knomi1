import Foundation

// Synthetic fixture evidence only. A client marker is NOT clinician authority.
// Server receipt time is intentionally absent: the RPC sets it, never the app.
struct DemoEvidence: Codable, Equatable {
  let observation_id: String
  let revision: Int
  let source_event_id: String
  let metric: String
  let unit: String
  let setting: String
  let method: String
  let status: String
  let effective_at: Date
  let demo_known_at: Date?
  let components: [String: Double]

  enum BuildError: Error { case missingCorrectionProvenance, conflictingRevision }

  static func rows(for p: Patient) throws -> [Self] {
    func bp(_ reading: Reading, root: String? = nil, revision: Int = 1,
            status: String? = nil, known: Date? = nil) -> Self {
      let fixture = ["clinic-A", "home-demo-A", "Method A · reviewed clinic fixture"].contains(reading.method)
      return Self(
        observation_id: root ?? reading.id.uuidString, revision: revision,
        source_event_id: reading.id.uuidString, metric: "BP", unit: "mmHg",
        setting: reading.home ? "home" : "clinic", method: reading.method,
        status: status ?? (fixture ? "fixture_reviewed" : "patient_reported"),
        effective_at: reading.date, demo_known_at: known ?? (fixture ? reading.date : nil),
        components: ["systolic": Double(reading.systolic), "diastolic": Double(reading.diastolic)])
    }
    var output = [Self]()
    let superseded = p.supersededBP
    var replacementID: UUID?
    if let old = superseded {
      // Existing demo saves the original reading and a dated correction history item.
      // Do not invent the amendment's knowledge time if that evidence is missing.
      guard let replacement = p.readings.first(where: {
        $0.date == old.date && $0.method == old.method && $0.id != old.id
      }), let audit = p.history.last(where: { $0.title == "9 Oct · 138/86 superseded by 139/87" })
      else { throw BuildError.missingCorrectionProvenance }
      replacementID = replacement.id
      output.append(bp(old))
      output.append(bp(replacement, root: old.id.uuidString, revision: 2, known: audit.date))
    }
    output += p.readings.filter { $0.id != replacementID && $0.id != superseded?.id }.map { bp($0) }
    if let flagged = p.flaggedBP {
      output.append(bp(flagged, status: "excluded", known: flagged.date))
    }
    if p.person == .sarah && p.plan > 0 {
      let values: [(String, String, Double, Double?)] = [
        ("TG", "mmol/L", 2.5, 1.9), ("HDL", "mmol/L", 1.0, 1.0),
        ("glucose", "mmol/L", 6.1, 6.3), ("waist", "cm", 102, 98),
        ("HbA1c", "%", 5.9, nil)
      ]
      func scalar(_ metric: String, _ unit: String, _ value: Double, _ final: Bool) -> Self {
        let time = final ? SarahStage.reviewed.date : SarahStage.first.date
        let id = metric + (final ? "-final" : "-base")
        return Self(observation_id: id, revision: 1, source_event_id: id, metric: metric,
                    unit: unit, setting: "clinic", method: "GP demo",
                    status: "fixture_reviewed", effective_at: time, demo_known_at: time,
                    components: ["value": value])
      }
      for (metric, unit, baseline, final) in values {
        output.append(scalar(metric, unit, baseline, false))
        if p.stage == .reviewed, let final {
          output.append(scalar(metric, unit, final, true))
        }
      }
    }
    // Stable order matters when sending predecessor and amendment in one atomic batch.
    var seen = [String: Self]()
    for row in output where row.effective_at <= p.today && (row.demo_known_at ?? p.today) <= p.today {
      let key = row.observation_id + "/" + String(row.revision)
      if let previous = seen[key], previous != row { throw BuildError.conflictingRevision }
      seen[key] = row
    }
    return seen.values.sorted {
      if $0.observation_id != $1.observation_id { return $0.observation_id < $1.observation_id }
      return $0.revision < $1.revision
    }
  }

  // Historical demo playback is separate from server receipt-time history.
  // Unknown client knowledge time is not silently substituted with measurement time.
  static func reviewed(at cutoff: Date, from rows: [Self]) -> [Self] {
    var latest = [String: Self]()
    for row in rows {
      guard let known = row.demo_known_at, known <= cutoff else { continue }
      if (latest[row.observation_id]?.revision ?? 0) < row.revision {
        latest[row.observation_id] = row
      }
    }
    return latest.values.filter {
      $0.effective_at <= cutoff && $0.status == "fixture_reviewed"
    }.sorted {
      if $0.effective_at != $1.effective_at { return $0.effective_at < $1.effective_at }
      return $0.observation_id < $1.observation_id
    }
  }

  var displayValue: String {
    if metric == "BP", let s = components["systolic"], let d = components["diastolic"] {
      return String(format: "%.0f/%.0f", s, d)
    }
    guard let v = components["value"] else { return "Unknown" }
    // Keep the established decimal display for labs and integers for waist.
    return String(format: metric == "waist" ? "%.0f" : "%.1f", locale: Locale(identifier: "en_US_POSIX"), v)
  }

  static func resultRows(for p: Patient) -> [[String]] {
    guard let rows = try? rows(for: p) else { return [] }
    let visible = reviewed(at: p.today, from: rows)
    return [
      ("Clinic BP", "BP", "mmHg"), ("Triglycerides", "TG", "mmol/L"),
      ("HDL", "HDL", "mmol/L"), ("Fasting glucose", "glucose", "mmol/L"),
      ("Waist", "waist", "cm"), ("HbA1c", "HbA1c", "%")
    ].map { label, metric, unit in
      let group = visible.filter {
        $0.metric == metric && $0.setting == "clinic" && $0.method == (metric == "BP" ? "clinic-A" : "GP demo")
      }
      let before = group.first?.displayValue ?? "Unknown"
      let after = group.count > 1 ? group.last!.displayValue : (p.stage == .reviewed ? "Pending" : "")
      return [label, before, after, metric == "glucose" && p.stage == .reviewed ? unit + " · discuss with GP" : unit]
    }
  }

  static func requestBody(for p: Patient) throws -> [String: Any] {
    let coder = JSONEncoder()
    coder.dateEncodingStrategy = .iso8601
    let data = try coder.encode(rows(for: p))
    return ["p_patient": p.person.code, "p_rows": try JSONSerialization.jsonObject(with: data)]
  }
}
