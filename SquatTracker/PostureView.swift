import Charts
import SquatCore
import SwiftUI

struct PostureView: View {
    @State private var session = PostureSession()
    @State private var showSettings = false
    @State private var pulse = false

    private var nudging: Bool { session.isSlouching && session.slouchDuration >= (session.demoMode ? 6 : session.alertAfter) }
    private var stateColor: Color {
        if !session.isRunning || session.phase == .calibrating { return Palette.figure }
        return nudging ? Palette.alert : session.isSlouching ? Palette.miss : Palette.hit
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 14) {
                    statusRow
                    PostureFigureView(tilt: session.tilt, slouchAngle: session.slouchAngle, color: stateColor)
                        .frame(height: 230)
                        .background(RoundedRectangle(cornerRadius: 28).fill(Palette.card))
                        .overlay(RoundedRectangle(cornerRadius: 28).stroke(Palette.alert.opacity(pulse ? 0.9 : 0), lineWidth: 3))
                    readout
                    if session.isRunning || session.uprightTime + session.slouchTime > 0 {
                        stats
                    }
                    if session.timeline.count > 2 {
                        chart
                    }
                }
                .padding(.horizontal, 20)
            }
            .safeAreaInset(edge: .bottom) {
                VStack(spacing: 10) {
                    hint
                    startButton
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 12)
                .background(Palette.background)
            }
            .background(Palette.background.ignoresSafeArea())
            .navigationTitle("Posture")
            .toolbarColorScheme(.dark, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { showSettings = true } label: { Image(systemName: "slider.horizontal.3") }
                        .accessibilityLabel("Settings")
                        .disabled(session.isRunning)
                }
            }
            .sheet(isPresented: $showSettings) { PostureSettingsView(session: session) }
        }
        .onChange(of: session.nudges) {
            withAnimation(.easeOut(duration: 0.1)) { pulse = true }
            withAnimation(.easeIn(duration: 0.8).delay(0.3)) { pulse = false }
        }
    }

    private var statusRow: some View {
        HStack(spacing: 8) {
            if session.demoMode {
                Chip(icon: "play.circle", text: "Demo", on: true)
            } else {
                Chip(icon: "airpods", text: session.airPodsLive ? "AirPods" : "No AirPods", on: session.airPodsLive)
            }
            Spacer()
            Text("Nudge after \(durationLabel(session.demoMode ? 6 : session.alertAfter)) past \(Int(session.slouchAngle))°")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.secondary)
        }
    }

    private var readout: some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 2) {
                Text("\(Int(max(0, session.tilt).rounded()))°")
                    .font(.system(size: 56, weight: .heavy, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(session.isRunning ? stateColor : .white)
                Text("head forward")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 2) {
                Text(statusTitle)
                    .font(.title2.bold())
                    .foregroundStyle(session.isRunning ? stateColor : .secondary)
                if session.isSlouching {
                    Text("for \(clock(session.slouchDuration))")
                        .font(.caption)
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    private var statusTitle: String {
        switch session.phase {
        case .idle: "Not watching"
        case .calibrating: "Sit tall…"
        case .watching: nudging ? "Sit up!" : session.isSlouching ? "Leaning in" : "Upright"
        }
    }

    private var stats: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                StatLine(label: "Upright", value: session.uprightShare.map { "\(Int(($0 * 100).rounded()))%" } ?? "–")
                Spacer()
                StatLine(label: "Nudges", value: "\(session.alertCount)")
                Spacer()
                StatLine(label: "Watching", value: clock(session.uprightTime + session.slouchTime))
            }
            if let line = usualLine {
                Text(line).font(.footnote).foregroundStyle(.secondary)
            }
        }
        .padding(16)
        .background(RoundedRectangle(cornerRadius: 22).fill(Palette.card))
    }

    /// How this session compares to how you usually sit.
    private var usualLine: String? {
        guard let usual = session.baseline?.usualTilt else {
            return session.typicalTilt.map { "Mostly \(Int(max(0, $0).rounded()))° forward this time. After a couple of sessions you'll see how that compares to usual." }
        }
        guard let now = session.typicalTilt else { return "You usually sit about \(Int(max(0, usual).rounded()))° forward." }
        let d = Int((now - usual).rounded())
        if abs(d) < 2 { return "Mostly \(Int(max(0, now).rounded()))° forward, about your usual." }
        return "Mostly \(Int(max(0, now).rounded()))° forward, \(abs(d))° \(d > 0 ? "more" : "less") than usual."
    }

    private var chart: some View {
        Card(title: "Head angle") {
            Chart {
                ForEach(Array(session.timeline.enumerated()), id: \.offset) { _, point in
                    AreaMark(x: .value("Time", point.time), y: .value("Forward", max(0, point.tilt)))
                        .foregroundStyle(Palette.hit.opacity(0.15))
                    LineMark(x: .value("Time", point.time), y: .value("Forward", max(0, point.tilt)))
                        .foregroundStyle(Palette.hit)
                }
                RuleMark(y: .value("Slouch", session.slouchAngle))
                    .lineStyle(StrokeStyle(lineWidth: 1.5, dash: [5, 5]))
                    .foregroundStyle(Palette.miss.opacity(0.8))
            }
            .chartYScale(domain: 0...max(40, (session.timeline.map(\.tilt).max() ?? 0) + 5))
            .chartXAxis(.hidden)
            .frame(height: 120)
        }
    }

    private var hint: some View {
        Group {
            if !session.demoMode && !session.airPodsLive && !session.isRunning {
                Text("Put your AirPods in to start. Turn on Demo mode in settings to see how it works.")
            } else if session.phase == .watching {
                Text("You can lock your phone. You'll hear a soft chime if you stay hunched over.")
            } else if !session.isRunning && session.baseline != nil {
                Text("Tap start. Spotter remembers how you sit tall, so it starts watching straight away.")
            } else if !session.isRunning {
                Text("Sit up straight, then tap start. Your AirPods measure how far your head tips forward from there, and Spotter remembers it.")
            }
        }
        .font(.footnote)
        .foregroundStyle(.secondary)
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
    }

    private var startButton: some View {
        Button {
            session.isRunning ? session.stop() : session.start()
        } label: {
            Text(session.isRunning ? "Stop" : "Start watching")
                .font(.title3.bold())
                .frame(maxWidth: .infinity)
                .padding(.vertical, 18)
                .background(Capsule().fill(session.isRunning ? Color.white.opacity(0.14) : Palette.hit))
                .foregroundStyle(session.isRunning ? .white : .black)
        }
        .buttonStyle(.plain)
        .disabled(!session.isRunning && !session.demoMode && !session.airPodsLive)
        .opacity(!session.isRunning && !session.demoMode && !session.airPodsLive ? 0.4 : 1)
    }
}

func clock(_ seconds: TimeInterval) -> String {
    let s = Int(seconds)
    return s >= 3600 ? String(format: "%d:%02d:%02d", s / 3600, s / 60 % 60, s % 60) : String(format: "%d:%02d", s / 60, s % 60)
}

func durationLabel(_ seconds: TimeInterval) -> String {
    seconds < 60 ? "\(Int(seconds))s" : "\(Int(seconds / 60)) min"
}

/// Side-on figure at a desk; the head and neck tip forward with your real head angle.
struct PostureFigureView: View {
    var tilt: Double
    var slouchAngle: Double
    var color: Color

    var body: some View {
        Canvas { context, size in
            let world = CGRect(x: -0.45, y: -0.05, width: 1.55, height: 1.45)
            let scale = min(size.width / world.width, size.height / world.height)
            let offsetX = (size.width - world.width * scale) / 2
            let offsetY = (size.height - world.height * scale) / 2
            func p(_ x: Double, _ y: Double) -> CGPoint {
                CGPoint(x: offsetX + (x - world.minX) * scale, y: size.height - offsetY - (y - world.minY) * scale)
            }
            func line(_ points: [(Double, Double)]) -> Path {
                var path = Path()
                path.move(to: p(points[0].0, points[0].1))
                for q in points.dropFirst() { path.addLine(to: p(q.0, q.1)) }
                return path
            }
            let rad = { (d: Double) in d * .pi / 180 }
            let headTilt = max(-10, min(60, tilt))

            // Floor, chair, desk, laptop.
            let furniture = StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round)
            context.stroke(line([(world.minX + 0.05, 0), (world.maxX - 0.05, 0)]), with: .color(Palette.faint), lineWidth: 2)
            context.stroke(line([(-0.3, 0.98), (-0.25, 0.45), (0.12, 0.45)]), with: .color(Palette.faint), style: furniture)
            context.stroke(line([(-0.08, 0.45), (-0.08, 0)]), with: .color(Palette.faint), style: furniture)
            context.stroke(line([(0.55, 0.74), (1.05, 0.74)]), with: .color(Palette.faint), style: furniture)
            context.stroke(line([(0.98, 0.74), (0.98, 0)]), with: .color(Palette.faint), style: furniture)
            context.stroke(line([(0.62, 0.755), (0.84, 0.755), (0.92, 1.0)]), with: .color(Palette.faint.opacity(1.6)), style: furniture)

            // Body: torso leans a little with the head, as it does when you hunch.
            let hip = (-0.12, 0.52)
            let lean = rad(headTilt * 0.3)
            let shoulder = (hip.0 + sin(lean) * 0.5, hip.1 + cos(lean) * 0.5)
            let headAngle = rad(headTilt)
            let neckEnd = (shoulder.0 + sin(headAngle) * 0.07, shoulder.1 + cos(headAngle) * 0.07)
            let head = (shoulder.0 + sin(headAngle) * 0.17, shoulder.1 + cos(headAngle) * 0.17)

            // Where your head is when you sit tall.
            let uprightHead = (hip.0 + 0, hip.1 + 0.5 + 0.17)
            let ghostR = 0.1 * scale
            let ghostCenter = p(uprightHead.0, uprightHead.1)
            context.stroke(Path(ellipseIn: CGRect(x: ghostCenter.x - ghostR, y: ghostCenter.y - ghostR, width: ghostR * 2, height: ghostR * 2)),
                           with: .color(Palette.faint.opacity(0.6)), style: StrokeStyle(lineWidth: 2, dash: [3, 5]))

            let limb = StrokeStyle(lineWidth: max(6, scale * 0.045), lineCap: .round, lineJoin: .round)
            context.stroke(line([(0.42, 0.0), (0.3, 0.0), (0.3, 0.5), hip, shoulder]), with: .color(Palette.figure), style: limb)
            context.stroke(line([shoulder, (shoulder.0 + 0.26, shoulder.1 - 0.24), (0.68, 0.78)]), with: .color(Palette.figure), style: limb)
            context.stroke(line([shoulder, neckEnd]), with: .color(color), style: limb)
            let hr = 0.1 * scale
            let hc = p(head.0, head.1)
            context.fill(Path(ellipseIn: CGRect(x: hc.x - hr, y: hc.y - hr, width: hr * 2, height: hr * 2)), with: .color(color))
            let ear = CGRect(x: hc.x - hr * 0.25, y: hc.y - hr * 0.15, width: hr * 0.4, height: hr * 0.55)
            context.fill(Path(roundedRect: ear, cornerRadius: hr * 0.2), with: .color(Palette.background.opacity(0.6)))
        }
        .accessibilityElement()
        .accessibilityLabel("Head tipped \(Int(max(0, tilt))) degrees forward")
    }
}

struct PostureSettingsView: View {
    @Bindable var session: PostureSession
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    VStack(alignment: .leading) {
                        HStack {
                            Text("Slouch angle")
                            Spacer()
                            Text("\(Int(session.slouchAngle))°").monospacedDigit().foregroundStyle(.secondary)
                        }
                        Slider(value: $session.slouchAngle, in: 8...30, step: 1)
                    }
                    Picker("Nudge after", selection: $session.alertAfter) {
                        Text("30 seconds").tag(30.0)
                        Text("1 minute").tag(60.0)
                        Text("2 minutes").tag(120.0)
                        Text("5 minutes").tag(300.0)
                    }
                } footer: {
                    Text("How far your head can tip forward from sitting tall, and for how long, before you hear a soft chime. Short glances down don't count.")
                }
                Section {
                    if session.baseline != nil {
                        Button("Sit tall again") { session.clearBaseline() }
                    } else {
                        Text("Not set yet").foregroundStyle(.secondary)
                    }
                } header: {
                    Text("Sit-tall baseline")
                } footer: {
                    if let baseline = session.baseline {
                        Text("Saved \(baseline.recordedAt.formatted(date: .abbreviated, time: .omitted)). If your AirPods sit differently in your ears, sit tall again to reset it. Your usual tilt starts over too.")
                    } else {
                        Text("Set the first time you start watching.")
                    }
                }
                Section {
                    Toggle("Demo mode", isOn: $session.demoMode)
                } footer: {
                    Text("Demo mode plays a pretend minute at a desk, with a nudge after 6 seconds of slouching.")
                }
            }
            .navigationTitle("Posture settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
        .preferredColorScheme(.dark)
    }
}

#Preview {
    PostureFigureView(tilt: 25, slouchAngle: 15, color: Palette.miss)
        .frame(height: 260)
        .background(Palette.background)
}
