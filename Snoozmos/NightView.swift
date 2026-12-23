import SwiftUI

struct EntranceView: View {
    @State private var session = Session()
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        EntranceCanvas(session: session, isPaused: scenePhase == .background)
            .ignoresSafeArea()
            .background(Color.black.ignoresSafeArea())
            .accessibilityElement()
            .accessibilityLabel("Sleep")
            .accessibilityAddTraits(.isButton)
            .accessibilityIdentifier("sleep")
            .accessibilityAction { session.enter() }
            .accessibilityAction(named: "3 AM Rescue") { session.beginRescue() }
            #if DEBUG || QA
            .overlay(alignment: .bottom) {
                if EntranceClock.frozenTime == nil { GestureReadout(session: session) }
            }
            #endif
            .onChange(of: scenePhase) { _, phase in
                if phase == .active { session.resume() } else { session.suspend() }
            }
    }
}

#if DEBUG || QA
/// Temporary Phase 1 feedback. Compiled out of release builds, kept in QA builds.
private struct GestureReadout: View {
    let session: Session

    var body: some View {
        Text(message)
            .font(.system(.footnote, design: .serif).italic())
            .foregroundStyle(Color(red: 0.75, green: 0.63, blue: 0.48))
            .padding(.bottom, 24)
            .allowsHitTesting(false)
            .accessibilityIdentifier("gesture-readout")
    }

    private var message: String {
        switch session.lastOutcome {
        case nil: "Debug · tap or hold SLEEP"
        case .enter: "Debug \(session.outcomeCount) · tap, would enter"
        case .rescue: "Debug \(session.outcomeCount) · hold, would begin rescue"
        case .cancelled: "Debug \(session.outcomeCount) · cancelled"
        }
    }
}
#endif
