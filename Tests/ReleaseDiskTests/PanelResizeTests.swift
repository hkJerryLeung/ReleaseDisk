import AppKit
import SwiftUI
import XCTest
@testable import ReleaseDisk

final class PanelResizeTests: XCTestCase {
    @MainActor
    func testDraggingPanelCornerResizesWindowAndContentTogether() throws {
        let suiteName = "ReleaseDiskPanelResize.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let initialSize = CGSize(width: 460, height: 640)
        let resizedSize = CGSize(width: 620, height: 740)
        guard let screen = NSScreen.main,
              screen.visibleFrame.width >= resizedSize.width + 10,
              screen.visibleFrame.height >= resizedSize.height + 10 else {
            throw XCTSkip("The display needs room for the larger test panel.")
        }
        let settings = AppSettings(defaults: defaults)
        let monitor = DriveMonitor(scan: { _, _ in
            InspectionSnapshot(volumes: [], scannedAt: Date(), scanFailures: [])
        })
        var contentSize: CGSize?
        let root = ReleaseDiskView(monitor: monitor, settings: settings, updater: AppUpdater())
            .background {
                GeometryReader { geometry in
                    Color.clear
                        .task(id: geometry.size) { contentSize = geometry.size }
                }
            }
        let anchor = CGRect(x: screen.visibleFrame.minX + initialSize.width / 2 - 4,
                            y: screen.visibleFrame.maxY, width: 28, height: 24)
        let frame = PanelSizing.openingFrame(for: initialSize, under: anchor, on: screen.visibleFrame)
        let window = ReleaseDiskPanel(frame: frame, content: root)
        let hostingView = try XCTUnwrap(window.contentView)
        XCTAssertEqual(window.level, .floating)
        window.level = .normal
        window.orderBack(nil)
        defer { window.close() }

        updateLayout(in: hostingView)
        XCTAssertEqual(window.frame, frame)
        XCTAssertEqual(contentSize, initialSize)
        let grip = try XCTUnwrap(resizeHandle(in: hostingView))
        let startFrame = window.frame
        let start = CGPoint(x: startFrame.maxX - 12, y: startFrame.minY + 12)
        let end = CGPoint(x: start.x + 160, y: start.y - 100)

        grip.beginResize(at: start)
        grip.dragResize(to: end)
        grip.dragResize(to: end)
        updateLayout(in: hostingView)
        XCTAssertEqual(hostingView.bounds.size, resizedSize)
        XCTAssertEqual(contentSize, resizedSize)
        XCTAssertEqual(window.frame.minX, startFrame.minX)
        XCTAssertEqual(window.frame.maxY, startFrame.maxY)
        XCTAssertEqual(settings.panelWidth, initialSize.width)
        XCTAssertEqual(settings.panelHeight, initialSize.height)

        grip.endResize()
        updateLayout(in: hostingView)
        XCTAssertEqual(contentSize, resizedSize)
        XCTAssertEqual(PanelSizing.storedWidth(in: defaults), resizedSize.width)
        XCTAssertEqual(PanelSizing.storedHeight(in: defaults), resizedSize.height)

        grip.beginResize(at: end)
        grip.dragResize(to: start)
        grip.endResize()
        updateLayout(in: hostingView)
        XCTAssertEqual(window.frame, startFrame)
        XCTAssertEqual(contentSize, initialSize)
    }

    func testPanelOpensBelowStatusIconAndWithinScreen() {
        let screen = CGRect(x: 0, y: 32, width: 1280, height: 868)
        let anchor = CGRect(x: 1210, y: screen.maxY, width: 28, height: 24)
        let frame = PanelSizing.openingFrame(
            for: CGSize(width: 460, height: 640),
            under: anchor,
            on: screen
        )
        XCTAssertEqual(frame, CGRect(x: 820, y: 256, width: 460, height: 640))
        XCTAssertTrue(screen.contains(frame))
    }

    func testPanelFrameFitsAnOffsetDisplay() {
        let screen = CGRect(x: -800, y: 40, width: 800, height: 620)
        let panel = CGRect(x: -530, y: 180, width: 460, height: 460)
        let targetSize = CGSize(width: 900, height: 750)
        let frame = PanelSizing.frame(for: targetSize, anchoredTo: panel, on: screen)
        XCTAssertEqual(frame, CGRect(x: -800, y: 40, width: 800, height: 600))
        XCTAssertEqual(frame.maxY, panel.maxY)
    }

    func testTallPanelKeepsItsGapBelowTheMenuBar() {
        let screen = CGRect(x: 0, y: 32, width: 1280, height: 868)
        let anchor = CGRect(x: 900, y: screen.maxY + 16, width: 28, height: 24)
        let frame = PanelSizing.openingFrame(
            for: CGSize(width: 460, height: 1_000),
            under: anchor,
            on: screen
        )

        XCTAssertEqual(frame.maxY, screen.maxY - 4)
        XCTAssertEqual(frame.minY, screen.minY)
    }

    @MainActor
    private func resizeHandle(in view: NSView) -> PanelResizeHandle? {
        if let handle = view as? PanelResizeHandle { return handle }
        for subview in view.subviews {
            if let handle = resizeHandle(in: subview) { return handle }
        }
        return nil
    }

    @MainActor
    private func updateLayout(in hostingView: NSView) {
        hostingView.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        hostingView.layoutSubtreeIfNeeded()
    }
}
