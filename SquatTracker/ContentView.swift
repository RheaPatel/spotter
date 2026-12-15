import SquatCore
import SwiftUI

struct SquatView: View {
    @State private var session = SquatSession()
    @State private var showSettings = false
    @State private var flash = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 14) {
                    statusRow
                    StickFigureView(thighAngle: session.angle, headTilt: session.headTilt, targetAngle: session.targetAngle)
                        .frame(maxWidth: .infinity)
                        .frame(height: 280)
                        .padding(.vertical, 8)
                        .background(RoundedRectangle(cornerRadius: 28).fill(Palette.card))
                        .overlay(RoundedRectangle(cornerRadius: 28).stroke(Palette.hit.opacity(flash ? 0.9 : 0), lineWidth: 3))
                    readout
                    repStrip
                }
                .padding(.horizontal, 20)
            }
            .scrollBounceBehavior(.basedOnSize)
            .safeAreaInset(edge: .bottom) {
                VStack(spacing: 10) {
                    hint
                    startButton
                    if needsBaseline {
                        Button("Skip and start a set") { session.start() }
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 12)
                .background(Palette.background)
            }
            .background(Palette.background.ignoresSafeArea())
            .navigationTitle("Squat")
            .toolbarColorScheme(.dark, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { showSettings = true } label: { Image(systemName: "slider.horizontal.3") }
                        .accessibilityLabel("Settings")
                        .disabled(session.isRunning)
                }
            }
            .sheet(isPresented: $showSettings) { SettingsView(session: session) }
            .sheet(isPresented: Binding(get: { session.phase == .finished }, set: { if !$0 { session.dismissSummary() } })) {
                if let summary = session.summary {
                    SummaryView(summary: summary, frames: session.frames,
                                baseline: session.baseline, isBaseline: session.summaryIsBaseline)
                }
            }
        }
        .onChange(of: session.depthHits) {
            withAnimation(.easeOut(duration: 0.08)) { flash = true }
            withAnimation(.easeIn(duration: 0.5).delay(0.15)) { flash = false }
        }
    }

    private var statusRow: some View {
        HStack(spacing: 8) {
            if session.demoMode {
                Chip(icon: "play.circle", text: "Demo", on: true)
            } else {
                Chip(icon: "iphone", text: "Pocket", on: session.phoneMotionAvailable)
                Chip(icon: "airpods", text: session.airPodsLive ? "AirPods" : "No AirPods", on: session.airPodsLive)
            }
            Spacer()
            Text(session.baseline.map { "Goal \(Int(session.targetAngle))° · Best \(Int($0.depth.rounded()))°" }
                 ?? "Goal \(Int(session.targetAngle))°")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.secondary)
        }
    }

    private var readout: some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 2) {
                Text("\(Int(session.angle.rounded()))°")
                    .font(.system(size: 56, weight: .heavy, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(session.angle >= session.targetAngle ? Palette.hit : .white)
                Text("thigh from vertical")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 2) {
                Text("\(session.reps.count)")
                    .font(.system(size: 56, weight: .heavy, design: .rounded))
                    .monospacedDigit()
                    .contentTransition(.numericText())
                Text(session.reps.count == 1 ? "rep" : "reps")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .animation(.snappy, value: session.reps.count)
    }

    private var repStrip: some View {
        HStack(spacing: 6) {
            ForEach(session.reps) { rep in
                Capsule()
                    .fill(rep.hitTarget ? Palette.hit : Palette.miss)
                    .frame(width: 10, height: max(10, 30 * rep.depth / 110))
            }
            Spacer()
        }
        .frame(height: 32, alignment: .bottom)
    }

    private var hint: some View {
        Group {
            if let notice = session.notice {
                Text(notice)
            } else {
                switch session.phase {
                case .idle, .finished:
                    if session.baseline == nil {
                        Text("Start with \(SquatBaseline.repsToCapture) of your best squats. Spotter sets your goal from them and compares every set to them.")
                    } else {
                    Text(session.demoMode
                         ? "Demo mode plays a pretend set so you can see how it works."
                         : "Tap start, put your phone in your front pocket, and stand tall. Your AirPods will count you in.")
                    }
                case .countdown(let n):
                    Text("Pocket it… \(n)").font(.title3.bold()).foregroundStyle(.white)
                case .calibrating:
                    Text("Stand tall and hold still").font(.title3.bold()).foregroundStyle(.white)
                case .squatting where session.capturingBaseline:
                    Text("Baseline: \(SquatBaseline.repsToCapture) of your best squats. \(session.reps.count) done.")
                        .font(.title3.bold()).foregroundStyle(.white)
                case .squatting:
                    Text(session.demoMode ? "Squatting…" : "Squat! Take your phone out and tap stop when you're done, or just stand still for 10 seconds.")
                }
            }
        }
        .font(.footnote)
        .foregroundStyle(.secondary)
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
    }

    private var needsBaseline: Bool { !session.isRunning && session.baseline == nil }

    private var startButton: some View {
        Button {
            if session.isRunning { session.stop() } else if needsBaseline { session.startBaseline() } else { session.start() }
        } label: {
            Text(session.isRunning ? "Stop" : needsBaseline ? "Set your baseline" : "Start set")
                .font(.title3.bold())
                .frame(maxWidth: .infinity)
                .padding(.vertical, 18)
                .background(Capsule().fill(session.isRunning ? Color.white.opacity(0.14) : Palette.hit))
                .foregroundStyle(session.isRunning ? .white : .black)
        }
        .buttonStyle(.plain)
    }
}

struct Chip: View {
    var icon: String
    var text: String
    var on: Bool

    var body: some View {
        Label(text, systemImage: icon)
            .font(.footnote.weight(.semibold))
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(Capsule().fill(on ? Palette.hit.opacity(0.16) : Color.white.opacity(0.08)))
            .foregroundStyle(on ? Palette.hit : .secondary)
    }
}

#Preview {
    SquatView()
}
