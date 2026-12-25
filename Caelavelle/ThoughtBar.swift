import SwiftUI
import UIKit

/// The quiet controls under the star field: a line to write on, the glowing orb that sends it
/// into the sky, and one changing hint. When the sky is empty the orb leaves for the countdown.
struct ThoughtBar: View {
    let session: Session
    let isPaused: Bool

    /// What the hint line says next. A new request replaces the one before.
    private struct Hint: Equatable {
        /// Said once, before the tips go on taking turns.
        var notice: String?
        var lasts = 2.3
        var nextTip = 0
        var number = 0
    }

    private static let tips = ["Tap a floating star to let it go", "Hold a star until its ring fills to save for tomorrow"]

    @State private var draft = ""
    @State private var hint = Hint()
    @State private var hintText = tips[0]
    @State private var isHintVisible = true
    @FocusState private var isWriting: Bool

    /// The controls have closed for the night. Stays true while this view is on its way out.
    private var isEmptying: Bool { session.stage != .thoughts }

    var body: some View {
        VStack(spacing: 18) {
            // Never both at once: the line to write on is gone before the first words appear.
            ZStack {
                field
                    .opacity(isEmptying ? 0 : 1)
                    .disabled(isEmptying)
                    .accessibilityHidden(isEmptying)
                if isEmptying { caption }
            }
            .frame(height: 40)
            orb
            Text(hintText)
                .font(.subheadline)
                .multilineTextAlignment(.center)
                .foregroundStyle(Color(hex: 0xeddac1))
                .shadow(color: .black, radius: 3)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .frame(height: 24)
                .opacity(isHintVisible && !isEmptying ? 1 : 0)
                .accessibilityIdentifier("hint")
        }
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        .frame(maxWidth: 470)
        .padding(.horizontal, 16)
        .padding(.bottom, 10)
        .background {
            GeometryReader { geometry in
                Color.clear.onChange(of: geometry.frame(in: .global).minY, initial: true) { _, top in
                    session.fitThoughts(above: Double(top) - 28)
                }
            }
        }
        // Closing is a cut, not a cross-fade: everything that should fade does so by its own clock.
        .opacity(session.stage.showsThoughts ? 1 : 0)
        .animation(nil, value: session.stage)
        .task(id: hint) { await tell(hint) }
        .onChange(of: session.pressedThought) { _, pressed in holdChanged(isHolding: pressed != nil) }
        .onChange(of: session.notice?.number) { _, _ in noticeChanged() }
        .onChange(of: session.stage) { _, _ in
            guard session.stage == .emptying else { return }
            draft = ""
            isWriting = false
            AccessibilityNotification.Announcement("Your mind is empty now").post()
        }
    }

    // MARK: Writing

    private var field: some View {
        TextField("Thought", text: $draft, prompt: Text("Type a thought…").foregroundStyle(Color(hex: 0xd0c9c2)))
            .font(.custom("Georgia-Italic", size: 21))
            .multilineTextAlignment(.center)
            .foregroundStyle(Color(hex: 0xfff4e2))
            .tint(Color(hex: 0xffe1a4))
            .shadow(color: Color(hex: 0xffdc8f).opacity(0.33), radius: 9)
            .submitLabel(.done)
            .autocorrectionDisabled()
            .focused($isWriting)
            .onSubmit {
                // Done on an empty line simply puts the keyboard away.
                if !draft.allSatisfy(\.isWhitespace) { submit() }
            }
            .onChange(of: draft) { _, text in
                if text.count > Thought.limit { draft = String(text.prefix(Thought.limit)) }
                if text.allSatisfy(\.isWhitespace) {
                    say(nil)
                } else {
                    say("Tap the glowing orb to add your thought", for: 3)
                }
            }
            .accessibilityIdentifier("thought-field")
    }

    private func submit() {
        switch session.submit(draft) {
        case .accepted:
            draft = ""
            say(nil)
            isWriting = true
        case .empty:
            say("Type a thought first")
            isWriting = true
        case .full:
            say("Tap a star to make room for another")
        case .unavailable:
            break
        }
    }

    // MARK: The orb

    private var orb: some View {
        Button(action: submit) {
            GeometryReader { geometry in
                let frame = geometry.frame(in: .global)
                let home = CGPoint(x: frame.midX, y: frame.midY)
                TimelineView(.animation(paused: isPaused)) { _ in
                    let glow = Orb.glow(at: session.elapsed, reduceMotion: session.reduceMotion)
                    let place = Orb.place(home: home, glow: glow, dissolve: session.orbAge, in: session.layout.size,
                                          reduceMotion: session.reduceMotion)
                    OrbView(glow: glow)
                        .scaleEffect(place.scale)
                        .opacity(place.opacity)
                        .offset(x: place.center.x - home.x, y: place.center.y - home.y)
                }
                .onChange(of: home, initial: true) { _, home in session.orbHome = home }
            }
            .frame(width: Orb.radius * 2, height: Orb.radius * 2)
            .contentShape(Circle())
        }
        .buttonStyle(OrbButtonStyle())
        .allowsHitTesting(!isEmptying)
        .accessibilityLabel("Add thought to the sky")
        .accessibilityIdentifier("add-thought")
        .accessibilityHidden(isEmptying)
    }

    // MARK: The empty sky

    private var caption: some View {
        TimelineView(.animation(paused: isPaused)) { _ in
            let words = Dissolve.caption(quiet: session.quiet, age: session.orbAge ?? -1)
            Text(words.text)
                .font(.custom("Georgia-Italic", size: 21))
                .foregroundStyle(Color(hex: 0xf1dfc2))
                .shadow(color: Color(hex: 0xffdc8f).opacity(0.33), radius: 9)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .opacity(words.opacity)
        }
        .accessibilityIdentifier("caption")
    }

    // MARK: Hints

    private func say(_ notice: String?, for seconds: Double = 2.3, thenTip tip: Int = 0) {
        hint = Hint(notice: notice, lasts: seconds, nextTip: tip, number: hint.number + 1)
    }

    /// Says the notice, then lets the two tips take turns until something else happens.
    private func tell(_ hint: Hint) async {
        var tip = hint.nextTip
        var text = hint.notice ?? Self.tips[tip], lasts = hint.notice == nil ? 5.1 : hint.lasts
        if hint.notice == nil { tip = 1 - tip }
        while !Task.isCancelled {
            hintText = text
            withAnimation(.easeInOut(duration: 0.72)) { isHintVisible = true }
            guard await rest(lasts) else { return }
            withAnimation(.easeInOut(duration: 0.72)) { isHintVisible = false }
            guard await rest(0.75) else { return }
            text = Self.tips[tip]
            tip = 1 - tip
            lasts = 5.1
        }
    }

    /// False if something else has been said in the meantime.
    private func rest(_ seconds: Double) async -> Bool {
        do {
            try await Task.sleep(for: .seconds(seconds))
            return true
        } catch {
            return false
        }
    }

    private func holdChanged(isHolding: Bool) {
        guard isHolding else {
            // A notice about the thought itself says enough.
            if hint.notice == Self.holding { say(nil, thenTip: 1) }
            return
        }
        let pressed = session.pressedThought
        Task {
            // A quick tap never mentions the ring.
            guard await rest(0.23), session.pressedThought == pressed else { return }
            say(Self.holding, for: 6, thenTip: 1)
        }
    }

    private static let holding = "Keep holding until the ring fills…"

    private func noticeChanged() {
        guard let kind = session.notice?.kind else { return }
        let text: String
        switch kind {
        case .released:
            text = "Let it go…"
            say(text, thenTip: 1)
        case .saved:
            text = "Saved for tomorrow ✦"
            UIImpactFeedbackGenerator(style: .soft).impactOccurred(intensity: 0.6)
            say(text)
        case .notSaved:
            text = "Couldn’t save. Your star is still here."
            say(text)
        }
        AccessibilityNotification.Announcement(text).post()
    }
}

private struct OrbButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.94 : 1)
            .animation(.easeOut(duration: 0.3), value: configuration.isPressed)
    }
}

/// A small glass planet with a star inside and a ring around it.
private struct OrbView: View {
    /// From 0 to 1.
    let glow: Double

    private let size = CGFloat(Orb.radius * 2)
    private let amber = Color(hex: 0xffba54)

    var body: some View {
        ZStack {
            halo
            glass
            ring
            Sparkle()
                .fill(Color(hex: 0xffedc0))
                .frame(width: 21, height: 21)
                .shadow(color: Color(hex: 0xffbc50), radius: 1.5 + 3 * glow)
                .opacity(0.68 + 0.32 * glow)
        }
        .frame(width: size, height: size)
    }

    /// The light around the orb. The part behind the glass stays clear.
    private var halo: some View {
        let stops: [Gradient.Stop] = [
            Gradient.Stop(color: .clear, location: 0.47),
            Gradient.Stop(color: amber.opacity(0.17), location: 0.48),
            Gradient.Stop(color: amber.opacity(0.05), location: 0.68),
            Gradient.Stop(color: .clear, location: 1)
        ]
        return Circle()
            .fill(RadialGradient(stops: stops, center: .center, startRadius: 0, endRadius: size * 1.05))
            .frame(width: size * 2.1, height: size * 2.1)
            .opacity(0.35 + 0.65 * glow)
    }

    private var glass: some View {
        let body: [Gradient.Stop] = [
            Gradient.Stop(color: Color(hex: 0xffe8ad).opacity(0.27), location: 0),
            Gradient.Stop(color: Color(hex: 0x553418).opacity(0.4), location: 0.65),
            Gradient.Stop(color: Color(hex: 0xecb864).opacity(0.27), location: 1)
        ]
        let rim: [Gradient.Stop] = [
            Gradient.Stop(color: .clear, location: 0.6),
            Gradient.Stop(color: Color(hex: 0xffcf7e).opacity(0.25), location: 1)
        ]
        return ZStack {
            Circle().fill(RadialGradient(stops: body, center: UnitPoint(x: 0.4, y: 0.3), startRadius: 0, endRadius: size * 0.92))
            Circle().fill(RadialGradient(stops: rim, center: .center, startRadius: 0, endRadius: size / 2))
                .opacity(0.35 + 0.65 * glow)
            Circle().strokeBorder(Color(hex: 0xf5d690).opacity(0.41 + 0.33 * glow), lineWidth: 1)
        }
    }

    private var ring: some View {
        let tilt = Angle(degrees: -29 + 10 * glow), scale = CGFloat(0.94 + 0.11 * glow)
        return Ellipse()
            .stroke(Color(hex: 0xffe0a6).opacity(0.5), lineWidth: 1)
            .frame(width: size + 24, height: size - 26)
            .rotationEffect(tilt)
            .scaleEffect(scale)
            .opacity(0.48 + 0.52 * glow)
    }
}

/// A four-pointed star.
private struct Sparkle: Shape {
    func path(in rect: CGRect) -> Path {
        func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            CGPoint(x: rect.minX + rect.width * x / 24, y: rect.minY + rect.height * y / 24)
        }
        var path = Path()
        path.move(to: point(12, 1))
        path.addQuadCurve(to: point(22, 12), control: point(13, 11))
        path.addQuadCurve(to: point(12, 23), control: point(13, 13))
        path.addQuadCurve(to: point(2, 12), control: point(11, 13))
        path.addQuadCurve(to: point(12, 1), control: point(11, 11))
        path.closeSubpath()
        return path
    }
}
