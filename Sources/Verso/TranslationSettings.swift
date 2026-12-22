import SwiftUI

/// Settings > Translation: who may propose translations.
struct TranslationSettings: View {
    @Environment(AppModel.self) private var model
    @State private var key = ""
    @State private var problem: String?

    var body: some View {
        @Bindable var assistant = model.assistant
        Section {
            Toggle(isOn: $assistant.usesApple) {
                Text("Suggest Apple’s translation")
                Text("Made on this Mac, without internet.")
            }
            .onChange(of: assistant.usesApple) { assistant.translateWithApple() }
        }
        Section {
            if assistant.hasKey {
                LabeledContent {
                    Button("Remove") { problem = assistant.saveKey(nil) }
                } label: {
                    Text("API key")
                    Text("Saved in the Keychain.")
                }
            } else {
                LabeledContent {
                    HStack(spacing: Space.sm) {
                        SecureField("API key", text: $key, prompt: Text(verbatim: "sk-ant-…"))
                            .labelsHidden()
                            .onSubmit(save)
                        Button("Save", action: save)
                            .disabled(key.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                } label: {
                    Text("API key")
                }
                Link("Get a key in the Claude Console", destination: URL(string: "https://platform.claude.com/settings/keys")!)
            }
            if let problem { Text(problem).foregroundStyle(.red) }
        } header: {
            Text(verbatim: "Claude")
        } footer: {
            Text("Claude is asked only when you choose it, and each request is billed to your Claude Console account. It gets the text, its comment, the project’s tone, matching terms and similar translations, never a file or a project’s name. Anthropic keeps requests for 30 days.")
                .font(.callout)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func save() {
        problem = model.assistant.saveKey(key)
        if problem == nil { key = "" }
    }
}
