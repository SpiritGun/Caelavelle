import SwiftUI

@main
struct SnoozmosApp: App {
    var body: some Scene {
        WindowGroup {
            NightView()
                .preferredColorScheme(.dark)
                .statusBarHidden()
                .persistentSystemOverlays(.hidden)
        }
    }
}
