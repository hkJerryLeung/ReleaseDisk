import AppKit
import SwiftUI

struct SettingsView: View {
    @ObservedObject var settings: AppSettings
    private let applicationIcon: NSImage
    private let appVersion: String

    init(
        settings: AppSettings,
        applicationIcon: NSImage? = nil,
        appVersion: String? = nil
    ) {
        self.settings = settings
        self.applicationIcon =
            applicationIcon ?? NSApp.applicationIconImage
        self.appVersion =
            appVersion
            ?? Bundle.main.object(
                forInfoDictionaryKey: "CFBundleShortVersionString"
            ) as? String
            ?? "0.3.0"
    }

    private var localizer: Localizer {
        settings.localizer
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            sectionDivider

            VStack(alignment: .leading, spacing: 20) {
                languageSection
                websiteSection
                safetySection
                aboutSection
            }
            .padding(20)
        }
        .frame(width: 460)
        .background(WWTTheme.background)
        .preferredColorScheme(.dark)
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
                Text("ReleaseDisk")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(WWTTheme.textSecondary)
            }

            Spacer()
        }
        .padding(20)
    }

    private var languageSection: some View {
        settingsCard {
            VStack(alignment: .leading, spacing: 12) {
                sectionHeading(
                    localizer.string(.languageTitle),
                    detail: localizer.string(.languageDescription)
                )

                Picker(
                    localizer.string(.languageTitle),
                    selection: $settings.language
                ) {
                    ForEach(AppLanguage.allCases) { language in
                        Text(language.nativeName)
                            .tag(language)
                    }
                }
                .labelsHidden()
                .pickerStyle(.menu)
                .frame(maxWidth: .infinity, alignment: .leading)

                Text(localizer.string(.languageDefaultNote))
                    .font(.system(size: 11))
                    .foregroundStyle(WWTTheme.textMuted)
            }
        }
    }

    private var websiteSection: some View {
        settingsCard {
            VStack(alignment: .leading, spacing: 12) {
                sectionHeading(
                    localizer.string(.websiteTitle),
                    detail: localizer.string(.websiteDescription)
                )
                WWTWebsiteButton(localizer: localizer)

                Rectangle()
                    .fill(WWTTheme.borderSubtle)
                    .frame(height: 1)

                sectionHeading(
                    localizer.string(.supportTitle),
                    detail: localizer.string(.supportDescription)
                )
                WWTBuyMeCoffeeButton(localizer: localizer)
            }
        }
    }

    private var safetySection: some View {
        settingsCard {
            sectionHeading(
                localizer.string(.safetyTitle),
                detail: localizer.string(.safetyDescription)
            )
        }
    }

    private var aboutSection: some View {
        settingsCard {
            HStack(alignment: .top, spacing: 12) {
                VStack(alignment: .leading, spacing: 5) {
                    Text(localizer.string(.aboutTitle))
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(WWTTheme.textPrimary)
                    Text(localizer.string(.aboutDescription))
                        .font(.system(size: 12))
                        .foregroundStyle(WWTTheme.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                Spacer()

                Text(
                    localizer.format(
                        .versionLabel,
                        appVersion
                    )
                )
                .font(.system(size: 11, design: .monospaced))
                .foregroundStyle(WWTTheme.textMuted)
            }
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
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(WWTTheme.panel)
            )
            .overlay {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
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
