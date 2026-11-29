//
//  TranslationSettingsSection.swift
//  wispr
//
//  Settings for "Dictate & Translate": switch it on, pick the language to
//  translate into, and download the language packs it needs.
//

import SwiftUI
import Translation

struct TranslationSettingsSection: View {

    enum AccessibilityHints {
        static let enabled =
            "When enabled, pressing T while recording translates that dictation. All processing stays on your Mac."
        static let target = "Select the language dictations are translated into"
    }

    @Environment(SettingsStore.self) private var settingsStore: SettingsStore

    /// Whether each spoken language can already be translated into the target.
    @State private var packStatus: [TranslationLanguage: LanguageAvailability.Status] = [:]

    /// Set to ask the system to download one language pack; the system shows its
    /// own confirmation sheet.
    @State private var downloadConfiguration: TranslationSession.Configuration?

    /// The languages a dictation can be translated from, given the current target.
    private var sourceLanguages: [TranslationLanguage] {
        TranslationLanguage.allCases.filter { $0 != settingsStore.translationTargetLanguage }
    }

    /// The translate key as shown to the user, e.g. "⌥T".
    private var translateKeyDisplay: String {
        let modifiers =
            HotkeyMonitor.isModifierOnlyHotkey(
                keyCode: settingsStore.hotkeyKeyCode, modifiers: settingsStore.hotkeyModifiers)
            ? 0 : settingsStore.hotkeyModifiers
        return KeyCodeMapping.shared.hotkeyDisplayString(
            keyCode: StateManager.translateKeyCode, modifiers: modifiers)
    }

    var body: some View {
        Section {
            @Bindable var store = settingsStore
            Toggle("Dictate & Translate", isOn: $store.translationEnabled)
                .accessibilityHint(AccessibilityHints.enabled)

            if settingsStore.translationEnabled {
                Picker("Translate To", selection: $store.translationTargetLanguage) {
                    ForEach(TranslationLanguage.allCases) { language in
                        Text(language.displayName).tag(language)
                    }
                }
                .accessibilityHint(AccessibilityHints.target)

                Label {
                    Text(
                        "While recording, press \(translateKeyDisplay) to translate that dictation into \(settingsStore.translationTargetLanguage.displayName). Press it again to cancel."
                    )
                } icon: {
                    Image(systemName: SFSymbols.info)
                        .foregroundStyle(.blue)
                }
                .font(.caption)

                ForEach(sourceLanguages) { source in
                    languagePackRow(for: source)
                }
            }
        } header: {
            SectionHeader(
                title: "Dictate & Translate",
                systemImage: SFSymbols.translate,
                tint: .indigo
            )
        }
        .motionRespectingAnimation(value: settingsStore.translationEnabled)
        .task(id: settingsStore.translationTargetLanguage) {
            await refreshPackStatus()
        }
        .translationTask(downloadConfiguration) { @concurrent session in
            // Shows the system download sheet when the pack is missing. The session
            // is used off the main actor, where the framework hands it over.
            try? await session.prepareTranslation()
            await refreshPackStatus()
        }
    }

    @ViewBuilder
    private func languagePackRow(for source: TranslationLanguage) -> some View {
        let target = settingsStore.translationTargetLanguage
        LabeledContent("\(source.displayName) → \(target.displayName)") {
            switch packStatus[source] {
            case .installed:
                Text("Ready")
                    .foregroundStyle(.secondary)
            case .supported:
                Button("Download") {
                    downloadConfiguration = TranslationSession.Configuration(
                        source: source.localeLanguage, target: target.localeLanguage)
                }
            case .unsupported:
                Text("Not available")
                    .foregroundStyle(.secondary)
            case nil:
                ProgressView()
                    .controlSize(.small)
            @unknown default:
                Text("Not available")
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func refreshPackStatus() async {
        let target = settingsStore.translationTargetLanguage
        let availability = LanguageAvailability()
        var status: [TranslationLanguage: LanguageAvailability.Status] = [:]
        for source in TranslationLanguage.allCases where source != target {
            status[source] = await availability.status(
                from: source.localeLanguage, to: target.localeLanguage)
        }
        packStatus = status
    }
}
