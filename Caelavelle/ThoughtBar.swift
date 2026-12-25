import SwiftUI
import UIKit

/// The quiet controls under the sky: a line to write on and one changing hint.
/// When the last thought has gone they close for the night.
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

    private static let tips = ["Tap a thought to let it go", "Hold a thought until the ring fills to save for tomorrow"]

    @State private var draft = ""
    @State private var hint = Hint()
    @State private var hintText = tips[0]
    @State private var isHintVisible = true
    @State private var isCaptionShown = false
    @FocusState private var isWriting: Bool

    /// The controls have closed for the night. Stays true while this view is on its way out.
    private var isEmptying: Bool { session.stage != .thoughts }

    var body: some View {
        VStack(spacing: 12) {
            // The line to write on closes at once, so the two never share the space.
            ZStack {
                field
                    .opacity(isEmptying ? 0 : 1)
                    .disabled(isEmptying)
                    .accessibilityHidden(isEmptying)
                if isEmptying { caption }
            }
            .frame(height: 46)
            Text(hintText)
                .font(.footnote)
                .multilineTextAlignment(.center)
                .foregroundStyle(Color(hex: 0xb4a99b))
                .shadow(color: .black, radius: 3)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .frame(height: 28)
                .opacity(isHintVisible && !isEmptying ? 1 : 0)
                .accessibilityIdentifier("hint")
        }
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        .frame(maxWidth: 420)
        .padding(.horizontal, 20)
        .padding(.bottom, 6)
        .background {
            GeometryReader { geometry in
                Color.clear.onChange(of: geometry.frame(in: .global).minY, initial: true) { _, top in
                    session.fitThoughts(above: Double(top) - 6)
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
            AccessibilityNotification.Announcement("Into the stillness").post()
        }
    }

    // MARK: Writing

    private var field: some View {
        TextField("Thought", text: $draft, prompt: Text("Type a thought…").foregroundStyle(Color(hex: 0xdfcba8).opacity(0.83)))
            .font(.custom("Georgia-Italic", size: 21))
            .multilineTextAlignment(.center)
            .foregroundStyle(Color(hex: 0xf4e5cd))
            .tint(Color(hex: 0xffdda0))
            .shadow(color: Color(hex: 0xe9c787).opacity(0.27), radius: 8)
            .padding(.horizontal, 54)
            .submitLabel(.done)
            .autocorrectionDisabled()
            .focused($isWriting)
            .onSubmit {
                // Done on an empty line simply puts the keyboard away.
                if hasDraft { submit() }
            }
            .onChange(of: draft) { _, text in
                if text.count > Thought.limit { draft = String(text.prefix(Thought.limit)) }
                if text.allSatisfy(\.isWhitespace) {
                    say(nil)
                } else {
                    say("Press Done or tap Add", for: 3)
                }
            }
            .accessibilityIdentifier("thought-field")
            .overlay(alignment: .trailing) { if hasDraft { addButton } }
    }

    private var hasDraft: Bool { !draft.allSatisfy(\.isWhitespace) }

    private var addButton: some View {
        Button(action: submit) {
            Text("Add ✧")
                .font(.system(size: 13))
                .tracking(0.3)
                .foregroundStyle(Color(hex: 0xecce97))
                .padding(.horizontal, 9)
                .frame(height: 46)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Add thought")
        .accessibilityIdentifier("add-thought")
    }

    private func submit() {
        switch session.submit(draft) {
        case .accepted:
            draft = ""
            say(nil)
            isWriting = true
        case .empty:
            isWriting = true
        case .full:
            say("Let a thought go to make room")
        case .unavailable:
            break
        }
    }

    // MARK: The empty sky

    private var caption: some View {
        TimelineView(.animation(paused: isPaused)) { _ in
            Text("Into the stillness…")
                .font(.custom("Georgia-Italic", size: 21))
                .foregroundStyle(Color(hex: 0xf4e5cd))
                .shadow(color: Color(hex: 0xe9c787).opacity(0.27), radius: 8)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .opacity(Dissolve.captionOpacity(at: session.dissolveAge ?? 0))
        }
        .opacity(isCaptionShown ? 1 : 0)
        .onAppear { withAnimation(.easeInOut(duration: 0.8)) { isCaptionShown = true } }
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
            text = "Could not save. Your thought is still here."
            say(text)
        }
        AccessibilityNotification.Announcement(text).post()
    }
}
