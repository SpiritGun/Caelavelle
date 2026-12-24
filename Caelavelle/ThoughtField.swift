import SwiftUI

/// The thoughts floating in the star field, and the lights of those kept for tomorrow.
struct ThoughtField: View {
    let session: Session
    let isPaused: Bool

    var body: some View {
        GeometryReader { geometry in
            TimelineView(.animation(paused: isPaused)) { _ in
                let now = session.elapsed
                ZStack {
                    ForEach(session.farewells, id: \.thought.id) { farewell in
                        FarewellLabel(label: farewell.thought.label, age: now - farewell.leftAt,
                                      reduceMotion: session.reduceMotion)
                            .modifier(ThoughtPlacement(thought: farewell.thought, time: farewell.leftAt,
                                                       size: geometry.size, reduceMotion: session.reduceMotion))
                    }
                    ForEach(session.thoughts) { thought in
                        ThoughtStar(session: session, thought: thought, age: now - thought.appearedAt)
                            .modifier(ThoughtPlacement(thought: thought, time: now, size: geometry.size,
                                                       reduceMotion: session.reduceMotion))
                    }
                    ForEach(Array(session.savedLights.enumerated()), id: \.element.id) { index, light in
                        savedLight(light, index: index, now: now, size: geometry.size)
                    }
                    if let latest = session.savedLights.last {
                        promise(age: now - latest.leftAt)
                            .position(x: geometry.size.width / 2, y: geometry.size.height * 0.5)
                    }
                }
            }
        }
        .ignoresSafeArea()
    }

    /// Rises to its place in the sky, lingers through the countdown and dissolves with the breath.
    @ViewBuilder
    private func savedLight(_ light: Departure, index: Int, now: TimeInterval, size: CGSize) -> some View {
        let fade = 1 - min(1, max(0, ((session.journeyTime ?? 0) - Journey.countdownEnds - 18) / 26))
        if fade > 0 {
            let progress = session.reduceMotion ? 1 : min(1, (now - light.leftAt) / 2.6)
            let travel = 1 - pow(1 - progress, 3)
            let from = ThoughtLayout.star(of: light, in: size, reduceMotion: session.reduceMotion)
            let to = ThoughtLayout.savedLight(index, in: size)
            Text(verbatim: "✦")
                .font(.custom("Georgia", fixedSize: 24))
                .foregroundStyle(Color(red: 1, green: 0.94, blue: 0.73))
                .shadow(color: Color(red: 1, green: 0.84, blue: 0), radius: 4)
                .shadow(color: .orange, radius: 9)
                .scaleEffect(1.6 + (0.39 - 1.6) * travel)
                .opacity((1 - 0.2 * travel) * fade)
                .position(x: from.x + (to.x - from.x) * travel, y: from.y + (to.y - from.y) * travel)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }

    @ViewBuilder
    private func promise(age: TimeInterval) -> some View {
        let progress = age / 2.5
        if progress < 1 {
            Text(session.saved.isStoredOnDevice ? "It can wait until tomorrow." : "Could not save for tomorrow.")
                .font(.custom("Georgia-Italic", size: 21))
                .multilineTextAlignment(.center)
                .foregroundStyle(Color(red: 1, green: 0.898, blue: 0.686))
                .shadow(color: .black, radius: 4)
                .opacity(progress < 0.25 ? progress / 0.25 : progress < 0.65 ? 1 : (1 - progress) / 0.35)
                .allowsHitTesting(false)
        }
    }
}

/// Puts a thought at its wandering place. The star stays put however large the text is.
private struct ThoughtPlacement: ViewModifier {
    let thought: Thought
    let time: TimeInterval
    let size: CGSize
    let reduceMotion: Bool

    static let height: CGFloat = 76

    func body(content: Content) -> some View {
        let middle = ThoughtLayout.center(slot: thought.slot, appearedAt: thought.appearedAt, isCustom: thought.isCustom,
                                          at: time, in: size, reduceMotion: reduceMotion)
        // The glyph's middle is 23 points from the top: 10 of padding and half of its 26.
        let starY = middle.y - CGFloat(ThoughtLayout.starLift)
        content
            .frame(width: min(size.width * 0.39, 330), height: Self.height, alignment: .top)
            .position(x: middle.x, y: starY - 23 + Self.height / 2)
    }
}

private struct ThoughtStar: View {
    let session: Session
    let thought: Thought
    let age: TimeInterval

    @GestureState private var isTouching = false

    var body: some View {
        let reduceMotion = session.reduceMotion
        let isPressed = session.pressedThought == thought.id
        // The first three emerge from the haze. New ones arrive as a spark that settles.
        let arrival = thought.isCustom ? 1 : min(1, age / (reduceMotion ? 0.24 : 1.55))
        let settled = 1 - (1 - arrival) * (1 - arrival)
        let spark = thought.isCustom && !reduceMotion ? 1.6 * pow(1 - min(1, age / 1.4), 2) : 0
        let glow = pulse

        VStack(spacing: 0) {
            Text(verbatim: "✦")
                .font(.custom("Georgia", fixedSize: 26))
                .foregroundStyle(Color(red: 1, green: 0.894, blue: 0.647))
                .shadow(color: Color(red: 1, green: 0.80, blue: 0.35), radius: isPressed ? 7 : 3 + glow)
                .shadow(color: Color(red: 1, green: 0.60, blue: 0.10), radius: isPressed ? 17 : 8.5 + 3.5 * glow)
                .opacity(isPressed ? 1 : 0.72 + 0.28 * glow)
                .scaleEffect(isPressed ? 1.9 : 0.87 + 0.23 * glow + spark)
                .animation(.easeInOut(duration: Session.saveThreshold), value: isPressed)
                .frame(height: 26)
            ThoughtLabel(text: thought.label)
        }
        .padding(.top, 10)
        .opacity(settled)
        .blur(radius: reduceMotion ? 0 : 3 * (1 - settled))
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .contentShape(Rectangle())
        .gesture(press)
        .onChange(of: isTouching) { _, touching in
            guard !touching else { return }
            // Runs after a normal lift has been handled, so this only catches interruptions.
            let id = thought.id
            DispatchQueue.main.async { session.thoughtPressCancelled(id) }
        }
        .accessibilityElement()
        .accessibilityLabel(thought.label)
        .accessibilityHint("Releases this thought")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { session.release(thought.id) }
        .accessibilityAction(named: "Save for tomorrow") { session.keep(thought.id) }
    }

    /// Lift to release, stay to save, slide away to change your mind. `Session` keeps the time.
    private var press: some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .global)
            .updating($isTouching) { _, state, _ in
                state = true
            }
            .onChanged { value in
                if value.translation == .zero {
                    session.thoughtPressBegan(thought.id)
                } else if hypot(value.translation.width, value.translation.height) > 22 {
                    session.thoughtPressCancelled(thought.id)
                }
            }
            .onEnded { _ in session.thoughtPressEnded(thought.id) }
    }

    /// Breathes between 0 and 1 every six seconds. Neighbors are out of step.
    private var pulse: Double {
        guard !session.reduceMotion else { return 0.5 }
        let phase = ((age + (thought.slot % 2 == 1 ? 2.4 : 0)) / 3).truncatingRemainder(dividingBy: 2)
        return ease(phase < 1 ? phase : 2 - phase)
    }
}

/// The words of a thought that has just gone, sinking out of focus.
private struct FarewellLabel: View {
    let label: String
    let age: TimeInterval
    let reduceMotion: Bool

    var body: some View {
        let progress = min(1, max(0, age / Session.farewellDuration))
        ThoughtLabel(text: label)
            .padding(.top, 36)
            .opacity(1 - progress)
            .blur(radius: reduceMotion ? 0 : 3.5 * progress)
            .offset(y: reduceMotion ? 0 : 14 * progress)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

private struct ThoughtLabel: View {
    let text: String

    var body: some View {
        Text(verbatim: text)
            .font(.custom("Georgia-Italic", size: 17))
            .foregroundStyle(Color(red: 1, green: 0.929, blue: 0.839))
            .shadow(color: .black, radius: 4)
            .lineLimit(1)
    }
}
