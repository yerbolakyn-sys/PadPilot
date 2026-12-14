import Combine
import Foundation

/// Язык интерфейса: системный, английский или русский.
enum AppLanguage: String, CaseIterable, Identifiable {
    case system, en, ru
    var id: String { rawValue }

    var title: String {
        switch self {
        case .system: L("Как в системе", "System")
        case .en: "English"
        case .ru: "Русский"
        }
    }
}

final class Lang: ObservableObject {
    static let shared = Lang()
    private static let key = "language"

    /// Кэш, чтобы L() не читал настройки при каждом вызове.
    private(set) static var isRussian = resolve(AppLanguage(rawValue: UserDefaults.standard.string(forKey: key) ?? "") ?? .system)

    @Published var choice = AppLanguage(rawValue: UserDefaults.standard.string(forKey: key) ?? "") ?? .system {
        didSet {
            UserDefaults.standard.set(choice.rawValue, forKey: Self.key)
            Self.isRussian = Self.resolve(choice)
        }
    }

    /// Язык только для этого запуска, без сохранения (снимки интерфейса).
    static func overrideForSession(_ choice: AppLanguage) { isRussian = resolve(choice) }

    private static func resolve(_ choice: AppLanguage) -> Bool {
        switch choice {
        case .ru: true
        case .en: false
        case .system: (Locale.preferredLanguages.first ?? "en").hasPrefix("ru")
        }
    }
}

/// Строка интерфейса на текущем языке.
@inline(__always)
func L(_ ru: String, _ en: String) -> String { Lang.isRussian ? ru : en }
