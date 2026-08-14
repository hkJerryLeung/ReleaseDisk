import AppKit
import SwiftUI

struct ReleaseDiskView: View {
    @ObservedObject var monitor: DriveMonitor
    @ObservedObject var settings: AppSettings
    @ObservedObject var updater: AppUpdater
    @Environment(\.openWindow) private var openWindow

    private var localizer: Localizer {
        settings.localizer
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            sectionDivider

            if let error = monitor.presentedError {
                messageBanner(
                    text: error.localized(using: localizer),
                    systemImage: "exclamationmark.triangle.fill",
                    color: WWTTheme.danger
                )
            } else if let status = monitor.status {
                messageBanner(
                    text: status.localized(using: localizer),
                    systemImage: "info.circle.fill",
                    color: WWTTheme.accentSecondary
                )
            }

            content
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            sectionDivider
            footer
        }
        .frame(
            width: settings.panelWidth,
            height: settings.panelHeight,
            alignment: .top
        )
        .background(WWTTheme.background)
        .wwtHideFocusRing()
        .overlay(alignment: .bottomTrailing) {
            PanelResizeGrip(
                width: $settings.panelWidth,
                height: $settings.panelHeight,
                accessibilityLabel: localizer.string(
                    .resizeWindowAccessibility
                )
            )
        }
        .preferredColorScheme(.dark)
        .onAppear {
            monitor.refresh()
            if !AppDistribution.usesAppStoreUpdates {
                updater.checkForUpdates()
            }
        }
        .onChange(of: settings.language) { _ in
            monitor.clearTransientMessages()
            monitor.refresh()
        }
    }

    private var header: some View {
        HStack(spacing: 12) {
            productMark

            VStack(alignment: .leading, spacing: 3) {
                Text(localizer.string(.appSectionLabel))
                    .font(.system(size: 10, weight: .semibold))
                    .tracking(1.1)
                    .foregroundStyle(WWTTheme.accentPrimary)

                Text("ReleaseDisk")
                    .font(.system(size: 18, weight: .bold))
                    .foregroundStyle(WWTTheme.textPrimary)
            }

            Spacer(minLength: 12)

            Button {
                openSettings()
            } label: {
                Image(systemName: "gearshape")
                    .font(.system(size: 14, weight: .medium))
            }
            .buttonStyle(WWTIconButtonStyle())
            .wwtHideFocusRing()
            .help(localizer.string(.settings))
            .accessibilityLabel(
                localizer.string(.settingsAccessibility)
            )

            Button {
                monitor.refresh()
            } label: {
                if monitor.isScanning {
                    ProgressView()
                        .controlSize(.small)
                        .tint(WWTTheme.accentSecondary)
                } else {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 13, weight: .semibold))
                }
            }
            .buttonStyle(WWTIconButtonStyle())
            .wwtHideFocusRing()
            .disabled(monitor.isScanning)
            .help(localizer.string(.refresh))
            .accessibilityLabel(
                localizer.string(.refreshAccessibility)
            )

            Button {
                NSApplication.shared.terminate(nil)
            } label: {
                Image(systemName: "power")
                    .font(.system(size: 13, weight: .semibold))
            }
            .buttonStyle(WWTIconButtonStyle())
            .wwtHideFocusRing()
            .help(localizer.string(.quitApp))
            .accessibilityLabel(localizer.string(.quitApp))
        }
        .padding(16)
    }

    private var productMark: some View {
        ZStack(alignment: .bottomTrailing) {
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(WWTTheme.panel)
                .overlay {
                    RoundedRectangle(
                        cornerRadius: 10,
                        style: .continuous
                    )
                    .stroke(WWTTheme.borderDefault, lineWidth: 1)
                }

            Image(systemName: monitor.menuBarSystemImage)
                .font(.system(size: 19, weight: .medium))
                .foregroundStyle(WWTTheme.textPrimary)
                .frame(maxWidth: .infinity, maxHeight: .infinity)

            Circle()
                .fill(
                    monitor.totalBlockerCount > 0
                        ? WWTTheme.accentPrimary
                        : WWTTheme.success
                )
                .frame(width: 7, height: 7)
                .overlay {
                    Circle()
                        .stroke(WWTTheme.panel, lineWidth: 2)
                }
                .offset(x: -5, y: -5)
        }
        .frame(width: 42, height: 42)
    }

    @ViewBuilder
    private var content: some View {
        if monitor.snapshot == nil {
            VStack(spacing: 14) {
                ProgressView()
                    .controlSize(.small)
                    .tint(WWTTheme.accentSecondary)
                Text(localizer.string(.scanning))
                    .font(.system(size: 13))
                    .foregroundStyle(WWTTheme.textSecondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if let snapshot = monitor.snapshot,
                  snapshot.volumes.isEmpty
        {
            emptyState(
                systemImage: "externaldrive.badge.plus",
                title: localizer.string(.noDrivesTitle),
                detail: localizer.string(.noDrivesDetail)
            )
        } else if let snapshot = monitor.snapshot {
            ScrollView {
                LazyVStack(spacing: 12) {
                    ForEach(snapshot.volumes) { inspection in
                        VolumeCard(
                            inspection: inspection,
                            monitor: monitor,
                            localizer: localizer
                        )
                    }
                }
                .padding(12)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private var footer: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) {
                WWTWebsiteButton(localizer: localizer)
                WWTBuyMeCoffeeButton(localizer: localizer)
                WWTVersionButton(
                    updater: updater,
                    localizer: localizer
                )
                Spacer(minLength: 4)
                lastScanLabel
            }

            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    WWTWebsiteButton(localizer: localizer)
                    WWTBuyMeCoffeeButton(localizer: localizer)
                    WWTVersionButton(
                        updater: updater,
                        localizer: localizer
                    )
                }
                HStack {
                    Spacer(minLength: 0)
                    lastScanLabel
                }
            }
        }
        .padding(12)
    }

    @ViewBuilder
    private var lastScanLabel: some View {
        if let scannedAt = monitor.snapshot?.scannedAt {
            Text(
                localizer.format(
                    .lastScan,
                    localizer.timeString(from: scannedAt)
                )
            )
            .font(.system(size: 10, design: .monospaced))
            .foregroundStyle(WWTTheme.textMuted)
            .lineLimit(1)
            .padding(.trailing, 18)
        }
    }

    private var sectionDivider: some View {
        Rectangle()
            .fill(WWTTheme.borderSubtle)
            .frame(height: 1)
    }

    private func messageBanner(
        text: String,
        systemImage: String,
        color: Color
    ) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: systemImage)
                .foregroundStyle(color)
            Text(text)
                .font(.system(size: 11))
                .foregroundStyle(WWTTheme.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(color.opacity(0.10))
    }

    private func emptyState(
        systemImage: String,
        title: String,
        detail: String
    ) -> some View {
        VStack(spacing: 10) {
            ZStack {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(WWTTheme.surface)
                Image(systemName: systemImage)
                    .font(.system(size: 24, weight: .light))
                    .foregroundStyle(WWTTheme.textSecondary)
            }
            .frame(width: 52, height: 52)

            Text(title)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(WWTTheme.textPrimary)

            Text(detail)
                .font(.system(size: 12))
                .multilineTextAlignment(.center)
                .foregroundStyle(WWTTheme.textSecondary)
                .frame(maxWidth: 330)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding()
    }

    private func openSettings() {
        openWindow(id: "settings")
        DispatchQueue.main.async {
            NSApp.activate(ignoringOtherApps: true)
        }
    }

}

private struct VolumeCard: View {
    let inspection: VolumeInspection
    @ObservedObject var monitor: DriveMonitor
    let localizer: Localizer

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                ZStack {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(WWTTheme.surface)
                    Image(
                        systemName:
                            inspection.volume.storageKind.systemImage
                    )
                    .font(.system(size: 17, weight: .medium))
                    .foregroundStyle(WWTTheme.textPrimary)
                }
                .frame(width: 36, height: 36)

                VStack(alignment: .leading, spacing: 3) {
                    Text(inspection.volume.name)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(WWTTheme.textPrimary)
                        .lineLimit(1)
                    Text(volumeMetadata)
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundStyle(WWTTheme.textPrimary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }

                Spacer()

                Text("\(inspection.blockers.count)")
                    .font(
                        .system(
                            size: 11,
                            weight: .bold,
                            design: .monospaced
                        )
                    )
                    .foregroundStyle(WWTTheme.textPrimary)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 4)
                    .background(WWTTheme.textPrimary.opacity(0.10))
                    .clipShape(Capsule())
                    .accessibilityLabel(
                        localizer.format(
                            .blockersCount,
                            inspection.blockers.count
                        )
                    )

                if AppDistribution.allowsProcessTermination {
                    if !eligibleBlockers.isEmpty {
                        Button {
                            confirmForceTerminateAll()
                        } label: {
                            ViewThatFits(in: .horizontal) {
                                HStack(spacing: 6) {
                                    Image(systemName: "xmark")
                                        .font(.system(size: 11, weight: .bold))
                                    Text(localizer.string(.forceQuitAll))
                                        .lineLimit(1)
                                }

                                Image(systemName: "xmark")
                                    .font(.system(size: 11, weight: .bold))
                            }
                        }
                        .buttonStyle(
                            WWTButtonStyle(kind: .danger, compact: true)
                        )
                        .disabled(hasBusyEligibleBlocker)
                        .help(
                            localizer.format(
                                .forceQuitAllHelp,
                                eligibleBlockers.count,
                                inspection.volume.name
                            )
                        )
                        .accessibilityLabel(
                            localizer.format(
                                .forceQuitAllAccessibility,
                                eligibleBlockers.count,
                                inspection.volume.name
                            )
                        )
                    }
                } else {
                    Button {
                        monitor.revealInFinder(inspection.volume)
                    } label: {
                        Image(systemName: "folder")
                            .font(.system(size: 11, weight: .bold))
                    }
                    .buttonStyle(
                        WWTIconButtonStyle(kind: .neutral)
                    )
                    .help(localizer.string(.revealInFinder))
                    .accessibilityLabel(
                        localizer.format(
                            .revealInFinderAccessibility,
                            inspection.volume.name
                        )
                    )

                    Button {
                        monitor.eject(inspection.volume)
                    } label: {
                        Image(systemName: "eject")
                            .font(.system(size: 11, weight: .bold))
                    }
                    .buttonStyle(
                        WWTIconButtonStyle(kind: .neutral)
                    )
                    .help(
                        localizer.format(
                            .ejectHelp,
                            inspection.volume.name
                        )
                    )
                    .accessibilityLabel(
                        localizer.format(
                            .ejectAccessibility,
                            inspection.volume.name
                        )
                    )
                }
            }

            if inspection.blockers.isEmpty {
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(WWTTheme.success)
                    Text(localizer.string(.noUserBlockers))
                        .font(.system(size: 11))
                        .foregroundStyle(WWTTheme.textPrimary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.vertical, 3)
            } else {
                sectionDivider

                ForEach(inspection.blockers) { blocker in
                    let eligibility = monitor.eligibility(of: blocker)
                    ProcessRow(
                        blocker: blocker,
                        volume: inspection.volume,
                        eligibility: eligibility,
                        classification: monitor.classification(of: blocker),
                        isBusy: monitor.busyProcessIDs.contains(
                            blocker.pid
                        ),
                        localizer: localizer,
                        onTerminate: {
                            if eligibility == .safeRelease {
                                monitor.safeRelease(
                                    blocker,
                                    on: inspection.volume
                                )
                            } else {
                                monitor.terminate(
                                    blocker,
                                    on: inspection.volume
                                )
                            }
                        },
                        onForceTerminate: {
                            monitor.forceTerminate(
                                blocker,
                                on: inspection.volume
                            )
                        }
                    )

                    if blocker.id != inspection.blockers.last?.id {
                        sectionDivider
                    }
                }

                if !AppDistribution.allowsProcessTermination {
                    Text(localizer.string(.appStoreHint))
                        .font(.system(size: 11))
                        .foregroundStyle(WWTTheme.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, 4)
                }
            }
        }
        .padding(14)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(WWTTheme.panel)
        )
        .overlay {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(WWTTheme.borderStrong, lineWidth: 1)
        }
    }

    private var sectionDivider: some View {
        Rectangle()
            .fill(WWTTheme.borderSubtle)
            .frame(height: 1)
    }

    private var eligibleBlockers: [BlockingProcess] {
        inspection.blockers.filter {
            monitor.eligibility(of: $0).allowsTerminationAttempt
        }
    }

    private var hasBusyEligibleBlocker: Bool {
        eligibleBlockers.contains {
            monitor.busyProcessIDs.contains($0.pid)
        }
    }

    private func confirmForceTerminateAll() {
        let alert = NSAlert()
        alert.alertStyle = .critical
        alert.messageText = localizer.format(
            .forceQuitAllConfirmTitle,
            eligibleBlockers.count,
            inspection.volume.name
        )
        alert.informativeText = localizer.string(
            .forceQuitAllConfirmBody
        )
        alert.addButton(
            withTitle: localizer.string(.forceQuitAllConfirmAction)
        )
        alert.addButton(withTitle: localizer.string(.cancel))

        if alert.runModal() == .alertFirstButtonReturn {
            monitor.forceTerminateAll(in: inspection)
        }
    }

    private var volumeMetadata: String {
        let kind: String
        switch inspection.volume.storageKind {
        case .solidState:
            kind = "SSD"
        case .rotational:
            kind = "HDD"
        case .unknown:
            kind = localizer.string(.externalDrive)
        }

        var parts = [kind]
        if let bus = inspection.volume.busProtocol, !bus.isEmpty {
            parts.append(bus)
        }
        if let size = inspection.volume.totalSize {
            parts.append(
                ByteCountFormatter.string(
                    fromByteCount: size,
                    countStyle: .file
                )
            )
        }
        return parts.joined(separator: " · ")
    }
}

private struct ProcessRow: View {
    let blocker: BlockingProcess
    let volume: MountedVolume
    let eligibility: TerminationEligibility
    let classification: ProtectionReason?
    let isBusy: Bool
    let localizer: Localizer
    let onTerminate: () -> Void
    let onForceTerminate: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(alignment: .center, spacing: 10) {
                Image(
                    systemName: blocker.isWriting
                        ? "pencil.and.scribble"
                        : "doc.text.magnifyingglass"
                )
                .font(.system(size: 13))
                .foregroundStyle(
                    blocker.isWriting
                        ? WWTTheme.warning
                        : WWTTheme.textMuted
                )
                .frame(width: 20, height: 20)

                Text(blocker.command)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(WWTTheme.textPrimary)
                    .lineLimit(1)
                    .layoutPriority(1)

                Text("PID \(blocker.pid)")
                    .font(
                        .system(
                            size: 9,
                            design: .monospaced
                        )
                    )
                    .foregroundStyle(WWTTheme.textPrimary)

                Spacer(minLength: 8)

                trailingControls
            }

            Text(pathSummary)
                .font(.system(size: 10))
                .foregroundStyle(WWTTheme.textPrimary)
                .lineLimit(2)
                .truncationMode(.middle)
                .padding(.leading, 30)

            HStack(spacing: 6) {
                if blocker.hasWorkingDirectory {
                    smallBadge(
                        localizer.string(.workDirectory),
                        color: WWTTheme.textPrimary
                    )
                }
                if blocker.isWriting {
                    smallBadge(
                        localizer.string(.maybeWriting),
                        color: WWTTheme.textPrimary
                    )
                }
                if blocker.files.count > 1 {
                    smallBadge(
                        localizer.format(
                            .handleCount,
                            blocker.files.count
                        ),
                        color: WWTTheme.textPrimary
                    )
                }
            }
            .padding(.leading, 30)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private var trailingControls: some View {
        if AppDistribution.allowsProcessTermination {
            if isBusy {
                ProgressView()
                    .controlSize(.small)
                    .tint(WWTTheme.textPrimary)
                    .frame(width: 68, height: 30)
            } else {
                VStack(alignment: .trailing, spacing: 4) {
                    HStack(spacing: 6) {
                        Button {
                            onTerminate()
                        } label: {
                            Text(localizer.string(.stop))
                        }
                        .buttonStyle(
                            WWTButtonStyle(kind: .outline, compact: true)
                        )
                        .help(
                            localizer.format(
                                .stopHelp,
                                blocker.command
                            )
                        )

                        Button {
                            confirmForceTerminate()
                        } label: {
                            Image(systemName: "xmark")
                                .font(.system(size: 11, weight: .bold))
                        }
                        .buttonStyle(
                            WWTIconButtonStyle(kind: .destructive)
                        )
                        .help(
                            localizer.format(
                                .forceQuitHelp,
                                blocker.command
                            )
                        )
                        .accessibilityLabel(
                            localizer.format(
                                .forceQuitAccessibility,
                                blocker.command
                            )
                        )
                    }

                    if let classification {
                        HStack(spacing: 4) {
                            Image(systemName: "info.circle")
                                .font(.system(size: 9))
                            Text(classification.localized(using: localizer))
                                .font(.system(size: 9))
                                .lineLimit(1)
                        }
                        .foregroundStyle(WWTTheme.textMuted)
                    }
                }
            }
        } else if let classification {
            HStack(spacing: 4) {
                Image(systemName: "info.circle")
                    .font(.system(size: 9))
                Text(classification.localized(using: localizer))
                    .font(.system(size: 9))
                    .lineLimit(1)
            }
            .foregroundStyle(WWTTheme.textMuted)
        }
    }

    private func confirmForceTerminate() {
        let alert = NSAlert()
        alert.alertStyle = .critical
        alert.messageText = localizer.format(
            .forceQuitConfirmTitle,
            blocker.command
        )
        alert.informativeText = localizer.string(
            .forceQuitConfirmBody
        )
        alert.addButton(
            withTitle: localizer.string(.forceQuitConfirmAction)
        )
        alert.addButton(withTitle: localizer.string(.cancel))

        if alert.runModal() == .alertFirstButtonReturn {
            onForceTerminate()
        }
    }

    private var pathSummary: String {
        let preferred = blocker.files.first(
            where: \.isWorkingDirectory
        ) ?? blocker.files.first

        guard let file = preferred else {
            return localizer.string(.unknownPath)
        }

        let relativePath: String
        if file.path == volume.mountPath {
            relativePath = "/"
        } else if file.path.hasPrefix(volume.mountPath + "/") {
            relativePath = String(
                file.path.dropFirst(volume.mountPath.count)
            )
        } else {
            relativePath = file.path
        }

        return localizer.format(
            file.isWorkingDirectory
                ? .workDirectoryPath
                : .openedFile,
            relativePath
        )
    }

    private func smallBadge(
        _ text: String,
        color: Color
    ) -> some View {
        Text(text)
            .font(.system(size: 9, weight: .medium))
            .foregroundStyle(color)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(color.opacity(0.09))
            .clipShape(Capsule())
    }
}
