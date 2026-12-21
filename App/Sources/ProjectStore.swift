import Foundation
import SwiftUI

/// The library of generated apps, persisted as one folder per project:
/// `project.json` plus one HTML file per version.
@MainActor
final class ProjectStore: ObservableObject {
    @Published private(set) var projects: [AppProject] = []

    private let root: URL
    private let fileManager = FileManager.default
    private static let maxVersions = 40

    init(uiTestMode: Bool) {
        let files = FileManager.default
        if uiTestMode {
            let directory = files.temporaryDirectory.appendingPathComponent("AtelierUITests", isDirectory: true)
            try? files.removeItem(at: directory)
            root = directory
        } else {
            root = files.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
                .appendingPathComponent("Atelier/Projects", isDirectory: true)
        }
        try? files.createDirectory(at: root, withIntermediateDirectories: true)
        load()
    }

    // MARK: - Reading

    var sortedProjects: [AppProject] {
        projects.sorted { lhs, rhs in
            if lhs.isFavorite != rhs.isFavorite { return lhs.isFavorite }
            return lhs.updatedAt > rhs.updatedAt
        }
    }

    func project(_ id: UUID) -> AppProject? {
        projects.first { $0.id == id }
    }

    func html(for projectID: UUID, version: UUID? = nil) -> String? {
        guard let project = project(projectID), let versionID = version ?? project.currentVersionID else { return nil }
        return try? String(contentsOf: versionURL(projectID, versionID), encoding: .utf8)
    }

    var totalUsage: TokenUsage {
        projects.reduce(TokenUsage()) { $0 + $1.totalUsage }
    }

    // MARK: - Writing

    @discardableResult
    func create(name: String) -> AppProject {
        let project = AppProject(name: name)
        projects.append(project)
        save(project)
        return project
    }

    func update(_ id: UUID, touch: Bool = true, _ change: (inout AppProject) -> Void) {
        guard let index = projects.firstIndex(where: { $0.id == id }) else { return }
        var project = projects[index]
        change(&project)
        if touch { project.updatedAt = Date() }
        projects[index] = project
        save(project)
    }

    func delete(_ id: UUID) {
        projects.removeAll { $0.id == id }
        try? fileManager.removeItem(at: folder(id))
    }

    @discardableResult
    func duplicate(_ id: UUID) -> AppProject? {
        guard let source = project(id) else { return nil }
        var copy = AppProject(name: source.name + " (copie)")
        copy.hasCustomName = true
        copy.emoji = source.emoji
        copy.colorHex = source.colorHex
        copy.summary = source.summary
        projects.append(copy)
        save(copy)
        if let html = html(for: id) {
            addVersion(to: copy.id, html: html, label: "Copie de « \(source.name) »", origin: .manual)
        }
        return project(copy.id)
    }

    /// Stores a new version of the app and makes it current.
    @discardableResult
    func addVersion(to id: UUID, html: String, label: String, origin: VersionOrigin) -> AppVersion? {
        guard let project = project(id) else { return nil }
        let version = AppVersion(number: project.nextVersionNumber,
                                 label: label,
                                 origin: origin,
                                 byteCount: html.utf8.count,
                                 lineCount: html.split(separator: "\n", omittingEmptySubsequences: false).count)
        do {
            try fileManager.createDirectory(at: versionsFolder(id), withIntermediateDirectories: true)
            try html.write(to: versionURL(id, version.id), atomically: true, encoding: .utf8)
        } catch {
            return nil
        }
        let meta = HTMLMeta.extract(from: html)
        update(id) { project in
            project.versions.append(version)
            project.currentVersionID = version.id
            if let title = meta.title, !project.hasCustomName { project.name = title }
            if let emoji = meta.emoji { project.emoji = emoji }
            if let color = meta.themeColor { project.colorHex = color }
            if let description = meta.description { project.summary = description }
            // Keep the folder bounded: drop the oldest versions beyond the limit.
            while project.versions.count > Self.maxVersions, let oldest = project.versions.first {
                project.versions.removeFirst()
                try? self.fileManager.removeItem(at: self.versionURL(id, oldest.id))
            }
        }
        return version
    }

    /// Makes an earlier version current again by storing it as a new version.
    func restore(version versionID: UUID, in id: UUID) {
        guard let project = project(id),
              let version = project.versions.first(where: { $0.id == versionID }),
              let html = html(for: id, version: versionID) else { return }
        addVersion(to: id, html: html, label: "Retour à la version \(version.number)", origin: .restored)
    }

    /// Writes the current app to a shareable `.html` file.
    func exportURL(for id: UUID) -> URL? {
        guard let project = project(id), let html = html(for: id) else { return nil }
        let safeName = project.name
            .components(separatedBy: CharacterSet(charactersIn: "/\\:?%*|\"<>"))
            .joined(separator: " ")
            .trimmingCharacters(in: .whitespaces)
        let directory = fileManager.temporaryDirectory.appendingPathComponent("AtelierExport", isDirectory: true)
        try? fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
        let url = directory.appendingPathComponent((safeName.isEmpty ? "Application" : safeName) + ".html")
        do {
            try html.write(to: url, atomically: true, encoding: .utf8)
            return url
        } catch {
            return nil
        }
    }

    // MARK: - Disk

    private func folder(_ id: UUID) -> URL {
        root.appendingPathComponent(id.uuidString, isDirectory: true)
    }

    private func versionsFolder(_ id: UUID) -> URL {
        folder(id).appendingPathComponent("versions", isDirectory: true)
    }

    private func versionURL(_ id: UUID, _ version: UUID) -> URL {
        versionsFolder(id).appendingPathComponent(version.uuidString + ".html")
    }

    private func save(_ project: AppProject) {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        do {
            try fileManager.createDirectory(at: folder(project.id), withIntermediateDirectories: true)
            let data = try encoder.encode(project)
            try data.write(to: folder(project.id).appendingPathComponent("project.json"), options: .atomic)
        } catch {
            // The in-memory copy stays authoritative for this session.
        }
    }

    private func load() {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let folders = (try? fileManager.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)) ?? []
        projects = folders.compactMap { folder in
            guard let data = try? Data(contentsOf: folder.appendingPathComponent("project.json")) else { return nil }
            return try? decoder.decode(AppProject.self, from: data)
        }
    }
}
