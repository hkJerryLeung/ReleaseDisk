import AppKit
import Combine
import Foundation

@MainActor
final class DriveMonitor: NSObject, ObservableObject {
    @Published private(set) var snapshot: InspectionSnapshot?
    @Published private(set) var isScanning = false
    @Published private(set) var busyProcessIDs = Set<Int32>()
    @Published private(set) var ejectingID: String?
    @Published private(set) var status: MonitorStatus?
    @Published private(set) var presentedError: MonitorError?

    private let service = DriveInspectionService()
    private let scan: @Sendable (InspectionSnapshot?) async throws -> InspectionSnapshot
    private let requestEject: @Sendable (MountedVolume) throws -> Void
    private let policy = TerminationPolicy()
    private var scanRequested = false

    init(
        scan: @escaping @Sendable (InspectionSnapshot?) async throws -> InspectionSnapshot = {
            try await DriveInspectionService().inspect(retrying: $0)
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
        do {
            let result = try await scan(previous)

            snapshot = result
            // Never show a previous success beside a mounted drive of the same name.
            if case .ejected(let name) = status,
               result.volumes.contains(where: { $0.volume.name == name }) {
                status = nil
            }
            let failures = result.scanFailures
            presentedError = failures.isEmpty ? nil : .driveScanFailures(failures)
            return result
        } catch {
            snapshot = nil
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

    func dismissStatus() {
        status = nil
    }

    func revealInFinder(_ volume: MountedVolume) {
        NSWorkspace.shared.activateFileViewerSelecting([
            URL(fileURLWithPath: volume.mountPath, isDirectory: true)
        ])
    }

    func eject(_ volume: MountedVolume) {
        guard ejectingID == nil, busyProcessIDs.isEmpty,
              snapshot?.volumes.contains(where: { $0.volume == volume }) == true else { return }

        ejectingID = volume.id
        status = .ejecting(volume.name)
        let requestEject = self.requestEject
        Task {
            do {
                try await Task.detached(priority: .userInitiated) {
                    try requestEject(volume)
                }.value
                status = .ejected(volume.name)
            } catch {
                status = .ejectFailed(volume.name)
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
        scope: TerminationScope?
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

            try? await Task.sleep(nanoseconds: 800_000_000)
            refresh(queueIfBusy: true)

            try? await Task.sleep(nanoseconds: 2_200_000_000)
            refresh(queueIfBusy: true)
        }
    }
}
