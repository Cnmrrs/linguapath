import SwiftUI
import UIKit

/// Yapay zekâ sağlayıcısı, model ve API anahtarı formu (onboarding + ayarlar)
struct AIConfigForm: View {
    @Binding var provider: AIProviderKind
    @Binding var model: String
    @Binding var apiKey: String

    @State private var testing = false
    @State private var testMessage: String?
    @State private var testOK = false
    @State private var revealKey = false

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 10) {
                ForEach(AIProviderKind.allCases) { kind in
                    SelectableCard(selected: provider == kind) {
                        provider = kind
                    } content: {
                        VStack(spacing: 6) {
                            Image(systemName: kind.icon).font(.title2)
                            Text(kind.displayName).font(.subheadline.bold())
                            Text(kind.company).font(.caption2).foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity)
                    }
                }
            }

            VStack(alignment: .leading, spacing: 6) {
                Text(T("Model", "Model")).font(.caption.bold()).foregroundStyle(.secondary)
                HStack {
                    TextField(provider.defaultModel, text: $model)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .font(.body.monospaced())
                    Menu {
                        ForEach(provider.suggestedModels, id: \.self) { m in
                            Button(m) { model = m }
                        }
                    } label: {
                        Image(systemName: "chevron.up.chevron.down")
                    }
                }
                .padding(12)
                .background(Color.card, in: RoundedRectangle(cornerRadius: Radius.medium, style: .continuous))
            }

            VStack(alignment: .leading, spacing: 6) {
                Text(T("API anahtarı", "API key")).font(.caption.bold()).foregroundStyle(.secondary)
                HStack {
                    Group {
                        if revealKey {
                            TextField(provider.keyPlaceholder, text: $apiKey)
                        } else {
                            SecureField(provider.keyPlaceholder, text: $apiKey)
                        }
                    }
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .font(.body.monospaced())
                    Button { revealKey.toggle() } label: {
                        Image(systemName: revealKey ? "eye.slash" : "eye")
                    }
                    Button {
                        if let s = UIPasteboard.general.string { apiKey = s.trimmingCharacters(in: .whitespacesAndNewlines) }
                    } label: {
                        Image(systemName: "doc.on.clipboard")
                    }
                }
                .padding(12)
                .background(Color.card, in: RoundedRectangle(cornerRadius: Radius.medium, style: .continuous))

                Link(destination: provider.keyURL) {
                    Label(T("\(provider.company) anahtarı nasıl alınır?", "Get a \(provider.company) key"), systemImage: "arrow.up.right.square")
                        .font(.footnote)
                }
                Text(T("Anahtarın yalnızca bu cihazın Keychain'inde saklanır ve sadece \(provider.company)'e istek gönderirken kullanılır.",
                       "Your key is stored only in this device's Keychain and is only sent to \(provider.company)."))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }

            Button {
                Task { await test() }
            } label: {
                HStack {
                    if testing { ProgressView() } else { Image(systemName: "bolt.horizontal.circle.fill") }
                    Text(T("Bağlantıyı test et", "Test connection"))
                }
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
            .disabled(apiKey.isEmpty || testing)

            if let testMessage {
                Label(testMessage, systemImage: testOK ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                    .font(.footnote)
                    .foregroundStyle(testOK ? Color.success : Color.danger)
            }
        }
        .onChange(of: provider) { _, newValue in
            model = newValue.defaultModel
            apiKey = KeychainHelper.load(account: newValue.rawValue) ?? ""
            testMessage = nil
        }
    }

    private func test() async {
        testing = true
        defer { testing = false }
        do {
            _ = try await AIService.shared.testConnection(provider: provider, model: model, apiKey: apiKey)
            testOK = true
            testMessage = T("Bağlantı başarılı! 🎉", "Connected successfully! 🎉")
        } catch {
            testOK = false
            testMessage = error.localizedDescription
        }
    }
}
