import AppKit
import SwiftUI

struct ReleaseDiskView: View {
    @ObservedObject var monitor: DriveMonitor
    @ObservedObject var settings: AppSettings
    @ObservedObject var updater: AppUpdater
    var openSettings: () -> Void = {}
    @State private var expandedVolumeIDs = Set<String>()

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
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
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
            .frame(width: 34, height: 34)
        }
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .overlay {
            RoundedRectangle(cornerRadius: 12)
                .strokeBorder(WWTTheme.borderSubtle, lineWidth: 1)
                .allowsHitTesting(false)
        }
        .preferredColorScheme(.dark)
        .onAppear {
            expandedVolumeIDs.removeAll()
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

            Text("ReleaseDisk")
                .font(.system(size: 18, weight: .bold))
                .foregroundStyle(WWTTheme.textPrimary)
                .fixedSize(horizontal: true, vertical: false)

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
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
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

            Image(systemName: ReleaseDiskApp.menuBarSystemImage)
                .font(.system(size: 19, weight: .medium))
                .foregroundStyle(WWTTheme.textPrimary)
                .frame(maxWidth: .infinity, maxHeight: .infinity)

            Circle()
                .fill(productStatusColor)
                .frame(width: 7, height: 7)
                .overlay {
                    Circle()
                        .stroke(WWTTheme.panel, lineWidth: 2)
                }
                .offset(x: -5, y: -5)
        }
        .frame(width: 36, height: 36)
    }

    private var productStatusColor: Color {
        if monitor.totalBlockerCount > 0 {
            return WWTTheme.accentPrimary
        }
        if monitor.snapshot?.scanFailures.isEmpty == true {
            return WWTTheme.success
        }
        return WWTTheme.textMuted
    }

    @ViewBuilder
    private var content: some View {
        if let snapshot = monitor.snapshot, !snapshot.volumes.isEmpty {
            volumeGrid(snapshot.volumes)
        } else if monitor.isScanning || (monitor.snapshot == nil && monitor.presentedError == nil) {
            VStack(spacing: 14) {
                ProgressView()
                    .controlSize(.small)
                    .tint(WWTTheme.accentSecondary)
                Text(localizer.string(.scanning))
                    .font(.system(size: 13))
                    .foregroundStyle(WWTTheme.textSecondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if monitor.presentedError != nil {
            Button {
                monitor.refresh()
            } label: {
                Label(localizer.string(.refresh), systemImage: "arrow.clockwise")
            }
            .buttonStyle(WWTButtonStyle(kind: .glass))
        } else {
            emptyState(
                systemImage: "externaldrive.badge.plus",
                title: localizer.string(.noDrivesTitle),
                detail: localizer.string(.noDrivesDetail)
            )
        }
    }

    private func volumeGrid(_ volumes: [VolumeInspection]) -> some View {
        let inset: CGFloat = 12
        let spacing: CGFloat = 10
        let minimumCardWidth: CGFloat = 160

        return GeometryReader { geometry in
            let width = min(geometry.size.width, PanelSizing.maximumWidth)
            let columns = max(1, Int((width - inset * 2 + spacing) / (minimumCardWidth + spacing)))
            ScrollView {
                LazyVStack(spacing: spacing) {
                    ForEach(Array(stride(from: 0, to: volumes.count, by: columns)), id: \.self) { start in
                        let row = volumes[start..<min(start + columns, volumes.count)]
                        HStack(spacing: spacing) {
                            ForEach(row) { inspection in
                                VolumeCard(
                                    inspection: inspection,
                                    localizer: localizer,
                                    isExpanded: expandedVolumeIDs.contains(inspection.id),
                                    onToggleExpanded: { toggleVolumeDetails(inspection.id) }
                                )
                            }
                            ForEach(row.count..<columns, id: \.self) { _ in
                                Color.clear.frame(height: 1).accessibilityHidden(true)
                            }
                        }
                        ForEach(row) { inspection in
                            if inspection.hasDetails && expandedVolumeIDs.contains(inspection.id) {
                                VolumeDetails(inspection: inspection, monitor: monitor, localizer: localizer)
                            }
                        }
                    }
                }
                .padding(inset)
            }
        }
    }

    private func toggleVolumeDetails(_ id: String) {
        if expandedVolumeIDs.remove(id) == nil {
            expandedVolumeIDs.insert(id)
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

}

private extension VolumeInspection {
    var hasDetails: Bool {
        !blockers.isEmpty || !AppDistribution.allowsProcessTermination
    }
}

private struct VolumeCard: View {
    let inspection: VolumeInspection
    let localizer: Localizer
    let isExpanded: Bool
    let onToggleExpanded: () -> Void

    @State private var isHovered = false

    private var volume: MountedVolume { inspection.volume }
    private var hasBlockers: Bool { !inspection.blockers.isEmpty }

    var body: some View {
        if inspection.hasDetails {
            Button(action: onToggleExpanded) {
                card
                    .contentShape(RoundedRectangle(cornerRadius: 10))
            }
            .buttonStyle(.plain)
            .onHover { isHovered = $0 }
            .help(disclosureLabel)
            .accessibilityLabel(disclosureLabel)
            .accessibilityValue("\(metadata), \(status)")
        } else {
            card
                .help("\(volume.name)\n\(status)")
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(volume.name), \(metadata)")
                .accessibilityValue(status)
        }
    }

    private var card: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Image(systemName: volume.storageKind.systemImage)
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(WWTTheme.textPrimary)
                    .frame(width: 26, height: 24)
                    .background(WWTTheme.surface, in: RoundedRectangle(cornerRadius: 6))

                Spacer()

                statusBadge
            }
            .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 3) {
                Text(volume.name)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(WWTTheme.textPrimary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)

                Text(metadata)
                    .font(.system(size: 10, weight: .medium, design: .monospaced))
                    .foregroundStyle(WWTTheme.textSecondary)
                    .lineLimit(1)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(11)
        .background(isHovered ? WWTTheme.surface : WWTTheme.panel, in: RoundedRectangle(cornerRadius: 10))
        .overlay {
            RoundedRectangle(cornerRadius: 10)
                .strokeBorder(isExpanded ? WWTTheme.warning.opacity(0.60) : WWTTheme.borderDefault, lineWidth: 1)
        }
    }

    private var statusBadge: some View {
        HStack(spacing: 5) {
            if hasBlockers {
                Text("\(inspection.blockers.count)")
                    .font(.system(size: 11, weight: .bold, design: .monospaced))
                    .monospacedDigit()
            } else {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 12))
            }

            if inspection.hasDetails {
                Image(systemName: isExpanded ? "chevron.down" : "chevron.right")
                    .font(.system(size: 8, weight: .semibold))
                    .frame(width: 8)
            }
        }
        .foregroundStyle(hasBlockers ? WWTTheme.warning : WWTTheme.success)
        .padding(.horizontal, 7)
        .frame(height: 22)
        .background((hasBlockers ? WWTTheme.warning : WWTTheme.success).opacity(0.10), in: Capsule())
    }

    private var disclosureLabel: String {
        let key: L10nKey
        if hasBlockers {
            key = isExpanded ? .hideVolumeBlockers : .showVolumeBlockers
        } else {
            key = isExpanded ? .hideVolumeDetails : .showVolumeDetails
        }
        return localizer.format(key, volume.name)
    }

    private var status: String {
        hasBlockers ? localizer.format(.blockersCount, inspection.blockers.count) : localizer.string(.noUserBlockers)
    }

    private var metadata: String {
        if let size = volume.totalSize, size > 0 {
            return ByteCountFormatter.string(fromByteCount: size, countStyle: .file)
        }
        switch volume.storageKind {
        case .solidState: return "SSD"
        case .rotational: return "HDD"
        case .unknown: return localizer.string(.externalDrive)
        }
    }
}

private struct VolumeDetails: View {
    let inspection: VolumeInspection
    @ObservedObject var monitor: DriveMonitor
    let localizer: Localizer

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Text(inspection.volume.name)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(WWTTheme.textPrimary)
                    .lineLimit(1)

                Spacer()

                if AppDistribution.allowsProcessTermination {
                    if !eligibleBlockers.isEmpty { forceQuitAllButton }
                } else {
                    finderActions
                }
            }

            ForEach(inspection.blockers) { blocker in
                Rectangle()
                    .fill(WWTTheme.borderSubtle)
                    .frame(height: 1)

                let eligibility = monitor.eligibility(of: blocker)
                ProcessRow(
                    blocker: blocker,
                    volume: inspection.volume,
                    eligibility: eligibility,
                    classification: monitor.classification(of: blocker),
                    isBusy: monitor.busyProcessIDs.contains(blocker.pid),
                    localizer: localizer,
                    onTerminate: {
                        if eligibility == .safeRelease {
                            monitor.safeRelease(blocker, on: inspection.volume)
                        } else {
                            monitor.terminate(blocker, on: inspection.volume)
                        }
                    },
                    onForceTerminate: {
                        monitor.forceTerminate(blocker, on: inspection.volume)
                    }
                )
            }

            if !AppDistribution.allowsProcessTermination && !inspection.blockers.isEmpty {
                Text(localizer.string(.appStoreHint))
                    .font(.system(size: 11))
                    .foregroundStyle(WWTTheme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(12)
        .background(WWTTheme.panel, in: RoundedRectangle(cornerRadius: 10))
        .overlay {
            RoundedRectangle(cornerRadius: 10)
                .strokeBorder(WWTTheme.borderDefault, lineWidth: 1)
        }
    }

    private var forceQuitAllButton: some View {
        Button {
            confirmForceTerminateAll()
        } label: {
            Label(localizer.string(.forceQuitAll), systemImage: "xmark")
                .lineLimit(1)
        }
        .buttonStyle(WWTButtonStyle(kind: .danger, compact: true))
        .disabled(eligibleBlockers.contains { monitor.busyProcessIDs.contains($0.pid) })
        .help(localizer.format(.forceQuitAllHelp, eligibleBlockers.count, inspection.volume.name))
        .accessibilityLabel(
            localizer.format(.forceQuitAllAccessibility, eligibleBlockers.count, inspection.volume.name)
        )
    }

    private var finderActions: some View {
        HStack(spacing: 8) {
            Button {
                monitor.revealInFinder(inspection.volume)
            } label: {
                Image(systemName: "folder")
                    .font(.system(size: 11, weight: .bold))
            }
            .buttonStyle(WWTIconButtonStyle())
            .help(localizer.string(.revealInFinder))
            .accessibilityLabel(localizer.format(.revealInFinderAccessibility, inspection.volume.name))

            Button {
                monitor.eject(inspection.volume)
            } label: {
                Image(systemName: "eject")
                    .font(.system(size: 11, weight: .bold))
            }
            .buttonStyle(WWTIconButtonStyle())
            .help(localizer.format(.ejectHelp, inspection.volume.name))
            .accessibilityLabel(localizer.format(.ejectAccessibility, inspection.volume.name))
        }
    }

    private var eligibleBlockers: [BlockingProcess] {
        inspection.blockers.filter {
            monitor.eligibility(of: $0).allowsTerminationAttempt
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
        alert.informativeText = localizer.string(.forceQuitAllConfirmBody)
        alert.addButton(withTitle: localizer.string(.forceQuitAllConfirmAction))
        alert.addButton(withTitle: localizer.string(.cancel))

        if alert.runModal() == .alertFirstButtonReturn {
            monitor.forceTerminateAll(in: inspection)
        }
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
