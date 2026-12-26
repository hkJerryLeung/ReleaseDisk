import AppKit
import SwiftUI

enum DriveFilter: CaseIterable {
    case all, busy, writing

    var title: L10nKey {
        switch self {
        case .all: return .filterAll
        case .busy: return .filterBusy
        case .writing: return .filterWriting
        }
    }

    func includes(_ inspection: VolumeInspection) -> Bool {
        switch self {
        case .all: return true
        case .busy: return !inspection.blockers.isEmpty
        case .writing: return inspection.writerCount > 0
        }
    }
}

struct ReleaseDiskView: View {
    @ObservedObject var monitor: DriveMonitor
    @ObservedObject var settings: AppSettings
    @ObservedObject var updater: AppUpdater
    var openSettings: () -> Void = {}
    @State private var expandedVolumes = Set<VolumeScope>()
    @State private var filter = DriveFilter.all
    @State private var scrollToVolume: VolumeScope?

    private var localizer: Localizer { settings.localizer }
    private var volumes: [VolumeInspection] { monitor.panelSnapshot?.volumes ?? [] }
    private var failedEject: EjectTarget? {
        guard case .ejectFailed(let target) = monitor.status,
              volumes.contains(where: { $0.scope.matches(target.volume) }) else { return nil }
        return target
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            if !volumes.isEmpty { filters }
            sectionDivider
            if let status = monitor.status {
                statusBanner(status)
            }
            if let error = monitor.presentedError {
                messageBanner(error.localized(using: localizer), "exclamationmark.triangle.fill", WWTTheme.warning)
            }
            content.frame(maxWidth: .infinity, maxHeight: .infinity)
            sectionDivider
            footer
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(WWTTheme.background)
        .wwtHideFocusRing()
        .overlay(alignment: .bottomTrailing) {
            PanelResizeGrip(width: $settings.panelWidth, height: $settings.panelHeight,
                            accessibilityLabel: localizer.string(.resizeWindowAccessibility))
                .frame(width: 34, height: 34)
        }
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .overlay {
            RoundedRectangle(cornerRadius: 12)
                .strokeBorder(WWTTheme.borderSubtle, lineWidth: 1)
                .allowsHitTesting(false)
        }
        .preferredColorScheme(.dark)
        .onChange(of: volumes.map(\.scope)) { scopes in
            expandedVolumes.formIntersection(scopes)
            if scopes.isEmpty { filter = .all }
        }
        .onAppear { revealFailedEject(failedEject) }
        .onChange(of: failedEject) { revealFailedEject($0) }
    }

    private func revealFailedEject(_ target: EjectTarget?) {
        guard let target else { return }
        filter = .all
        // Keep another drive’s controls out of the failed-eject instructions.
        let scope = VolumeScope(volume: target.volume)
        expandedVolumes = [scope]
        scrollToVolume = scope
    }

    private var header: some View {
        HStack(spacing: 8) {
            Image(systemName: ReleaseDiskApp.menuBarSystemImage)
                .font(.system(size: 21, weight: .medium))
                .foregroundStyle(WWTTheme.textPrimary)
                .frame(width: 36, height: 36)
                .background(WWTTheme.accentPrimary, in: RoundedRectangle(cornerRadius: 10))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text("ReleaseDisk")
                    .font(.system(size: 17, weight: .bold))
                    .foregroundStyle(WWTTheme.textPrimary)
                if monitor.isScanning {
                    Text(localizer.string(.scanning))
                } else if let date = monitor.snapshot?.scannedAt {
                    Text(localizer.format(.lastScan, localizer.timeString(from: date)))
                        .monospacedDigit()
                }
            }
            .font(.system(size: 11))
            .foregroundStyle(WWTTheme.textSecondary)
            .lineLimit(1)
            Spacer(minLength: 2)

            Button { monitor.refresh() } label: {
                if monitor.isScanning {
                    ProgressView().controlSize(.small)
                } else {
                    Image(systemName: "arrow.clockwise").font(.system(size: 14, weight: .semibold))
                }
            }
            .buttonStyle(WWTIconButtonStyle())
            .disabled(monitor.isScanning || monitor.ejectingID != nil)
            .keyboardShortcut("r", modifiers: .command)
            .help(localizer.string(.refresh))
            .accessibilityLabel(localizer.string(.refreshAccessibility))

            Button(action: openSettings) {
                Image(systemName: "gearshape").font(.system(size: 15, weight: .medium))
            }
            .buttonStyle(WWTIconButtonStyle())
            .keyboardShortcut(",", modifiers: .command)
            .help(localizer.string(.settings))
            .accessibilityLabel(localizer.string(.settingsAccessibility))

            Button { NSApplication.shared.terminate(nil) } label: {
                Image(systemName: "power").font(.system(size: 13, weight: .semibold))
            }
            .buttonStyle(WWTIconButtonStyle())
            .disabled(updater.status == .installing || monitor.ejectingID != nil)
            .help(localizer.string(.quitApp))
            .accessibilityLabel(localizer.string(.quitApp))
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
    }

    private var filters: some View {
        HStack(spacing: 3) {
            ForEach(DriveFilter.allCases, id: \.self) { option in
                let count = volumes.reduce(0) { $0 + (option.includes($1) ? 1 : 0) }
                let selected = filter == option
                Button { filter = option } label: {
                    HStack(spacing: 6) {
                        Text(localizer.string(option.title))
                            .lineLimit(1)
                            .minimumScaleFactor(0.85)
                        Text("\(count)")
                            .monospacedDigit()
                            .foregroundStyle(countColor(option, count))
                    }
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(selected ? WWTTheme.textPrimary : WWTTheme.textSecondary)
                    .frame(maxWidth: .infinity, minHeight: 27)
                    .background(selected ? WWTTheme.active : Color.clear, in: RoundedRectangle(cornerRadius: 6))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
        .padding(3)
        .background(WWTTheme.panel, in: RoundedRectangle(cornerRadius: 8))
        .padding(.horizontal, 12)
        .padding(.bottom, 10)
    }

    private func countColor(_ option: DriveFilter, _ count: Int) -> Color {
        guard count > 0 else { return WWTTheme.textMuted }
        switch option {
        case .all: return WWTTheme.textPrimary
        case .busy: return WWTTheme.warning
        case .writing: return WWTTheme.danger
        }
    }

    @ViewBuilder
    private var content: some View {
        if !volumes.isEmpty {
            let visible = volumes.filter(filter.includes)
            if visible.isEmpty {
                VStack(spacing: 12) {
                    Text(localizer.string(.noMatches))
                        .foregroundStyle(WWTTheme.textSecondary)
                    Button(localizer.string(.filterAll)) { filter = .all }
                        .buttonStyle(WWTButtonStyle(kind: .outline, compact: true))
                }
            } else {
                volumeGrid(visible)
            }
        } else if monitor.isScanning || (monitor.snapshot == nil && monitor.presentedError == nil) {
            ProgressView().controlSize(.small)
        } else if monitor.presentedError != nil {
            Button { monitor.refresh() } label: {
                Label(localizer.string(.refresh), systemImage: "arrow.clockwise")
            }
            .buttonStyle(WWTButtonStyle(kind: .glass))
        } else {
            VStack(spacing: 10) {
                Image(systemName: "externaldrive.badge.plus")
                    .font(.system(size: 32, weight: .light))
                Text(localizer.string(.noDrivesTitle))
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(WWTTheme.textPrimary)
                Text(localizer.string(.noDrivesDetail))
                    .font(.system(size: 12))
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 330)
            }
            .foregroundStyle(WWTTheme.textSecondary)
            .padding()
        }
    }

    private func volumeGrid(_ visible: [VolumeInspection]) -> some View {
        GeometryReader { geometry in
            let spacing: CGFloat = 9
            let width = max(0, geometry.size.width - 24)
            let columns = max(1, Int((width + spacing) / (158 + spacing)))
            let cellWidth = max(0, (width + spacing) / CGFloat(columns) - spacing)
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: spacing) {
                        ForEach(Array(stride(from: 0, to: visible.count, by: columns)), id: \.self) { start in
                            let row = visible[start..<min(start + columns, visible.count)]
                            HStack(spacing: spacing) {
                                ForEach(row, id: \.scope) { inspection in
                                    VolumeCard(
                                        inspection: inspection, monitor: monitor, localizer: localizer,
                                        isExpanded: expandedVolumes.contains(inspection.scope)
                                    ) {
                                        if expandedVolumes.remove(inspection.scope) == nil {
                                            expandedVolumes.subtract(row.map(\.scope))
                                            expandedVolumes.insert(inspection.scope)
                                            scrollToVolume = inspection.scope
                                        }
                                    }
                                    .frame(width: cellWidth)
                                }
                            }
                            .id("row-\(start)")
                            ForEach(row, id: \.scope) { inspection in
                                if expandedVolumes.contains(inspection.scope) {
                                    VolumeDetails(inspection: inspection, monitor: monitor, localizer: localizer)
                                }
                            }
                        }
                    }
                    .frame(width: width, alignment: .leading)
                    .padding(12)
                }
                .id(filter)
                .onChange(of: scrollToVolume) { scope in
                    guard let scope else { return }
                    scrollToVolume = nil
                    if let index = visible.firstIndex(where: { $0.scope == scope }) {
                        proxy.scrollTo("row-\(index / columns * columns)", anchor: .top)
                    }
                }
            }
        }
    }

    private var footer: some View {
        HStack(spacing: 8) {
            WWTVersionButton(updater: updater, localizer: localizer, openSettings: openSettings)
            Spacer(minLength: 2)
            WWTWebsiteButton(localizer: localizer)
            WWTBuyMeCoffeeButton(localizer: localizer)
        }
        .padding(.leading, 12)
        .padding(.trailing, 36)
        .padding(.vertical, 10)
    }

    private var sectionDivider: some View {
        Rectangle().fill(WWTTheme.borderSubtle).frame(height: 1)
    }

    @ViewBuilder
    private func statusBanner(_ status: MonitorStatus) -> some View {
        let text = status.localized(using: localizer)
        switch status {
        case .ejected:
            messageBanner(text, "checkmark.circle.fill", WWTTheme.success, dismiss: true)
        case .ejectFailed, .noEligible, .terminationFailed:
            messageBanner(text, "exclamationmark.triangle.fill", WWTTheme.warning, dismiss: true)
        case .terminationResults(_, let failures):
            messageBanner(text, "info.circle.fill", failures.isEmpty ? WWTTheme.success : WWTTheme.warning, dismiss: true)
        case .ejecting, .revalidating:
            messageBanner(text, "clock", WWTTheme.textSecondary)
        }
    }

    private func messageBanner(_ text: String, _ symbol: String, _ color: Color, dismiss: Bool = false) -> some View {
        HStack(spacing: 8) {
            Image(systemName: symbol).foregroundStyle(color)
            Text(text)
                .font(.system(size: 12))
                .foregroundStyle(WWTTheme.textPrimary)
                .lineLimit(3)
                .help(text)
            Spacer(minLength: 0)
            if dismiss {
                Button { monitor.dismissStatus() } label: {
                    Image(systemName: "xmark").frame(width: 22, height: 22)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(localizer.string(.dismiss))
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 7)
        .background(color.opacity(0.10))
    }
}

private struct VolumeCard: View {
    let inspection: VolumeInspection
    @ObservedObject var monitor: DriveMonitor
    let localizer: Localizer
    let isExpanded: Bool
    let toggle: () -> Void
    @State private var isHovered = false

    private var volume: MountedVolume { inspection.volume }
    private var displayName: String { monitor.displayName(for: volume) }
    private var isWriting: Bool { inspection.writerCount > 0 }
    private var isEjecting: Bool { monitor.ejectingID == volume.id }

    var body: some View {
        ZStack(alignment: .topTrailing) {
            Button(action: toggle) {
                VStack(alignment: .leading, spacing: 9) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(volume.name)
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(WWTTheme.textPrimary)
                            .truncationMode(.middle)
                        HStack(spacing: 5) {
                            Image(systemName: volume.storageKind.systemImage)
                                .font(.system(size: 12, weight: .medium))
                            Text(metadata)
                                .font(.system(size: 11, weight: .medium))
                                .minimumScaleFactor(0.85)
                        }
                        .foregroundStyle(WWTTheme.textSecondary)
                    }
                    .lineLimit(1)
                    .padding(.trailing, 34)
                    .frame(height: 33)
                    HStack(spacing: 6) {
                        Image(systemName: indicator)
                            .font(.system(size: 11, weight: .semibold))
                        Text(status)
                            .font(.system(size: 11, weight: .semibold))
                            .lineLimit(1)
                            .minimumScaleFactor(0.85)
                        Spacer(minLength: 0)
                        Image(systemName: isExpanded ? "chevron.up" : "chevron.down")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(WWTTheme.textSecondary)
                    }
                    .foregroundStyle(tint)
                    .frame(height: 17)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(11)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .onHover { isHovered = $0 }
            .help("\(displayName)\n\(status)\n\(volume.mountPath)")
            .accessibilityLabel(localizer.format(isExpanded ? .hideVolumeDetails : .showVolumeDetails, displayName))
            .accessibilityValue("\(metadata), \(status)")

            Button { tryEject() } label: {
                if isEjecting {
                    ProgressView().controlSize(.small)
                } else {
                    Image(systemName: "eject.fill").font(.system(size: 13, weight: .medium))
                }
            }
            .buttonStyle(WWTIconButtonStyle())
            .disabled(monitor.ejectingID != nil || !monitor.busyProcessIDs.isEmpty)
            .padding(9)
            .help(localizer.format(.ejectHelp, displayName))
            .accessibilityLabel(localizer.format(.ejectAccessibility, displayName))
        }
        .background(isHovered || isExpanded ? WWTTheme.elevated : WWTTheme.panel,
                    in: RoundedRectangle(cornerRadius: 10))
        .overlay {
            RoundedRectangle(cornerRadius: 10)
                .strokeBorder(isExpanded ? tint : WWTTheme.borderDefault, lineWidth: 1)
                .allowsHitTesting(false)
        }
    }

    private var tint: Color {
        if isEjecting { return WWTTheme.textSecondary }
        if isWriting { return WWTTheme.danger }
        return inspection.blockers.isEmpty ? WWTTheme.success : WWTTheme.warning
    }

    private var indicator: String {
        if isEjecting { return "clock" }
        if isWriting { return "pencil" }
        return inspection.blockers.isEmpty ? "checkmark.circle" : "lock.fill"
    }

    private var status: String {
        if isEjecting { return localizer.string(.eject) + "…" }
        if inspection.blockers.isEmpty { return localizer.string(.noHandles) }
        let writers = inspection.writerCount
        return writers > 0 ? localizer.format(.writeCount, writers)
            : localizer.format(.activeCount, inspection.blockers.count)
    }

    private var metadata: String {
        var parts: [String] = []
        if displayName != volume.name {
            // Keep both identifiers readable even in a narrow two-column grid.
            parts.append(volume.deviceIdentifier)
        } else if volume.storageKind != .unknown {
            parts.append(volume.storageKind == .solidState ? "SSD" : "HDD")
        }
        if let size = volume.totalSize, size > 0 {
            parts.append(ByteCountFormatter.string(fromByteCount: size, countStyle: .file))
        }
        return parts.isEmpty ? localizer.string(.externalDrive) : parts.joined(separator: " · ")
    }

    private func tryEject() {
        if isWriting && !confirmDriveAction(
            title: localizer.format(.ejectConfirmTitle, displayName),
            body: localizer.string(.ejectConfirmBody), action: localizer.string(.eject), localizer: localizer
        ) { return }
        monitor.eject(volume)
    }
}
