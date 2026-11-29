//
//  TranslationLanguage.swift
//  wispr
//
//  Languages offered by "Dictate & Translate". Limited to the main European
//  languages for the first beta; add a case to offer another one.
//

import Foundation

nonisolated enum TranslationLanguage: String, Codable, Sendable, CaseIterable, Identifiable {
    case english = "en"
    case french = "fr"
    case german = "de"
    case italian = "it"
    case spanish = "es"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .english: "English"
        case .french: "French"
        case .german: "German"
        case .italian: "Italian"
        case .spanish: "Spanish"
        }
    }

    /// The language as the Translation framework identifies it.
    var localeLanguage: Locale.Language { Locale.Language(identifier: rawValue) }

    /// The supported language for an ISO 639-1 code such as `"fr"` or `"fr-FR"`,
    /// or `nil` when the language is not offered.
    init?(code: String) {
        let base = code.split(separator: "-").first.map(String.init)?.lowercased() ?? ""
        self.init(rawValue: base)
    }
}
