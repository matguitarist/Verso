import Foundation

/// verso://project?path=<folder>: another app of mine, like Slipway, shows a project's texts here.
nonisolated enum ProjectLink {
    /// The folder a link names, or nil when it isn't one of these links.
    static func folder(in url: URL) -> URL? {
        guard url.scheme?.lowercased() == "verso", url.host()?.lowercased() == "project",
              let path = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first(where: { $0.name == "path" })?.value,
              path.hasPrefix("/") else { return nil }
        return URL(filePath: path, directoryHint: .isDirectory).standardizedFileURL
    }
}

extension AppModel {
    /// Shows the project's texts. Any web page can open a link, so a project that isn't in the list is only
    /// added once the person says so.
    func open(link url: URL) {
        guard let folder = ProjectLink.folder(in: url) else { return }
        if let project = project(at: Self.realPath(folder)) {
            search = ""
            sidebar = .project(project.path)
        } else if (try? folder.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true {
            folderToAdd = folder
        } else {
            notice = String(localized: "That project’s folder isn’t on this Mac.")
        }
    }

    /// The project in that folder, or the first one inside it, or the one it's part of.
    private func project(at path: String) -> Project? {
        projects.first { $0.path == path } ?? projects.first { $0.path.hasPrefix(path + "/") } ?? projects.first { path.hasPrefix($0.path + "/") }
    }
}
