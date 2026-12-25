import SwiftUI

/// The tangled thoughts floating around the figure.
struct ThoughtField: View {
    let session: Session
    let isPaused: Bool

    var body: some View {
        GeometryReader { geometry in
            TimelineView(.animation(paused: isPaused)) { _ in
                let now = session.elapsed, width = geometry.size.width
                ZStack {
                    ForEach(session.farewells, id: \.thought.id) { farewell in
                        FarewellThought(thought: farewell.thought, age: now - farewell.leftAt, time: farewell.leftAt,
                                        isSaved: farewell.isSaved, width: width, reduceMotion: session.reduceMotion)
                            .modifier(ThoughtPlacement(star: farewell.star, width: width))
                    }
                    ForEach(session.thoughts) { thought in
                        FloatingThought(session: session, thought: thought, now: now, width: width)
                            .modifier(ThoughtPlacement(
                                star: session.layout.star(of: thought, at: now, reduceMotion: session.reduceMotion),
                                width: width))
                    }
                }
                .opacity(reveal)
            }
            // The controls report their real height once they appear.
            .onChange(of: geometry.size, initial: true) { _, size in
                session.fitThoughts(in: size, above: Double(size.height) * 0.84)
            }
        }
        .ignoresSafeArea()
    }

    /// The thoughts come out of the violet together with their sky.
    private var reveal: Double {
        session.passage.map { Crossing.reveal(at: $0, reduceMotion: session.reduceMotion) } ?? 0
    }
}

/// Hangs a thought from its knot. The knot stays put however long the words are.
private struct ThoughtPlacement: ViewModifier {
    let star: CGPoint
    let width: CGFloat

    private static let height: CGFloat = 110

    func body(content: Content) -> some View {
        content
            .frame(width: ThoughtBody.width(in: width), height: Self.height, alignment: .top)
            .position(x: star.x, y: star.y - ThoughtBody.knotMiddle + Self.height / 2)
    }
}

/// A small animated knot with the words of the thought under it.
private struct ThoughtBody: View {
    let thought: Thought
    let time: TimeInterval
    let width: CGFloat
    /// How full the ring around the knot is, or nil when nothing is held.
    var ring: Double?

    /// From the top of the thought to the middle of its knot.
    static let knotMiddle: CGFloat = 15

    static func width(in screen: CGFloat) -> CGFloat { min(154, max(86, screen * 0.29)) }

    var body: some View {
        VStack(spacing: 2) {
            Knot(slot: thought.slot, time: time)
                .frame(width: 32, height: 32)
                .frame(width: 24, height: 24)
                .overlay { if let ring { HoldRing(progress: ring) } }
            Text(verbatim: thought.label)
                .font(.custom("Georgia-Italic", size: min(19, max(16, width * 0.044))))
                .multilineTextAlignment(.center)
                .foregroundStyle(Color(hex: 0xfaf8f3))
                .shadow(color: .black, radius: 4)
                .lineLimit(2)
        }
        .padding(.vertical, 3)
    }
}

/// A thread that keeps rearranging itself, never quite coming undone.
private struct Knot: View {
    let slot: Int
    let time: TimeInterval

    var body: some View {
        Canvas { context, size in
            func place(_ p: SIMD2<Double>) -> CGPoint {
                CGPoint(x: size.width / 2 + CGFloat(p.x), y: size.height / 2 + CGFloat(p.y))
            }
            for curve in KnotTurn.curves(slot: slot, at: time) {
                var path = Path()
                path.move(to: place(curve.from))
                path.addCurve(to: place(curve.to), control1: place(curve.controlA), control2: place(curve.controlB))
                let style = StrokeStyle(lineWidth: CGFloat(curve.width), lineCap: .round, lineJoin: .round)
                context.stroke(path, with: .color(Color(hex: 0xfaf9ff).opacity(curve.opacity)), style: style)
            }
        }
        .allowsHitTesting(false)
    }
}

private struct FloatingThought: View {
    let session: Session
    let thought: Thought
    let now: TimeInterval
    let width: CGFloat

    @GestureState private var isTouching = false

    var body: some View {
        let isPressed = session.pressedThought == thought.id
        // The first three are already there when the violet clears. New ones settle in quickly.
        let arrival = thought.isCustom ? ease((now - thought.appearedAt) / 0.35) : 1

        ThoughtBody(thought: thought, time: session.reduceMotion ? 0 : now, width: width,
                    ring: isPressed ? session.holdProgress : nil)
            .opacity(arrival)
            .scaleEffect(CGFloat(0.96 + 0.04 * arrival))
            .frame(maxWidth: .infinity, minHeight: 48, alignment: .top)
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
}

/// Fills while a thought is held. A moment after it is full the thought is saved.
private struct HoldRing: View {
    let progress: Double

    var body: some View {
        let gold = Color(hex: 0xffe1a2)
        ZStack {
            Circle().stroke(gold.opacity(0.26), lineWidth: 1)
            Circle().trim(from: 0, to: progress)
                .stroke(gold, style: StrokeStyle(lineWidth: 1.7, lineCap: .round))
                .rotationEffect(.degrees(-90))
        }
        .frame(width: 35, height: 35)
        .allowsHitTesting(false)
    }
}

/// A thought that has just gone. Released ones sink out of focus, saved ones rise.
private struct FarewellThought: View {
    let thought: Thought
    let age: TimeInterval
    let time: TimeInterval
    let isSaved: Bool
    let width: CGFloat
    let reduceMotion: Bool

    var body: some View {
        let progress = min(1, max(0, age / (isSaved ? 0.66 : 0.82)))
        let travel: CGFloat = reduceMotion ? 0 : isSaved ? -20 : 16

        ThoughtBody(thought: thought, time: reduceMotion ? 0 : time + age, width: width, ring: isSaved ? 1 : nil)
            .opacity(1 - progress)
            .blur(radius: reduceMotion ? 0 : 4 * CGFloat(progress))
            .offset(y: travel * CGFloat(progress))
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}
