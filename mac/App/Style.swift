import SwiftUI

extension Font {
    static func heading(_ size: CGFloat) -> Font { .custom("Funnel Display", size: size).weight(.bold) }
    /// Falls back to the system font in builds without the licensed file.
    static func text(_ size: CGFloat, medium: Bool = false) -> Font {
        .custom(medium ? "TimelessSans-GroteskMedium" : "TimelessSans-GroteskRegular", size: size)
    }
    static func mono(_ size: CGFloat) -> Font { .custom("IBM Plex Mono", size: size) }
}

struct SectionLabel: View {
    let title: String
    init(_ title: String) { self.title = title }

    var body: some View {
        Text(title.uppercased())
            .font(.mono(10)).tracking(1.4)
            .foregroundStyle(.secondary)
            .accessibilityLabel(title)
            .accessibilityAddTraits(.isHeader)
    }
}

/// Square, monochrome button. `filled` marks the one main action.
struct SquareButton: ButtonStyle {
    var filled = false
    var fullWidth = false
    @State private var hovering = false
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.text(13, medium: true))
            .foregroundStyle(filled ? AnyShapeStyle(.background) : AnyShapeStyle(.primary))
            .padding(.horizontal, fullWidth ? 4 : 12)
            .frame(maxWidth: fullWidth ? .infinity : nil, minHeight: 32)
            .background(Color.primary.opacity(filled ? (hovering ? 0.85 : 1) : (hovering ? 0.12 : 0.06)))
            .contentShape(Rectangle())
            .opacity(isEnabled ? 1 : 0.4)
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.97 : 1)
            .animation(.timingCurve(0.23, 1, 0.32, 1, duration: 0.12), value: configuration.isPressed)
            .onHover { hovering = $0 }
    }
}

struct Notice: View {
    let text: String

    var body: some View {
        Label(text, systemImage: "exclamationmark.triangle")
            .font(.text(12))
            .fixedSize(horizontal: false, vertical: true)
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.primary.opacity(0.08))
    }
}
