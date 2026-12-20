import SwiftUI

struct SarahResults: View {
  let patient: Patient
  var body: some View {
    let finalReview = patient.stage == .reviewed
    let interim = patient.stage.rawValue >= SarahStage.interim.rawValue
    let values = [
      ["Clinic BP", "142/90", finalReview ? "134/84" : interim ? "138/86" : "", "mmHg"],
      ["Triglycerides", "2.5", finalReview ? "1.9" : "", "mmol/L"],
      ["HDL", "1.0", finalReview ? "1.0" : "", "mmol/L"],
      [
        "Fasting glucose", "6.1", finalReview ? "6.3" : "",
        finalReview ? "mmol/L · discuss with GP" : "mmol/L",
      ],
      ["Waist", "102", finalReview ? "98" : "", "cm"],
      ["HbA1c", "5.9%", finalReview ? "Pending" : "", ""],
    ]
    VStack(spacing: 6) {
      Text("GP plan v" + String(patient.plan) + " · " + patient.labNote).font(.caption)
      TabView {
        ForEach(values, id: \.first) { row in
          VStack(spacing: 6) {
            Text(row[0]).font(.headline)
            if let before = Double(row[1]), let after = Double(row[2]) {
              let scale = max(before, after)
              VStack(alignment: .leading, spacing: 4) {
                Capsule().fill(evergreen.opacity(0.22)).frame(
                  width: 170 * CGFloat(before / scale), height: 7)
                Capsule().fill(evergreen).frame(width: 170 * CGFloat(after / scale), height: 7)
              }.accessibilityHidden(true)
            }
            HStack {
              Text(row[1])
              if !row[2].isEmpty {
                Image(systemName: "arrow.right").font(.body)
                Text(row[2]).bold()
              }
            }.font(.system(.title, design: .rounded))
            Text(row[3]).font(.caption)
          }.padding(.bottom, 24)
        }
      }.tabViewStyle(.page).indexViewStyle(.page(backgroundDisplayMode: .always)).frame(height: 173)
    }.padding(10).foregroundStyle(evergreen).background(
      .white.opacity(0.7), in: RoundedRectangle(cornerRadius: 26))
  }
}
#if DEBUG
  #Preview("Sarah · GP review") {
    var mock: Patient {
      var p = Patient(.sarah)
      p.receivePlan()
      while p.plan == 1 { p.advanceSarah() }
      return p
    }
    SarahResults(patient: mock)
  }
#endif
