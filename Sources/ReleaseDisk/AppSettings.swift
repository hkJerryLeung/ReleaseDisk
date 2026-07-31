import Combine
import Foundation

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

    private let defaults: UserDefaults
    private let resourceRoot: URL?

    init(
        defaults: UserDefaults = .standard,
        resourceRoot: URL? = Bundle.main.resourceURL
    ) {
        self.defaults = defaults
        self.resourceRoot = resourceRoot
        language = AppLanguage.stored(in: defaults)
        panelWidth = PanelSizing.storedWidth(in: defaults)
        panelHeight = PanelSizing.storedHeight(in: defaults)
    }

    var localizer: Localizer {
        Localizer(
            language: language,
            resourceRoot: resourceRoot
        )
    }
}
