import SwiftUI

/// The quiet controls under the star field.
struct ThoughtBar: View {
    let session: Session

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
        }
        .frame(maxWidth: 475)
        .padding(.horizontal, 18)
        .padding(.bottom, 10)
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
