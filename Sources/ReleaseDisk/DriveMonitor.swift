import AppKit
import Combine
import Foundation

@MainActor
final class DriveMonitor: NSObject, ObservableObject {
    @Published private(set) var snapshot: InspectionSnapshot?
    @Published private(set) var isScanning = false
    @Published private(set) var busyProcessIDs = Set<Int32>()
    @Published private(set) var status: MonitorStatus?
    @Published private(set) var presentedError: MonitorError?

    private let service = DriveInspectionService()
    private let scan: @Sendable (InspectionSnapshot?) throws -> InspectionSnapshot
    private let policy = TerminationPolicy()
    private var scanRequested = false

    init(
        scan: @escaping @Sendable (InspectionSnapshot?) throws -> InspectionSnapshot = {
            try DriveInspectionService().inspect(retrying: $0)
        }
    ) {
        self.scan = scan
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
        snapshot?.allBlockers.count ?? 0
    }

    var eligibleBlockers: [BlockingProcess] {
        (snapshot?.allBlockers ?? []).filter {
            policy.eligibility(of: $0).allowsTerminationAttempt
        }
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
        guard !isScanning else {
            if queueIfBusy { scanRequested = true }
            return
        }

        isScanning = true
        presentedError = nil

        Task {
            let partialSnapshot = await inspect()
            let failed = partialSnapshot?.scanFailures.isEmpty != true
            if failed && !scanRequested {
                try? await Task.sleep(for: .milliseconds(400))
                if !scanRequested {
                    _ = await inspect(retrying: partialSnapshot)
                }
            }

            isScanning = false
            if scanRequested {
                scanRequested = false
                refresh()
            }
        }
    }

    private func inspect(retrying previous: InspectionSnapshot? = nil) async -> InspectionSnapshot? {
        let scan = self.scan
        do {
            let result = try await Task.detached(priority: .userInitiated) {
                try scan(previous)
            }.value

            snapshot = result
            let failures = result.scanFailures
            presentedError = failures.isEmpty ? nil : .driveScanFailures(failures)
            return result
        } catch {
            presentedError = MonitorError(error)
            return nil
        }
    }

    func terminate(
        _ process: BlockingProcess,
        on volume: MountedVolume
    ) {
        terminate(
            [process],
            mode: .normal,
            scope: TerminationScope(volume: volume)
        )
    }

    func forceTerminate(
        _ process: BlockingProcess,
        on volume: MountedVolume
    ) {
        terminate(
            [process],
            mode: .force,
            scope: TerminationScope(volume: volume)
        )
    }

    func safeRelease(
        _ process: BlockingProcess,
        on volume: MountedVolume
    ) {
        terminate(
            [process],
            mode: .safeRelease,
            scope: TerminationScope(volume: volume)
        )
    }

    func forceTerminateAll(in inspection: VolumeInspection) {
        let targets = inspection.blockers.filter {
            policy.eligibility(of: $0).allowsTerminationAttempt
        }
        terminate(
            targets,
            mode: .force,
            scope: TerminationScope(volume: inspection.volume)
        )
    }

    func clearTransientMessages() {
        status = nil
        presentedError = nil
    }

    func revealInFinder(_ volume: MountedVolume) {
        NSWorkspace.shared.activateFileViewerSelecting([
            URL(fileURLWithPath: volume.mountPath, isDirectory: true)
        ])
    }

    func eject(_ volume: MountedVolume) {
        presentedError = nil
        if NSWorkspace.shared.unmountAndEjectDevice(atPath: volume.mountPath) {
            status = .ejected(volume.name)
        } else {
            status = .ejectFailed(volume.name)
        }
    }

    private func terminate(
        _ targets: [BlockingProcess],
        mode: ProcessTerminationMode,
        scope: TerminationScope?
    ) {
        let deduplicatedTargets = Dictionary(
            uniqueKeysWithValues: targets.map { ($0.pid, $0) }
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
                presentedError = MonitorError(error)
            }

            busyProcessIDs.subtract(uniqueTargets.map(\.pid))

            try? await Task.sleep(nanoseconds: 800_000_000)
            refresh(queueIfBusy: true)

            try? await Task.sleep(nanoseconds: 2_200_000_000)
            refresh(queueIfBusy: true)
        }
    }
}
