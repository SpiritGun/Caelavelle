import QuartzCore
import SwiftUI

struct NightView: View {
    @State private var session: Session
    @State private var sound: Soundscape
    @State private var isMorningShown = false
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init() {
        #if DEBUG || QA
        let saved = LaunchOptions.isFreshStart
            ? SavedThoughts(file: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
            : SavedThoughts()
        #else
        let saved = SavedThoughts()
        #endif
        let session = Session(clock: CACurrentMediaTime, saved: saved)
        #if DEBUG || QA
        if let time = LaunchOptions.journeyTime { session.jump(toJourney: time) }
        #endif
        _session = State(initialValue: session)
        _sound = State(initialValue: Soundscape(session: session))
    }

    /// Nothing is drawn at black or out of sight.
    private var isStill: Bool { scenePhase == .background || session.stage == .dark }

    var body: some View {
        ZStack {
            sky.ignoresSafeArea()
            VStack(spacing: 0) {
                if session.stage == .entrance, !session.saved.items.isEmpty {
                    MorningLink(title: "Morning · \(session.saved.items.count)") { isMorningShown = true }
                        .foregroundStyle(Color(red: 0.16, green: 0.12, blue: 0.18))
                        .background(.white.opacity(0.35), in: Capsule())
                        .padding(.trailing, 14)
                        .frame(maxWidth: .infinity, alignment: .trailing)
                }
                Spacer(minLength: 0)
                if session.stage == .thoughts {
                    ThoughtBar(session: session, sound: sound) { isMorningShown = true }
                        .transition(.asymmetric(insertion: .opacity.combined(with: .offset(y: 4)), removal: .identity))
                }
            }
            .animation(.easeOut(duration: reduceMotion ? 0.2 : 1.4), value: session.stage == .thoughts)
        }
        .fullScreenCover(isPresented: $isMorningShown) { MorningView(saved: session.saved) }
        .onChange(of: reduceMotion, initial: true) { _, value in session.reduceMotion = value }
        .onChange(of: isMorningShown) { session.cancelPresses() }
        .onChange(of: session.stage) { _, stage in
            sound.stageChanged(to: stage)
            keepScreenAwake()
        }
        .onChange(of: scenePhase, initial: true) { _, phase in
            switch phase {
            case .active: session.resume()
            case .background: session.suspend()
            default: session.cancelPresses()
            }
            keepScreenAwake()
        }
    }

    /// Fills the screen and stays put when the keyboard appears.
    private var sky: some View {
        ZStack {
            Color.black
            NightCanvas(session: session, isPaused: isStill) { sound.toggle() }
                .accessibilityElement()
                .accessibilityLabel("Sleep")
                .accessibilityAddTraits(.isButton)
                .accessibilityIdentifier("sleep")
                .accessibilityAction { session.enter() }
                .accessibilityAction(named: "3 AM Rescue") { session.beginRescue() }
                .accessibilityAction(named: sound.timer == .off ? "Turn sound on" : "Turn sound off") { sound.toggle() }
                .accessibilityHidden(session.stage != .entrance)
            if !session.thoughts.isEmpty || !session.farewells.isEmpty || !session.savedLights.isEmpty {
                ThoughtField(session: session, isPaused: isStill)
            }
            if session.stage == .dark { returnButton }
        }
    }

    /// True black over a sky that has stopped drawing. A touch anywhere brings the title back.
    private var returnButton: some View {
        Button { session.wake() } label: { Color.black }
            .buttonStyle(.plain)
            .accessibilityLabel("Return to Sleep")
            .accessibilityIdentifier("return")
    }

    /// The screen stays on only while a sequence is playing, then locks as usual.
    private func keepScreenAwake() {
        UIApplication.shared.isIdleTimerDisabled = scenePhase == .active && session.stage.isPassive
    }
}
