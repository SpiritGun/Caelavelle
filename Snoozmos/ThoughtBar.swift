import SwiftUI

/// The quiet controls under the star field.
struct ThoughtBar: View {
    let session: Session
    let sound: Soundscape
    let showMorning: () -> Void

    private static let guidance = "Tap to release · Hold to save for tomorrow"

    @State private var draft = ""
    @State private var hint = guidance
    @FocusState private var isWriting: Bool

    private let cream = Color(red: 0.91, green: 0.835, blue: 0.769)
    private let amber = Color(red: 0.961, green: 0.651, blue: 0.137)

    var body: some View {
        VStack(spacing: 10) {
            HStack(spacing: 10) {
                TextField("Thought", text: $draft,
                          prompt: Text("What’s on your mind?").foregroundStyle(cream.opacity(0.62)))
                    .font(.custom("Georgia-Italic", size: 18))
                    .foregroundStyle(cream)
                    .tint(amber)
                    .submitLabel(.done)
                    .autocorrectionDisabled()
                    .focused($isWriting)
                    .onSubmit(submit)
                    .onChange(of: draft) { _, text in
                        if text.count > Thought.limit { draft = String(text.prefix(Thought.limit)) }
                    }
                    .accessibilityIdentifier("thought-field")
                Button("Let it float", action: submit)
                    .font(.system(.caption, design: .monospaced))
                    .foregroundStyle(cream)
                    .padding(.horizontal, 14)
                    .frame(minHeight: 44)
                    .background(amber.opacity(0.08), in: RoundedRectangle(cornerRadius: 8))
                    .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(amber.opacity(0.38)))
            }
            .padding(.vertical, 5)
            .overlay(alignment: .bottom) {
                Rectangle().fill(amber.opacity(isWriting ? 0.8 : 0.4)).frame(height: 1)
            }

            Text(hint)
                .font(.system(.caption2, design: .monospaced))
                .multilineTextAlignment(.center)
                .foregroundStyle(Color(red: 0.8, green: 0.7, blue: 0.61))
                .accessibilityIdentifier("hint")

            HStack {
                if sound.isAvailable { soundMenu }
                Spacer(minLength: 8)
                MorningLink(title: savedCount == 0 ? "Morning view" : "Morning view · \(savedCount)", action: showMorning)
                    .foregroundStyle(Color(red: 0.98, green: 0.867, blue: 0.667))
            }
        }
        .frame(maxWidth: 475)
        .padding(.horizontal, 18)
        .padding(.bottom, 10)
    }

    private var savedCount: Int { session.saved.items.count }

    private var soundMenu: some View {
        Menu {
            Picker("Music timer", selection: Binding(get: { sound.timer }, set: { sound.choose($0) })) {
                ForEach(SoundTimer.allCases) { Text($0.title).tag($0) }
            }
        } label: {
            Label(sound.timer == .off ? "Sound off" : "\(sound.timer.rawValue) min",
                  systemImage: sound.timer == .off ? "speaker.slash" : "speaker.wave.2")
                .font(.system(.caption, design: .monospaced))
                .foregroundStyle(Color(red: 0.816, green: 0.718, blue: 0.604))
                .padding(.horizontal, 14)
                .frame(minHeight: 44)
                .contentShape(Rectangle())
        }
        .accessibilityLabel("Music timer")
        .accessibilityValue(sound.timer.title)
    }

    private func submit() {
        switch session.submit(draft) {
        case .accepted:
            draft = ""
            hint = Self.guidance
            isWriting = false
        case .empty:
            hint = "Write a thought first."
            isWriting = true
        case .full:
            hint = "Release a star to make room for another."
        case .unavailable:
            break
        }
    }
}

struct MorningLink: View {
    let title: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text("✦ \(title)")
                .font(.custom("Georgia", size: 15))
                .padding(.horizontal, 12)
                .frame(minHeight: 44)
                .contentShape(Rectangle())
        }
        .accessibilityLabel(title)
    }
}
