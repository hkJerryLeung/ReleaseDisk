import AppKit
import SwiftUI
import XCTest
@testable import ReleaseDisk

final class UISnapshotTests: XCTestCase {
    private var captureSamples: Bool {
        let selected = ProcessInfo.processInfo.environment["RELEASEDISK_CAPTURE_SNAPSHOTS"]
        return selected == "1" || selected == "samples"
    }

    private static let outputDirectory: Result<URL, Error> = Result {
        let base = ProcessInfo.processInfo.environment["RELEASEDISK_SNAPSHOT_DIR"]
            .map { URL(fileURLWithPath: $0, isDirectory: true) } ?? FileManager.default.temporaryDirectory
        let directory = base.appendingPathComponent("ReleaseDisk-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false,
                                                attributes: [.posixPermissions: 0o700])
        print("UI snapshot directory: \(directory.path)")
        return directory
    }

    private func snapshotURL(_ name: String) throws -> URL {
        try Self.outputDirectory.get().appendingPathComponent("ReleaseDisk-\(name).png")
    }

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
        let updater = try makeUpdater()
        let start = ContinuousClock.now
        let monitor = DriveMonitor()
        let scanDeadline = ContinuousClock.now + .seconds(45)
        while monitor.isScanning || (monitor.snapshot == nil && monitor.presentedError == nil),
              ContinuousClock.now < scanDeadline
        {
            try await Task.sleep(for: .milliseconds(100))
        }

        guard !monitor.isScanning, let snapshot = monitor.snapshot,
              !snapshot.volumes.isEmpty || monitor.presentedError == nil
        else {
            let detail = monitor.presentedError?.localized(using: settings.localizer)
                ?? "The live drive scan did not finish within 45 seconds."
            XCTFail("Could not capture a live drive snapshot. \(detail)")
            return
        }

        print("Live scan: \(snapshot.volumes.count) drives, \(snapshot.scanFailures.count) failures, \(start.duration(to: .now)).")
        for inspection in snapshot.volumes {
            XCTAssertTrue(inspection.volume.mountPath.hasPrefix("/Volumes/"))
            XCTAssertEqual(inspection.volume.id, inspection.volume.deviceIdentifier)
            XCTAssertTrue(inspection.blockers.allSatisfy { $0.volumeIDs == [inspection.volume.id] })
        }

        for language in AppLanguage.allCases {
            settings.language = language
            try await Task.sleep(nanoseconds: 200_000_000)

            try await render(
                ReleaseDiskView(
                    monitor: monitor,
                    settings: settings,
                    updater: updater
                ),
                size: NSSize(width: settings.panelWidth, height: settings.panelHeight),
                to: snapshotURL("main-\(language.rawValue)")
            )

            try await render(
                SettingsView(
                    settings: settings,
                    updater: updater,
                    applicationIcon: snapshotApplicationIcon
                ),
                size: NSSize(width: 460, height: AppDistribution.usesAppStoreUpdates ? 610 : 438),
                to: snapshotURL("settings-\(language.rawValue)")
            )
        }

        settings.language = .english
        settings.panelWidth = 720
        settings.panelHeight = 780
        try await render(
            ReleaseDiskView(
                monitor: monitor,
                settings: settings,
                updater: updater
            ),
            size: NSSize(width: settings.panelWidth, height: settings.panelHeight),
            to: snapshotURL("main-expanded-en")
        )
    }

    @MainActor
    private func makeUpdater() throws -> AppUpdater {
        let url = projectRoot.appendingPathComponent("Resources/Info.plist")
        let plist = try PropertyListSerialization.propertyList(from: Data(contentsOf: url), format: nil)
        let info = try XCTUnwrap(plist as? [String: Any])
        return AppUpdater(currentVersion: info["CFBundleShortVersionString"] as? String,
                          currentBuild: info["CFBundleVersion"] as? String)
    }

    @MainActor
    func testCompactGridAndDetailsWhenRequested() async throws {
        guard captureSamples else {
            throw XCTSkip("UI snapshot capture is opt-in")
        }
        let suite = "ReleaseDiskGrid.\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let settings = AppSettings(defaults: defaults, resourceRoot: appBundleResources)
        let updater = try makeUpdater()
        let sample = Self.sampleVolumes()
        let monitor = DriveMonitor(scan: { _, _ in
            InspectionSnapshot(volumes: sample, scannedAt: Date(), scanFailures: [])
        }, requestEject: { _ in XCTFail("The card should only expand") })
        let deadline = ContinuousClock.now + .seconds(2)
        while monitor.snapshot == nil && ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(10))
        }
        XCTAssertEqual(monitor.snapshot?.volumes.count, sample.count)
        for (language, width, height) in [(AppLanguage.traditionalChinese, 528, 483),
                                          (.english, 528, 483), (.english, 380, 420), (.japanese, 380, 460),
                                          (.traditionalChinese, 460, 610)] {
            settings.language = language
            let name = "grid-\(language.rawValue)-\(width)"
            let size = CGSize(width: width, height: height)
            try await render(ReleaseDiskView(monitor: monitor, settings: settings, updater: updater),
                             size: size, to: snapshotURL(name))
            try await render(ReleaseDiskView(monitor: monitor, settings: settings, updater: updater),
                             size: size, to: snapshotURL(name + "-detail"),
                             clicks: [CGPoint(x: 55, y: width == 528 ? 324 : 150)])
        }
    }

    @MainActor
    func testReadyCardsDuringSlowScanWhenRequested() async throws {
        guard captureSamples else { throw XCTSkip("UI snapshot capture is opt-in") }
        let suite = "ReleaseDiskSlow.\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let settings = AppSettings(defaults: defaults, resourceRoot: appBundleResources)
        settings.language = .traditionalChinese
        let updater = try makeUpdater()
        let sample = Self.sampleVolumes()
        let slow = AsyncStream<Void>.makeStream()
        defer { slow.continuation.finish() }
        let monitor = DriveMonitor(scan: { _, progress in
            await progress(sample[2])
            await progress(sample[0])
            for await _ in slow.stream {}
            return InspectionSnapshot(volumes: sample, scannedAt: Date(), scanFailures: [])
        }, requestEject: { _ in XCTFail("Unexpected eject") })
        let deadline = ContinuousClock.now + .seconds(3)
        while monitor.panelSnapshot?.volumes.count != 2 && ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(10))
        }
        XCTAssertEqual(monitor.panelSnapshot?.volumes.map(\.id), ["demo2", "demo0"])
        XCTAssertNil(monitor.snapshot)
        try await render(ReleaseDiskView(monitor: monitor, settings: settings, updater: updater),
                         size: CGSize(width: 380, height: 540), to: snapshotURL("grid-scanning"))
        XCTAssertTrue(monitor.isScanning)
        slow.continuation.finish()
        try await waitForScan(monitor)
        XCTAssertEqual(monitor.panelSnapshot?.volumes, sample)
    }

    @MainActor
    func testFailedEjectRevealsOnlyTheSelectedTwinWhenRequested() async throws {
        guard captureSamples else { throw XCTSkip("UI snapshot capture is opt-in") }
        let suite = "ReleaseDiskTwins.\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let settings = AppSettings(defaults: defaults, resourceRoot: appBundleResources)
        settings.language = .english
        let updater = try makeUpdater()
        let first = Self.twin(index: 1, command: "First Reader")
        let second = Self.twin(index: 2, command: "Second Reader")
        let replacement = Self.twin(index: 2, command: "Replacement")
        for swap in [false, true] {
            let source = SampleDrives([first, second])
            let monitor = DriveMonitor(scan: { _, _ in
                await source.snapshot()
            }, requestEject: { volume in
                XCTAssertEqual(volume, second.volume)
                throw POSIXError(.EBUSY)
            })
            try await waitForScan(monitor)
            try await render(ReleaseDiskView(monitor: monitor, settings: settings, updater: updater),
                             size: CGSize(width: 380, height: 540),
                             to: snapshotURL(swap ? "twin-replaced" : "twin-failed"),
                             clicks: [CGPoint(x: 55, y: 150)]) {
                monitor.eject(second.volume)
                try await self.waitForScan(monitor)
                guard case .ejectFailed(let target) = monitor.status else { return XCTFail("Missing error") }
                XCTAssertEqual(target.volume, second.volume)
                try await Task.sleep(for: .milliseconds(150))
                if swap {
                    await source.replace(with: [first, replacement])
                    monitor.refresh()
                    try await self.waitForScan(monitor)
                    try await Task.sleep(for: .milliseconds(150))
                    XCTAssertNil(monitor.status)
                }
            }
        }
    }

    @MainActor
    private func waitForScan(_ monitor: DriveMonitor) async throws {
        let deadline = ContinuousClock.now + .seconds(3)
        while (monitor.snapshot == nil || monitor.ejectingID != nil || monitor.isScanning) && ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(10))
        }
        XCTAssertNotNil(monitor.snapshot)
        XCTAssertNil(monitor.ejectingID)
        XCTAssertFalse(monitor.isScanning)
    }

    private static func twin(index: Int, command: String) -> VolumeInspection {
        let id = "disk\(index)s1"
        let path = index == 1 ? "/Volumes/Studio" : "/Volumes/Studio 1"
        let volume = MountedVolume(id: id, name: "Studio", mountPath: path, deviceIdentifier: id,
                                   storageKind: .solidState, busProtocol: "USB", filesystem: "apfs",
                                   totalSize: nil, volumeUUID: command)
        let file = BlockingFile(path: "\(path)/sample.wav", descriptor: "3", accessMode: .read)
        let process = BlockingProcess(pid: Int32(index + 100), command: command, userID: getuid(), files: [file],
                                      volumeIDs: [id], identity: nil)
        return VolumeInspection(volume: volume, blockers: [process])
    }

    func testFiltersCountDrivesAndIncludePotentialWritersInBothViews() {
        let volumes = Self.sampleVolumes()
        XCTAssertEqual(volumes.filter(DriveFilter.all.includes).count, 8)
        XCTAssertEqual(volumes.filter(DriveFilter.busy.includes).map(\.id), ["demo0", "demo2", "demo6"])
        XCTAssertEqual(volumes.filter(DriveFilter.writing.includes).map(\.id), ["demo0", "demo6"])
    }

    private static func sampleVolumes() -> [VolumeInspection] {
        let names = ["Studio SSD", "Archive", "Field Audio", "Backup 01",
                     "Backup 02", "Projects", "Production Media Library 2026", "Travel"]
        return names.enumerated().map { index, name in
            let id = "demo\(index)"
            let volume = MountedVolume(id: id, name: name, mountPath: "/Volumes/\(name)",
                                       deviceIdentifier: id, storageKind: index % 2 == 0 ? .solidState : .rotational,
                                       busProtocol: "USB", filesystem: "apfs", totalSize: 2_000_000_000_000)
            func process(_ command: String, pid: Int32, file: String, mode: BlockingAccessMode) -> BlockingProcess {
                let identity = ProcessIdentity(pid: pid, parentPID: 1, userID: getuid(), startSeconds: 1,
                                               startMicroseconds: 1, executablePath: "/Applications/\(command).app",
                                               isSystemProcess: false)
                let handle = BlockingFile(path: "\(volume.mountPath)/\(file)", descriptor: "4", accessMode: mode)
                return BlockingProcess(pid: pid, command: command, userID: getuid(), files: [handle],
                                       volumeIDs: [id], identity: identity)
            }
            var blockers: [BlockingProcess] = []
            if index == 0 || index == 6 {
                blockers.append(process("Audio Editor", pid: 3249, file: "Sessions/Live/Take 03.wav", mode: .readWrite))
            }
            if [0, 2, 6].contains(index) {
                blockers.append(process("Preview", pid: 8812, file: "Artwork/Album cover.png", mode: .read))
            }
            return VolumeInspection(volume: volume, blockers: blockers)
        }
    }

    @MainActor
    private func render<Content: View>(
        _ content: Content,
        size: NSSize,
        to outputURL: URL,
        clicks: [CGPoint] = [],
        afterLayout: (@MainActor () async throws -> Void)? = nil
    ) async throws {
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
        try await Task.sleep(for: .milliseconds(80))
        hostingView.layoutSubtreeIfNeeded()
        for point in clicks {
            let position = CGPoint(x: point.x, y: size.height - point.y)
            for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
                let event = try XCTUnwrap(NSEvent.mouseEvent(
                    with: type, location: position, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                    windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1
                ))
                window.sendEvent(event)
            }
            try await Task.sleep(for: .milliseconds(150))
            hostingView.layoutSubtreeIfNeeded()
        }
        if let afterLayout {
            try await afterLayout()
            hostingView.layoutSubtreeIfNeeded()
        }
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

private actor SampleDrives {
    private var volumes: [VolumeInspection]

    init(_ volumes: [VolumeInspection]) {
        self.volumes = volumes
    }

    func snapshot() -> InspectionSnapshot {
        InspectionSnapshot(volumes: volumes, scannedAt: Date(), scanFailures: [])
    }

    func replace(with volumes: [VolumeInspection]) {
        self.volumes = volumes
    }
}
