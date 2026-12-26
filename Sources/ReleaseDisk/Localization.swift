import Foundation

enum AppLanguage: String, CaseIterable, Identifiable, Sendable {
    case english = "en"
    case traditionalChinese = "zh-Hant"
    case simplifiedChinese = "zh-Hans"
    case japanese = "ja"

    static let defaultsKey = "releaseDisk.language"

    var id: String { rawValue }

    var nativeName: String {
        switch self {
        case .english:
            return "English"
        case .traditionalChinese:
            return "繁體中文（香港）"
        case .simplifiedChinese:
            return "简体中文"
        case .japanese:
            return "日本語"
        }
    }

    var locale: Locale {
        switch self {
        case .english:
            return Locale(identifier: "en")
        case .traditionalChinese:
            return Locale(identifier: "zh-Hant-HK")
        case .simplifiedChinese:
            return Locale(identifier: "zh-Hans-CN")
        case .japanese:
            return Locale(identifier: "ja-JP")
        }
    }

    static func stored(in defaults: UserDefaults) -> AppLanguage {
        guard let rawValue = defaults.string(forKey: defaultsKey),
              let language = AppLanguage(rawValue: rawValue)
        else {
            return .english
        }
        return language
    }
}

enum L10nKey: String, CaseIterable, Sendable {
    case filterAll = "filter.all"
    case filterBusy = "filter.busy"
    case filterWriting = "filter.writing"
    case noMatches = "filter.empty"
    case noHandles = "volume.no_handles"
    case activeCount = "volume.active_count"
    case writeCount = "volume.write_count"
    case ejectConfirmTitle = "alert.eject.title"
    case ejectConfirmBody = "alert.eject.body"
    case stopWritingTitle = "alert.stop_writing.title"
    case stopWritingBody = "alert.stop_writing.body"
    case copyPath = "action.copy_path"
    case moreActions = "action.more"
    case dismiss = "action.dismiss"
    case localBuild = "settings.local_build"
    case viewRelease = "settings.view_release"
    case appSubtitle = "app.subtitle"
    case refresh = "action.refresh"
    case refreshAccessibility = "accessibility.refresh"
    case settings = "action.settings"
    case settingsAccessibility = "accessibility.settings"
    case resizeWindowAccessibility = "accessibility.resize_window"
    case scanning = "state.scanning"
    case noDrivesTitle = "state.no_drives.title"
    case noDrivesDetail = "state.no_drives.detail"
    case stopAll = "action.stop_all"
    case lastChecked = "update.last_checked"
    case lastScan = "status.last_scan"
    case quitApp = "action.quit"
    case blockersCount = "volume.blockers_count"
    case showVolumeBlockers = "accessibility.show_volume_blockers"
    case hideVolumeBlockers = "accessibility.hide_volume_blockers"
    case showVolumeDetails = "accessibility.show_volume_details"
    case hideVolumeDetails = "accessibility.hide_volume_details"
    case noUserBlockers = "volume.no_user_blockers"
    case externalDrive = "volume.external_drive"
    case workDirectory = "process.work_directory"
    case workDirectoryPath = "process.work_directory_path"
    case openedFile = "process.opened_file"
    case maybeWriting = "process.maybe_writing"
    case handleCount = "process.handle_count"
    case stop = "action.stop"
    case stopHelp = "action.stop_help"
    case safeRelease = "action.safe_release"
    case safeReleaseHelp = "action.safe_release_help"
    case safeReleaseAccessibility = "accessibility.safe_release"
    case safeReleaseConfirmTitle = "alert.safe_release.title"
    case safeReleaseConfirmBody = "alert.safe_release.body"
    case safeReleaseConfirmAction = "alert.safe_release.confirm"
    case forceQuit = "action.force_quit"
    case forceQuitHelp = "action.force_quit_help"
    case forceQuitAccessibility = "accessibility.force_quit"
    case unknownPath = "process.unknown_path"
    case stopAllConfirmTitle = "alert.stop_all.title"
    case stopAllConfirmBody = "alert.stop_all.body"
    case stopProcesses = "alert.stop_all.confirm"
    case forceQuitConfirmTitle = "alert.force_quit.title"
    case forceQuitConfirmBody = "alert.force_quit.body"
    case forceQuitConfirmAction = "alert.force_quit.confirm"
    case forceQuitAll = "action.force_quit_all"
    case forceQuitAllHelp = "action.force_quit_all_help"
    case forceQuitAllAccessibility = "accessibility.force_quit_all"
    case forceQuitAllConfirmTitle = "alert.force_quit_all.title"
    case forceQuitAllConfirmBody = "alert.force_quit_all.body"
    case forceQuitAllConfirmAction = "alert.force_quit_all.confirm"
    case cancel = "action.cancel"
    case menuScanning = "menu.scanning"
    case menuUnknown = "menu.unknown"
    case menuNoBlockers = "menu.no_blockers"
    case menuBlockerCount = "menu.blocker_count"
    case settingsTitle = "settings.title"
    case languageTitle = "settings.language.title"
    case languageDescription = "settings.language.description"
    case languageDefaultNote = "settings.language.default_note"
    case startupTitle = "settings.startup.title"
    case startupDescription = "settings.startup.description"
    case startupNeedsApproval = "settings.startup.needs_approval"
    case startupOpenLoginItems = "action.open_login_items"
    case websiteTitle = "settings.website.title"
    case websiteDescription = "settings.website.description"
    case visitWebsite = "action.visit_website"
    case websiteAccessibility = "accessibility.website"
    case supportTitle = "settings.support.title"
    case supportDescription = "settings.support.description"
    case buyMeCoffee = "action.buy_me_a_coffee"
    case buyMeCoffeeAccessibility = "accessibility.buy_me_a_coffee"
    case updateTitle = "settings.update.title"
    case updateDescription = "settings.update.description"
    case versionLabel = "settings.version"
    case updateCheck = "action.check_for_updates"
    case updateNow = "action.update_now"
    case checkFailed = "update.error.check_failed"
    case downloadFailed = "update.error.download_failed"
    case invalidRelease = "update.error.invalid_release"
    case invalidBundle = "update.error.invalid_bundle"
    case invalidSignature = "update.error.invalid_signature"
    case installFailed = "update.error.install_failed"
    case updateAhead = "update.status.ahead"
    case updateUpToDate = "update.status.up_to_date"
    case updateAvailableStatus = "update.status.available"
    case updateChecking = "update.status.checking"
    case updateDownloading = "update.status.downloading"
    case updateInstalling = "update.status.installing"
    case updateFailed = "update.status.failed"
    case versionButton = "action.version"
    case versionButtonUpdate = "action.version_update"
    case versionButtonChecking = "action.version_checking"
    case versionButtonDownloading = "action.version_downloading"
    case versionButtonInstalling = "action.version_installing"
    case versionAccessibility = "accessibility.version"
    case versionUpdateAccessibility = "accessibility.version_update"
    case statusNoEligible = "status.no_eligible"
    case statusRevalidating = "status.revalidating"
    case statusTerminationSuccess = "status.termination_success"
    case statusTerminationPartial = "status.termination_partial"
    case protectionCoreProcess = "protection.core_process"
    case protectionSelfProcess = "protection.self_process"
    case protectionUnknownIdentity = "protection.unknown_identity"
    case protectionOtherUser = "protection.other_user"
    case protectionSystemProcess = "protection.system_process"
    case protectionAppleProcess = "protection.apple_process"
    case protectionProtectedProcess = "protection.protected_process"
    case terminationNoLongerBlocking = "termination.no_longer_blocking"
    case terminationIdentityChanged = "termination.identity_changed"
    case terminationWriteAccessChanged = "termination.write_access_changed"
    case terminationFinderNotReadOnly = "termination.finder_not_read_only"
    case terminationPreflightFailed = "termination.preflight_failed"
    case terminationSignalSent = "termination.signal_sent"
    case terminationForceSignalSent = "termination.force_signal_sent"
    case terminationSafeReleaseSent = "termination.safe_release_sent"
    case terminationAlreadyStopped = "termination.already_stopped"
    case errorLaunchFailed = "error.launch_failed"
    case errorTimeout = "error.timeout"
    case errorNoDetails = "error.no_details"
    case errorExecutionFailed = "error.execution_failed"
    case errorReadFailed = "error.read_failed"
    case errorOutputTooLarge = "error.output_too_large"
    case errorIncompleteScan = "error.incomplete_scan"
    case revealInFinder = "action.reveal_in_finder"
    case revealInFinderAccessibility = "accessibility.reveal_in_finder"
    case eject = "action.eject"
    case ejectHelp = "action.eject_help"
    case ejectAccessibility = "accessibility.eject"
    case statusEjecting = "status.ejecting"
    case statusEjected = "status.ejected"
    case statusEjectFailed = "status.eject_failed"
    case appStoreHint = "volume.app_store_hint"
    case updateAppStoreDescription = "settings.update.app_store.description"
    case fullDiskAccessTitle = "settings.full_disk_access.title"
    case fullDiskAccessDescription = "settings.full_disk_access.description"
    case openFullDiskAccess = "action.open_full_disk_access"
}

struct Localizer {
    let language: AppLanguage

    private let primaryBundle: Bundle?
    private let fallbackBundle: Bundle?

    init(
        language: AppLanguage,
        resourceRoot: URL? = Bundle.main.resourceURL
    ) {
        self.language = language
        primaryBundle = Self.bundle(
            language: language,
            resourceRoot: resourceRoot
        )
        fallbackBundle = Self.bundle(
            language: .english,
            resourceRoot: resourceRoot
        )
    }

    func string(_ key: L10nKey) -> String {
        if let value = localizedValue(for: key, in: primaryBundle) {
            return value
        }
        if let value = localizedValue(for: key, in: fallbackBundle) {
            return value
        }
        return key.rawValue
    }

    func format(_ key: L10nKey, _ arguments: CVarArg...) -> String {
        String(
            format: string(key),
            locale: language.locale,
            arguments: arguments
        )
    }

    func timeString(from date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = language.locale
        formatter.dateStyle = .none
        formatter.timeStyle = .medium
        return formatter.string(from: date)
    }

    private func localizedValue(
        for key: L10nKey,
        in bundle: Bundle?
    ) -> String? {
        guard let bundle else {
            return nil
        }

        let value = bundle.localizedString(
            forKey: key.rawValue,
            value: nil,
            table: nil
        )
        return value == key.rawValue ? nil : value
    }

    private static func bundle(
        language: AppLanguage,
        resourceRoot: URL?
    ) -> Bundle? {
        guard let resourceRoot else {
            return nil
        }

        let path = resourceRoot
            .appendingPathComponent(
                "\(language.rawValue).lproj",
                isDirectory: true
            )
            .path
        return Bundle(path: path)
    }
}

extension ProtectionReason {
    var localizationKey: L10nKey {
        switch self {
        case .coreProcess:
            return .protectionCoreProcess
        case .selfProcess:
            return .protectionSelfProcess
        case .unknownIdentity:
            return .protectionUnknownIdentity
        case .otherUser:
            return .protectionOtherUser
        case .systemProcess:
            return .protectionSystemProcess
        case .appleProcess:
            return .protectionAppleProcess
        case .protectedProcess:
            return .protectionProtectedProcess
        }
    }

    func localized(using localizer: Localizer) -> String {
        localizer.string(localizationKey)
    }
}

extension TerminationMessage {
    func localized(using localizer: Localizer) -> String {
        switch self {
        case .noLongerBlocking:
            return localizer.string(.terminationNoLongerBlocking)
        case .identityChanged:
            return localizer.string(.terminationIdentityChanged)
        case .writeAccessChanged:
            return localizer.string(.terminationWriteAccessChanged)
        case .finderNotReadOnly:
            return localizer.string(.terminationFinderNotReadOnly)
        case .protected(let reason):
            return reason.localized(using: localizer)
        case .preflightFailed:
            return localizer.string(.terminationPreflightFailed)
        case .signalSent(let mode):
            switch mode {
            case .normal:
                return localizer.string(.terminationSignalSent)
            case .force:
                return localizer.string(.terminationForceSignalSent)
            case .safeRelease:
                return localizer.string(.terminationSafeReleaseSent)
            }
        case .alreadyStopped:
            return localizer.string(.terminationAlreadyStopped)
        case .systemError(let message):
            return message
        }
    }
}

extension CommandRunnerError {
    func localized(using localizer: Localizer) -> String {
        switch self {
        case .launchFailed(let message):
            return localizer.format(.errorLaunchFailed, message)
        case .timedOut(let executable):
            return localizer.format(.errorTimeout, executable)
        case .failed(let executable, let exitCode, let detail):
            let detailText: String
            switch detail {
            case .noDetails:
                detailText = localizer.string(.errorNoDetails)
            case .message(let message):
                detailText = message
            case .readFailed:
                detailText = localizer.string(.errorReadFailed)
            case .outputTooLarge:
                detailText = localizer.string(.errorOutputTooLarge)
            case .incompleteScan:
                detailText = localizer.string(.errorIncompleteScan)
            }
            return localizer.format(
                .errorExecutionFailed,
                executable,
                exitCode,
                detailText
            )
        }
    }
}

extension MonitorStatus {
    func localized(using localizer: Localizer) -> String {
        switch self {
        case .noEligible:
            return localizer.string(.statusNoEligible)
        case .revalidating:
            return localizer.string(.statusRevalidating)
        case .terminationFailed(let error):
            return error.localized(using: localizer)
        case .terminationResults(let succeeded, let failures):
            guard !failures.isEmpty else {
                return localizer.format(
                    .statusTerminationSuccess,
                    succeeded
                )
            }

            let failureNames = failures
                .map {
                    "\($0.command): \($0.message.localized(using: localizer))"
                }
                .joined(separator: "; ")
            return localizer.format(
                .statusTerminationPartial,
                succeeded,
                failureNames
            )
        case .ejecting(let target):
            return localizer.format(.statusEjecting, target.displayName)
        case .ejected(let target):
            return localizer.format(.statusEjected, target.displayName)
        case .ejectFailed(let target):
            return localizer.format(.statusEjectFailed, target.displayName)
        }
    }
}

extension MonitorError {
    func localized(using localizer: Localizer) -> String {
        switch self {
        case .command(let error):
            return error.localized(using: localizer)
        case .generic(let message):
            return message
        case .driveScanFailures(let failures):
            let visibleNames = failures.prefix(2).map(\.mount.name).joined(separator: ", ")
            let additionalCount = failures.count - 2
            let names = additionalCount > 0 ? "\(visibleNames) +\(additionalCount)" : visibleNames
            let message = failures.count == 1
                ? failures[0].cause.localized(using: localizer)
                : localizer.string(.errorIncompleteScan)
            let summary = message.split(whereSeparator: \.isNewline).first ?? ""
            return "\(names) — \(summary.prefix(180))"
        }
    }
}
