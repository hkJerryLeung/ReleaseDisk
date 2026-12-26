import AppKit
import SwiftUI

@MainActor
func confirmDriveAction(title: String, body: String, action: String, localizer: Localizer) -> Bool {
    let alert = NSAlert()
    alert.alertStyle = .warning
    alert.messageText = title
    alert.informativeText = body
    // Return should never confirm a destructive action.
    alert.addButton(withTitle: localizer.string(.cancel)).keyEquivalent = "\r"
    alert.addButton(withTitle: action).hasDestructiveAction = true
    return alert.runModal() == .alertSecondButtonReturn
}

@MainActor
private func copyPath(_ path: String) {
    NSPasteboard.general.clearContents()
    NSPasteboard.general.setString(path, forType: .string)
}

struct VolumeDetails: View {
    let inspection: VolumeInspection
    @ObservedObject var monitor: DriveMonitor
    let localizer: Localizer
    private var volume: MountedVolume { inspection.volume }
    private var displayName: String { monitor.snapshot?.displayName(for: volume) ?? volume.name }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(volume.name)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(WWTTheme.textPrimary)
                        .lineLimit(2)
                        .textSelection(.enabled)
                    Text([volume.busProtocol, volume.filesystem?.uppercased(), volume.deviceIdentifier]
                        .compactMap { $0 }.joined(separator: " · "))
                        .font(.system(size: 11))
                        .foregroundStyle(WWTTheme.textSecondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
                Button { monitor.revealInFinder(volume) } label: {
                    Image(systemName: "folder").font(.system(size: 14))
                }
                .buttonStyle(WWTIconButtonStyle())
                .help(localizer.string(.revealInFinder))
                .accessibilityLabel(localizer.format(.revealInFinderAccessibility, displayName))
                Menu {
                    Button(localizer.string(.copyPath)) { copyPath(volume.mountPath) }
                    let count = AppDistribution.allowsProcessTermination ? eligibleCount : 0
                    if count > 0 {
                        Divider()
                        Button(localizer.string(.forceQuitAll), role: .destructive) {
                            confirmForceTerminateAll()
                        }
                        .disabled(monitor.ejectingID != nil || !monitor.busyProcessIDs.isEmpty)
                        .help(localizer.format(.forceQuitAllHelp, count, displayName))
                    }
                } label: {
                    Image(systemName: "ellipsis").frame(width: 30, height: 30)
                        .contentShape(Rectangle())
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .frame(width: 30, height: 30)
                .background(WWTTheme.elevated, in: RoundedRectangle(cornerRadius: 6))
                .help(localizer.string(.moreActions))
                .accessibilityLabel(localizer.string(.moreActions))
            }

            ForEach(inspection.blockers) { blocker in
                Rectangle().fill(WWTTheme.borderSubtle).frame(height: 1)
                ProcessRow(blocker: blocker, volume: volume, monitor: monitor, localizer: localizer)
            }
            if inspection.blockers.isEmpty || !AppDistribution.allowsProcessTermination {
                Text(localizer.string(inspection.blockers.isEmpty ? .noUserBlockers : .appStoreHint))
                    .font(.system(size: 12))
                    .foregroundStyle(WWTTheme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(12)
        .background(WWTTheme.panel, in: RoundedRectangle(cornerRadius: 10))
        .overlay {
            RoundedRectangle(cornerRadius: 10)
                .strokeBorder(WWTTheme.borderDefault, lineWidth: 1)
                .allowsHitTesting(false)
        }
    }

    private var eligibleCount: Int {
        inspection.blockers.reduce(0) { $0 + (monitor.eligibility(of: $1).allowsTerminationAttempt ? 1 : 0) }
    }

    private func confirmForceTerminateAll() {
        let eligibleBlockers = inspection.blockers.filter { monitor.eligibility(of: $0).allowsTerminationAttempt }
        let names = eligibleBlockers.prefix(8).map(\.command).joined(separator: ", ")
        if confirmDriveAction(
            title: localizer.format(.forceQuitAllConfirmTitle, eligibleBlockers.count, displayName),
            body: names + (eligibleBlockers.count > 8 ? "…" : "") + "\n\n" + localizer.string(.forceQuitAllConfirmBody),
            action: localizer.string(.forceQuitAllConfirmAction), localizer: localizer
        ) {
            monitor.forceTerminateAll(in: inspection)
        }
    }
}

private struct ProcessRow: View {
    let blocker: BlockingProcess
    let volume: MountedVolume
    @ObservedObject var monitor: DriveMonitor
    let localizer: Localizer

    private var eligibility: TerminationEligibility { monitor.eligibility(of: blocker) }
    private var file: BlockingFile? { blocker.displayFile }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 7) {
                Image(systemName: blocker.isWriting ? "pencil" : "doc.text")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(blocker.isWriting ? WWTTheme.danger : WWTTheme.textSecondary)
                    .frame(width: 18)
                Text(blocker.command)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(WWTTheme.textPrimary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .help(blocker.command)
                Text(verbatim: "PID \(blocker.pid)")
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundStyle(WWTTheme.textSecondary)
                    .fixedSize()
                Spacer(minLength: 0)
                if AppDistribution.allowsProcessTermination {
                    processControls
                }
            }

            VStack(alignment: .leading, spacing: 5) {
                Text(pathSummary)
                    .font(.system(size: 12))
                    .foregroundStyle(WWTTheme.textSecondary)
                    .lineLimit(2)
                    .truncationMode(.middle)
                    .textSelection(.enabled)
                    .help(file?.path ?? pathSummary)
                    .contextMenu {
                        if let file {
                            Button(localizer.string(.copyPath)) { copyPath(file.path) }
                            Button(localizer.string(.revealInFinder)) {
                                NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: file.path)])
                            }
                        }
                    }
                let labels = annotations
                if !labels.isEmpty {
                    Text(labels.joined(separator: " · "))
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(blocker.isWriting ? WWTTheme.danger : WWTTheme.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(.leading, 25)
        }
    }

    @ViewBuilder
    private var processControls: some View {
        if monitor.busyProcessIDs.contains(blocker.pid) {
            ProgressView().controlSize(.small).frame(width: 68, height: 30)
        } else {
            HStack(spacing: 6) {
                Button(localizer.string(eligibility == .safeRelease ? .safeRelease : .stop)) {
                    requestStop()
                }
                .buttonStyle(WWTButtonStyle(kind: .outline, compact: true))
                .help(localizer.format(eligibility == .safeRelease ? .safeReleaseHelp : .stopHelp, blocker.command))

                Button {
                    if confirmDriveAction(
                        title: localizer.format(.forceQuitConfirmTitle, blocker.command),
                        body: localizer.string(.forceQuitConfirmBody),
                        action: localizer.string(.forceQuitConfirmAction), localizer: localizer
                    ) {
                        monitor.forceTerminate(blocker, on: volume)
                    }
                } label: {
                    Image(systemName: "xmark").font(.system(size: 11, weight: .bold))
                }
                .buttonStyle(WWTIconButtonStyle(kind: .destructive))
                .help(localizer.format(.forceQuitHelp, blocker.command))
                .accessibilityLabel(localizer.format(.forceQuitAccessibility, blocker.command))
            }
            .fixedSize()
            .disabled(!eligibility.allowsTerminationAttempt || monitor.ejectingID != nil)
        }
    }

    private func requestStop() {
        if eligibility == .safeRelease {
            if confirmDriveAction(
                title: localizer.format(.safeReleaseConfirmTitle, blocker.command),
                body: localizer.string(.safeReleaseConfirmBody),
                action: localizer.string(.safeReleaseConfirmAction), localizer: localizer
            ) {
                monitor.safeRelease(blocker, on: volume)
            }
        } else if !blocker.isWriting || confirmDriveAction(
            title: localizer.format(.stopWritingTitle, blocker.command),
            body: localizer.string(.stopWritingBody), action: localizer.string(.stop), localizer: localizer
        ) {
            monitor.terminate(blocker, on: volume)
        }
    }

    private var annotations: [String] {
        var values: [String] = []
        if blocker.isWriting { values.append(localizer.string(.maybeWriting)) }
        if blocker.files.count > 1 { values.append(localizer.format(.handleCount, blocker.files.count)) }
        if let reason = monitor.classification(of: blocker) { values.append(reason.localized(using: localizer)) }
        return values
    }

    private var pathSummary: String {
        guard let file else { return localizer.string(.unknownPath) }
        let relativePath: String
        if file.path == volume.mountPath {
            relativePath = "/"
        } else if file.path.hasPrefix(volume.mountPath + "/") {
            relativePath = String(file.path.dropFirst(volume.mountPath.count))
        } else {
            relativePath = file.path
        }
        return localizer.format(file.isWorkingDirectory ? .workDirectoryPath : .openedFile, relativePath)
    }
}
