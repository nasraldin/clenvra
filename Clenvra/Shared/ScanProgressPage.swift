import SwiftUI

/// Use a measured fraction only when the scanner knows how much work remains.
struct ScanProgressPage<Detail: View>: View {
    let title: Text
    var fraction: Double?
    var symbol = "viewfinder"
    var stopTitle: LocalizedStringResource = "Stop Scan"
    var stop: (() -> Void)?
    @ViewBuilder var detail: Detail
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { pane in
            let compact = pane.size.height < 410
            let diameter = min(200, max(80, pane.size.height - (compact ? 160 : 210)))
            ScrollView {
                VStack(spacing: compact ? 12 : 22) {
                    ZStack {
                        ScanSpinner().padding(min(15, diameter * 0.15))
                        if let fraction {
                            let value = min(1, max(0, fraction))
                            ScanRing(progress: value, measuring: true)
                                .animation(reduceMotion ? nil : .linear(duration: 0.2), value: value)
                        } else {
                            ScanRing(progress: 0, measuring: false)
                            Image(systemName: symbol).font(.system(size: diameter * 0.22, weight: .medium))
                                .foregroundStyle(Color.instrument)
                        }
                    }
                    .frame(width: diameter, height: diameter)
                    .accessibilityElement(children: .combine)
                    title.font(.title.bold()).multilineTextAlignment(.center)
                    detail.monospacedDigit().multilineTextAlignment(.center)
                    if let stop {
                        Button(action: stop) { Text(stopTitle) }
                            .keyboardShortcut(.cancelAction).controlSize(.large)
                    }
                }
                .padding(.vertical, 6)
                .frame(maxWidth: .infinity)
            }.workspaceScrolling()
                .defaultScrollAnchor(.center, for: .alignment)
                .scrollBounceBehavior(.basedOnSize)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("review.scanning")
    }
}

/// Only measured progress can light the stationary outer ticks.
private struct ScanRing: View, Animatable {
    var progress: Double
    let measuring: Bool

    var animatableData: Double {
        get { progress }
        set { progress = newValue }
    }

    var body: some View {
        // nextUp avoids losing a tick to rounding at boundaries such as 0.29 × 100.
        let percent = measuring ? (progress >= 1 ? 100 : min(99, Int((progress * 100).nextUp))) : 0
        ZStack {
            Canvas { context, size in
                // Keep the entire tick and its antialiased edge inside the canvas at every angle.
                let radius = min(size.width, size.height) / 2
                let outer = radius - 1
                let length = min(7, radius * 0.125)
                context.translateBy(x: size.width / 2, y: size.height / 2)
                let tick = Path { path in
                    path.move(to: CGPoint(x: 0, y: -outer + length))
                    path.addLine(to: CGPoint(x: 0, y: -outer))
                }
                let step = Angle.degrees(3.6)
                context.rotate(by: .degrees(1.8))
                for index in 0..<100 {
                    context.stroke(
                        tick, with: .color(Color.instrument.opacity(index < percent ? 1 : 0.16)),
                        lineWidth: min(2, radius * 0.03))
                    context.rotate(by: step)
                }
            }
            .accessibilityHidden(true)
            if measuring {
                GeometryReader { pane in
                    Text(Double(percent) / 100, format: .percent.precision(.fractionLength(0)))
                        .font(.system(size: pane.size.width * 0.18, weight: .bold)).monospacedDigit()
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
        }
    }
}

/// Keep the spinner on its own clock so incoming measurements never restart it.
private struct ScanSpinner: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            Circle().stroke(WorkspaceLayout.fill, lineWidth: 6)
            TimelineView(.animation(minimumInterval: 1 / 30, paused: reduceMotion)) { tick in
                let turn = tick.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 1.8) / 1.8
                Circle().trim(from: 0, to: 0.32)
                    .stroke(Color.instrument, style: StrokeStyle(lineWidth: 6, lineCap: .round))
                    .rotationEffect(.degrees(reduceMotion ? -90 : turn * 360))
            }
        }
        .accessibilityHidden(true)
    }
}

extension ScanProgressPage where Detail == EmptyView {
    init(_ title: LocalizedStringResource, symbol: String = "viewfinder") {
        self.init(title: Text(title), symbol: symbol) { EmptyView() }
    }
}
