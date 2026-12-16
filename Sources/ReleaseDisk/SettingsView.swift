import AppKit
import SwiftUI

struct SettingsView: View {
    @ObservedObject var settings: AppSettings
    @ObservedObject var updater: AppUpdater
    private let applicationIcon: NSImage

    init(
        settings: AppSettings,
        updater: AppUpdater,
        applicationIcon: NSImage? = nil
    ) {
        self.settings = settings
        self.updater = updater
        self.applicationIcon =
            applicationIcon ?? NSApp.applicationIconImage
    }

    private var localizer: Localizer {
        settings.localizer
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            sectionDivider

            VStack(alignment: .leading, spacing: 12) {
                updateSection
                languageSection
                startupSection
                if AppDistribution.usesAppStoreUpdates {
                    fullDiskAccessSection
                }
                websiteSection
            }
            .padding(20)
        }
        .frame(width: 460)
        .background(WWTTheme.background)
        .wwtHideFocusRing()
        .preferredColorScheme(.dark)
        .onAppear {
            settings.refreshOpenAtLoginStatus()
        }
    }

    private var header: some View {
        HStack(spacing: 14) {
            Image(nsImage: applicationIcon)
                .resizable()
                .scaledToFit()
                .frame(width: 48, height: 48)

            VStack(alignment: .leading, spacing: 4) {
                Text(localizer.string(.settingsTitle))
                    .font(.system(size: 18, weight: .bold))
                    .foregroundStyle(WWTTheme.textPrimary)
                Text("ReleaseDisk  v\(updater.versionWithBuild)" + (updater.isLocalBuild ? "  ·  " + localizer.string(.localBuild) : ""))
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(WWTTheme.textSecondary)
            }

            Spacer()
        }
        .padding(20)
    }

    private var languageSection: some View {
        settingsCard {
            HStack {
                Text(localizer.string(.languageTitle))
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(WWTTheme.textPrimary)
                Spacer()
                Picker(localizer.string(.languageTitle), selection: $settings.language) {
                    ForEach(AppLanguage.allCases) { language in
                        Text(language.nativeName).tag(language)
                    }
                }
                .labelsHidden()
                .pickerStyle(.menu)
                .fixedSize()
            }
        }
    }

    private var startupSection: some View {
        settingsCard {
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .center, spacing: 12) {
                    sectionHeading(
                        localizer.string(.startupTitle),
                        detail: localizer.string(.startupDescription)
                    )

                    Spacer(minLength: 8)

                    Toggle(
                        localizer.string(.startupTitle),
                        isOn: $settings.openAtLogin
                    )
                    .labelsHidden()
                    .toggleStyle(.switch)
                    .tint(WWTTheme.accentSecondary)
                    .accessibilityLabel(localizer.string(.startupTitle))
                }

                if settings.openAtLoginNeedsApproval {
                    Text(localizer.string(.startupNeedsApproval))
                        .font(.system(size: 11))
                        .foregroundStyle(WWTTheme.warning)
                        .fixedSize(horizontal: false, vertical: true)

                    Button {
                        settings.openSystemLoginItemsSettings()
                    } label: {
                        Text(localizer.string(.startupOpenLoginItems))
                    }
                    .buttonStyle(
                        WWTButtonStyle(kind: .outline, compact: true)
                    )
                }

                if let error = settings.openAtLoginError {
                    Text(error)
                        .font(.system(size: 11))
                        .foregroundStyle(WWTTheme.danger)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    private var websiteSection: some View {
        HStack(spacing: 10) {
            WWTWebsiteButton(localizer: localizer)
            Spacer()
            Text(localizer.string(.supportTitle))
                .foregroundStyle(WWTTheme.textSecondary)
                .font(.system(size: 12, weight: .medium))
            WWTBuyMeCoffeeButton(localizer: localizer)
        }
        .padding(.top, 2)
    }

    private var fullDiskAccessSection: some View {
        settingsCard {
            VStack(alignment: .leading, spacing: 12) {
                sectionHeading(
                    localizer.string(.fullDiskAccessTitle),
                    detail: localizer.string(.fullDiskAccessDescription)
                )

                Button {
                    AppDistribution.openFullDiskAccessSettings()
                } label: {
                    Text(localizer.string(.openFullDiskAccess))
                }
                .buttonStyle(
                    WWTButtonStyle(kind: .outline, compact: true)
                )
            }
        }
    }

    private var updateSection: some View {
        settingsCard {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text(localizer.string(.updateTitle))
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(WWTTheme.textPrimary)
                    Spacer()
                    if !AppDistribution.usesAppStoreUpdates {
                        Button { NSWorkspace.shared.open(AppUpdater.releasesURL) } label: {
                            HStack(spacing: 4) {
                                Text(localizer.string(.viewRelease))
                                Image(systemName: "arrow.up.right")
                            }
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(WWTTheme.textSecondary)
                        }
                        .buttonStyle(.plain)
                    }
                }
                if AppDistribution.usesAppStoreUpdates {
                    Text(localizer.string(.updateAppStoreDescription))
                        .font(.system(size: 12))
                        .foregroundStyle(WWTTheme.textSecondary)
                } else {
                    HStack(spacing: 14) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(updateStatusText)
                                .font(.system(size: 12))
                                .foregroundStyle(updateStatusColor)
                                .fixedSize(horizontal: false, vertical: true)
                                .textSelection(.enabled)
                            if let date = updater.lastCheckedAt, !updater.isBusy {
                                Text(localizer.format(.lastChecked, localizer.timeString(from: date)))
                                    .font(.system(size: 11))
                                    .monospacedDigit()
                                    .foregroundStyle(WWTTheme.textMuted)
                            }
                        }
                        Spacer(minLength: 0)
                        Button { updater.primaryAction() } label: {
                            HStack(spacing: 7) {
                                if updater.isBusy { ProgressView().controlSize(.small) }
                                Text(updateActionTitle)
                            }
                        }
                        .buttonStyle(WWTButtonStyle(kind: updater.isUpdateAvailable ? .primary : .outline, compact: true))
                        .fixedSize()
                        .disabled(updater.isBusy)
                    }
                }
            }
        }
    }

    private var updateStatusColor: Color {
        switch updater.status {
        case .upToDate: return WWTTheme.success
        case .failed: return WWTTheme.danger
        case .updateAvailable: return WWTTheme.textPrimary
        default: return WWTTheme.textSecondary
        }
    }

    private var updateStatusText: String {
        switch updater.status {
        case .idle:
            return localizer.string(.updateDescription)
        case .checking:
            return localizer.string(.updateChecking)
        case .aheadOfRelease(let version):
            return localizer.format(.updateAhead, version)
        case .upToDate:
            return "GitHub v\(updater.currentVersion) · " + localizer.string(.updateUpToDate)
        case .updateAvailable(let version, _, _):
            return localizer.format(.updateAvailableStatus, version)
        case .downloading:
            return localizer.string(.updateDownloading)
        case .installing:
            return localizer.string(.updateInstalling)
        case .failed(let message):
            return localizer.format(.updateFailed, message.localized(using: localizer))
        }
    }

    private var updateActionTitle: String {
        switch updater.status {
        case .updateAvailable(let version, _, _):
            return localizer.format(.updateNow, version)
        case .downloading:
            return localizer.string(.versionButtonDownloading)
        case .installing:
            return localizer.string(.versionButtonInstalling)
        case .checking:
            return localizer.string(.versionButtonChecking)
        default:
            return localizer.string(.updateCheck)
        }
    }

    private var sectionDivider: some View {
        Rectangle()
            .fill(WWTTheme.borderSubtle)
            .frame(height: 1)
    }

    private func settingsCard<Content: View>(
        @ViewBuilder content: () -> Content
    ) -> some View {
        content()
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(16)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(WWTTheme.panel)
            )
            .overlay {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .stroke(WWTTheme.borderSubtle, lineWidth: 1)
            }
    }

    private func sectionHeading(
        _ title: String,
        detail: String
    ) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(WWTTheme.textPrimary)
            Text(detail)
                .font(.system(size: 12))
                .foregroundStyle(WWTTheme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}
