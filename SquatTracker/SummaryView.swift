import Charts
import SquatCore
import SwiftUI

struct SummaryView: View {
    let summary: SetSummary
    let frames: [Frame]
    var baseline: SquatBaseline? = nil
    /// This set was the one that just set your baseline.
    var isBaseline = false
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    headline
                    if isBaseline, let baseline {
                        baselineSaved(baseline)
                    } else if let baseline, summary.count > 0 {
                        versusBaseline(baseline)
                    }
                    if !frames.isEmpty {
                        ReplayView(frames: frames, targetAngle: summary.targetAngle)
                    }
                    if summary.count > 0 {
                        depthChart
                        stats
                        repList
                    }
                }
                .padding(20)
            }
            .background(Palette.background.ignoresSafeArea())
            .navigationTitle(isBaseline ? "Baseline saved" : "Set done")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
        .preferredColorScheme(.dark)
        .tint(Palette.hit)
    }

    private var headline: some View {
        HStack(alignment: .firstTextBaseline, spacing: 18) {
            BigStat(value: "\(summary.count)", label: summary.count == 1 ? "rep" : "reps")
            BigStat(value: "\(summary.hitCount)/\(summary.count)", label: "hit depth",
                    color: summary.hitCount == summary.count && summary.count > 0 ? Palette.hit : .white)
            if let avg = summary.averageDepth {
                BigStat(value: "\(Int(avg.rounded()))°", label: "avg depth")
            }
        }
    }

    private func baselineSaved(_ baseline: SquatBaseline) -> some View {
        Card(title: "Your baseline") {
            VStack(alignment: .leading, spacing: 10) {
                Text("From your \(baseline.repCount == 1 ? "best rep" : "best \(baseline.repCount) reps"). Your depth goal is now \(Int(baseline.suggestedGoal))°, and every set from here is compared to this.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                BaselineGrid(baseline: baseline)
            }
        }
    }

    private func versusBaseline(_ baseline: SquatBaseline) -> some View {
        Card(title: "Vs your baseline") {
            Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 8) {
                ForEach(summary.compared(to: baseline), id: \.label) { line in
                    GridRow {
                        Text(line.label).font(.subheadline).foregroundStyle(.secondary)
                        Text(line.text)
                            .font(.subheadline.weight(.semibold))
                            .monospacedDigit()
                            .foregroundStyle(line.better == true ? Palette.hit : line.better == false ? Palette.miss : .white)
                    }
                }
            }
        }
    }

    private var depthChart: some View {
        Card(title: "Depth per rep") {
            Chart {
                ForEach(summary.reps) { rep in
                    BarMark(x: .value("Rep", "\(rep.number)"), y: .value("Depth", rep.depth))
                        .foregroundStyle(rep.hitTarget ? Palette.hit : Palette.miss)
                        .cornerRadius(6)
                }
                RuleMark(y: .value("Goal", summary.targetAngle))
                    .lineStyle(StrokeStyle(lineWidth: 1.5, dash: [5, 5]))
                    .foregroundStyle(.white.opacity(0.6))
                    .annotation(position: .top, alignment: .leading) {
                        Text("goal \(Int(summary.targetAngle))°").font(.caption2).foregroundStyle(.secondary)
                    }
            }
            .chartYScale(domain: 0...max(120, (summary.deepest?.depth ?? 0) + 10))
            .chartYAxis { AxisMarks(values: [0, 45, 90]) { AxisGridLine(); AxisValueLabel() } }
            .frame(height: 170)
        }
    }

    private var stats: some View {
        Card(title: "Tempo & form") {
            Grid(alignment: .leading, horizontalSpacing: 24, verticalSpacing: 10) {
                if let down = summary.averageDescent, let up = summary.averageAscent {
                    GridRow {
                        StatLine(label: "Down (avg)", value: String(format: "%.1fs", down))
                        StatLine(label: "Up (avg)", value: String(format: "%.1fs", up))
                    }
                }
                GridRow {
                    StatLine(label: "Time under tension", value: String(format: "%.1fs", summary.timeUnderTension))
                    StatLine(label: "Time at depth", value: String(format: "%.1fs", summary.timeAtDepth))
                }
                GridRow {
                    if let deepest = summary.deepest {
                        StatLine(label: "Deepest", value: "\(Int(deepest.depth.rounded()))° (rep \(deepest.number))")
                    }
                    if let spread = summary.depthSpread {
                        StatLine(label: "Consistency", value: "±\(Int(spread.rounded()))°")
                    }
                }
                if let drop = summary.averageHeadDrop {
                    GridRow {
                        StatLine(label: "Head drop", value: "~\(Int((drop * 100).rounded())) cm")
                        if let tilt = summary.averageHeadTilt {
                            StatLine(label: "Head dips", value: "\(Int(tilt.rounded()))° down")
                        }
                    }
                }
            }
        }
    }

    private var repList: some View {
        Card(title: "Reps") {
            VStack(spacing: 10) {
                ForEach(summary.reps) { rep in
                    VStack(alignment: .leading, spacing: 3) {
                        HStack {
                            Circle().fill(rep.hitTarget ? Palette.hit : Palette.miss).frame(width: 8, height: 8)
                            Text("Rep \(rep.number)").font(.subheadline.weight(.semibold))
                            Spacer()
                            Text("\(Int(rep.depth.rounded()))°").font(.subheadline.weight(.semibold)).monospacedDigit()
                        }
                        Text(repDetail(rep))
                            .font(.caption)
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                            .padding(.leading, 16)
                    }
                }
            }
        }
    }
}

private func repDetail(_ rep: Rep) -> String {
    var parts = [String(format: "%.1fs under tension", rep.timeUnderTension)]
    if rep.timeAtDepth > 0 { parts.append(String(format: "%.1fs at depth", rep.timeAtDepth)) }
    parts.append(String(format: "↓%.1fs ↑%.1fs", rep.descentDuration, rep.ascentDuration))
    if let drop = rep.headDrop { parts.append("head \(Int((drop * 100).rounded()))cm") }
    return parts.joined(separator: " · ")
}

/// Plays your set back as the stick figure.
struct ReplayView: View {
    let frames: [Frame]
    let targetAngle: Double
    @State private var playhead: Double = 0
    @State private var playing = true
    @State private var lastTick: Date?

    private var duration: Double { frames.last?.time ?? 0 }

    var body: some View {
        Card(title: "Replay") {
            VStack(spacing: 12) {
                TimelineView(.animation(paused: !playing)) { context in
                    let frame = Frame.interpolate(frames, at: playhead)
                    StickFigureView(thighAngle: frame?.thighAngle ?? 0, headTilt: frame?.headTilt ?? 0, targetAngle: targetAngle)
                        .frame(height: 240)
                        .onChange(of: context.date) { advance(to: context.date) }
                }
                HStack(spacing: 12) {
                    Button {
                        if playhead >= duration { playhead = 0 }
                        playing.toggle()
                        lastTick = nil
                    } label: {
                        Image(systemName: playing ? "pause.fill" : "play.fill").font(.title3)
                    }
                    Slider(value: Binding(get: { playhead }, set: { playhead = $0; playing = false }), in: 0...max(duration, 0.1))
                    Text(String(format: "%.0fs", playhead)).monospacedDigit().font(.caption).foregroundStyle(.secondary)
                }
            }
        }
    }

    private func advance(to date: Date) {
        defer { lastTick = date }
        guard playing, let last = lastTick else { return }
        playhead = min(duration, playhead + date.timeIntervalSince(last))
        if playhead >= duration { playing = false }
    }
}

struct Card<Content: View>: View {
    var title: String
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title.uppercased()).font(.caption.weight(.bold)).foregroundStyle(.secondary)
            content
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 22).fill(Palette.card))
    }
}

struct BigStat: View {
    var value: String
    var label: String
    var color: Color = .white

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(value).font(.system(size: 38, weight: .heavy, design: .rounded)).foregroundStyle(color)
            Text(label).font(.caption).foregroundStyle(.secondary)
        }
    }
}

struct StatLine: View {
    var label: String
    var value: String

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label).font(.caption).foregroundStyle(.secondary)
            Text(value).font(.body.weight(.semibold)).monospacedDigit()
        }
    }
}

/// The numbers that make up a baseline, for the summary and settings.
struct BaselineGrid: View {
    let baseline: SquatBaseline

    var body: some View {
        Grid(alignment: .leading, horizontalSpacing: 24, verticalSpacing: 10) {
            GridRow {
                StatLine(label: "Depth", value: "\(Int(baseline.depth.rounded()))°")
                StatLine(label: "Under tension", value: String(format: "%.1fs per rep", baseline.timeUnderTension))
            }
            GridRow {
                StatLine(label: "Down", value: String(format: "%.1fs", baseline.descent))
                StatLine(label: "Up", value: String(format: "%.1fs", baseline.ascent))
            }
            if let drop = baseline.headDrop {
                GridRow {
                    StatLine(label: "Head drop", value: "~\(Int((drop * 100).rounded())) cm")
                }
            }
        }
    }
}
