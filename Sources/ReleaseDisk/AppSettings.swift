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

    private let defaults: UserDefaults
    private let resourceRoot: URL?

    init(
        defaults: UserDefaults = .standard,
        resourceRoot: URL? = Bundle.main.resourceURL
    ) {
        self.defaults = defaults
        self.resourceRoot = resourceRoot
        language = AppLanguage.stored(in: defaults)
    }

    var localizer: Localizer {
        Localizer(
            language: language,
            resourceRoot: resourceRoot
        )
    }
}
