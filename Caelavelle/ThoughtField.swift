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
                                      isSaved: farewell.isSaved, reduceMotion: session.reduceMotion)
                            .modifier(ThoughtPlacement(star: farewell.star, width: geometry.size.width))
                    }
                    ForEach(session.thoughts) { thought in
                        ThoughtStar(session: session, thought: thought, age: now - thought.appearedAt)
                            .modifier(ThoughtPlacement(
                                star: session.layout.star(of: thought, at: now, reduceMotion: session.reduceMotion),
                                width: geometry.size.width))
                    }
                    ForEach(Array(session.savedLights.enumerated()), id: \.element.id) { index, light in
                        savedLight(light, index: index, now: now, size: geometry.size)
                    }
                }
            }
            // The controls report their real height once they appear.
            .onChange(of: geometry.size, initial: true) { _, size in
                session.fitThoughts(in: size, above: Double(size.height) * 0.76)
            }
        }
        .ignoresSafeArea()
    }

    /// Rises to its place in the sky, and fades as the orb sets out for the middle.
    @ViewBuilder
    private func savedLight(_ light: Departure, index: Int, now: TimeInterval, size: CGSize) -> some View {
        let fade = Dissolve.savedLightOpacity(at: session.dissolveAge ?? 0)
        if fade > 0 {
            let progress = session.reduceMotion ? 1 : min(1, (now - light.leftAt) / 2.6)
            let travel = 1 - pow(1 - progress, 3)
            let from = light.star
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
}

/// Hangs a thought from its star. The star stays put however long the words are.
private struct ThoughtPlacement: ViewModifier {
    let star: CGPoint
    let width: CGFloat

    private static let height: CGFloat = 110

    func body(content: Content) -> some View {
        // The glyph's middle is 23 points from the top: 10 of padding and half of its 26.
        content
            .frame(width: min(width * 0.42, 330), height: Self.height, alignment: .top)
            .position(x: star.x, y: star.y - 23 + Self.height / 2)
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
                .foregroundStyle(isPressed ? .white : Color(red: 1, green: 0.894, blue: 0.647))
                .shadow(color: Color(red: 1, green: 0.80, blue: 0.35), radius: 3 + glow)
                .shadow(color: Color(red: 1, green: 0.60, blue: 0.10), radius: 8.5 + 3.5 * glow)
                .opacity(isPressed ? 1 : 0.72 + 0.28 * glow)
                .scaleEffect(isPressed ? 1 : 0.87 + 0.23 * glow + spark)
                .animation(.easeOut(duration: 0.2), value: isPressed)
                .frame(height: 26)
                .overlay { if isPressed { HoldRing(progress: session.holdProgress) } }
            ThoughtLabel(text: thought.label)
        }
        .padding(.top, 10)
        .opacity(settled)
        .blur(radius: reduceMotion ? 0 : 3 * (1 - settled))
        .frame(maxWidth: .infinity, minHeight: 58, alignment: .top)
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

/// Fills while a thought is held. Once it is full the thought is saved.
private struct HoldRing: View {
    let progress: Double

    var body: some View {
        let gold = Color(hex: 0xffe1a2), isFull = progress >= 1
        ZStack {
            Circle().stroke(gold.opacity(0.26), lineWidth: 1)
            Circle().trim(from: 0, to: progress)
                .stroke(isFull ? Color(hex: 0xffecca) : gold, style: StrokeStyle(lineWidth: 2, lineCap: .round))
                .rotationEffect(.degrees(-90))
        }
        .frame(width: 42, height: 42)
        .shadow(color: Color(hex: 0xffc471).opacity(isFull ? 0.9 : 0), radius: 4)
        .allowsHitTesting(false)
    }
}

/// The words of a thought that has just gone. Released ones sink out of focus, saved ones rise.
private struct FarewellLabel: View {
    let label: String
    let age: TimeInterval
    let isSaved: Bool
    let reduceMotion: Bool

    var body: some View {
        // The full ring stays for a moment, so that saving is seen to be complete.
        let pause = isSaved && !reduceMotion ? 0.18 : 0
        let linear = min(1, max(0, (age - pause) / (isSaved ? 0.66 : Session.farewellDuration)))
        let progress = 1 - (1 - linear) * (1 - linear)
        VStack(spacing: 0) {
            Color.clear.frame(height: 26)
                .overlay { if isSaved { HoldRing(progress: 1) } }
            ThoughtLabel(text: label)
        }
        .padding(.top, 10)
        .opacity(progress < 0.32 ? 1 - progress / 0.64 : 0.5 * (1 - progress) / 0.68)
        .blur(radius: reduceMotion ? 0 : 2.5 * progress)
        .offset(y: reduceMotion ? 0 : (isSaved ? -18 : 22) * progress)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

private struct ThoughtLabel: View {
    let text: String

    var body: some View {
        Text(verbatim: text)
            .font(.custom("Georgia-Italic", size: 17))
            .multilineTextAlignment(.center)
            .foregroundStyle(Color(red: 1, green: 0.929, blue: 0.839))
            .shadow(color: .black, radius: 4)
            .lineLimit(2)
    }
}
