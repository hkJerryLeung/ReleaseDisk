import Combine
import Foundation
import ServiceManagement

@MainActor
final class AppSettings: ObservableObject {
    @Published var language: AppLanguage {
        didSet {
            defaults.set(
                language.rawValue,
                forKey: AppLanguage.defaultsKey
            )
        }
    }

    @Published var panelWidth: CGFloat {
        didSet {
            defaults.set(
                Double(panelWidth),
                forKey: PanelSizing.widthDefaultsKey
            )
        }
    }

    @Published var panelHeight: CGFloat {
        didSet {
            defaults.set(
                Double(panelHeight),
                forKey: PanelSizing.heightDefaultsKey
            )
        }
    }

    @Published var openAtLogin = false {
        didSet {
            guard !isSyncingOpenAtLogin, openAtLogin != oldValue else {
                return
            }
            applyOpenAtLogin(openAtLogin)
        }
    }

    @Published private(set) var openAtLoginNeedsApproval = false
    @Published private(set) var openAtLoginError: String?

    private let defaults: UserDefaults
    private let resourceRoot: URL?
    private var isSyncingOpenAtLogin = false

    init(
        defaults: UserDefaults = .standard,
        resourceRoot: URL? = Bundle.main.resourceURL
    ) {
        self.defaults = defaults
        self.resourceRoot = resourceRoot
        language = AppLanguage.stored(in: defaults)
        panelWidth = PanelSizing.storedWidth(in: defaults)
        panelHeight = PanelSizing.storedHeight(in: defaults)
        syncOpenAtLoginFromSystem()
    }

    var localizer: Localizer {
        Localizer(
            language: language,
            resourceRoot: resourceRoot
        )
    }

    func refreshOpenAtLoginStatus() {
        syncOpenAtLoginFromSystem()
    }

    func openSystemLoginItemsSettings() {
        SMAppService.openSystemSettingsLoginItems()
    }

    private func applyOpenAtLogin(_ enabled: Bool) {
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else if SMAppService.mainApp.status != .notRegistered {
                try SMAppService.mainApp.unregister()
            }
            openAtLoginError = nil
            syncOpenAtLoginFromSystem()
        } catch {
            openAtLoginError = error.localizedDescription
            syncOpenAtLoginFromSystem()
        }
    }

    private func syncOpenAtLoginFromSystem() {
        let status = SMAppService.mainApp.status
        let enabled: Bool
        switch status {
        case .enabled, .requiresApproval:
            enabled = true
        default:
            enabled = false
        }

        isSyncingOpenAtLogin = true
        openAtLogin = enabled
        openAtLoginNeedsApproval = status == .requiresApproval
        isSyncingOpenAtLogin = false
    }
}
