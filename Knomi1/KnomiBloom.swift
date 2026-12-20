import SwiftUI

/// Layered translucent petals for the coordinator's breathing indicator.
struct KnomiBloom: View {
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  var listening = false
  var body: some View {
    TimelineView(.animation(minimumInterval: 1 / 24, paused: reduceMotion)) { timeline in
      let phase =
        reduceMotion
        ? 0 : sin(timeline.date.timeIntervalSinceReferenceDate * (listening ? 2.4 : 0.65))
      ZStack {
        ForEach(0..<9) { index in
          Ellipse()
            .fill(
              LinearGradient(
                colors: [.mint.opacity(0.36), evergreen.opacity(0.12), .teal.opacity(0.30)],
                startPoint: .topLeading, endPoint: .bottomTrailing)
            )
            .overlay { Ellipse().stroke(.teal.opacity(0.24), lineWidth: 0.8) }
            .scaleEffect(x: 0.49, y: 0.72)
            .offset(y: -13 - 3 * phase)
            .rotationEffect(.degrees(Double(index) * 40 + phase * 9))
        }
        Circle().fill(.white.opacity(0.7)).scaleEffect(0.13)
      }
    }.aspectRatio(1, contentMode: .fit).accessibilityHidden(true)
  }
}
