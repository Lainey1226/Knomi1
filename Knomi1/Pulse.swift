import Charts
import SwiftUI

struct Pulse: View {
  let p: Patient
  var body: some View {
    VStack(spacing: 18) {
      if p.stage.rawValue <= SarahStage.repeatBP.rawValue {
        let rows = p.homeSeries
        if let last = rows.last {
          HStack {
            Image(systemName: "house.fill")
            Text(last.display).font(.title2.bold()).monospacedDigit()
          }
          Chart(rows) { row in
            LineMark(
              x: .value("Date", row.date), y: .value("Systolic", row.systolic),
              series: .value("Metric", "Systolic")
            ).symbol(.circle).foregroundStyle(evergreen)
            LineMark(
              x: .value("Date", row.date), y: .value("Diastolic", row.diastolic),
              series: .value("Metric", "Diastolic")
            ).symbol(.circle).foregroundStyle(.orange)
          }.chartYAxis(.hidden).chartXAxis(.hidden).frame(height: 52).padding(.horizontal)
          if p.stage == .unclear {
            Label("151/96 excluded · repeat tomorrow", systemImage: "exclamationmark.circle")
            Text("Context unclear · GP review open").font(.caption)
          } else if rows.count > 1 {
            Text(p.homeChange).font(.caption)
          }
        }
      } else {
        let steps = [SarahStage.interim, .checkpoint, .sample, .report, .reviewed]
        HStack(spacing: 4) {
          ForEach(steps.indices, id: \.self) { i in
            if i > 0 { Rectangle().frame(height: 2).opacity(0.2) }
            let reached = p.stage.rawValue >= steps[i].rawValue
            Image(
              systemName: ["stethoscope", "calendar", "testtube.2", "doc.text", "checkmark.seal"][i]
            )
            .frame(width: 39, height: 39).foregroundStyle(reached ? Color.white : evergreen)
            .background(reached ? evergreen : paper, in: Circle()).accessibilityLabel(
              steps[i].label)
          }
        }
        Text(p.labNote).font(.headline)
      }
    }.padding(20).frame(maxWidth: .infinity).background(
      .white.opacity(0.8), in: RoundedRectangle(cornerRadius: 28)
    ).foregroundStyle(evergreen)
  }
}
