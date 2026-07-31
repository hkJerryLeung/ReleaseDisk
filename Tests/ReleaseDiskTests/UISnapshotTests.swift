import AppKit
import SwiftUI
import XCTest
@testable import ReleaseDisk

final class UISnapshotTests: XCTestCase {
    @MainActor
    func testCaptureUISnapshotsWhenRequested() async throws {
        guard ProcessInfo.processInfo.environment[
            "RELEASEDISK_CAPTURE_SNAPSHOTS"
        ] == "1" else {
            throw XCTSkip("UI snapshot capture is opt-in")
        }

        let suiteName = "ReleaseDiskUISnapshots.\(UUID().uuidString)"
        guard let defaults = UserDefaults(suiteName: suiteName) else {
            XCTFail("Could not create isolated UserDefaults")
            return
        }
        defer {
            defaults.removePersistentDomain(forName: suiteName)
        }

        let settings = AppSettings(
            defaults: defaults,
            resourceRoot: appBundleResources
        )
        let monitor = DriveMonitor()
        try await Task.sleep(nanoseconds: 1_000_000_000)

        for language in AppLanguage.allCases {
            settings.language = language
            try await Task.sleep(nanoseconds: 200_000_000)

            try render(
                ReleaseDiskView(
                    monitor: monitor,
                    settings: settings,
                    updater: AppUpdater(currentVersion: "0.3.0")
                ),
                size: NSSize(width: 460, height: 760),
                to: URL(
                    fileURLWithPath:
                        "/tmp/ReleaseDisk-main-\(language.rawValue).png"
                )
            )

            try render(
                SettingsView(
                    settings: settings,
                    updater: AppUpdater(currentVersion: "0.3.0"),
                    applicationIcon: snapshotApplicationIcon
                ),
                size: NSSize(width: 460, height: 760),
                to: URL(
                    fileURLWithPath:
                        "/tmp/ReleaseDisk-settings-\(language.rawValue).png"
                )
            )
        }
    }

    @MainActor
    private func render<Content: View>(
        _ content: Content,
        size: NSSize,
        to outputURL: URL
    ) throws {
        let root = content
            .frame(
                width: size.width,
                height: size.height,
                alignment: .top
            )
            .background(WWTTheme.background)
            .environment(\.colorScheme, .dark)

        let hostingView = NSHostingView(rootView: root)
        hostingView.frame = NSRect(origin: .zero, size: size)
        let window = NSWindow(
            contentRect: hostingView.frame,
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        window.isReleasedWhenClosed = false
        window.contentView = hostingView
        window.orderBack(nil)
        defer {
            window.orderOut(nil)
            window.contentView = nil
            window.close()
        }

        hostingView.needsLayout = true
        hostingView.layoutSubtreeIfNeeded()
        RunLoop.main.run(
            until: Date().addingTimeInterval(0.08)
        )
        hostingView.layoutSubtreeIfNeeded()
        hostingView.displayIfNeeded()

        guard let bitmap = hostingView.bitmapImageRepForCachingDisplay(
            in: hostingView.bounds
        ) else {
            XCTFail("Could not allocate UI snapshot bitmap")
            return
        }

        hostingView.cacheDisplay(
            in: hostingView.bounds,
            to: bitmap
        )

        guard let data = bitmap.representation(
            using: .png,
            properties: [:]
        ) else {
            XCTFail("Could not encode UI snapshot")
            return
        }

        try data.write(to: outputURL, options: .atomic)
    }

    private var projectRoot: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
    }

    private var appBundleResources: URL {
        projectRoot
            .appendingPathComponent("Resources/AppBundle")
    }

    private var snapshotApplicationIcon: NSImage? {
        NSImage(
            contentsOf: projectRoot
                .appendingPathComponent("Resources/ReleaseDiskIcon.png")
        )
    }
}
