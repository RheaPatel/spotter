import SwiftUI

@main
struct SquatTrackerApp: App {
    var body: some Scene {
        WindowGroup {
            TabView {
                SquatView()
                    .tabItem { Label("Squat", systemImage: "figure.strengthtraining.functional") }
                PostureView()
                    .tabItem { Label("Posture", systemImage: "figure.seated.side.right") }
            }
            .preferredColorScheme(.dark)
            .tint(Palette.hit)
            .onAppear { AirPodsMotion.shared.start() }
        }
    }
}
