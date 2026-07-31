import AppKit
import SwiftUI

enum PanelSizing {
    static let defaultWidth: CGFloat = 460
    static let defaultHeight: CGFloat = 640
    static let minimumWidth: CGFloat = 380
    static let minimumHeight: CGFloat = 420
    static let maximumWidth: CGFloat = 900
    static let maximumHeight: CGFloat = 1_000

    static let widthDefaultsKey = "releaseDisk.panelWidth"
    static let heightDefaultsKey = "releaseDisk.panelHeight"

    static func clampWidth(_ value: CGFloat) -> CGFloat {
        min(max(value, minimumWidth), maximumWidth)
    }

    static func clampHeight(_ value: CGFloat) -> CGFloat {
        min(max(value, minimumHeight), maximumHeight)
    }

    static func storedWidth(in defaults: UserDefaults) -> CGFloat {
        let stored = defaults.double(forKey: widthDefaultsKey)
        guard stored > 0 else {
            return defaultWidth
        }
        return clampWidth(stored)
    }

    static func storedHeight(in defaults: UserDefaults) -> CGFloat {
        let stored = defaults.double(forKey: heightDefaultsKey)
        guard stored > 0 else {
            return defaultHeight
        }
        return clampHeight(stored)
    }
}

/// Bottom-right drag handle for MenuBarExtra panels.
/// Menu bar windows do not expose a reliable system resize corner,
/// so size is driven by SwiftUI content bounds and persisted in settings.
struct PanelResizeGrip: View {
    @Binding var width: CGFloat
    @Binding var height: CGFloat
    let accessibilityLabel: String

    @State private var dragOrigin: CGSize?

    var body: some View {
        gripMarks
            .frame(width: 14, height: 14)
            .padding(10)
            .contentShape(Rectangle())
            .onHover { hovering in
                if hovering {
                    NSCursor.crosshair.push()
                } else {
                    NSCursor.pop()
                }
            }
            .gesture(
                DragGesture(minimumDistance: 1, coordinateSpace: .global)
                    .onChanged(handleDragChanged)
                    .onEnded { _ in
                        dragOrigin = nil
                    }
            )
            .accessibilityLabel(accessibilityLabel)
            .accessibilityAddTraits(.isButton)
            .help(accessibilityLabel)
    }

    private var gripMarks: some View {
        Canvas { context, size in
            let stroke = WWTTheme.textMuted.opacity(0.85)
            for index in 0..<3 {
                let inset = CGFloat(index) * 3.5 + 1.5
                var path = Path()
                path.move(
                    to: CGPoint(x: size.width - inset, y: size.height)
                )
                path.addLine(
                    to: CGPoint(x: size.width, y: size.height - inset)
                )
                context.stroke(
                    path,
                    with: .color(stroke),
                    style: StrokeStyle(lineWidth: 1.4, lineCap: .round)
                )
            }
        }
    }

    private func handleDragChanged(_ value: DragGesture.Value) {
        if dragOrigin == nil {
            dragOrigin = CGSize(width: width, height: height)
        }
        guard let dragOrigin else {
            return
        }

        width = PanelSizing.clampWidth(
            dragOrigin.width + value.translation.width
        )
        height = PanelSizing.clampHeight(
            dragOrigin.height + value.translation.height
        )
    }
}
