import SwiftUI

/// The Settings window. One tab per topic, each a grouped Form that sizes to its content.
struct SettingsView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        TabView(selection: $model.settingsTab) {
            ForEach(SettingsTab.allCases) { tab in
                page(tab)
                    .tabItem { Label(tab.title, systemImage: tab.symbol) }
                    .tag(tab)
            }
        }
        .noInitialFocus()
    }

    private func page(_ tab: SettingsTab) -> some View {
        Form {
            switch tab {
            case .general: GeneralSettings()
            case .translation: TranslationSettings()
            case .appearance: AppearanceSettings()
            case .updates: UpdatesSection()
            }
        }
        .formStyle(.grouped)
        .fitsContent()
        .frame(width: 520)
    }
}

/// The Settings tabs. Snapshot mode walks through every case.
enum SettingsTab: String, CaseIterable, Identifiable {
    case general, translation, appearance, updates

    var id: String { rawValue }

    var title: String {
        switch self {
        case .general: String(localized: "General")
        case .translation: String(localized: "Translation")
        case .appearance: String(localized: "Appearance")
        case .updates: String(localized: "Updates")
        }
    }

    var symbol: String {
        switch self {
        case .general: "gearshape"
        case .translation: "character.bubble"
        case .appearance: "paintpalette"
        case .updates: "arrow.triangle.2.circlepath"
        }
    }
}

private struct GeneralSettings: View {
    @Environment(AppModel.self) private var model
    @State private var allowsAgents = Agent.isAllowed

    var body: some View {
        Section("Language") { LanguagePicker() }
        Section("Command Line") {
            Toggle(isOn: $allowsAgents) {
                Text("Let commands and agents use Verso")
                Text("The verso command and Claude Code can then read, correct and save your texts. Undo works here.")
            }
            .onChange(of: allowsAgents) { Agent.isAllowed = allowsAgents }
        }
        Section("Several Versions") {
            LabeledContent {
                Button("Show Again") { model.forgetAccepted() }
                    .disabled(model.acceptedCount == 0)
            } label: {
                Text("\(model.acceptedCount) English texts marked All Fine")
                Text("Their different translations aren’t shown as a problem.")
            }
        }
    }
}
