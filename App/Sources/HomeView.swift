import SwiftUI

struct HomeView: View {
    @EnvironmentObject private var appState: AppState
    @EnvironmentObject private var store: ProjectStore
    @EnvironmentObject private var settings: SettingsStore

    @State private var prompt = ""
    @State private var attachment: ImageAttachment?
    @State private var search = ""
    @State private var showSettings = false
    @State private var playing: AppProject?
    @State private var renaming: AppProject?
    @State private var renameText = ""
    @State private var pendingDelete: AppProject?
    @State private var shareItem: ShareItem?
    @FocusState private var promptFocused: Bool

    private var filteredProjects: [AppProject] {
        let query = search.trimmingCharacters(in: .whitespaces).lowercased()
        guard !query.isEmpty else { return store.sortedProjects }
        return store.sortedProjects.filter {
            $0.name.lowercased().contains(query) || $0.summary.lowercased().contains(query)
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 26) {
                header
                composer
                ideas
                library
            }
            .padding(.horizontal, 20)
            .padding(.top, 8)
            .padding(.bottom, 48)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(Theme.canvas.ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
        .sheet(isPresented: $showSettings) { SettingsView() }
        .sheet(item: $shareItem) { item in ShareSheet(items: [item.url]) }
        .fullScreenCover(item: $playing) { project in
            PlayerView(projectID: project.id,
                       html: store.html(for: project.id) ?? "",
                       contentKey: project.currentVersionID?.uuidString ?? "")
        }
        .alert("Renommer l'application", isPresented: renameBinding) {
            TextField("Nom", text: $renameText)
            Button("Annuler", role: .cancel) {}
            Button("Renommer") { applyRename() }
        }
        .confirmationDialog("Supprimer « \(pendingDelete?.name ?? "") » ?",
                            isPresented: deleteBinding, titleVisibility: .visible) {
            Button("Supprimer définitivement", role: .destructive) {
                if let project = pendingDelete { appState.deleteProject(project.id) }
                pendingDelete = nil
            }
            Button("Annuler", role: .cancel) { pendingDelete = nil }
        } message: {
            Text("L'application, ses versions et la discussion seront effacées de cet appareil.")
        }
    }

    // MARK: - Sections

    private var header: some View {
        HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 8) {
                    Image(systemName: "sparkle")
                        .font(.system(size: 24, weight: .bold))
                        .foregroundStyle(Theme.gradient)
                    Text("Atelier IA")
                        .font(.system(size: 32, weight: .heavy, design: .rounded))
                }
                Text("Décris une idée. Obtiens une application.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button {
                showSettings = true
            } label: {
                Image(systemName: "gearshape.fill")
                    .font(.system(size: 18, weight: .medium))
                    .foregroundStyle(.secondary)
                    .frame(width: 44, height: 44)
                    .background(Theme.card, in: Circle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("settingsButton")
            .accessibilityLabel("Réglages")
        }
    }

    private var composer: some View {
        VStack(alignment: .leading, spacing: 12) {
            TextField("Quelle application veux-tu créer ?", text: $prompt, axis: .vertical)
                .lineLimit(3...9)
                .font(.body)
                .focused($promptFocused)
                .accessibilityIdentifier("homePrompt")

            if let attachment {
                AttachmentChip(attachment: attachment) { self.attachment = nil }
            }

            HStack(spacing: 8) {
                AttachmentPicker(attachment: $attachment)
                Button {
                    showSettings = true
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: settings.isConfigured ? "cpu" : "exclamationmark.triangle.fill")
                        Text(settings.isConfigured ? settings.settings.modelDisplayName : "Configurer l'IA")
                            .lineLimit(1)
                    }
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(settings.isConfigured ? Color.secondary : Theme.accent)
                    .padding(.horizontal, 12)
                    .frame(height: 34)
                    .background(Color(uiColor: .tertiarySystemFill), in: Capsule())
                }
                .accessibilityIdentifier("modelChip")
                Spacer(minLength: 0)
                SendButton(isEnabled: canSubmit, size: 44, action: submit)
            }
        }
        .padding(16)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 26, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 26, style: .continuous)
                .strokeBorder(Theme.gradient.opacity(promptFocused ? 0.9 : 0.35), lineWidth: 1.5)
        )
        .shadow(color: Color.black.opacity(0.06), radius: 18, y: 8)
        .animation(.easeOut(duration: 0.2), value: promptFocused)
    }

    private var ideas: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Idées pour démarrer")
                .font(.headline)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(IdeaCatalog.all) { idea in
                        Button {
                            Haptics.selection()
                            prompt = idea.prompt
                            promptFocused = true
                        } label: {
                            HStack(spacing: 8) {
                                Text(idea.emoji)
                                Text(idea.title)
                                    .font(.subheadline.weight(.medium))
                                    .foregroundStyle(.primary)
                            }
                            .padding(.horizontal, 14)
                            .frame(height: 42)
                            .background(Theme.card, in: Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 20)
            }
            .padding(.horizontal, -20)
        }
    }

    @ViewBuilder
    private var library: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline) {
                Text("Mes applications")
                    .font(.headline)
                if !store.projects.isEmpty {
                    Text("\(store.projects.count)")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.secondary)
                }
                Spacer()
            }

            if store.projects.count > 5 {
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                    TextField("Rechercher", text: $search)
                        .autocorrectionDisabled()
                    if !search.isEmpty {
                        Button { search = "" } label: {
                            Image(systemName: "xmark.circle.fill").foregroundStyle(.tertiary)
                        }
                    }
                }
                .padding(.horizontal, 12)
                .frame(height: 40)
                .background(Theme.card, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            }

            if store.projects.isEmpty {
                emptyLibrary
            } else if filteredProjects.isEmpty {
                Text("Aucune application ne correspond à « \(search) ».")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .center)
                    .padding(.vertical, 24)
            } else {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 156), spacing: 14)], spacing: 14) {
                    ForEach(filteredProjects) { project in
                        ProjectCard(project: project,
                                    engine: appState.engine(for: project.id),
                                    onOpen: { appState.path.append(project.id) },
                                    onPlay: { playing = project })
                            .contextMenu { menu(for: project) }
                    }
                }
            }
        }
    }

    private var emptyLibrary: some View {
        VStack(spacing: 10) {
            Image(systemName: "square.grid.2x2")
                .font(.system(size: 30, weight: .light))
                .foregroundStyle(.tertiary)
            Text("Ta bibliothèque est vide")
                .font(.subheadline.weight(.semibold))
            Text("Les applications que tu crées apparaissent ici, prêtes à être lancées ou améliorées.")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 32)
        .padding(.horizontal, 24)
        .background(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .strokeBorder(Color.secondary.opacity(0.25), style: StrokeStyle(lineWidth: 1.5, dash: [6, 6]))
        )
    }

    @ViewBuilder
    private func menu(for project: AppProject) -> some View {
        Button { appState.path.append(project.id) } label: { Label("Ouvrir l'atelier", systemImage: "hammer") }
        if project.hasApp {
            Button { playing = project } label: { Label("Lancer", systemImage: "play") }
        }
        Button {
            store.update(project.id, touch: false) { $0.isFavorite.toggle() }
        } label: {
            Label(project.isFavorite ? "Retirer des favoris" : "Ajouter aux favoris",
                  systemImage: project.isFavorite ? "star.slash" : "star")
        }
        Button {
            renameText = project.name
            renaming = project
        } label: { Label("Renommer", systemImage: "pencil") }
        if project.hasApp {
            Button { store.duplicate(project.id) } label: { Label("Dupliquer", systemImage: "plus.square.on.square") }
            Button {
                if let url = store.exportURL(for: project.id) { shareItem = ShareItem(url: url) }
            } label: { Label("Partager le fichier", systemImage: "square.and.arrow.up") }
        }
        Divider()
        Button(role: .destructive) { pendingDelete = project } label: { Label("Supprimer", systemImage: "trash") }
    }

    // MARK: - Actions

    private var canSubmit: Bool {
        !prompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private func submit() {
        let text = prompt.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        guard settings.isConfigured else {
            showSettings = true
            return
        }
        promptFocused = false
        Haptics.impact(.medium)
        appState.startProject(prompt: text, attachment: attachment)
        prompt = ""
        attachment = nil
    }

    private var renameBinding: Binding<Bool> {
        Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } })
    }

    private var deleteBinding: Binding<Bool> {
        Binding(get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } })
    }

    private func applyRename() {
        let name = renameText.trimmingCharacters(in: .whitespacesAndNewlines)
        if let project = renaming, !name.isEmpty {
            store.update(project.id, touch: false) {
                $0.name = name
                $0.hasCustomName = true
            }
        }
        renaming = nil
    }
}

struct ShareItem: Identifiable {
    let id = UUID()
    let url: URL
}

/// One app in the library grid.
struct ProjectCard: View {
    let project: AppProject
    @ObservedObject var engine: GenerationEngine
    let onOpen: () -> Void
    let onPlay: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top) {
                AppIconTile(emoji: project.emoji, colorHex: project.colorHex, size: 56)
                Spacer()
                if engine.isRunning {
                    ProgressView()
                        .frame(width: 38, height: 38)
                } else if project.hasApp {
                    Button(action: onPlay) {
                        Image(systemName: "play.fill")
                            .font(.system(size: 14, weight: .bold))
                            .foregroundStyle(Theme.accent)
                            .frame(width: 38, height: 38)
                            .background(Theme.accent.opacity(0.14), in: Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Lancer \(project.name)")
                }
            }
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 4) {
                    Text(project.name)
                        .font(.headline)
                        .lineLimit(1)
                    if project.isFavorite {
                        Image(systemName: "star.fill")
                            .font(.caption2)
                            .foregroundStyle(.yellow)
                    }
                }
                Text(subtitle)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .lineLimit(2, reservesSpace: true)
            }
            Text(project.updatedAt, format: .relative(presentation: .named))
                .font(.caption2)
                .foregroundStyle(.tertiary)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .contentShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        .onTapGesture(perform: onOpen)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("projectCard")
    }

    private var subtitle: String {
        if engine.isRunning { return engine.phaseLabel }
        if !project.summary.isEmpty { return project.summary }
        return project.hasApp ? "Application prête" : "Aucune version pour l'instant"
    }
}
