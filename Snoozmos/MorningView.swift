import SwiftUI

/// Thoughts kept overnight, to review and clear.
struct MorningView: View {
    let saved: SavedThoughts
    @Environment(\.dismiss) private var dismiss

    private let gold = Color(red: 0.98, green: 0.867, blue: 0.667)

    var body: some View {
        ScrollView {
            VStack(spacing: 20) {
                Text("✦  TOMORROW STARS  ✦")
                    .font(.system(.caption2, design: .monospaced))
                    .tracking(2.4)
                    .foregroundStyle(Color(red: 0.96, green: 0.796, blue: 0.565))
                    .accessibilityLabel("Tomorrow stars")
                Text("Good morning")
                    .font(.custom("Georgia-Italic", size: 38, relativeTo: .largeTitle))
                    .accessibilityAddTraits(.isHeader)
                Text(saved.isStoredOnDevice ? "Saved on this iPhone until you clear them."
                                            : "Kept until you close the app.")

                if saved.items.isEmpty {
                    Text("Hold a thought in the night sky to leave it here.")
                        .padding(.vertical, 28)
                } else {
                    VStack(spacing: 0) { ForEach(saved.items) { row($0) } }
                        .padding(.vertical, 20)
                }

                Button { dismiss() } label: {
                    Text("Return to night")
                        .padding(.horizontal, 25)
                        .frame(minHeight: 48)
                        .overlay(Capsule().strokeBorder(gold.opacity(0.4)))
                        .contentShape(Capsule())
                }
                .foregroundStyle(gold)
            }
            .font(.custom("Georgia", size: 17))
            .multilineTextAlignment(.center)
            .foregroundStyle(Color(red: 1, green: 0.922, blue: 0.808))
            .frame(maxWidth: 460)
            .padding(.horizontal, 24)
            .padding(.vertical, 64)
            .frame(maxWidth: .infinity)
        }
        .background { dawn.ignoresSafeArea() }
        .preferredColorScheme(.dark)
    }

    private func row(_ thought: SavedThought) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(verbatim: "✦  \(thought.text)")
                .multilineTextAlignment(.leading)
                .textSelection(.enabled)
                .accessibilityLabel(thought.text)
            Spacer(minLength: 12)
            Button("Clear") { withAnimation { saved.clear(thought.id) } }
                .font(.custom("Georgia", size: 14))
                .foregroundStyle(gold)
                .frame(minWidth: 44, minHeight: 44)
                .accessibilityLabel("Clear \(thought.text)")
        }
        .padding(.vertical, 6)
        .overlay(alignment: .bottom) { Rectangle().fill(gold.opacity(0.22)).frame(height: 1) }
    }

    private var dawn: some View {
        LinearGradient(stops: [
            .init(color: Color(red: 0.035, green: 0.043, blue: 0.102), location: 0),
            .init(color: Color(red: 0.153, green: 0.125, blue: 0.208), location: 0.68),
            .init(color: Color(red: 0.447, green: 0.263, blue: 0.255), location: 1)
        ], startPoint: .top, endPoint: .bottom)
        .overlay {
            EllipticalGradient(stops: [
                .init(color: Color(red: 1, green: 0.863, blue: 0.604), location: 0),
                .init(color: Color(red: 0.659, green: 0.337, blue: 0.259).opacity(0.67), location: 0.36),
                .init(color: .clear, location: 0.92)
            ], center: UnitPoint(x: 0.5, y: 1.05), startRadiusFraction: 0, endRadiusFraction: 0.45)
        }
    }
}
