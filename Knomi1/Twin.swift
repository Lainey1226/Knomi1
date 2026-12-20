import Charts
import SwiftUI

struct Twin: View {
  let p: Patient
  @State private var selection: Int?
  @State private var angle = 0.0
  @GestureState private var turn = 0.0
  let names = ["Sleep", "Blood pressure", "Waist", "Activity"]
  let symbols = ["moon.stars.fill", "heart.fill", "ruler", "figure.walk"]
  let sites: [CGPoint] = [
    .init(x: 0.5, y: 0.10), .init(x: 0.55, y: 0.265), .init(x: 0.5, y: 0.415),
    .init(x: 0.427, y: 0.72),
  ]
  func series(_ index: Int) -> [Double] {
    switch index {
    case 0:
      return p.person == .sarah
        ? [6.8, 6, 5.7, 6.3, 5.9, 6.1, 5.8] : [7, 7.4, 6.5, 7.1, 7.5, 6.9, 7.2]
    case 2:
      return p.person == .sarah
        ? (p.stage == .reviewed ? [102, 98] : [102]) : [92, 92, 91, 91, 90]
    default: return p.person == .emma ? [8, 9, 7, 10, 9, 8, 10] : [18, 25, 15, 23, 20, 26, 21]
    }
  }
  func marker(_ i: Int) -> String {
    if i == 1 {
      guard let bp = p.readings.filter({ !$0.home }).max(by: { $0.date < $1.date }) else {
        return "—"
      }
      return String(bp.systolic) + "/" + String(bp.diastolic)
    }
    return (series(i).last ?? 0).formatted() + [" h", "", " cm", " min"][i]
  }
  var body: some View {
    VStack(spacing: 8) {
      GeometryReader { g in
        let w = g.size.width
        let h = min(g.size.height, w * 1.72)
        let rotation = angle + turn
        ZStack {
          Ellipse().fill(.black.opacity(0.22)).frame(width: w * 0.42, height: 14).blur(radius: 7)
            .offset(y: h * 0.45)
          Atlas(angle: rotation).frame(width: w, height: h).allowsHitTesting(false)
          ForEach(sites.indices, id: \.self) { i in
            let left = i == 0 || i == 2
            let anchor = CGPoint(
              x: w / 2 + h * ((sites[i].x - 0.5) * 0.53 * cos(rotation) + 0.05 * sin(rotation)),
              y: h * sites[i].y)
            let edge = left ? w * 0.14 : w * 0.86
            Path { path in
              path.move(to: anchor)
              path.addLine(to: CGPoint(x: edge, y: anchor.y))
            }.stroke(.white.opacity(0.5), lineWidth: 1)
            Button {
              selection = i
            } label: {
              VStack(spacing: 3) {
                Text(names[i]).font(.caption2)
                Text(marker(i)).font(.callout.bold()).monospacedDigit()
              }
              .foregroundStyle(.white).padding(9).background(
                Color.black.opacity(0.33), in: RoundedRectangle(cornerRadius: 14))
            }.position(x: edge, y: anchor.y)
            Button {
              selection = i
            } label: {
              Image(systemName: symbols[i]).font(.caption).foregroundStyle(evergreen).frame(
                width: 28, height: 28
              ).background(.white, in: Circle()).overlay {
                Circle().stroke(.white.opacity(0.6)).padding(-5)
              }.frame(width: 44, height: 44)
            }.position(anchor).accessibilityLabel(names[i])
          }
        }.frame(width: w, height: h).contentShape(Rectangle())
          .simultaneousGesture(
            DragGesture(minimumDistance: 8).updating($turn) { value, state, _ in
              state = Double(value.translation.width) * 0.012
            }.onEnded { angle += Double($0.translation.width) * 0.012 }
          )
          .position(x: w / 2, y: g.size.height / 2)
      }
      HStack {
        Button {
          angle = 0
        } label: {
          Label("Front", systemImage: "rotate.3d")
        }
        Spacer()
        Text("Demo · Drag to rotate").font(.caption)
        Spacer()
        NavigationLink {
          credits
        } label: {
          Image(systemName: "info.circle").frame(width: 44, height: 44)
        }.accessibilityLabel("Model credits")
      }.padding(.horizontal, 20).foregroundStyle(.white)
    }.background(
      RadialGradient(
        colors: [
          Color(red: 0.20, green: 0.41, blue: 0.41), Color(red: 0.035, green: 0.13, blue: 0.16),
        ], center: .center, startRadius: 0, endRadius: 420
      ).ignoresSafeArea()
    )
    .navigationTitle("Digital Twin").navigationBarTitleDisplayMode(.inline).toolbarColorScheme(
      .dark, for: .navigationBar
    ).toolbarBackground(Color(red: 0.035, green: 0.13, blue: 0.16), for: .navigationBar)
    .toolbarBackground(.visible, for: .navigationBar)
    .navigationDestination(item: $selection) { i in
      VStack(spacing: 18) {
        Label(names[i], systemImage: symbols[i]).font(.headline)
        if i == 1 {
          BloodPressureTrend(p: p, showTitle: false)
        } else {
          let values = series(i)
          let fixture = p.person == .sarah && i == 2
          Text((values.last ?? 0).formatted() + " " + ["h", "", "cm", "min"][i]).font(
            .title.bold())
          Chart(values.indices, id: \.self) { n in
            LineMark(x: .value("Sample", n + 1), y: .value(names[i], values[n])).symbol(.circle)
              .foregroundStyle(evergreen)
          }
          Text(
            fixture
              ? (values.count == 2 ? "GP demo · Oct → Dec" : "GP demo · October baseline")
              : "Simulated · daily samples"
          ).font(.caption)
        }
      }.padding(28).navigationTitle(names[i]).navigationBarTitleDisplayMode(.inline)
    }
  }
  var credits: some View {
    VStack(alignment: .leading, spacing: 16) {
      Text("A shared anatomical reference, not a scan of you.").font(.headline)
      Link(
        "Kristen Browne & Heidi Schlehlein · 3D Reference Organ for Skin, Female v1.5",
        destination: URL(string: "https://doi.org/10.48539/HBM453.MVPL.398")!)
      Text(
        "HuBMAP Human Reference Atlas · Visible Human Dataset, National Library of Medicine. Mesh reindexed, centered and shaded for Knomi."
      )
      Link("CC BY 4.0", destination: URL(string: "https://creativecommons.org/licenses/by/4.0/")!)
    }.padding().navigationTitle("Model credits")
  }
}

struct BloodPressureTrend: View {
  let p: Patient
  var showTitle = true
  @State private var home = false
  var body: some View {
    VStack(spacing: 12) {
      if showTitle { Text("Blood pressure").font(.subheadline) }
      Picker("Source", selection: $home) {
        Text("Clinic").tag(false)
        Text("Home").tag(true)
      }.pickerStyle(.segmented)
      let rows =
        (home && p.person == .sarah ? p.homeSeries : p.readings.filter { $0.home == home })
        .sorted { $0.date < $1.date }
      if let last = rows.last {
        Text(last.display).font(.system(.title2, design: .rounded).weight(.medium))
        if rows.count > 1 {
          HStack(spacing: 18) {
            Label("Systolic", systemImage: "circle.fill").foregroundStyle(evergreen)
            Label("Diastolic", systemImage: "square.fill").foregroundStyle(
              Color(red: 0.63, green: 0.32, blue: 0.09))
          }.font(.caption)
          Chart(rows) { r in
            LineMark(
              x: .value("Date", r.date), y: .value("Systolic", r.systolic),
              series: .value("BP", "S")
            ).foregroundStyle(evergreen).symbol(.circle)
            LineMark(
              x: .value("Date", r.date), y: .value("Diastolic", r.diastolic),
              series: .value("BP", "D")
            ).foregroundStyle(Color(red: 0.63, green: 0.32, blue: 0.09)).symbol(.square)
          }.frame(height: 144)
            .chartXScale(range: .plotDimension(padding: 10))
            .chartYAxis { AxisMarks(position: .leading, values: .automatic(desiredCount: 3)) }
            .chartXAxis(.hidden)
          HStack {
            Text(rows[0].date.careDate)
            Spacer()
            Text(last.date.careDate)
          }.font(.caption)
        } else {
          Text("First reading · " + last.date.careDate).font(.caption)
        }
      } else {
        Text("No comparable readings")
      }
      if home, let flag = p.flaggedBP {
        Text(flag.display + " · excluded, GP review open").font(.caption)
      }
    }
  }
}
