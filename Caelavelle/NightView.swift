import QuartzCore
import SwiftUI

struct NightView: View {
    /// Places beside the ritual, reached from the moon.
    private enum Room: Equatable {
        case sounds
        case listening(Sound, minutes: Int)
        case silence

        var isListening: Bool { self != .sounds }
    }

    @State private var session: Session
    @State private var sound = Soundscape()
    @State private var room: Room?
    private let reminder = MorningReminder.shared
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init() {
        let saved = LaunchOptions.isFreshStart
            ? SavedThoughts(file: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
            : SavedThoughts()
        let session = LaunchOptions.isFreshStart
            ? Session(clock: CACurrentMediaTime, saved: saved, dealThoughts: { ["Tomorrow", "Can I?", "Less time"] })
            : Session(clock: CACurrentMediaTime, saved: saved)
        #if DEBUG
        if let time = LaunchOptions.journeyTime { session.jump(toJourney: time) }
        #endif
        _session = State(initialValue: session)
    }

    /// Nothing is drawn at black, out of sight or behind another place.
    private var isStill: Bool {
        scenePhase == .background || session.stage == .dark
            || room?.isListening == true || reminder.openedDay != nil
    }

    var body: some View {
        ZStack {
            night.accessibilityHidden(room != nil || reminder.openedDay != nil)
            places
            if let day = reminder.openedDay {
                MorningView(saved: session.saved, day: day) { reminder.openedDay = nil }
                    .transition(.opacity)
            }
        }
        .animation(.easeOut(duration: 0.8), value: reminder.openedDay)
        .onChange(of: reduceMotion, initial: true) { _, value in session.reduceMotion = value }
        .onChange(of: session.stage) { _, stage in stageChanged(to: stage) }
        .onChange(of: session.farewell.stage) { _, stage in farewellChanged(to: stage) }
        .onChange(of: scenePhase, initial: true) { _, phase in phaseChanged(to: phase) }
        .onChange(of: reminder.openedDay, initial: true) { _, day in morningChanged(isOpen: day != nil) }
        .onChange(of: session.saved.items.count) { before, after in savedCountChanged(from: before, to: after) }
        .onAppear(perform: connect)
    }

    // MARK: The night

    private var night: some View {
        ZStack {
            sky.ignoresSafeArea()
            VStack(spacing: 0) {
                Spacer(minLength: 0)
                switch session.stage {
                case .entrance:
                    SoundWaveButton(isEnabled: sound.isEnabled, reduceMotion: reduceMotion, action: openSounds)
                        .transition(.opacity)
                case .thoughts, .emptying:
                    ThoughtBar(session: session, isPaused: isStill)
                        .transition(.asymmetric(insertion: .opacity.combined(with: .offset(y: 4)), removal: .identity))
                default:
                    EmptyView()
                }
                if session.farewell.isWaiting {
                    FarewellPrompt(text: farewellText).transition(.opacity)
                }
            }
            .animation(.easeOut(duration: reduceMotion ? 0.2 : 1.4), value: session.stage)
            .animation(.easeOut(duration: reduceMotion ? 0.2 : 1.8), value: session.farewell.isWaiting)
            if reminder.isNoticeShown { notice }
        }
    }

    /// Fills the screen and stays put when the keyboard appears.
    private var sky: some View {
        ZStack {
            Color.black
            NightCanvas(session: session, isPaused: isStill) { sound.playLanding() }
                .accessibilityElement()
                .accessibilityLabel("Begin the night")
                .accessibilityAddTraits(.isButton)
                .accessibilityIdentifier("moon")
                .accessibilityAction { session.enter() }
                .accessibilityAction(named: "3 AM Rescue") { session.beginRescue() }
                .accessibilityHidden(session.stage != .entrance)
            if session.stage.showsThoughts, !session.thoughts.isEmpty || !session.farewells.isEmpty {
                ThoughtField(session: session, isPaused: isStill)
            }
            if session.farewell.isWaiting { exhaleButton }
            if session.stage == .dark { returnButton }
        }
    }

    private var farewellText: String {
        session.farewell.stage == .awaitingLast ? "One last gentle exhale" : "Gently breathe out"
    }

    /// The light follows the breath by itself. A touch anywhere lets it go sooner.
    private var exhaleButton: some View {
        Button { session.exhale() } label: { Color.clear.contentShape(Rectangle()) }
            .buttonStyle(.plain)
            .accessibilityLabel(farewellText)
            .accessibilityIdentifier("exhale")
    }

    /// True black over a sky that has stopped drawing. A touch anywhere brings the moon back.
    private var returnButton: some View {
        Button { session.wake() } label: { Color.black }
            .buttonStyle(.plain)
            .accessibilityLabel("Return to the moon")
            .accessibilityIdentifier("return")
    }

    private var notice: some View {
        Text("Your thought is saved. To see it in the morning, allow notifications for Caelavelle in Settings.")
            .font(.custom("Georgia-Italic", size: 15))
            .multilineTextAlignment(.center)
            .foregroundStyle(Color(hex: 0xffe5af))
            .shadow(color: .black, radius: 4)
            .padding(.horizontal, 36)
            .padding(.top, 24)
            .frame(maxHeight: .infinity, alignment: .top)
            .allowsHitTesting(false)
            .transition(.opacity)
    }

    // MARK: Beside the night

    private var places: some View {
        ZStack {
            if room == .sounds {
                SoundsView(sound: sound, close: closeSounds, listen: listen)
                    .transition(reduceMotion ? .opacity : .glass)
            }
            if case .listening(let sound, let minutes) = room {
                ListeningView(sound: sound, minutes: minutes, isWorking: self.sound.isWorking,
                              reduceMotion: reduceMotion, close: stopListening)
                    .transition(.opacity)
            }
            if room == .silence {
                Button(action: stopListening) { Color.black.ignoresSafeArea() }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Return to the moon")
            }
        }
    }

    private func openSounds() {
        guard session.stage == .entrance else { return }
        session.cancelPresses()
        sound.playLanding()
        withAnimation(.timingCurve(0.16, 1, 0.3, 1, duration: reduceMotion ? 0.01 : 0.92)) { room = .sounds }
    }

    private func closeSounds() {
        withAnimation(.easeInOut(duration: reduceMotion ? 0.01 : 0.62)) { room = nil }
        sound.playLanding()
    }

    private func listen(to choice: Sound, minutes: Int) {
        withAnimation(.easeInOut(duration: 0.6)) { room = .listening(choice, minutes: minutes) }
        sound.setEnabled(true)
        sound.play(choice, for: .listening, minutes: Double(minutes))
    }

    private func stopListening() {
        room = nil
        sound.stop(over: 1.2)
        sound.playLanding()
    }

    // MARK: Events

    private func connect() {
        sound.onListeningEnded = {
            // If the sound could not start, the screen says so instead of going dark.
            if room?.isListening == true, sound.isWorking { room = .silence }
        }
    }

    private func stageChanged(to stage: Session.Stage) {
        switch stage {
        // The music of the moon plays on through the thoughts, the mist and the title.
        case .journey, .rescue: sound.playJourney()
        case .waking: sound.playLanding()
        case .entrance where reminder.openedDay == nil: sound.playLanding()
        default: break
        }
        keepScreenAwake()
    }

    private func farewellChanged(to stage: Farewell.Stage) {
        if stage == .fading { sound.stop(over: Farewell.soundFade) }
    }

    /// Music greets the viewer at the moon, from the first moment and after every return to the app.
    private func welcome() {
        guard [.entrance, .entering, .thoughts].contains(session.stage), reminder.openedDay == nil, sound.current == nil else { return }
        if room == nil || room == .sounds { sound.playLanding() }
    }

    private func phaseChanged(to phase: ScenePhase) {
        switch phase {
        case .active:
            session.resume()
            session.saved.loadIfNeeded()
            welcome()
            if !LaunchOptions.isFreshStart { Task { await reminder.sync(with: session.saved) } }
        case .background:
            session.suspend()
            // Only the journey's own music has a timer, so only that may play on behind a locked screen.
            if session.stage == .emptying || session.stage == .falling { sound.playJourney() }
            sound.enteredBackground()
        default:
            session.cancelPresses()
        }
        keepScreenAwake()
    }

    /// The morning page replaces the night completely: no music, no drawing behind it.
    private func morningChanged(isOpen: Bool) {
        guard isOpen else {
            if scenePhase == .active { welcome() }
            return
        }
        room = nil
        session.returnToEntrance()
        session.saved.loadIfNeeded()
        sound.stop(over: 0.5)
    }

    private func savedCountChanged(from before: Int, to after: Int) {
        guard !LaunchOptions.isFreshStart else { return }
        Task {
            if after > before, session.stage != .entrance {
                await reminder.thoughtWasKept(in: session.saved) { isAsking in
                    if isAsking { session.pause() } else { session.resume() }
                }
            } else {
                await reminder.sync(with: session.saved)
            }
        }
    }

    /// The screen stays on only while a sequence is playing, then locks as usual.
    private func keepScreenAwake() {
        UIApplication.shared.isIdleTimerDisabled = scenePhase == .active && session.stage.isPassive
    }
}

/// Asks for a gentle breath out.
private struct FarewellPrompt: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.custom("Georgia-Italic", size: 17))
            .tracking(0.9)
            .multilineTextAlignment(.center)
            .foregroundStyle(Color(hex: 0xd5bf98))
            .shadow(color: Color(hex: 0xb78a44).opacity(0.25), radius: 6)
            .padding(.horizontal, 18)
            .padding(.bottom, 64)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

extension Color {
    init(hex: UInt32) {
        self.init(red: Double(hex >> 16 & 255) / 255, green: Double(hex >> 8 & 255) / 255, blue: Double(hex & 255) / 255)
    }
}
