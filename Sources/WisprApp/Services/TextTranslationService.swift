//
//  TextTranslationService.swift
//  wispr
//
//  On-device translation of dictated text using Apple's Translation framework.
//
//  A dedicated translation model is used rather than the Apple Intelligence
//  language model: dictated text is often an instruction ("write me Python
//  code"), which a general model tends to answer instead of translating.
//

import Foundation
import NaturalLanguage
import Translation
import os

/// Why a translation could not be produced. The message is shown to the user.
nonisolated enum TextTranslationError: Error, Equatable, LocalizedError {
    /// The spoken language could not be identified as one of the offered languages.
    case unknownSourceLanguage
    /// The language pair is offered but its language pack is not downloaded yet.
    case languagePackMissing(source: TranslationLanguage, target: TranslationLanguage)
    /// The system cannot translate between these languages.
    case unsupportedPair(source: TranslationLanguage, target: TranslationLanguage)
    /// The translation did not finish in time.
    case timedOut
    /// The Translation framework reported an error.
    case failed(String)

    var errorDescription: String? {
        switch self {
        case .unknownSourceLanguage:
            "Could not tell which language was spoken. The original text was inserted."
        case .languagePackMissing(let source, let target):
            "Download the \(source.displayName) to \(target.displayName) language in Settings → Dictate & Translate. The original text was inserted."
        case .unsupportedPair(let source, let target):
            "Translating \(source.displayName) to \(target.displayName) is not supported. The original text was inserted."
        case .timedOut:
            "Translation took too long. The original text was inserted."
        case .failed(let message):
            "Translation failed: \(message). The original text was inserted."
        }
    }
}

/// Translates text, enabling dependency injection in tests.
@MainActor
protocol TextTranslating: AnyObject {
    /// Translates `text` into `target`.
    ///
    /// - Parameter sourceCode: The spoken language when known (ISO 639-1), such as
    ///   the transcription language setting or the engine-detected language.
    ///   When `nil` or not an offered language, the language is detected from `text`.
    /// - Returns: The translation, or `text` unchanged when it is already in `target`.
    func translate(_ text: String, sourceCode: String?, to target: TranslationLanguage) async throws
        -> String
}

@MainActor
final class TextTranslationService: TextTranslating {

    /// How long a translation may take before the original text is used instead.
    private let timeout: Duration

    init(timeout: Duration = .seconds(10)) {
        self.timeout = timeout
    }

    func translate(_ text: String, sourceCode: String?, to target: TranslationLanguage) async throws
        -> String
    {
        guard !text.isEmpty else { return text }
        guard let source = Self.sourceLanguage(for: text, sourceCode: sourceCode) else {
            throw TextTranslationError.unknownSourceLanguage
        }
        guard source != target else { return text }

        let status = await LanguageAvailability().status(
            from: source.localeLanguage, to: target.localeLanguage)
        switch status {
        case .installed:
            break
        case .supported:
            throw TextTranslationError.languagePackMissing(source: source, target: target)
        case .unsupported:
            throw TextTranslationError.unsupportedPair(source: source, target: target)
        @unknown default:
            throw TextTranslationError.unsupportedPair(source: source, target: target)
        }

        let sourceLanguage = source.localeLanguage
        let targetLanguage = target.localeLanguage
        let timeout = self.timeout
        do {
            return try await withThrowingTaskGroup(of: String?.self) { group in
                group.addTask {
                    let session = TranslationSession(
                        installedSource: sourceLanguage, target: targetLanguage)
                    return try await session.translate(text).targetText
                }
                group.addTask {
                    try await Task.sleep(for: timeout)
                    return nil
                }
                defer { group.cancelAll() }
                guard let first = try await group.next(), let translated = first else {
                    throw TextTranslationError.timedOut
                }
                return translated.isEmpty ? text : translated
            }
        } catch let error as TextTranslationError {
            throw error
        } catch {
            throw TextTranslationError.failed(error.localizedDescription)
        }
    }

    /// The offered language that `text` is in.
    ///
    /// A known `sourceCode` is trusted, so a language that is not offered gives
    /// `nil`. Without one, the language is detected from the text, considering
    /// only the offered languages.
    nonisolated static func sourceLanguage(for text: String, sourceCode: String?)
        -> TranslationLanguage?
    {
        if let sourceCode {
            return TranslationLanguage(code: sourceCode)
        }
        let recognizer = NLLanguageRecognizer()
        recognizer.languageConstraints = TranslationLanguage.allCases.map {
            NLLanguage(rawValue: $0.rawValue)
        }
        recognizer.processString(text)
        guard let detected = recognizer.dominantLanguage else { return nil }
        return TranslationLanguage(code: detected.rawValue)
    }
}
