import SwiftUI

struct SettingsView: View {
    @EnvironmentObject private var settings: SettingsStore
    @EnvironmentObject private var store: ProjectStore
    @Environment(\.dismiss) private var dismiss

    private enum TestState: Equatable {
        case idle
        case running
        case success(String)
        case failure(String)
    }

    @State private var testState: TestState = .idle
    @State private var revealKey = false

    private let tokenChoices = [16_000, 32_000, 64_000, 128_000]

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Service", selection: $settings.settings.provider) {
                        ForEach(ProviderKind.allCases) { provider in
                            Text(provider.title).tag(provider)
                        }
                    }
                    .accessibilityIdentifier("providerPicker")
                } header: {
                    Text("Moteur d'IA")
                } footer: {
                    Text(providerFooter)
                }

                switch settings.settings.provider {
                case .anthropic: anthropicSections
                case .openAICompatible: openAISections
                case .demo: EmptyView()
                }

                if settings.settings.provider != .demo {
                    Section {
                        Button {
                            Task { await testConnection() }
                        } label: {
                            HStack {
                                Label("Tester la connexion", systemImage: "bolt.horizontal")
                                Spacer()
                                if testState == .running { ProgressView() }
                            }
                        }
                        .disabled(testState == .running || !settings.isConfigured)

                        switch testState {
                        case .success(let message):
                            Label(message, systemImage: "checkmark.circle.fill")
                                .font(.footnote)
                                .foregroundStyle(.green)
                        case .failure(let message):
                            Label(message, systemImage: "xmark.octagon.fill")
                                .font(.footnote)
                                .foregroundStyle(.red)
                        default:
                            EmptyView()
                        }
                    }
                }

                Section {
                    LabeledContent("Applications créées", value: "\(store.projects.count)")
                    LabeledContent("Jetons envoyés", value: store.totalUsage.input.compactTokenCount)
                    LabeledContent("Jetons reçus", value: store.totalUsage.output.compactTokenCount)
                } header: {
                    Text("Utilisation")
                } footer: {
                    Text("Chaque création consomme des jetons facturés par ton fournisseur d'IA sur ton propre compte. L'Atelier n'ajoute aucun frais et n'impose aucune limite : tu crées autant d'applications que ton compte le permet.")
                }

                Section {
                    LabeledContent("Version", value: Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0")
                } header: {
                    Text("À propos")
                } footer: {
                    Text("Tes applications, tes discussions et ta clé restent sur cet iPhone. Tes demandes sont envoyées uniquement au service d'IA que tu as choisi.")
                }
            }
            .navigationTitle("Réglages")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("OK") { dismiss() }
                        .fontWeight(.semibold)
                        .accessibilityIdentifier("settingsDone")
                }
            }
            .onChange(of: settings.settings) { _, _ in testState = .idle }
        }
    }

    private var providerFooter: String {
        switch settings.settings.provider {
        case .anthropic:
            return "Les modèles Claude d'Anthropic, parmi les meilleurs pour écrire du code. Il te faut une clé API de ton compte Claude Platform."
        case .openAICompatible:
            return "N'importe quel service qui parle le protocole OpenAI : OpenRouter, Groq, Mistral, un serveur local Ollama ou LM Studio…"
        case .demo:
            return "Aucune IA n'est appelée : l'Atelier rejoue une application d'exemple pour te montrer le fonctionnement. Choisis un vrai service pour créer tes propres applications."
        }
    }

    // MARK: - Anthropic

    @ViewBuilder
    private var anthropicSections: some View {
        Section {
            keyField("sk-ant-…", text: $settings.anthropicKey)
            Link(destination: URL(string: "https://platform.claude.com/settings/keys")!) {
                Label("Créer une clé sur Claude Platform", systemImage: "arrow.up.right.square")
                    .font(.subheadline)
            }
        } header: {
            Text("Clé API")
        } footer: {
            Text("La clé est conservée dans le trousseau de l'iPhone.")
        }

        Section {
            ForEach(ModelCatalog.anthropic) { model in
                modelRow(id: model.id, name: model.name, tagline: model.tagline)
            }
            modelRow(id: ModelCatalog.customID, name: "Autre modèle", tagline: "Saisir un identifiant de modèle")
            if settings.settings.anthropicModel == ModelCatalog.customID {
                TextField("Identifiant, ex. claude-opus-5", text: $settings.settings.customAnthropicModel)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .font(.system(.body, design: .monospaced))
            }
        } header: {
            Text("Modèle")
        }

        Section {
            Picker("Niveau de réflexion", selection: $settings.settings.effort) {
                ForEach(EffortLevel.allCases) { level in
                    Text(level.title).tag(level)
                }
            }
            Picker("Longueur maximale", selection: $settings.settings.maxOutputTokens) {
                ForEach(tokenChoices, id: \.self) { value in
                    Text("\(value / 1000) k jetons").tag(value)
                }
            }
        } header: {
            Text("Qualité")
        } footer: {
            Text("Un niveau de réflexion plus élevé donne des applications plus abouties, mais prend plus de temps et consomme plus de jetons. Si une réponse atteint la longueur maximale, l'Atelier la fait continuer automatiquement.")
        }
    }

    private func modelRow(id: String, name: String, tagline: String) -> some View {
        Button {
            Haptics.selection()
            settings.settings.anthropicModel = id
        } label: {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(name)
                        .foregroundStyle(.primary)
                    Text(tagline)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                if settings.settings.anthropicModel == id {
                    Image(systemName: "checkmark")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(Theme.accent)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    // MARK: - OpenAI-compatible

    @ViewBuilder
    private var openAISections: some View {
        Section {
            TextField("https://openrouter.ai/api/v1", text: $settings.settings.openAIBaseURL)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .keyboardType(.URL)
            keyField("Clé API (vide pour un serveur local)", text: $settings.openAIKey)
            TextField("Nom du modèle", text: $settings.settings.openAIModel)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
        } header: {
            Text("Service")
        } footer: {
            Text("Indique l'adresse de base du service (elle se termine en général par /v1), ta clé, et le nom exact du modèle à utiliser.")
        }

        Section {
            Picker("Longueur maximale", selection: $settings.settings.openAIMaxTokens) {
                Text("Choix du service").tag(0)
                ForEach([8_000, 16_000, 32_000, 64_000], id: \.self) { value in
                    Text("\(value / 1000) k jetons").tag(value)
                }
            }
        } footer: {
            Text("Les applications complètes demandent des réponses longues : choisis un modèle capable d'écrire au moins 16 k jetons.")
        }
    }

    private func keyField(_ placeholder: String, text: Binding<String>) -> some View {
        HStack {
            Group {
                if revealKey {
                    TextField(placeholder, text: text)
                } else {
                    SecureField(placeholder, text: text)
                }
            }
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            .font(.system(.body, design: .monospaced))
            .accessibilityIdentifier("apiKeyField")
            Button {
                revealKey.toggle()
            } label: {
                Image(systemName: revealKey ? "eye.slash" : "eye")
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(revealKey ? "Masquer la clé" : "Afficher la clé")
        }
    }

    // MARK: - Connection test

    private func testConnection() async {
        testState = .running
        var probe = settings.settings
        probe.maxOutputTokens = 1024
        probe.effort = .low
        if probe.openAIMaxTokens > 0 { probe.openAIMaxTokens = 64 }
        var reply = ""
        do {
            let stream = LLMClient.stream(settings: probe,
                                          apiKey: settings.activeKey,
                                          system: "Tu es un service de test de connexion. Réponds uniquement par le mot OK.",
                                          messages: [WireMessage(role: .user, text: "Test de connexion.")])
            for try await event in stream {
                if case .text(let text) = event { reply += text }
            }
            testState = .success("Connexion réussie : \(settings.settings.modelDisplayName) a répondu.")
            Haptics.notify(.success)
        } catch {
            testState = .failure(error.localizedDescription)
            Haptics.notify(.error)
        }
    }
}

/// Shown on first launch.
struct OnboardingView: View {
    @EnvironmentObject private var settings: SettingsStore
    @Environment(\.dismiss) private var dismiss
    @State private var showSettings = false

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(spacing: 28) {
                    Image(systemName: "sparkle")
                        .font(.system(size: 54, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 104, height: 104)
                        .background(Theme.gradient, in: RoundedRectangle(cornerRadius: 28, style: .continuous))
                        .shadow(color: Theme.accent.opacity(0.35), radius: 22, y: 12)
                        .padding(.top, 44)

                    VStack(spacing: 8) {
                        Text("Bienvenue dans l'Atelier")
                            .font(.system(size: 28, weight: .heavy, design: .rounded))
                            .multilineTextAlignment(.center)
                        Text("Décris une application avec tes mots. Une IA l'écrit pour toi, et elle tourne aussitôt sur ton iPhone.")
                            .font(.body)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                    }

                    VStack(alignment: .leading, spacing: 20) {
                        feature("text.bubble.fill", "Tu décris, l'IA construit",
                                "Jeux, outils, suivis, carnets : des applications complètes, pas des maquettes.")
                        feature("arrow.triangle.2.circlepath", "Améliore sans fin",
                                "Demande des changements dans la discussion. Chaque version est conservée.")
                        feature("square.grid.2x2.fill", "Ta bibliothèque d'apps",
                                "Lance tes créations en plein écran, hors ligne, avec leurs données.")
                        feature("key.fill", "Ton propre moteur d'IA",
                                "L'Atelier utilise ta clé API (Claude ou service compatible). Aucune limite ajoutée.")
                    }
                    .padding(.horizontal, 4)
                }
                .padding(.horizontal, 28)
                .padding(.bottom, 24)
            }

            VStack(spacing: 10) {
                Button {
                    showSettings = true
                } label: {
                    Text("Configurer mon IA")
                        .font(.headline)
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                        .frame(height: 54)
                        .background(Theme.gradient, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                }
                .accessibilityIdentifier("onboardingConfigure")
                Button("Essayer d'abord la démo") {
                    settings.settings.provider = .demo
                    finish()
                }
                .font(.subheadline.weight(.semibold))
                .frame(height: 40)
                .accessibilityIdentifier("onboardingDemo")
            }
            .padding(.horizontal, 24)
            .padding(.bottom, 16)
        }
        .background(Theme.canvas.ignoresSafeArea())
        .interactiveDismissDisabled()
        .sheet(isPresented: $showSettings, onDismiss: finish) {
            SettingsView()
        }
    }

    private func feature(_ symbol: String, _ title: String, _ detail: String) -> some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: symbol)
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(Theme.accent)
                .frame(width: 40, height: 40)
                .background(Theme.accent.opacity(0.13), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.subheadline.weight(.semibold))
                Text(detail)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func finish() {
        settings.hasSeenOnboarding = true
        dismiss()
    }
}
