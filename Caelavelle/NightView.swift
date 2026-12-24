import QuartzCore
import SwiftUI

struct NightView: View {
    /// Places beside the ritual, reached from the title.
    private enum Room: Equatable {
        case sounds
        case listening(Sound, minutes: Int)
        case silence

        var isListening: Bool { self != .sounds }
    }

    @State private var session: Session
    @State private var sound = Soundscape()
    @State private var listener = ExhaleListener()
    @State private var room: Room?
    private let reminder = MorningReminder.shared
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init() {
        let saved = LaunchOptions.isFreshStart
            ? SavedThoughts(file: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
            : SavedThoughts()
        let session = Session(clock: CACurrentMediaTime, saved: saved)
        #if DEBUG
        if let time = LaunchOptions.journeyTime { session.jump(toJourney: time) }
        #endif
        _session = State(initialValue: session)
    }

    /// Nothing is drawn at black, out of sight or behind another place.
    private var isStill: Bool {
        scenePhase == .background || session.stage == .dark || session.isResting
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
        .onChange(of: session.isResting) { _, isResting in
            if isResting { listener.stop() }
            keepScreenAwake()
        }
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
                case .thoughts:
                    ThoughtBar(session: session)
                        .transition(.asymmetric(insertion: .opacity.combined(with: .offset(y: 4)), removal: .identity))
                default:
                    EmptyView()
                }
                if session.farewell.isWaiting {
                    FarewellPrompt(session: session, listener: listener).transition(.opacity)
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
                .accessibilityLabel("Sleep")
                .accessibilityAddTraits(.isButton)
                .accessibilityIdentifier("sleep")
                .accessibilityAction { session.enter() }
                .accessibilityAction(named: "3 AM Rescue") { session.beginRescue() }
                .accessibilityHidden(session.stage != .entrance)
            if !session.thoughts.isEmpty || !session.farewells.isEmpty || !session.savedLights.isEmpty {
                ThoughtField(session: session, isPaused: isStill)
            }
            if session.isResting {
                Color.clear
                    .contentShape(Rectangle())
                    .onTapGesture { session.stayAwake() }
                    .accessibilityHidden(true)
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
                    .accessibilityLabel("Return to Sleep")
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
        listener.onExhale = { [session] in session.exhale() }
        listener.onChange = { [sound] in sound.setListening($0) }
        sound.onListeningEnded = {
            // If the sound could not start, the screen says so instead of going dark.
            if room?.isListening == true, sound.isWorking { room = .silence }
        }
    }

    private func stageChanged(to stage: Session.Stage) {
        switch stage {
        case .entering, .rescue: sound.playJourney()
        case .waking: sound.stop(over: 0.9)
        case .entrance where reminder.openedDay == nil: sound.playLanding()
        default: break
        }
        keepScreenAwake()
    }

    private func farewellChanged(to stage: Farewell.Stage) {
        switch stage {
        case .awaitingFirst, .awaitingLast: listener.startOver()
        case .fading:
            listener.stop()
            sound.stop(over: Farewell.soundFade)
        default: break
        }
    }

    private func phaseChanged(to phase: ScenePhase) {
        switch phase {
        case .active:
            session.resume()
            session.saved.loadIfNeeded()
            if reminder.openedDay == nil { sound.enteredForeground() }
            if !LaunchOptions.isFreshStart { Task { await reminder.sync(with: session.saved) } }
        case .background:
            session.suspend()
            listener.stop()
            sound.enteredBackground()
        default:
            session.cancelPresses()
        }
        keepScreenAwake()
    }

    /// The morning page replaces the night completely: no music, no microphone, no drawing behind it.
    private func morningChanged(isOpen: Bool) {
        guard isOpen else { return }
        room = nil
        listener.stop()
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
        UIApplication.shared.isIdleTimerDisabled = scenePhase == .active && session.stage.isPassive && !session.isResting
    }
}

/// Asks for a gentle breath out. A tap always does the same.
private struct FarewellPrompt: View {
    let session: Session
    let listener: ExhaleListener

    var body: some View {
        VStack(spacing: 10) {
            Text(session.farewell.stage == .awaitingLast ? "One last gentle exhale" : "Gently breathe out")
                .font(.custom("Georgia-Italic", size: 17))
                .tracking(0.9)
                .foregroundStyle(Color(hex: 0xd5bf98))
                .shadow(color: Color(hex: 0xb78a44).opacity(0.25), radius: 6)
            HStack(spacing: 10) {
                button(listener.state == .listening ? "Listening · tap to stop"
                       : listener.state == .connecting ? "Connecting…" : "Enable microphone") {
                    session.stayAwake()
                    listener.toggle()
                }
                .disabled(listener.state == .connecting)
                button("Tap instead") { session.exhale() }
                    .accessibilityIdentifier("exhale")
            }
            Text(note)
                .font(.system(.caption2))
                .multilineTextAlignment(.center)
                .foregroundStyle(Color(hex: 0xad9c85))
        }
        .padding(.horizontal, 18)
        .padding(.bottom, 34)
    }

    private var note: String {
        if session.isResting { return "Tap to continue whenever you’re ready" }
        switch listener.state {
        case .listening: return "Breathe comfortably near the mic · or tap instead"
        case .unavailable: return "Microphone unavailable or not allowed · tap instead"
        default: return "Optional · Breath sound stays on this device"
        }
    }

    private func button(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.custom("Georgia", size: 13))
                .foregroundStyle(Color(hex: 0xbaab94))
                .padding(.horizontal, 16)
                .frame(minHeight: 44)
                .background(Color(hex: 0x0d0b12).opacity(0.72), in: Capsule())
                .overlay(Capsule().strokeBorder(Color(hex: 0xcba971).opacity(0.22)))
                .contentShape(Capsule())
        }
    }
}

extension Color {
    init(hex: UInt32) {
        self.init(red: Double(hex >> 16 & 255) / 255, green: Double(hex >> 8 & 255) / 255, blue: Double(hex & 255) / 255)
    }
}
