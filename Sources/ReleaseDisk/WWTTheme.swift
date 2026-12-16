import AppKit
import SwiftUI

enum WWTTheme {
    static let background = color(6, 6, 8)
    static let darker = color(10, 10, 12)
    static let panel = color(20, 20, 22)
    static let surface = color(26, 26, 30)
    static let elevated = color(34, 34, 38)
    static let hover = color(42, 42, 48)
    static let active = color(51, 51, 58)

    static let textPrimary = color(232, 232, 236)
    static let textSecondary = color(173, 173, 182)
    static let textMuted = color(139, 139, 148)
    static let textDisabled = color(64, 64, 72)

    static let accentPrimary = color(153, 0, 17)
    static let accentPrimaryHover = color(179, 0, 20)
    static let accentSecondary = color(255, 26, 36)
    static let accentHighlight = color(245, 0, 10)
    static let warning = color(253, 203, 110)
    static let danger = color(253, 135, 110)
    static let success = color(87, 207, 165)

    static let borderSubtle = Color.white.opacity(0.14)
    static let borderDefault = Color.white.opacity(0.18)
    static let borderStrong = Color.white.opacity(0.26)

    static let fastAnimation = Animation.timingCurve(
        0.22,
        1,
        0.36,
        1,
        duration: 0.12
    )
    static let normalAnimation = Animation.timingCurve(
        0.22,
        1,
        0.36,
        1,
        duration: 0.20
    )

    private static func color(
        _ red: Double,
        _ green: Double,
        _ blue: Double
    ) -> Color {
        Color(
            red: red / 255,
            green: green / 255,
            blue: blue / 255
        )
    }
}

enum WWTButtonKind {
    case primary
    case danger
    case glass
    case outline
}

struct WWTButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    let kind: WWTButtonKind
    var compact = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(foregroundColor)
            .padding(.horizontal, compact ? 10 : 16)
            .padding(.vertical, compact ? 7 : 10)
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(backgroundColor(configuration: configuration))
            )
            .overlay {
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .stroke(borderColor, lineWidth: borderWidth)
            }
            .scaleEffect(configuration.isPressed ? 0.98 : 1)
            .opacity(isEnabled ? 1 : 0.45)
            .animation(
                WWTTheme.fastAnimation,
                value: configuration.isPressed
            )
            .wwtHideFocusRing()
    }

    private var foregroundColor: Color {
        switch kind {
        case .primary, .danger:
            return WWTTheme.textPrimary
        case .glass:
            return WWTTheme.textSecondary
        case .outline:
            return WWTTheme.textPrimary
        }
    }

    private func backgroundColor(
        configuration: Configuration
    ) -> Color {
        switch kind {
        case .primary:
            return configuration.isPressed
                ? WWTTheme.accentPrimaryHover
                : WWTTheme.accentPrimary
        case .danger:
            return configuration.isPressed
                ? WWTTheme.accentPrimaryHover
                : WWTTheme.accentPrimary
        case .glass:
            return configuration.isPressed
                ? WWTTheme.active
                : Color.white.opacity(0.08)
        case .outline:
            return configuration.isPressed
                ? Color.white.opacity(0.05)
                : Color.clear
        }
    }

    private var borderColor: Color {
        switch kind {
        case .primary, .danger:
            return Color.clear
        case .glass:
            return WWTTheme.borderDefault
        case .outline:
            return WWTTheme.borderStrong
        }
    }

    private var borderWidth: CGFloat {
        switch kind {
        case .primary, .danger:
            return 0
        case .glass, .outline:
            return 1
        }
    }
}

enum WWTIconButtonKind {
    case neutral
    case destructive
}

struct WWTIconButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    var kind: WWTIconButtonKind = .neutral

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .frame(width: 30, height: 30)
            .foregroundStyle(foregroundColor)
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(backgroundColor(configuration: configuration))
            )
            .overlay {
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .stroke(borderColor, lineWidth: 1)
            }
            .scaleEffect(configuration.isPressed ? 0.96 : 1)
            .opacity(isEnabled ? 1 : 0.45)
            .animation(
                WWTTheme.fastAnimation,
                value: configuration.isPressed
            )
            .wwtHideFocusRing()
    }

    private var foregroundColor: Color {
        switch kind {
        case .neutral:
            return WWTTheme.textSecondary
        case .destructive:
            return WWTTheme.textPrimary
        }
    }

    private func backgroundColor(
        configuration: Configuration
    ) -> Color {
        switch kind {
        case .neutral:
            return configuration.isPressed
                ? WWTTheme.active
                : Color.white.opacity(0.06)
        case .destructive:
            return configuration.isPressed
                ? WWTTheme.accentPrimaryHover
                : WWTTheme.accentPrimary
        }
    }

    private var borderColor: Color {
        switch kind {
        case .neutral:
            return WWTTheme.borderDefault
        case .destructive:
            return Color.clear
        }
    }
}

extension View {
    @ViewBuilder
    func wwtHideFocusRing() -> some View {
        if #available(macOS 14.0, *) {
            self
                .focusEffectDisabled(true)
                .background(FocusRingDisabler())
        } else {
            self
                .focusable(false)
                .background(FocusRingDisabler())
        }
    }
}

private struct FocusRingDisabler: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView {
        FocusRingDisabledView()
    }

    func updateNSView(_ nsView: NSView, context: Context) {}
}

private final class FocusRingDisabledView: NSView {
    override func hitTest(_ point: NSPoint) -> NSView? {
        nil
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        clearFocusRings()
    }

    override func viewDidMoveToSuperview() {
        super.viewDidMoveToSuperview()
        clearFocusRings()
    }

    private func clearFocusRings() {
        var current: NSView? = superview
        while let view = current {
            disableFocusRing(on: view)
            current = view.superview
        }
        if let content = window?.contentView {
            disableFocusRings(in: content)
        }
    }

    private func disableFocusRings(in root: NSView) {
        disableFocusRing(on: root)
        for subview in root.subviews {
            disableFocusRings(in: subview)
        }
    }

    private func disableFocusRing(on view: NSView) {
        view.focusRingType = .none
        if let button = view as? NSButton {
            button.focusRingType = .none
        }
    }
}
