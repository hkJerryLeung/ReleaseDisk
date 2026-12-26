import Darwin
import Foundation

struct ProcessTerminator: Sendable {
    typealias IdentityProvider = @Sendable (Int32) -> ProcessIdentity?
    typealias SignalSender = @Sendable (Int32, Int32) -> Int32

    private let policy: TerminationPolicy
    private let identityProvider: IdentityProvider
    private let signalSender: SignalSender

    init(
        policy: TerminationPolicy = TerminationPolicy(),
        processInspector: ProcessInspector = ProcessInspector()
    ) {
        self.policy = policy
        identityProvider = { pid in
            processInspector.identity(for: pid)
        }
        signalSender = { pid, signal in
            kill(pid, signal)
        }
    }

    init(
        policy: TerminationPolicy,
        identityProvider: @escaping IdentityProvider,
        signalSender: @escaping SignalSender
    ) {
        self.policy = policy
        self.identityProvider = identityProvider
        self.signalSender = signalSender
    }

    func terminate(
        targets: [BlockingProcess],
        verifiedCurrentBlockers: [BlockingProcess],
        mode: ProcessTerminationMode = .normal,
        requiredVolumeID: String? = nil
    ) -> [TerminationOutcome] {
        let currentByPID = Dictionary(
            uniqueKeysWithValues: verifiedCurrentBlockers
                .filter { blocker in
                    guard let requiredVolumeID else {
                        return true
                    }
                    return blocker.volumeIDs.contains(requiredVolumeID)
                }
                .map { ($0.pid, $0) }
        )

        let uniqueTargets = Dictionary(
            targets.map { ($0.pid, $0) },
            uniquingKeysWith: { first, _ in first }
        ).values.sorted { $0.pid < $1.pid }

        return uniqueTargets.map { target in
            guard let current = currentByPID[target.pid]
            else {
                return TerminationOutcome(
                    pid: target.pid,
                    command: target.command,
                    succeeded: true,
                    message: .noLongerBlocking
                )
            }

            guard let targetIdentity = target.identity,
                  let currentIdentity = current.identity,
                  targetIdentity == currentIdentity
            else {
                return TerminationOutcome(
                    pid: target.pid,
                    command: target.command,
                    succeeded: false,
                    message: .identityChanged
                )
            }

            switch policy.eligibility(of: current) {
            case .protected(let reason):
                return TerminationOutcome(
                    pid: current.pid,
                    command: current.command,
                    succeeded: false,
                    message: .protected(reason)
                )

            case .allowed:
                guard mode != .safeRelease else {
                    return TerminationOutcome(
                        pid: current.pid,
                        command: current.command,
                        succeeded: false,
                        message: current.command == "Finder" && !current.hasOnlyReadHandles
                            ? .finderNotReadOnly : .protected(.protectedProcess)
                    )
                }

            case .safeRelease:
                break
            }

            // Stop shows a warning for writers. Do not use a request made
            // before the process acquired write access as that confirmation.
            if mode == .normal && !target.isWriting && current.isWriting {
                return TerminationOutcome(
                    pid: current.pid,
                    command: current.command,
                    succeeded: false,
                    message: .writeAccessChanged
                )
            }

            guard identityProvider(current.pid) == currentIdentity else {
                return TerminationOutcome(
                    pid: current.pid,
                    command: current.command,
                    succeeded: false,
                    message: .preflightFailed
                )
            }

            let signal = mode == .force ? SIGKILL : SIGTERM
            if signalSender(current.pid, signal) == 0 {
                return TerminationOutcome(
                    pid: current.pid,
                    command: current.command,
                    succeeded: true,
                    message: .signalSent(mode)
                )
            }

            let errorCode = errno
            if errorCode == ESRCH {
                return TerminationOutcome(
                    pid: current.pid,
                    command: current.command,
                    succeeded: true,
                    message: .alreadyStopped
                )
            }

            return TerminationOutcome(
                pid: current.pid,
                command: current.command,
                succeeded: false,
                message: .systemError(
                    String(cString: strerror(errorCode))
                )
            )
        }
    }
}
