import SwiftUI

/// Five bars that breathe. The only control beside the title.
struct SoundWaveButton: View {
    let isEnabled: Bool
    let reduceMotion: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            SoundWave(isMoving: isEnabled && !reduceMotion)
                .frame(width: 58, height: 58)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .opacity(isEnabled ? 0.83 : 0.47)
        .padding(.bottom, 8)
        .accessibilityLabel("Sounds")
        .accessibilityValue(isEnabled ? "On" : "Muted")
        .accessibilityIdentifier("sounds")
    }
}

private struct SoundWave: View {
    let isMoving: Bool

    private static let heights: [CGFloat] = [7, 15, 25, 15, 7]
    private static let leads = [0, 0.6, 1.2, 0.6, 0]

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30, paused: !isMoving)) { timeline in
            let time = timeline.date.timeIntervalSinceReferenceDate
            HStack(spacing: 4) {
                ForEach(0..<5, id: \.self) { index in
                    let swell = isMoving ? 0.5 - 0.5 * cos((time + Self.leads[index]) / 6 * 2 * .pi) : 1
                    Capsule()
                        .fill(Color(hex: 0xe8c999))
                        .frame(width: 2, height: Self.heights[index] * CGFloat(0.72 + 0.28 * swell))
                        .opacity(0.6 + 0.4 * swell)
                        .shadow(color: Color(hex: 0xe1bd84).opacity(0.45), radius: 3.5)
                }
            }
            .frame(height: 25)
        }
    }
}

/// A full-screen room of glass: hear every sound, then keep one for the night or just listen.
struct SoundsView: View {
    let sound: Soundscape
    let close: () -> Void
    let listen: (Sound, Int) -> Void

    @State private var group: Sound.Group
    @State private var chosen: Sound
    @State private var minutes = 30
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private let gold = Color(hex: 0xe2c69b)

    init(sound: Soundscape, close: @escaping () -> Void, listen: @escaping (Sound, Int) -> Void) {
        self.sound = sound
        self.close = close
        self.listen = listen
        _chosen = State(initialValue: sound.journeySound)
        _group = State(initialValue: sound.journeySound.group)
    }

    private var previewed: Sound? { sound.current?.purpose == .preview ? sound.current?.sound : nil }

    var body: some View {
        VStack(spacing: 0) {
            header.padding(.bottom, 20)
            tabs.padding(.bottom, 10)
            ScrollView {
                VStack(spacing: 0) { ForEach(Sound.all.filter { $0.group == group }) { row($0) } }
            }
            .id(group)
            if group == .beats {
                Text("Use stereo headphones for binaural beats.")
                    .font(.system(.caption2))
                    .foregroundStyle(Color(hex: 0xa8a2b0))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.vertical, 8)
            }
            dock
        }
        .frame(maxWidth: 530)
        .padding(.horizontal, 24)
        .padding(.vertical, 16)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background { CosmicGlass(reduceMotion: reduceMotion).ignoresSafeArea() }
        .accessibilityAction(.escape, close)
    }

    private var header: some View {
        HStack {
            Button(action: close) {
                Image(systemName: "chevron.left")
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(Color(hex: 0xe1caa5))
                    .frame(width: 44, height: 44)
                    .background(Color(hex: 0xc1c8ff).opacity(0.03), in: Circle())
                    .overlay(Circle().strokeBorder(Color(hex: 0xe3d6bb).opacity(0.08)))
                    .contentShape(Circle())
            }
            .accessibilityLabel("Return to the moon")
            .accessibilityIdentifier("close-sounds")
            Text("Sounds")
                .font(.custom("Georgia", size: 35, relativeTo: .largeTitle))
                .tracking(-1.4)
                .foregroundStyle(Color(hex: 0xf3e6d1))
                .frame(maxWidth: .infinity)
                .accessibilityAddTraits(.isHeader)
            SoundWave(isMoving: false)
                .scaleEffect(0.78)
                .opacity(0.62)
                .frame(width: 44)
                .accessibilityHidden(true)
        }
    }

    private var tabs: some View {
        HStack(spacing: 20) {
            ForEach(Sound.Group.allCases) { tab in
                let isSelected = tab == group
                Button { group = tab } label: {
                    Text(tab.rawValue)
                        .font(.system(.footnote))
                        .lineLimit(1)
                        .foregroundStyle(isSelected ? Color(hex: 0xffe1ac) : Color(hex: 0xb5afbd))
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .overlay(alignment: .bottom) {
                            Capsule()
                                .fill(Color(hex: 0xd6bb87))
                                .frame(height: 2)
                                .shadow(color: Color(hex: 0xe7be75), radius: 6)
                                .padding(.horizontal, 16)
                                .opacity(isSelected ? 1 : 0)
                        }
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
        .overlay(alignment: .bottom) { line(0.12) }
    }

    private func row(_ item: Sound) -> some View {
        let isChosen = item == chosen
        return Button { preview(item) } label: {
            HStack(spacing: 13) {
                SoundOrb(tint: Color(hex: item.tint), reduceMotion: reduceMotion)
                VStack(alignment: .leading, spacing: 4) {
                    Text(item.name)
                        .font(.system(.subheadline).weight(.medium))
                        .foregroundStyle(Color(hex: 0xe8dfd3))
                    Text(item.detail)
                        .font(.system(.caption2))
                        .foregroundStyle(Color(hex: 0xa8a4b5))
                }
                .multilineTextAlignment(.leading)
                Spacer(minLength: 8)
                Image(systemName: item == previewed ? "pause.fill" : item == sound.journeySound ? "checkmark" : "play.fill")
                    .font(.system(size: 13))
                    .foregroundStyle(Color(hex: 0xe0c494))
                    .frame(width: 24)
            }
            .padding(.horizontal, 7)
            .padding(.vertical, 11)
            .frame(minHeight: 66)
            .background {
                if isChosen {
                    LinearGradient(colors: [Color(hex: 0xd7b88a).opacity(0.07), .clear], startPoint: .leading, endPoint: .trailing)
                }
            }
            .overlay(alignment: .leading) {
                if isChosen {
                    Capsule().fill(Color(hex: 0xe2c18c)).frame(width: 2, height: 38)
                        .shadow(color: Color(hex: 0xe2c18c).opacity(0.56), radius: 5)
                }
            }
            .overlay(alignment: .bottom) { line(isChosen ? 0.18 : 0.07) }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityHint(item == previewed ? "Stops the preview" : "Plays a preview")
        .accessibilityAddTraits(isChosen ? .isSelected : [])
    }

    private var dock: some View {
        VStack(spacing: 14) {
            Text(status)
                .font(.system(.caption2))
                .foregroundStyle(Color(hex: 0xe0c298))
                .frame(maxWidth: .infinity, alignment: .leading)
            HStack(spacing: 10) {
                Button(sound.isEnabled ? "Sound on" : "Sound off", action: toggleSound)
                    .font(.system(.caption2))
                    .foregroundStyle(Color(hex: 0xe0c69c))
                    .padding(.horizontal, 11)
                    .frame(minHeight: 34)
                    .overlay(Capsule().strokeBorder(gold.opacity(0.25)))
                    .contentShape(Rectangle())
                Slider(value: Binding(get: { sound.volume }, set: { sound.setVolume($0) }), in: 0...1)
                    .tint(Color(hex: 0xd6be91))
                    .accessibilityLabel("Sound volume")
                Text("\(Int((sound.volume * 100).rounded()))%")
                    .font(.system(.caption2).monospacedDigit())
                    .foregroundStyle(Color(hex: 0xc1b7be))
                    .frame(minWidth: 36, alignment: .trailing)
                    .accessibilityHidden(true)
            }
            Button {
                sound.chooseForJourney(chosen)
                close()
            } label: {
                Text("Use for my journey")
                    .font(.system(.footnote).weight(.semibold))
                    .foregroundStyle(Color(hex: 0x211a13))
                    .frame(maxWidth: .infinity, minHeight: 46)
                    .background(LinearGradient(colors: [Color(hex: 0xcfac76), Color(hex: 0xe7cca3), Color(hex: 0xcfb283)],
                                               startPoint: .leading, endPoint: .trailing),
                                in: RoundedRectangle(cornerRadius: 12))
                    .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Color(hex: 0xefdab9).opacity(0.63)))
                    .shadow(color: Color(hex: 0xe4bf70).opacity(0.12), radius: 12)
            }
            .accessibilityIdentifier("use-for-journey")
            HStack(spacing: 8) {
                Button { listen(chosen, minutes) } label: {
                    Text("Just listen")
                        .font(.system(.footnote))
                        .foregroundStyle(gold)
                        .frame(maxWidth: .infinity, minHeight: 46)
                        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(gold.opacity(0.27)))
                        .contentShape(Rectangle())
                }
                .accessibilityIdentifier("just-listen")
                Picker("Listening timer", selection: $minutes) {
                    ForEach([15, 30, 60], id: \.self) { Text("\($0) min").tag($0) }
                }
                .pickerStyle(.menu)
                .tint(Color(hex: 0xd7c7b2))
                .frame(minHeight: 46)
                .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(gold.opacity(0.21)))
            }
        }
        .padding(.top, 13)
        .overlay(alignment: .top) { line(0.15) }
    }

    private var status: String {
        if !sound.isWorking { return "This sound could not be played." }
        if let previewed { return "Previewing · \(previewed.name)" }
        return (chosen == sound.journeySound ? "Journey · " : "Selected · ") + chosen.name
    }

    private func line(_ opacity: Double) -> some View {
        Rectangle().fill(Color(hex: 0xd8c6ad).opacity(opacity)).frame(height: 1)
    }

    private func preview(_ item: Sound) {
        chosen = item
        if item == previewed { return sound.stop(over: 0.35) }
        sound.setEnabled(true)
        sound.play(item, for: .preview)
    }

    private func toggleSound() {
        sound.setEnabled(!sound.isEnabled)
        if sound.isEnabled { sound.playLanding() }
    }
}

private struct SoundOrb: View {
    let tint: Color
    let reduceMotion: Bool
    @State private var isWide = false

    var body: some View {
        Circle()
            .fill(RadialGradient(stops: [
                .init(color: tint, location: 0), .init(color: tint.opacity(0.62), location: 0.1),
                .init(color: tint.opacity(0.25), location: 0.37), .init(color: tint.opacity(0.05), location: 0.64),
                .init(color: .clear, location: 1)
            ], center: UnitPoint(x: 0.43, y: 0.4), startRadius: 0, endRadius: 21))
            .overlay {
                Circle()
                    .strokeBorder(tint.opacity(0.55), style: StrokeStyle(lineWidth: 1, dash: [1, 2.5]))
                    .padding(2)
                    .scaleEffect(isWide ? 1.04 : 0.81)
                    .opacity(isWide ? 0.9 : 0.47)
            }
            .overlay { Circle().strokeBorder(Color(hex: 0xd7daef).opacity(0.07)) }
            .frame(width: 43, height: 43)
            .onAppear {
                guard !reduceMotion else { return }
                withAnimation(.easeInOut(duration: 6.5).repeatForever(autoreverses: true)) { isWide = true }
            }
            .accessibilityHidden(true)
    }
}

/// Smoked glass with a little stardust, over the light of the title.
private struct CosmicGlass: View {
    let reduceMotion: Bool

    var body: some View {
        ZStack {
            Rectangle().fill(.ultraThinMaterial)
            Color(hex: 0x06080f).opacity(0.78)
            LinearGradient(stops: [
                .init(color: Color(hex: 0x151723).opacity(0.71), location: 0),
                .init(color: Color(hex: 0x090c16).opacity(0.88), location: 0.54),
                .init(color: Color(hex: 0x10151c).opacity(0.74), location: 1)
            ], startPoint: .topLeading, endPoint: .bottomTrailing)
            wash(0x8d739b, 0.14, x: 0.25, y: 0.08)
            wash(0x3a507c, 0.19, x: 0.85, y: 0.37)
            wash(0x8b6542, 0.11, x: 0.22, y: 0.93)
            TimelineView(.animation(minimumInterval: 1.0 / 20, paused: reduceMotion)) { timeline in
                let time = timeline.date.timeIntervalSinceReferenceDate
                Canvas { context, size in
                    let width = Double(size.width), height = Double(size.height)
                    for i in 1...100 {
                        let n = Double(i), life = 6 + Double(i % 9)
                        let lap = ((time + Double(i % 13)) / life).truncatingRemainder(dividingBy: 2)
                        let sweep = ease(abs(lap - 1))
                        let side = 0.55 + Double(i % 11) / 10
                        let x = (n * 0.6180339).truncatingRemainder(dividingBy: 1) * width + 6 * sweep
                        let y = (n * 0.41421356).truncatingRemainder(dividingBy: 1) * height - 11 * sweep
                        let alpha = (0.12 + Double(i % 8) * 0.055) * (0.25 + 0.75 * sweep)
                        context.fill(Path(ellipseIn: CGRect(x: x, y: y, width: side, height: side)),
                                     with: .color(Color(hex: i % 5 == 0 ? 0xead6ad : 0xbac6ee).opacity(alpha)))
                    }
                }
            }
        }
        .accessibilityHidden(true)
    }

    private func wash(_ color: UInt32, _ opacity: Double, x: CGFloat, y: CGFloat) -> some View {
        EllipticalGradient(stops: [.init(color: Color(hex: color).opacity(opacity), location: 0), .init(color: .clear, location: 1)],
                           center: UnitPoint(x: x, y: y), startRadiusFraction: 0, endRadiusFraction: 0.6)
    }
}

/// One sound, a slow halo and nothing else.
struct ListeningView: View {
    let sound: Sound
    let minutes: Int
    let isWorking: Bool
    let reduceMotion: Bool
    let close: () -> Void

    var body: some View {
        ZStack {
            EllipticalGradient(stops: [
                .init(color: Color(hex: 0x16192d), location: 0), .init(color: Color(hex: 0x090b14), location: 0.48),
                .init(color: .black, location: 0.83)
            ], center: UnitPoint(x: 0.5, y: 0.44), startRadiusFraction: 0, endRadiusFraction: 0.75)
            .ignoresSafeArea()
            halo
            VStack(spacing: 7) {
                Spacer()
                Text(sound.name)
                    .font(.custom("Georgia", size: 24, relativeTo: .title2))
                    .foregroundStyle(Color(hex: 0xecd8bb))
                Text(isWorking ? "\(minutes) min · fades to silence" : "This sound could not be played.")
                    .font(.system(.caption2))
                    .foregroundStyle(Color(hex: 0x9e9aab))
                Button(action: close) {
                    Text("Return to the moon")
                        .font(.system(.caption))
                        .foregroundStyle(Color(hex: 0xcbb496))
                        .padding(.horizontal, 17)
                        .frame(minHeight: 44)
                        .overlay(Capsule().strokeBorder(Color(hex: 0xdebc87).opacity(0.26)))
                        .contentShape(Capsule())
                }
                .padding(.top, 18)
                .accessibilityIdentifier("stop-listening")
            }
            .padding(.bottom, 44)
        }
    }

    private var halo: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30, paused: reduceMotion)) { timeline in
            let time = timeline.date.timeIntervalSinceReferenceDate
            let breath = reduceMotion ? 0.5 : 0.5 - 0.5 * cos(time / 12 * 2 * .pi)
            Canvas { context, size in
                let width = Double(size.width), height = Double(size.height)
                let side = min(min(width, height) * 0.6, 300) * (0.86 + 0.25 * breath)
                let left = width / 2 - side / 2, top = height * 0.44 - side / 2
                context.opacity = 0.58 + 0.37 * breath
                for i in 0..<390 {
                    let n = Double(i), angle = n * 2.39996323
                    let radius = 0.38 + 0.05 * sin(n * 1.79) + 0.05 * cos(n * 0.33)
                    let dot = 0.6 + Double(i * 17 % 13) / 9
                    let x = left + (0.5 + cos(angle) * radius) * side, y = top + (0.5 + sin(angle) * radius) * side
                    let color = Color(hex: i % 5 == 0 ? 0xb2bfff : 0xdbbc87), alpha = 0.18 + Double(i * 13 % 73) / 100
                    context.fill(Path(ellipseIn: CGRect(x: x - dot, y: y - dot, width: dot * 3, height: dot * 3)),
                                 with: .color(color.opacity(alpha * 0.18)))
                    context.fill(Path(ellipseIn: CGRect(x: x, y: y, width: dot, height: dot)),
                                 with: .color(color.opacity(alpha)))
                }
            }
        }
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }
}

// MARK: - Transition

extension AnyTransition {
    /// Glass that opens from the control at the bottom of the screen, and simply clears.
    static var glass: AnyTransition {
        .asymmetric(insertion: .modifier(active: GlassReveal(progress: 0), identity: GlassReveal(progress: 1)), removal: .opacity)
    }
}

private struct GlassReveal: ViewModifier {
    let progress: Double

    func body(content: Content) -> some View {
        content.opacity(progress).clipShape(GlassEdge(progress: progress))
    }
}

private struct GlassEdge: Shape {
    var progress: Double

    var animatableData: Double {
        get { progress }
        set { progress = newValue }
    }

    func path(in rect: CGRect) -> Path {
        let width = rect.width * (0.12 + 1.6 * progress), height = rect.height * (0.09 + 1.6 * progress)
        return Path(ellipseIn: CGRect(x: rect.midX - width, y: rect.minY + rect.height * 0.96 - height,
                                      width: width * 2, height: height * 2))
    }
}
