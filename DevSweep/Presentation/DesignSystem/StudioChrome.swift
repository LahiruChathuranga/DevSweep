import SwiftUI
import DevSweepKit

// MARK: - SwiftDen-inspired Studio Theme & Glass Surfaces

enum StudioAppearance: String, CaseIterable, Identifiable {
    case system = "System"
    case light = "Light"
    case dark = "Dark"
    var id: String { rawValue }

    var colorScheme: ColorScheme? {
        switch self {
        case .system: nil
        case .light: .light
        case .dark: .dark
        }
    }

    var symbol: String {
        switch self {
        case .system: "circle.lefthalf.filled"
        case .light: "sun.max"
        case .dark: "moon"
        }
    }

    func next() -> StudioAppearance {
        switch self {
        case .system: .light
        case .light: .dark
        case .dark: .system
        }
    }
}

enum StudioPalette {
    static func canvas(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(red: 0.16, green: 0.16, blue: 0.17) : Color(red: 0.91, green: 0.91, blue: 0.92)
    }

    static func pane(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(red: 0.21, green: 0.21, blue: 0.22) : Color(red: 0.985, green: 0.985, blue: 0.99)
    }

    static func paneHeader(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color.white.opacity(0.04) : Color.black.opacity(0.03)
    }

    static func innerCard(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(red: 0.165, green: 0.168, blue: 0.18) : Color.white
    }

    static func pillFill(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color.white.opacity(0.08) : Color.white.opacity(0.82)
    }

    static func border(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color.white.opacity(0.10) : Color.black.opacity(0.09)
    }
}

/// Floating rounded studio pane (like SwiftDen's sidebar, editor, preview, and console panes).
struct StudioPane<Content: View>: View {
    @Environment(\.colorScheme) private var scheme
    var cornerRadius: CGFloat = 16
    @ViewBuilder var content: Content

    var body: some View {
        content
            .background(StudioPalette.pane(scheme), in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(StudioPalette.border(scheme), lineWidth: 1)
            )
            .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .shadow(color: Color.black.opacity(scheme == .dark ? 0.24 : 0.06), radius: 8, y: 2)
    }
}

/// Crisp top header bar inside a floating StudioPane (status dot + uppercase title + badge + trailing controls).
struct StudioPaneHeader<Trailing: View>: View {
    @Environment(\.colorScheme) private var scheme
    let title: String
    var dotColor: Color? = nil
    var badge: String? = nil
    @ViewBuilder var trailing: Trailing

    init(_ title: String, dotColor: Color? = nil, badge: String? = nil,
         @ViewBuilder trailing: () -> Trailing = { EmptyView() }) {
        self.title = title
        self.dotColor = dotColor
        self.badge = badge
        self.trailing = trailing()
    }

    var body: some View {
        HStack(spacing: 8) {
            if let dotColor {
                Circle().fill(dotColor).frame(width: 7, height: 7)
            }
            Text(title.uppercased())
                .font(.system(size: 11, weight: .semibold))
                .tracking(0.7)
                .foregroundStyle(.secondary)
            if let badge {
                Text(badge)
                    .font(.system(size: 11, weight: .medium).monospacedDigit())
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2)
                    .background(Color.primary.opacity(0.06), in: Capsule())
            }
            Spacer(minLength: 8)
            trailing
        }
        .padding(.horizontal, 14)
        .frame(height: 38)
        .background(StudioPalette.paneHeader(scheme))
        .overlay(alignment: .bottom) {
            Rectangle().fill(StudioPalette.border(scheme)).frame(height: 1)
        }
    }
}

/// Glass pill button surface matching SwiftDen's top toolbar pills.
struct GlassPill<Content: View>: View {
    @Environment(\.colorScheme) private var scheme
    var tint: Color? = nil
    @ViewBuilder var content: Content

    var body: some View {
        content
            .padding(.horizontal, 12)
            .frame(height: 30)
            .background {
                if let tint {
                    Capsule().fill(
                        LinearGradient(colors: [tint.opacity(0.95), tint.opacity(0.75)],
                                       startPoint: .top, endPoint: .bottom)
                    )
                } else {
                    Capsule().fill(StudioPalette.pillFill(scheme))
                }
            }
            .overlay(
                Capsule().strokeBorder(
                    tint != nil ? Color.white.opacity(0.28) : StudioPalette.border(scheme),
                    lineWidth: 1
                )
            )
            .shadow(color: Color.black.opacity(scheme == .dark ? 0.22 : 0.06), radius: 4, y: 1)
            .contentShape(Capsule())
    }
}

/// Subtle dot-grid canvas inspired by SwiftDen's Live Preview pane.
struct DotGridBackground: View {
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        Canvas { context, size in
            let spacing: CGFloat = 16
            let dotColor = scheme == .dark ? Color.white.opacity(0.06) : Color.black.opacity(0.06)
            var y: CGFloat = spacing / 2
            while y < size.height {
                var x: CGFloat = spacing / 2
                while x < size.width {
                    context.fill(Path(ellipseIn: CGRect(x: x, y: y, width: 1.5, height: 1.5)),
                                 with: .color(dotColor))
                    x += spacing
                }
                y += spacing
            }
        }
        .allowsHitTesting(false)
    }
}

/// Enables smooth window dragging on the hidden-titlebar studio window.
struct StudioWindowConfigurator: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        DispatchQueue.main.async {
            if let window = view.window {
                window.isMovableByWindowBackground = true
                window.titlebarAppearsTransparent = true
            }
        }
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        if let window = nsView.window {
            window.isMovableByWindowBackground = true
            window.titlebarAppearsTransparent = true
        }
    }
}
