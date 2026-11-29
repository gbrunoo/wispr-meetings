//
//  TranslationTests.swift
//  wisprTests
//
//  Covers "Dictate & Translate": language parsing, source-language choice,
//  the translate key toggle, the insertion pipeline and its settings.
//

import Foundation
import Testing
import WisprCore

@testable import WisprApp

/// Records what it was asked to translate and returns a canned answer.
@MainActor
private final class FakeTranslator: TextTranslating {
    var result: Result<String, TextTranslationError> = .success("translated")
    private(set) var calls: [(text: String, sourceCode: String?, target: TranslationLanguage)] = []

    func translate(_ text: String, sourceCode: String?, to target: TranslationLanguage) async throws
        -> String
    {
        calls.append((text, sourceCode, target))
        return try result.get()
    }
}

@MainActor
@Suite("Dictate & Translate Tests")
struct TranslationTests {

    private struct Fixture {
        let manager: StateManager
        let settings: SettingsStore
        let inserter: MockTextInsertionService
        let translator: FakeTranslator
    }

    private func makeFixture() -> Fixture {
        let settings = SettingsStore(
            defaults: UserDefaults(suiteName: "test.wispr.translation.\(UUID().uuidString)")!)
        settings.translationEnabled = true
        let inserter = MockTextInsertionService()
        let translator = FakeTranslator()
        let permissions = PermissionManager()
        permissions.microphoneStatus = .authorized
        permissions.accessibilityStatus = .authorized
        let manager = StateManager(
            audioEngine: AudioEngine(),
            whisperService: WhisperService(),
            textInsertionService: inserter,
            textCorrectionService: TextCorrectionService(),
            hotkeyMonitor: HotkeyMonitor(),
            permissionManager: permissions,
            settingsStore: settings,
            textTranslationService: translator
        )
        manager.markAsReady()
        return Fixture(manager: manager, settings: settings, inserter: inserter, translator: translator)
    }

    // MARK: - Languages

    @Test("Language codes with a region resolve to the offered language")
    func testLanguageFromCode() {
        #expect(TranslationLanguage(code: "fr") == .french)
        #expect(TranslationLanguage(code: "fr-FR") == .french)
        #expect(TranslationLanguage(code: "EN") == .english)
        #expect(TranslationLanguage(code: "pt") == nil)
        #expect(TranslationLanguage(code: "") == nil)
    }

    @Test("A known source language is used as is, even when it is not offered")
    func testKnownSourceLanguage() {
        #expect(TextTranslationService.sourceLanguage(for: "Hello there", sourceCode: "de") == .german)
        #expect(TextTranslationService.sourceLanguage(for: "Bonjour", sourceCode: "pt") == nil)
    }

    @Test("Without a known source language, it is detected from the text")
    func testDetectedSourceLanguage() {
        let french = "Je pense qu'on devrait corriger la page de connexion avant la démo de demain."
        #expect(TextTranslationService.sourceLanguage(for: french, sourceCode: nil) == .french)
    }

    // MARK: - Translate key

    @Test("The translate key toggles translation while recording")
    func testToggleWhileRecording() {
        let fixture = makeFixture()
        fixture.manager.appState = .recording

        fixture.manager.toggleTranslation()
        #expect(fixture.manager.translationArmed)

        fixture.manager.toggleTranslation()
        #expect(!fixture.manager.translationArmed)
    }

    @Test("The translate key does nothing when not recording or when switched off")
    func testToggleIgnored() {
        let fixture = makeFixture()
        fixture.manager.toggleTranslation()
        #expect(!fixture.manager.translationArmed)

        fixture.manager.appState = .recording
        fixture.settings.translationEnabled = false
        fixture.manager.toggleTranslation()
        #expect(!fixture.manager.translationArmed)
    }

    // MARK: - Pipeline

    @Test("A dictation marked for translation inserts the translation")
    func testInsertsTranslation() async {
        let fixture = makeFixture()
        fixture.settings.translationTargetLanguage = .english
        fixture.manager.translationArmed = true

        await fixture.manager.insertTranscribedText("Bonjour tout le monde", detectedLanguage: "fr")

        #expect(fixture.inserter.insertedTexts == ["translated"])
        #expect(fixture.translator.calls.count == 1)
        #expect(fixture.translator.calls.first?.sourceCode == "fr")
        #expect(fixture.translator.calls.first?.target == .english)
        #expect(fixture.manager.appState == .idle)
        #expect(!fixture.manager.translationArmed)
    }

    @Test("A pinned transcription language is passed as the source language")
    func testPinnedLanguageIsSource() async {
        let fixture = makeFixture()
        fixture.settings.languageMode = .pinned(code: "it")
        fixture.manager.translationArmed = true

        await fixture.manager.insertTranscribedText("Ciao a tutti", detectedLanguage: "es")

        #expect(fixture.translator.calls.first?.sourceCode == "it")
    }

    @Test("A dictation not marked for translation is inserted untranslated")
    func testNotArmedSkipsTranslation() async {
        let fixture = makeFixture()

        await fixture.manager.insertTranscribedText("Bonjour", detectedLanguage: "fr")

        #expect(fixture.inserter.insertedTexts == ["Bonjour"])
        #expect(fixture.translator.calls.isEmpty)
    }

    @Test("A failed translation inserts the original text and shows the reason")
    func testFailureInsertsOriginal() async {
        let fixture = makeFixture()
        fixture.translator.result = .failure(.languagePackMissing(source: .french, target: .english))
        fixture.manager.translationArmed = true

        await fixture.manager.insertTranscribedText("Bonjour", detectedLanguage: "fr")

        #expect(fixture.inserter.insertedTexts == ["Bonjour"])
        let expected = TextTranslationError.languagePackMissing(source: .french, target: .english)
            .localizedDescription
        #expect(fixture.manager.appState == .error(expected))
        #expect(!fixture.manager.translationArmed)
    }

    @Test("Returning to idle clears the translate choice")
    func testResetClearsArmed() async {
        let fixture = makeFixture()
        fixture.manager.translationArmed = true

        await fixture.manager.resetToIdle()

        #expect(!fixture.manager.translationArmed)
    }

    // MARK: - Settings

    @Test("Translation settings persist and restore to their defaults")
    func testSettingsPersistence() {
        let defaults = UserDefaults(suiteName: "test.wispr.translation.settings.\(UUID().uuidString)")!
        let store = SettingsStore(defaults: defaults)
        #expect(store.translationEnabled == false)
        #expect(store.translationTargetLanguage == .english)

        store.translationEnabled = true
        store.translationTargetLanguage = .german

        let reloaded = SettingsStore(defaults: defaults)
        #expect(reloaded.translationEnabled)
        #expect(reloaded.translationTargetLanguage == .german)

        reloaded.restoreDefaults()
        #expect(reloaded.translationEnabled == false)
        #expect(reloaded.translationTargetLanguage == .english)
    }
}
