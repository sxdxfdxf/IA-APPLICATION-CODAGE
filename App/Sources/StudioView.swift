import SwiftUI

/// The workshop of one app: the conversation with the AI, the live preview and the code.
struct StudioView: View {
    let projectID: UUID
    @EnvironmentObject private var appState: AppState
    @EnvironmentObject private var store: ProjectStore

    var body: some View {
        if let project = store.project(projectID) {
            StudioContent(project: project, engine: appState.engine(for: projectID))
        } else {
            ContentUnavailableView("Application introuvable", systemImage: "questionmark.square.dashed")
        }
    }
}

private struct StudioContent: View {
    enum Tab: String, CaseIterable, Identifiable {
        case chat = "Discussion"
        case preview = "Aperçu"
        case code = "Code"
        var id: String { rawValue }
    }

    let project: AppProject
    @ObservedObject var engine: GenerationEngine

    @EnvironmentObject private var appState: AppState
    @EnvironmentObject private var store: ProjectStore
    @EnvironmentObject private var settings: SettingsStore

    @State private var tab: Tab = .chat
    @State private var didChooseInitialTab = false
    @State private var draft = ""
    @State private var attachment: ImageAttachment?
    /// The version shown in the preview, loaded from disk once per version.
    @State private var loaded: LoadedApp?
    @State private var codeDraft = ""
    @State private var isEditingCode = false
    @State private var jsErrors: [String] = []
    @State private var reloadToken = 0
    @State private var showVersions = false
    @State private var showPlayer = false
    @State private var showSettings = false
    @State private var showRename = false
    @State private var renameText = ""
    @State private var confirmDelete = false
    @State private var shareItem: ShareItem?
    @State private var copied = false
    @FocusState private var composerFocused: Bool

    private struct LoadedApp: Equatable {
        let versionID: UUID
        let html: String
    }

    private var html: String? { loaded?.html }

    var body: some View {
        VStack(spacing: 0) {
            Picker("Vue", selection: $tab) {
                ForEach(Tab.allCases) { tab in
                    Text(tab.rawValue).tag(tab)
                }
            }
            .pickerStyle(.segmented)
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .accessibilityIdentifier("studioTabs")

            ZStack {
                // The preview stays mounted so the app keeps its state between tabs.
                previewLayer
                    .opacity(tab == .preview ? 1 : 0)
                    .allowsHitTesting(tab == .preview)
                    .accessibilityHidden(tab != .preview)
                if tab == .chat { chatLayer }
                if tab == .code { codeLayer }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            if !(tab == .code && isEditingCode) {
                composer
            }
        }
        .background(Theme.canvas.ignoresSafeArea())
        .navigationTitle(project.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { toolbar }
        .task(id: project.currentVersionID) {
            if let versionID = project.currentVersionID, let document = store.html(for: project.id, version: versionID) {
                loaded = LoadedApp(versionID: versionID, html: document)
            } else {
                loaded = nil
            }
            if !isEditingCode { codeDraft = html ?? "" }
            if !didChooseInitialTab {
                didChooseInitialTab = true
                if project.hasApp, !engine.isRunning { tab = .preview }
            }
        }
        .onChange(of: engine.deliveredVersionID) { _, _ in
            jsErrors = []
            withAnimation(.easeInOut(duration: 0.25)) { tab = .preview }
        }
        .sheet(isPresented: $showVersions) {
            VersionsSheet(project: project)
        }
        .sheet(isPresented: $showSettings) { SettingsView() }
        .sheet(item: $shareItem) { item in ShareSheet(items: [item.url]) }
        .fullScreenCover(isPresented: $showPlayer) {
            PlayerView(projectID: project.id, html: html ?? "",
                       contentKey: loaded?.versionID.uuidString ?? "")
        }
        .alert("Renommer l'application", isPresented: $showRename) {
            TextField("Nom", text: $renameText)
            Button("Annuler", role: .cancel) {}
            Button("Renommer") {
                let name = renameText.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !name.isEmpty else { return }
                store.update(project.id, touch: false) {
                    $0.name = name
                    $0.hasCustomName = true
                }
            }
        }
        .confirmationDialog("Supprimer « \(project.name) » ?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Supprimer définitivement", role: .destructive) {
                appState.deleteProject(project.id)
            }
            Button("Annuler", role: .cancel) {}
        } message: {
            Text("L'application, ses versions et la discussion seront effacées de cet appareil.")
        }
    }

    // MARK: - Toolbar

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        ToolbarItemGroup(placement: .topBarTrailing) {
            Button {
                showPlayer = true
            } label: {
                Image(systemName: "play.fill")
            }
            .disabled(html == nil)
            .accessibilityIdentifier("playButton")
            .accessibilityLabel("Lancer en plein écran")

            Menu {
                Button { showVersions = true } label: {
                    Label("Versions (\(project.versions.count))", systemImage: "clock.arrow.circlepath")
                }
                .disabled(project.versions.isEmpty)
                Button {
                    renameText = project.name
                    showRename = true
                } label: { Label("Renommer", systemImage: "pencil") }
                Button {
                    if let url = store.exportURL(for: project.id) { shareItem = ShareItem(url: url) }
                } label: { Label("Partager le fichier", systemImage: "square.and.arrow.up") }
                .disabled(html == nil)
                Button {
                    if let copy = store.duplicate(project.id) {
                        appState.path = [copy.id]
                    }
                } label: { Label("Dupliquer", systemImage: "plus.square.on.square") }
                .disabled(html == nil)
                Button { showSettings = true } label: { Label("Réglages de l'IA", systemImage: "cpu") }
                Divider()
                Button(role: .destructive) { confirmDelete = true } label: { Label("Supprimer", systemImage: "trash") }
            } label: {
                Image(systemName: "ellipsis.circle")
            }
            .accessibilityIdentifier("studioMenu")
        }
    }

    // MARK: - Discussion

    private var chatLayer: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 16) {
                    if project.messages.isEmpty, !engine.isRunning {
                        emptyChat
                    }
                    ForEach(project.messages) { message in
                        MessageRow(message: message,
                                   project: project,
                                   isLast: message.id == project.messages.last?.id,
                                   canRetry: !engine.isRunning,
                                   onOpenPreview: { tab = .preview },
                                   onRetry: { engine.retryLast() })
                    }
                    if engine.isRunning {
                        BuildCard(engine: engine)
                    }
                    Color.clear.frame(height: 1).id("bottom")
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
            }
            .defaultScrollAnchor(.bottom)
            .scrollDismissesKeyboard(.interactively)
            .onChange(of: project.messages.count) { _, _ in
                withAnimation(.easeOut(duration: 0.25)) { proxy.scrollTo("bottom", anchor: .bottom) }
            }
            .onChange(of: engine.liveLineCount) { _, _ in
                proxy.scrollTo("bottom", anchor: .bottom)
            }
            .onChange(of: engine.phase) { _, _ in
                proxy.scrollTo("bottom", anchor: .bottom)
            }
        }
    }

    private var emptyChat: some View {
        VStack(spacing: 10) {
            Image(systemName: "sparkles")
                .font(.system(size: 30))
                .foregroundStyle(Theme.gradient)
            Text("Décris ce que tu veux")
                .font(.headline)
            Text("Explique ton idée avec tes mots. L'IA écrit l'application, puis tu peux lui demander tous les changements que tu veux.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 60)
        .padding(.horizontal, 24)
    }

    // MARK: - Preview

    @ViewBuilder
    private var previewLayer: some View {
        if let loaded {
            AppWebView(projectID: project.id,
                       html: loaded.html,
                       contentKey: loaded.versionID.uuidString,
                       reloadToken: reloadToken,
                       onError: { message in
                           if !jsErrors.contains(message), jsErrors.count < 8 { jsErrors.append(message) }
                       })
                .overlay(alignment: .top) {
                    if !jsErrors.isEmpty, tab == .preview { errorBanner }
                }
                .overlay(alignment: .bottomTrailing) {
                    if tab == .preview {
                        Button {
                            jsErrors = []
                            reloadToken += 1
                        } label: {
                            Image(systemName: "arrow.clockwise")
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(.primary)
                                .frame(width: 38, height: 38)
                                .background(.regularMaterial, in: Circle())
                        }
                        .padding(12)
                        .accessibilityLabel("Relancer l'application")
                    }
                }
        } else if tab == .preview {
            VStack(spacing: 14) {
                if engine.isRunning {
                    BuildCard(engine: engine)
                        .padding(.horizontal, 16)
                } else {
                    Image(systemName: "iphone")
                        .font(.system(size: 40, weight: .light))
                        .foregroundStyle(.tertiary)
                    Text("L'aperçu apparaîtra ici")
                        .font(.headline)
                    Text("Décris ton application dans le champ ci-dessous pour lancer sa création.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 32)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private var errorBanner: some View {
        HStack(alignment: .center, spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(.orange)
            VStack(alignment: .leading, spacing: 2) {
                Text(jsErrors.count > 1 ? "\(jsErrors.count) erreurs détectées" : "Erreur détectée")
                    .font(.footnote.weight(.semibold))
                Text(jsErrors.first ?? "")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
            Spacer(minLength: 4)
            Button("Corriger") { fixErrors() }
                .font(.footnote.weight(.semibold))
                .buttonStyle(.borderedProminent)
                .buttonBorderShape(.capsule)
                .controlSize(.small)
                .disabled(engine.isRunning)
            Button {
                jsErrors = []
            } label: {
                Image(systemName: "xmark")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(.secondary)
                    .frame(width: 28, height: 28)
            }
            .accessibilityLabel("Ignorer")
        }
        .padding(.leading, 12)
        .padding(.trailing, 6)
        .padding(.vertical, 8)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .padding(.horizontal, 12)
        .padding(.top, 8)
        .transition(.move(edge: .top).combined(with: .opacity))
    }

    // MARK: - Code

    private var codeLayer: some View {
        VStack(spacing: 0) {
            if html == nil {
                VStack(spacing: 10) {
                    Image(systemName: "chevron.left.forwardslash.chevron.right")
                        .font(.system(size: 34, weight: .light))
                        .foregroundStyle(.tertiary)
                    Text("Le code apparaîtra ici")
                        .font(.headline)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                CodeEditor(text: $codeDraft, isEditable: isEditingCode)
                HStack(spacing: 12) {
                    Text("\(project.currentVersion?.lineCount ?? 0) lignes · \(ByteCountFormatter.string(fromByteCount: Int64(codeDraft.utf8.count), countStyle: .file))")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                    Spacer()
                    if isEditingCode {
                        Button("Annuler") {
                            codeDraft = html ?? ""
                            isEditingCode = false
                        }
                        Button("Enregistrer") { saveManualEdit() }
                            .fontWeight(.semibold)
                    } else {
                        Button {
                            UIPasteboard.general.string = codeDraft
                            Haptics.notify(.success)
                            copied = true
                            Task {
                                try? await Task.sleep(nanoseconds: 1_600_000_000)
                                copied = false
                            }
                        } label: {
                            Label(copied ? "Copié" : "Copier", systemImage: copied ? "checkmark" : "doc.on.doc")
                        }
                        Button {
                            isEditingCode = true
                        } label: {
                            Label("Modifier", systemImage: "pencil")
                        }
                        .disabled(engine.isRunning)
                    }
                }
                .font(.footnote)
                .padding(.horizontal, 16)
                .frame(height: 44)
                .background(.bar)
            }
        }
    }

    // MARK: - Composer

    private var composer: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let attachment {
                AttachmentChip(attachment: attachment) { self.attachment = nil }
            }
            HStack(alignment: .bottom, spacing: 6) {
                AttachmentPicker(attachment: $attachment)
                TextField(project.hasApp ? "Demande une modification…" : "Décris ton application…",
                          text: $draft, axis: .vertical)
                    .lineLimit(1...5)
                    .focused($composerFocused)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .background(Theme.card, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                    .accessibilityIdentifier("studioPrompt")
                if engine.isRunning {
                    Button {
                        engine.stop()
                    } label: {
                        Image(systemName: "stop.fill")
                            .font(.system(size: 15, weight: .bold))
                            .foregroundStyle(.white)
                            .frame(width: 40, height: 40)
                            .background(Color.primary.opacity(0.75), in: Circle())
                    }
                    .accessibilityIdentifier("stopButton")
                    .accessibilityLabel("Arrêter")
                } else {
                    SendButton(isEnabled: !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, action: submit)
                }
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(.bar)
    }

    // MARK: - Actions

    private func submit() {
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !engine.isRunning else { return }
        guard settings.isConfigured else {
            showSettings = true
            return
        }
        Haptics.impact(.medium)
        engine.send(text, imageJPEGBase64: attachment?.base64)
        draft = ""
        attachment = nil
        composerFocused = false
        if tab == .code { tab = .chat }
        if tab == .preview, html == nil { tab = .chat }
    }

    private func fixErrors() {
        guard settings.isConfigured else {
            showSettings = true
            return
        }
        let errors = jsErrors
        jsErrors = []
        engine.send(Prompts.fixErrors(errors))
        tab = .chat
    }

    private func saveManualEdit() {
        let edited = codeDraft
        isEditingCode = false
        guard edited != html else { return }
        store.addVersion(to: project.id, html: edited, label: "Modification manuelle du code", origin: .manual)
        Haptics.notify(.success)
    }
}

// MARK: - Messages

private struct MessageRow: View {
    let message: ChatMessage
    let project: AppProject
    let isLast: Bool
    let canRetry: Bool
    let onOpenPreview: () -> Void
    let onRetry: () -> Void

    var body: some View {
        switch (message.role, message.kind) {
        case (_, .notice):
            Text(message.text)
                .font(.footnote)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .center)
        case (_, .error):
            errorCard
        case (.user, _):
            userBubble
        case (.assistant, _):
            assistantBlock
        }
    }

    private var userBubble: some View {
        HStack {
            Spacer(minLength: 44)
            VStack(alignment: .leading, spacing: 6) {
                if message.hasImage {
                    Label("Image jointe", systemImage: "photo")
                        .font(.caption.weight(.medium))
                        .opacity(0.85)
                }
                Text(message.text)
                    .textSelection(.enabled)
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(Theme.gradient, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        }
    }

    private var assistantBlock: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "sparkle")
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: 28, height: 28)
                .background(Theme.gradient, in: Circle())
            VStack(alignment: .leading, spacing: 10) {
                Text(MessageFormatter.attributed(message.text))
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                if let versionID = message.versionID,
                   let version = project.versions.first(where: { $0.id == versionID }) {
                    versionChip(version)
                }
            }
            Spacer(minLength: 12)
        }
    }

    private func versionChip(_ version: AppVersion) -> some View {
        Button(action: onOpenPreview) {
            HStack(spacing: 12) {
                AppIconTile(emoji: project.emoji, colorHex: project.colorHex, size: 38)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Version \(version.number)")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.primary)
                    Text("\(version.lineCount) lignes · \(version.origin.title)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 8)
                Image(systemName: "play.circle.fill")
                    .font(.system(size: 26))
                    .foregroundStyle(Theme.accent)
            }
            .padding(10)
            .background(Theme.card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("versionChip")
    }

    private var errorCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("La création n'a pas abouti", systemImage: "exclamationmark.triangle.fill")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.red)
            Text(message.text)
                .font(.subheadline)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
            if isLast {
                Button(action: onRetry) {
                    Label("Réessayer", systemImage: "arrow.clockwise")
                        .font(.subheadline.weight(.semibold))
                }
                .buttonStyle(.borderedProminent)
                .buttonBorderShape(.capsule)
                .controlSize(.small)
                .disabled(!canRetry)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.red.opacity(0.09), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }
}

extension VersionOrigin {
    var title: String {
        switch self {
        case .generated: return "créée par l'IA"
        case .edited: return "modifiée par l'IA"
        case .manual: return "modifiée à la main"
        case .restored: return "restaurée"
        }
    }
}

/// Renders the light Markdown the AI uses in its explanations.
enum MessageFormatter {
    static func attributed(_ text: String) -> AttributedString {
        let prepared = text.components(separatedBy: "\n").map { line -> String in
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("#") {
                let title = trimmed.drop { $0 == "#" }.trimmingCharacters(in: .whitespaces)
                return title.isEmpty ? "" : "**\(title)**"
            }
            if trimmed.hasPrefix("- ") || trimmed.hasPrefix("* ") {
                return "•  " + String(trimmed.dropFirst(2))
            }
            return line
        }.joined(separator: "\n")
        let options = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        return (try? AttributedString(markdown: prepared, options: options)) ?? AttributedString(text)
    }
}

// MARK: - Live build display

/// Shows what the AI is doing while it works: its plan, then the code as it is written.
struct BuildCard: View {
    @ObservedObject var engine: GenerationEngine

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                Image(systemName: "sparkles")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(Theme.gradient)
                    .symbolEffect(.variableColor.iterative, options: .repeating)
                Text(engine.phaseLabel)
                    .font(.subheadline.weight(.semibold))
                Spacer()
                if let startedAt = engine.startedAt {
                    TimelineView(.periodic(from: startedAt, by: 1)) { context in
                        Text(Self.elapsed(from: startedAt, to: context.date))
                            .font(.footnote.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                }
            }

            if !engine.liveProse.isEmpty {
                Text(MessageFormatter.attributed(engine.liveProse))
                    .font(.subheadline)
                    .fixedSize(horizontal: false, vertical: true)
            } else if engine.phase == .thinking, !engine.liveThinking.isEmpty {
                Text(engine.liveThinking)
                    .font(.footnote)
                    .italic()
                    .foregroundStyle(.secondary)
                    .lineLimit(4)
            }

            if engine.liveLineCount > 0 {
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(Array(engine.liveCodeTail.enumerated()), id: \.offset) { _, line in
                        Text(line.isEmpty ? " " : line)
                            .font(.system(size: 10.5, design: .monospaced))
                            .foregroundStyle(Theme.codeText.opacity(0.85))
                            .lineLimit(1)
                            .truncationMode(.tail)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(12)
                .background(Theme.codeBackground, in: RoundedRectangle(cornerRadius: 12, style: .continuous))

                Text("\(engine.liveLineCount) lignes de code écrites")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .accessibilityIdentifier("buildCard")
    }

    private static func elapsed(from start: Date, to now: Date) -> String {
        let seconds = max(0, Int(now.timeIntervalSince(start)))
        return String(format: "%d:%02d", seconds / 60, seconds % 60)
    }
}

// MARK: - Versions

private struct VersionsSheet: View {
    let project: AppProject
    @EnvironmentObject private var store: ProjectStore
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                ForEach(liveProject.versions.reversed()) { version in
                    HStack(alignment: .center, spacing: 12) {
                        VStack(alignment: .leading, spacing: 4) {
                            HStack(spacing: 6) {
                                Text("Version \(version.number)")
                                    .font(.subheadline.weight(.semibold))
                                if version.id == liveProject.currentVersionID {
                                    Text("actuelle")
                                        .font(.caption2.weight(.bold))
                                        .foregroundStyle(.white)
                                        .padding(.horizontal, 7)
                                        .padding(.vertical, 2)
                                        .background(Theme.accent, in: Capsule())
                                }
                            }
                            Text(version.label)
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                                .lineLimit(2)
                            Text("\(version.createdAt.formatted(date: .abbreviated, time: .shortened)) · \(version.lineCount) lignes · \(version.origin.title)")
                                .font(.caption2)
                                .foregroundStyle(.tertiary)
                        }
                        Spacer(minLength: 8)
                        if version.id != liveProject.currentVersionID {
                            Button("Restaurer") {
                                store.restore(version: version.id, in: project.id)
                                Haptics.notify(.success)
                                dismiss()
                            }
                            .font(.footnote.weight(.semibold))
                            .buttonStyle(.bordered)
                            .buttonBorderShape(.capsule)
                        }
                    }
                    .padding(.vertical, 4)
                }
            }
            .navigationTitle("Versions")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("OK") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private var liveProject: AppProject {
        store.project(project.id) ?? project
    }
}

// MARK: - Full screen player

/// Runs an app edge to edge, like an installed app.
struct PlayerView: View {
    let projectID: UUID
    let html: String
    let contentKey: String
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ZStack(alignment: .topTrailing) {
            Color(uiColor: .systemBackground).ignoresSafeArea()
            AppWebView(projectID: projectID, html: html, contentKey: contentKey)
                .ignoresSafeArea()
            Button {
                dismiss()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 12, weight: .heavy))
                    .foregroundStyle(.white)
                    .frame(width: 30, height: 30)
                    .background(Color.black.opacity(0.42), in: Circle())
                    .overlay(Circle().strokeBorder(Color.white.opacity(0.25), lineWidth: 1))
            }
            .padding(.trailing, 12)
            .padding(.top, 2)
            .accessibilityIdentifier("closePlayer")
            .accessibilityLabel("Fermer l'application")
        }
    }
}
