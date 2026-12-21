import SwiftUI

@main
struct AtelierApp: App {
    @StateObject private var appState = AppState()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(appState)
                .environmentObject(appState.store)
                .environmentObject(appState.settings)
                .tint(Theme.accent)
        }
    }
}

/// Shared state: the library, the settings, and one generation engine per
/// project so a creation keeps running while the user browses elsewhere.
@MainActor
final class AppState: ObservableObject {
    static let isUITest = ProcessInfo.processInfo.arguments.contains("-uiTestMode")

    let store: ProjectStore
    let settings: SettingsStore
    @Published var path: [UUID] = []

    private var engines: [UUID: GenerationEngine] = [:]

    init() {
        store = ProjectStore(uiTestMode: Self.isUITest)
        settings = SettingsStore(uiTestMode: Self.isUITest)
        DemoProvider.fast = Self.isUITest
    }

    func engine(for projectID: UUID) -> GenerationEngine {
        if let engine = engines[projectID] { return engine }
        let engine = GenerationEngine(projectID: projectID, store: store, settingsStore: settings)
        engines[projectID] = engine
        return engine
    }

    /// Creates a project from a first request and opens its studio.
    func startProject(prompt: String, attachment: ImageAttachment?) {
        let project = store.create(name: "Nouvelle application")
        engine(for: project.id).send(prompt, imageJPEGBase64: attachment?.base64)
        path.append(project.id)
    }

    func deleteProject(_ id: UUID) {
        engines[id]?.stop()
        engines[id] = nil
        path.removeAll { $0 == id }
        store.delete(id)
    }
}

struct RootView: View {
    @EnvironmentObject private var appState: AppState
    @EnvironmentObject private var settings: SettingsStore
    @State private var showOnboarding = false

    var body: some View {
        NavigationStack(path: $appState.path) {
            HomeView()
                .navigationDestination(for: UUID.self) { id in
                    StudioView(projectID: id)
                }
        }
        .sheet(isPresented: $showOnboarding) {
            OnboardingView()
        }
        .onAppear {
            if !settings.hasSeenOnboarding { showOnboarding = true }
        }
    }
}
