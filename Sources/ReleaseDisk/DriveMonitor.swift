import AppKit
import Combine
import Foundation

@MainActor
final class DriveMonitor: NSObject, ObservableObject {
    typealias Scan = @Sendable (InspectionSnapshot?, DriveScan.Progress) async throws -> InspectionSnapshot

    @Published private(set) var snapshot: InspectionSnapshot?
    @Published private var preview: InspectionSnapshot?
    @Published private(set) var isScanning = false
    @Published private(set) var busyProcessIDs = Set<Int32>()
    @Published private(set) var ejectingID: String?
    @Published private(set) var status: MonitorStatus?
    @Published private(set) var presentedError: MonitorError?

    private let service = DriveInspectionService()
    private let scan: Scan
    private let requestEject: @Sendable (MountedVolume) throws -> Void
    private let policy = TerminationPolicy()
    private var scanRequested = false
    private var readyVolumes: [VolumeInspection] = []
    private var previewTask: Task<Void, Never>?

    init(
        scan: @escaping Scan = { previous, onVolume in
            try await DriveInspectionService().inspect(retrying: previous, onVolume: onVolume)
        },
        requestEject: @escaping @Sendable (MountedVolume) throws -> Void = {
            try DriveInspectionService().eject($0)
        }
    ) {
        self.scan = scan
        self.requestEject = requestEject
        super.init()

        let notificationCenter = NSWorkspace.shared.notificationCenter
        notificationCenter.addObserver(
            self,
            selector: #selector(volumeDidChange(_:)),
            name: NSWorkspace.didMountNotification,
            object: nil
        )
        notificationCenter.addObserver(
            self,
            selector: #selector(volumeDidChange(_:)),
            name: NSWorkspace.didUnmountNotification,
            object: nil
        )
        notificationCenter.addObserver(
            self,
            selector: #selector(volumeDidChange(_:)),
            name: NSWorkspace.didRenameVolumeNotification,
            object: nil
        )

        Task { @MainActor [weak self] in
            self?.refresh()
        }
    }

    deinit {
        NSWorkspace.shared.notificationCenter.removeObserver(self)
    }

    var totalBlockerCount: Int {
        snapshot?.uniqueBlockerCount ?? 0
    }

    // Only the panel can show individual completed inspections while the
    // scan is pending. Menu counts and retries always use a settled snapshot.
    var panelSnapshot: InspectionSnapshot? { preview ?? snapshot }

    func displayName(for volume: MountedVolume) -> String {
        // Another drive with this name may still be pending.
        panelSnapshot?.displayName(for: volume, includeDevice: preview != nil) ?? volume.name
    }

    func eligibility(of process: BlockingProcess) -> TerminationEligibility {
        policy.eligibility(of: process)
    }

    func classification(of process: BlockingProcess) -> ProtectionReason? {
        policy.classification(of: process)
    }

    @objc
    nonisolated private func volumeDidChange(_ notification: Notification) {
        Task { @MainActor [weak self] in
            self?.refresh(queueIfBusy: true)
        }
    }

    func refresh(queueIfBusy: Bool = false) {
        guard !isScanning, ejectingID == nil else {
            if queueIfBusy {
                scanRequested = true
                clearPreview()
            }
            return
        }

        isScanning = true

        Task {
            repeat {
                guard ejectingID == nil else { break }
                scanRequested = false
                presentedError = nil
                let partialSnapshot = await inspect()
                let failed = partialSnapshot?.scanFailures.isEmpty != true
                if failed && canPublishScan {
                    try? await Task.sleep(for: .milliseconds(400))
                    if canPublishScan {
                        _ = await inspect(retrying: partialSnapshot)
                    }
                }
            } while scanRequested && ejectingID == nil
            isScanning = false
        }
    }

    // A queued disk change supersedes the whole in-flight result, including
    // any error. An eject always requests a fresh scan when it finishes.
    private var canPublishScan: Bool { !scanRequested && ejectingID == nil }

    private func received(_ item: VolumeInspection) {
        guard canPublishScan, snapshot?.volumes.isEmpty != false else { return }
        readyVolumes.append(item)
        // Coalesce the initial burst. A quick scan never needs a second layout.
        guard previewTask == nil else { return }
        previewTask = Task { [weak self] in
            do { try await Task.sleep(for: .milliseconds(100)) } catch { return }
            guard !Task.isCancelled, let self, self.canPublishScan, self.isScanning else { return }
            self.previewTask = nil
            let ready = InspectionSnapshot(volumes: self.readyVolumes.sorted(by: DriveScan.displayOrder),
                                           scannedAt: Date(), scanFailures: [])
            self.reconcileEjectStatus(with: ready, complete: false)
            self.preview = ready
        }
    }

    private func clearPreview() {
        previewTask?.cancel()
        previewTask = nil
        readyVolumes.removeAll()
        if preview != nil { preview = nil }
    }

    private func inspect(retrying previous: InspectionSnapshot? = nil) async -> InspectionSnapshot? {
        defer { clearPreview() }
        do {
            let result = try await scan(previous) { [weak self] item in self?.received(item) }
            guard canPublishScan else { return nil }

            snapshot = result
            reconcileEjectStatus(with: result)
            let failures = result.scanFailures
            presentedError = failures.isEmpty ? nil : .driveScanFailures(failures)
            return result
        } catch {
            guard canPublishScan else { return nil }
            snapshot = nil
            presentedError = MonitorError(error)
            return nil
        }
    }

    private func reconcileEjectStatus(with result: InspectionSnapshot, complete: Bool = true) {
        switch status {
        case .ejected(let target):
            // Never show an old success beside a remounted drive.
            if result.volumes.contains(where: { $0.volume.name == target.volume.name }) {
                status = nil
            }
        case .ejectFailed(let target):
            // A failed inspection cannot prove removal. Keep the warning until
            // the device is known to be gone or replaced.
            let found = result.volumes.contains { $0.scope.matches(target.volume) }
            let unknown = result.scanFailures.contains {
                $0.mount.devicePath == "/dev/\(target.volume.deviceIdentifier)" &&
                    $0.mount.path == target.volume.mountPath
            }
            let replaced = result.volumes.contains { $0.volume.deviceIdentifier == target.volume.deviceIdentifier }
            if !found && (replaced || (complete && !unknown)) { status = nil }
        default:
            break
        }
    }

    func terminate(
        _ process: BlockingProcess,
        on volume: MountedVolume
    ) {
        terminate(
            [process],
            mode: .normal,
            scope: VolumeScope(volume: volume)
        )
    }

    func forceTerminate(
        _ process: BlockingProcess,
        on volume: MountedVolume
    ) {
        terminate(
            [process],
            mode: .force,
            scope: VolumeScope(volume: volume)
        )
    }

    func safeRelease(
        _ process: BlockingProcess,
        on volume: MountedVolume
    ) {
        terminate(
            [process],
            mode: .safeRelease,
            scope: VolumeScope(volume: volume)
        )
    }

    func forceTerminateAll(in inspection: VolumeInspection) {
        let targets = inspection.blockers.filter {
            policy.eligibility(of: $0).allowsTerminationAttempt
        }
        terminate(
            targets,
            mode: .force,
            scope: inspection.scope
        )
    }

    func dismissStatus() {
        status = nil
    }

    func revealInFinder(_ volume: MountedVolume) {
        NSWorkspace.shared.activateFileViewerSelecting([
            URL(fileURLWithPath: volume.mountPath, isDirectory: true)
        ])
    }

    func eject(_ volume: MountedVolume, confirmWriting: () -> Bool = { false }) {
        guard ejectingID == nil, busyProcessIDs.isEmpty,
              let current = panelSnapshot?.volumes.first(where: { $0.volume == volume }) else { return }
        if current.writerCount > 0 {
            // A modal alert can run the event loop. Check the target again afterwards.
            guard confirmWriting(), ejectingID == nil, busyProcessIDs.isEmpty,
                  panelSnapshot?.volumes.contains(where: { $0.volume == volume }) == true else { return }
        }

        let target = EjectTarget(volume: volume, displayName: displayName(for: volume))
        ejectingID = volume.id
        status = .ejecting(target)
        let requestEject = self.requestEject
        Task {
            do {
                try await Task.detached(priority: .userInitiated) {
                    try requestEject(volume)
                }.value
                clearPreview()
                if let previous = snapshot {
                    snapshot = InspectionSnapshot(
                        volumes: previous.volumes.filter { $0.volume != volume },
                        scannedAt: previous.scannedAt,
                        scanFailures: previous.scanFailures
                    )
                }
                status = .ejected(target)
            } catch {
                clearPreview()
                status = .ejectFailed(target)
            }
            ejectingID = nil
            // Mount notifications during an eject are covered by this fresh scan.
            scanRequested = false
            refresh(queueIfBusy: true)
        }
    }

    private func terminate(
        _ targets: [BlockingProcess],
        mode: ProcessTerminationMode,
        scope: VolumeScope?
    ) {
        guard ejectingID == nil else { return }
        let deduplicatedTargets = Dictionary(
            targets.map { ($0.pid, $0) }, uniquingKeysWith: { first, _ in first }
        ).values.sorted { $0.pid < $1.pid }

        guard !deduplicatedTargets.isEmpty else {
            status = .noEligible
            return
        }

        let uniqueTargets = deduplicatedTargets.filter {
            !busyProcessIDs.contains($0.pid)
        }
        guard !uniqueTargets.isEmpty else {
            return
        }

        guard AppDistribution.allowsProcessTermination else {
            status = .noEligible
            return
        }

        busyProcessIDs.formUnion(uniqueTargets.map(\.pid))
        presentedError = nil
        status = .revalidating

        let service = self.service
        Task {
            do {
                let outcomes = try await Task.detached(priority: .userInitiated) {
                    try service.terminate(
                        targets: uniqueTargets,
                        mode: mode,
                        scope: scope
                    )
                }.value

                let succeeded = outcomes.filter(\.succeeded).count
                let failures = outcomes.filter { !$0.succeeded }

                status = .terminationResults(
                    succeeded: succeeded,
                    failures: failures
                )
            } catch {
                status = .terminationFailed(MonitorError(error))
            }

            busyProcessIDs.subtract(uniqueTargets.map(\.pid))

            if case .terminationResults(_, let failures) = status,
               failures.contains(where: { $0.message == .writeAccessChanged || $0.message == .finderNotReadOnly }) {
                refresh(queueIfBusy: true)
                return
            }

            try? await Task.sleep(nanoseconds: 800_000_000)
            refresh(queueIfBusy: true)

            try? await Task.sleep(nanoseconds: 2_200_000_000)
            refresh(queueIfBusy: true)
        }
    }
}
