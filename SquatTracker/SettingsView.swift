import SquatCore
import SwiftUI

struct SettingsView: View {
    @Bindable var session: SquatSession
    @Environment(\.dismiss) private var dismiss
    @State private var confirmClear = false

    private var baselineSection: some View {
        Section {
            if let baseline = session.baseline {
                BaselineGrid(baseline: baseline).padding(.vertical, 4)
                Button("Redo baseline") {
                    dismiss()
                    session.startBaseline()
                }
                Button("Clear baseline", role: .destructive) { confirmClear = true }
            } else {
                Button("Set your baseline") {
                    dismiss()
                    session.startBaseline()
                }
            }
        } header: {
            Text("Baseline")
        } footer: {
            if let baseline = session.baseline {
                Text("Saved \(baseline.recordedAt.formatted(date: .abbreviated, time: .omitted))\(session.demoMode ? " in demo mode" : ""). Every set is compared to it.")
            } else {
                Text("Do \(SquatBaseline.repsToCapture) of your best squats once. Spotter sets your depth goal from them and compares every set to them.")
            }
        }
    }

    var body: some View {
        NavigationStack {
            Form {
                baselineSection
                Section {
                    VStack(alignment: .leading) {
                        HStack {
                            Text("Depth goal")
                            Spacer()
                            Text("\(Int(session.targetAngle))°").monospacedDigit().foregroundStyle(.secondary)
                        }
                        Slider(value: $session.targetAngle, in: 70...115, step: 5)
                    }
                } footer: {
                    Text("Thigh angle from vertical. 90° is thigh parallel to the floor; more is below parallel. You get a chime and a buzz when you hit it.")
                }

                Section {
                    Toggle("Voice coach", isOn: $session.voiceOn)
                    Toggle("Demo mode", isOn: $session.demoMode)
                } footer: {
                    Text("Demo mode plays a pretend set without using the sensors.")
                }

                Section("How it works") {
                    Text("Your phone sits in your front pocket and tilts with your thigh, so it measures how deep you go. Your AirPods' motion sensors track your head: how far it drops and whether you look down. Everything stays on your phone.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle("Settings")
            .confirmationDialog("Clear your baseline?", isPresented: $confirmClear, titleVisibility: .visible) {
                Button("Clear baseline", role: .destructive) { session.clearBaseline() }
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
        .preferredColorScheme(.dark)
    }
}
