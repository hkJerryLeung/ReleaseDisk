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
    private let policy = TerminationPolicy()

    override init() {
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

    var menuBarSystemImage: String {
        if isScanning {
            return "arrow.triangle.2.circlepath"
        }
        if snapshot == nil {
            return "externaldrive.badge.questionmark"
        }
        if totalBlockerCount > 0 {
            return "externaldrive.badge.exclamationmark"
        }
        return "externaldrive.badge.checkmark"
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
    private func volumeDidChange(_ notification: Notification) {
        refresh()
    }

    func refresh() {
        guard !isScanning else {
            return
        }

        isScanning = true
        presentedError = nil

        let service = self.service
        Task {
            do {
                let newSnapshot = try await Task.detached(priority: .userInitiated) {
                    try service.inspect()
                }.value

                snapshot = newSnapshot
            } catch {
                presentedError = monitorError(from: error)
            }

            isScanning = false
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
                presentedError = monitorError(from: error)
            }

            busyProcessIDs.subtract(uniqueTargets.map(\.pid))

            try? await Task.sleep(nanoseconds: 800_000_000)
            refresh()

            try? await Task.sleep(nanoseconds: 2_200_000_000)
            refresh()
        }
    }

    private func monitorError(from error: Error) -> MonitorError {
        if let commandError = error as? CommandRunnerError {
            return .command(commandError)
        }
        return .generic(error.localizedDescription)
    }
}
