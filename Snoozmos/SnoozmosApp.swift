import SwiftUI

@main
struct SnoozmosApp: App {
    var body: some Scene {
        WindowGroup {
            EntranceView()
                .preferredColorScheme(.dark)
                .statusBarHidden()
                .persistentSystemOverlays(.hidden)
        }
    }
}
