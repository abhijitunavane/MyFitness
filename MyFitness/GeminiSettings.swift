import SwiftUI

/// The user's Gemini API key (Keychain) and the model to use (UserDefaults).
@MainActor
final class GeminiSettings: ObservableObject {
    static let shared = GeminiSettings()
    private static let account = "gemini-api-key"
    /// "v2": earlier builds saved full Flash (20 free requests a day); this starts everyone on
    /// Flash-Lite (500 a day).
    private static let modelKey = "gemini.model.v2"

    @Published private(set) var hasKey = Keychain.read(account) != nil
    @Published var model: String = UserDefaults.standard.string(forKey: modelKey) ?? GeminiTimelineClient.defaultModel {
        didSet { UserDefaults.standard.set(model, forKey: Self.modelKey) }
    }

    var key: String? { Keychain.read(Self.account) }

    /// Checks the key with Google, then keeps it and the best model it can use.
    func save(key: String) async throws {
        let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw GeminiError.noKey }
        let best = try await GeminiTimelineClient.checkKey(trimmed)
        guard Keychain.save(trimmed, for: Self.account) else { throw GeminiError.keychain }
        hasKey = true
        model = best
    }

    func removeKey() {
        Keychain.delete(Self.account)
        hasKey = false
    }
}

struct GeminiSettingsView: View {
    @ObservedObject private var settings = GeminiSettings.shared
    @State private var keyText = ""
    @State private var checking = false
    @State private var error: String?

    var body: some View {
        Form {
            Section {
                if settings.hasKey {
                    LabeledContent("API key", value: "Saved on this iPhone")
                    Button("Remove key", role: .destructive) { settings.removeKey() }
                } else {
                    SecureField("Paste your Gemini API key", text: $keyText)
                        .textInputAutocapitalization(.never).autocorrectionDisabled()
                    Button {
                        Task {
                            checking = true
                            defer { checking = false }
                            do { try await settings.save(key: keyText); keyText = ""; error = nil }
                            catch { self.error = error.localizedDescription }
                        }
                    } label: {
                        if checking { ProgressView() } else { Text("Check and save") }
                    }
                    .disabled(keyText.isEmpty || checking)
                }
                if let error { Text(error).foregroundStyle(.red).font(.footnote) }
            } footer: {
                Text("Gemini watches a public YouTube video and lists its exercises when the description has no chapters. Get a free key at aistudio.google.com. The key stays in this iPhone's Keychain and is only sent to Google.")
            }
            if settings.hasKey {
                Section {
                    TextField("Model", text: $settings.model)
                        .textInputAutocapitalization(.never).autocorrectionDisabled()
                } header: {
                    Text("Model")
                } footer: {
                    Text("Picked when the key was saved: the newest Flash-Lite model, which the free tier allows 500 times a day (full Flash: 20). \(GeminiTimelineClient.defaultModel) always points at the current one.")
                }
            }
        }
        .navigationTitle("Gemini")
    }
}
