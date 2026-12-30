import ByheartCore
import SwiftUI
import UIKit

/// A text box that can also be talked to, after the `voice-bar` web component. Words come into focus
/// as they are heard, over a field of dots that follows the voice.
struct VoiceBar<Field: View>: View {
    @Environment(\.byheartPalette) private var palette
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.openURL) private var openURL
    @Environment(\.scenePhase) private var scenePhase
    let voice: any VoiceInput
    @Binding var text: String
    let isFocused: Bool
    let focus: () -> Void
    /// Closes the keyboard, wherever it is open.
    let willListen: () -> Void
    @ViewBuilder let field: Field

    @State private var phaseStart = Date.now
    @State private var ripple: Date?
    @State private var note: String?
    @State private var isBlocked = false
    @State private var isStarting = false
    /// Four lines.
    @ScaledMetric private var heardHeight = 110.0

    var body: some View {
        let phase = voice.phase
        VStack(alignment: .leading, spacing: 8) {
            bar(phase)
            if isBlocked { blocked }
        }
        .animation(.easeOut(duration: 0.2), value: phase)
        .onChange(of: phase) { phaseStart = .now }
        .onChange(of: scenePhase) { _, now in
            if now == .background { voice.finish() }
        }
        .onDisappear { voice.cancel() }
        .task(id: note) {
            guard note != nil, (try? await Task.sleep(for: .seconds(5))) != nil else { return }
            note = nil
        }
        .sensoryFeedback(trigger: phase) { _, now in now == .listening ? .impact(weight: .light) : nil }
        .sensoryFeedback(.success, trigger: ripple)
    }

    private func bar(_ phase: DotField.Phase) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            Group {
                if phase == .idle {
                    field.frame(maxWidth: .infinity, minHeight: 72, alignment: .topLeading)
                } else {
                    // Always as tall, or every new line would push the buttons away from under a finger.
                    LatestLines(height: heardHeight) {
                        HeardWords(before: text, heard: voice.heard, phase: phase)
                    }
                    .clipped()
                }
            }
            .font(.geist(18, .medium))
            HStack(spacing: 8) {
                status(phase)
                Spacer(minLength: 0)
                controls(phase)
            }
            .frame(minHeight: 44)
            .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        }
        .padding(12)
        .background(alignment: .bottom) {
            DotFieldView(voice: voice, phaseStart: phaseStart, ripple: ripple).frame(height: 72)
        }
        .background { Color.clear.contentShape(Rectangle()).onTapGesture(perform: focus) }
        .primerBox(border: isFocused ? palette.tint : nil, width: isFocused ? 2 : 1)
    }

    @ViewBuilder
    private func status(_ phase: DotField.Phase) -> some View {
        Group {
            switch phase {
            case .idle: Text(isStarting ? "Getting ready" : note ?? "Tap to talk").foregroundStyle(palette.textMuted)
            case .writing: Text("Writing").statusChip(palette)
            case .listening:
                TimelineView(.periodic(from: phaseStart, by: 1)) { timeline in
                    let seconds = max(0, timeline.date.timeIntervalSince(phaseStart).rounded(.down))
                    Text("Listening \(Duration.seconds(seconds).formatted(.time(pattern: .minuteSecond)))").statusChip(palette)
                }
            }
        }
        .font(.geist(13, .medium))
        .monospacedDigit()
        .lineLimit(2)
    }

    @ViewBuilder
    private func controls(_ phase: DotField.Phase) -> some View {
        let pop = AnyTransition.asymmetric(insertion: .scale(scale: reduceMotion ? 1 : 0.9).combined(with: .opacity), removal: .identity)
        if phase == .idle {
            Button(action: talk) { Label("Talk", systemImage: "waveform") }
                .buttonStyle(VoiceButtonStyle())
                .disabled(isStarting)
                .transition(pop)
        } else {
            Button { voice.finish() } label: { Label("Finish", systemImage: "mic") }
                .buttonStyle(VoiceButtonStyle())
                .disabled(phase == .writing)
                .transition(pop)
            Button { voice.cancel() } label: { Label("Stop without saving", systemImage: "xmark") }
                .buttonStyle(VoiceButtonStyle())
                .transition(pop)
        }
    }

    private var blocked: some View {
        Notice(.attention, symbol: "mic.slash") {
            Text("Byheart cannot hear you").font(.geist(14, .semibold))
            Text("Allow Microphone and Speech Recognition for Byheart in iPhone Settings.")
            Button("Open Settings") {
                if let settings = URL(string: UIApplication.openSettingsURLString) { openURL(settings) }
            }
            .buttonStyle(PrimerButtonStyle())
        }
    }

    private func talk() {
        willListen()
        note = nil
        isBlocked = false
        isStarting = true
        Task {
            defer { isStarting = false }
            do {
                let words = try await voice.listen()
                text = Transcript.join(text, words)
                let count = Transcript.words(words).count
                say(count == 1 ? "Wrote 1 word" : "Wrote \(count) words")
                ripple = .now
            } catch is CancellationError {
            } catch VoiceProblem.notAllowed {
                isBlocked = true
            } catch VoiceProblem.dictationOff {
                say("Turn on Dictation in iPhone Settings first")
            } catch VoiceProblem.nothingHeard {
                say("Nothing heard")
            } catch VoiceProblem.unavailable {
                say("Voice is not available right now")
            } catch {
                say("Voice stopped. Try again.")
            }
        }
    }

    private func say(_ message: String) {
        note = message
        AccessibilityNotification.Announcement(message).post()
    }
}

private extension View {
    /// Filled, so the words stay readable when the dots rise behind them.
    func statusChip(_ palette: ThemePalette) -> some View {
        foregroundStyle(palette.text)
            .padding(.horizontal, 10)
            .frame(minHeight: 32)
            .primerBox(fill: palette.control)
    }
}

private struct VoiceButtonStyle: ButtonStyle {
    @Environment(\.byheartPalette) private var palette
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .labelStyle(.iconOnly)
            .font(.system(size: 17, weight: .medium))
            .foregroundStyle(isEnabled ? palette.text : palette.textDisabled)
            .frame(width: 44, height: 44)
            .primerBox(fill: configuration.isPressed ? palette.controlPressed : palette.control)
            .contentShape(Rectangle())
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(.easeOut(duration: 0.16), value: configuration.isPressed)
    }
}

/// Shows the end of its content when that does not fit.
private struct LatestLines: Layout {
    let height: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout Void) -> CGSize {
        CGSize(width: proposal.width ?? 0, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout Void) {
        let proposal = ProposedViewSize(width: bounds.width, height: nil)
        for subview in subviews {
            let top = min(bounds.minY, bounds.maxY - subview.sizeThatFits(proposal).height)
            subview.place(at: CGPoint(x: bounds.minX, y: top), proposal: proposal)
        }
    }
}

/// Each new word arrives out of focus and settles.
private struct HeardWords: View {
    @Environment(\.byheartPalette) private var palette
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let before: String
    let heard: String
    let phase: DotField.Phase

    var body: some View {
        let words = heard.split(whereSeparator: \.isWhitespace).map(String.init)
        VStack(alignment: .leading, spacing: 5) {
            if !before.isEmpty {
                Text(before).lineSpacing(5).lineLimit(3).truncationMode(.head).foregroundStyle(palette.textMuted)
            }
            if words.isEmpty {
                Text(phase == .writing ? "Writing" : "Listening").foregroundStyle(palette.textMuted)
            } else {
                FlowLayout(spacing: 5) {
                    ForEach(words.indices, id: \.self) { index in
                        Text(words[index]).transition(.asymmetric(insertion: AnyTransition(IntoFocus(isStill: reduceMotion)), removal: .identity))
                    }
                }
                .animation(.timingCurve(0.3, 0.7, 0.2, 1, duration: 0.3), value: words.count)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(heard.isEmpty ? "Listening" : heard)
        .accessibilityIdentifier("heard")
    }
}

private struct IntoFocus: Transition {
    let isStill: Bool

    func body(content: Content, phase: TransitionPhase) -> some View {
        let isMoved = !phase.isIdentity && !isStill
        content
            .opacity(phase.isIdentity ? 1 : 0)
            .blur(radius: isMoved ? 4 : 0)
            .offset(y: isMoved ? 4 : 0)
    }
}

private struct DotFieldView: View {
    @Environment(\.byheartPalette) private var palette
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let voice: any VoiceInput
    let phaseStart: Date
    let ripple: Date?

    /// Changes on every frame, so it must not cause a redraw of its own.
    private final class Box { var field = DotField() }
    private struct Motion: Equatable {
        let phase: DotField.Phase
        let ripple: Date?
    }

    @State private var box = Box()
    @State private var isResting = true

    var body: some View {
        let phase = voice.phase
        TimelineView(.animation(minimumInterval: 1.0 / 60, paused: isResting)) { timeline in
            Canvas { context, size in
                draw(phase, at: timeline.date.timeIntervalSinceReferenceDate, in: &context, size)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        // Once everything has died down there is nothing left to draw.
        .task(id: Motion(phase: phase, ripple: ripple)) {
            isResting = false
            guard phase == .idle, (try? await Task.sleep(for: .seconds(2.5))) != nil else { return }
            isResting = true
        }
    }

    private func draw(_ phase: DotField.Phase, at time: Double, in context: inout GraphicsContext, _ size: CGSize) {
        let columns = DotField.count(in: size.width), rows = DotField.count(in: size.height)
        guard columns > 0, rows > 0 else { return }
        box.field.step(
            to: time, columns: columns, rows: rows, phase: phase, since: phaseStart.timeIntervalSinceReferenceDate,
            sound: voice.sound, ripple: ripple?.timeIntervalSinceReferenceDate, isStill: reduceMotion
        )
        let left = (size.width - (Double(columns) * DotField.pitch - DotField.pitch + DotField.dot)) / 2
        // One path for each shade, because a thousand separate fills are slow.
        var shades = Array(repeating: Path(), count: 12)
        box.field.dots(at: time) { column, row, opacity in
            let shade = min(shades.count, Int((opacity * Double(shades.count)).rounded(.up))) - 1
            guard shade >= 0 else { return }
            shades[shade].addRect(CGRect(
                x: left + Double(column) * DotField.pitch, y: size.height - DotField.dot - Double(row) * DotField.pitch,
                width: DotField.dot, height: DotField.dot
            ))
        }
        let glow = Gradient(colors: [palette.primary.opacity(0.14 * box.field.energy), palette.primary.opacity(0)])
        // Stretched sideways, so it has faded out before it reaches the top.
        var wide = context
        wide.translateBy(x: size.width / 2, y: size.height)
        wide.scaleBy(x: size.width * 0.4 / size.height, y: 1)
        wide.fill(
            Path(CGRect(x: -size.height, y: -size.height, width: size.height * 2, height: size.height)),
            with: .radialGradient(glow, center: .zero, startRadius: 0, endRadius: size.height)
        )
        for (index, path) in shades.enumerated() {
            context.fill(path, with: .color(palette.primary.opacity(Double(index + 1) / Double(shades.count))))
        }
    }
}
