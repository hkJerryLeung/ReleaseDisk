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

    static func frame(for size: CGSize, anchoredTo originalFrame: CGRect, on screen: CGRect) -> CGRect {
        let width = min(size.width, screen.width)
        let left = min(max(originalFrame.minX, screen.minX), screen.maxX - width)
        let top = min(originalFrame.maxY, screen.maxY)
        let height = min(size.height, top - screen.minY)
        return CGRect(x: left, y: top - height, width: width, height: height)
    }

    static func openingFrame(for size: CGSize, under anchor: CGRect, on screen: CGRect) -> CGRect {
        let top = min(anchor.minY, screen.maxY) - 4
        let placement = CGRect(x: anchor.midX - size.width / 2, y: top - size.height,
                               width: size.width, height: size.height)
        return frame(for: size, anchoredTo: placement, on: screen)
    }
}

struct PanelResizeGrip: NSViewRepresentable {
    @Binding var width: CGFloat
    @Binding var height: CGFloat
    let accessibilityLabel: String

    func makeNSView(context: Context) -> PanelResizeHandle {
        let view = PanelResizeHandle()
        view.setAccessibilityElement(true)
        view.setAccessibilityRole(.growArea)
        return view
    }

    func updateNSView(_ view: PanelResizeHandle, context: Context) {
        view.toolTip = accessibilityLabel
        view.setAccessibilityLabel(accessibilityLabel)
        view.saveSize = { size in
            if width != size.width { width = size.width }
            if height != size.height { height = size.height }
        }
    }
}

final class PanelResizeHandle: NSView {
    var saveSize: ((CGSize) -> Void)?

    private struct Drag {
        let pointer: CGPoint
        let frame: CGRect
        let screen: CGRect
    }

    private var drag: Drag?

    override func resetCursorRects() {
        addCursorRect(bounds, cursor: .crosshair)
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseDown(with event: NSEvent) {
        guard let window else { return }
        beginResize(at: window.convertPoint(toScreen: event.locationInWindow))
    }

    override func mouseDragged(with event: NSEvent) {
        guard let window else { return }
        dragResize(to: window.convertPoint(toScreen: event.locationInWindow))
    }

    override func mouseUp(with event: NSEvent) {
        endResize()
    }

    func beginResize(at pointer: CGPoint) {
        guard let window, let screen = window.screen ?? NSScreen.main else { return }
        drag = Drag(
            pointer: pointer,
            frame: window.frame,
            screen: screen.visibleFrame
        )
    }

    func dragResize(to pointer: CGPoint) {
        guard let window, let drag else { return }
        // Screen coordinates stay steady as the window and its resize handle move.
        let size = CGSize(
            width: PanelSizing.clampWidth(drag.frame.width + pointer.x - drag.pointer.x),
            height: PanelSizing.clampHeight(drag.frame.height + drag.pointer.y - pointer.y)
        )
        let target = PanelSizing.frame(for: size, anchoredTo: drag.frame, on: drag.screen)
        if window.frame != target {
            window.setFrame(target, display: true)
        }
    }

    func endResize() {
        guard let window, let drag else { return }
        self.drag = nil
        let size = window.frame.size
        if size != drag.frame.size {
            saveSize?(size)
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        NSColor(WWTTheme.textMuted.opacity(0.85)).setStroke()
        let marks = NSBezierPath()
        marks.lineWidth = 1.4
        marks.lineCapStyle = .round
        for index in 0..<3 {
            let inset = CGFloat(index) * 3.5 + 1.5
            marks.move(to: CGPoint(x: bounds.maxX - 10 - inset, y: bounds.minY + 10))
            marks.line(to: CGPoint(x: bounds.maxX - 10, y: bounds.minY + 10 + inset))
        }
        marks.stroke()
    }
}
