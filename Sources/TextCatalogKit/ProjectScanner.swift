import Foundation

/// Finds text files in a project's folder.
public enum ProjectScanner {
    public struct Found: Sendable, Equatable {
        public let url: URL
        /// The script that writes this file, when one does: it must be edited there instead.
        public let generator: String?
    }

    /// Folders a build or a package manager makes.
    static let skipped: Set<String> = ["build", "Build", "DerivedData", "node_modules", "checkouts", "SourcePackages", "Pods", "Carthage",
                                       "dist", "target", "venv", "vendor", "bin", "obj", "site-packages"]

    public static func files(in folder: URL) -> [Found] {
        var urls: [URL] = []
        walk(folder) { url in
            switch url.pathExtension.lowercased() {
            case "xcstrings": urls.append(url)
            case "csv":
                guard let handle = try? FileHandle(forReadingFrom: url), let head = try? handle.read(upToCount: 8192) else { return }
                try? handle.close()
                if CSVLayout.looksRight([UInt8](head)) { urls.append(url) }
            default: return
            }
        }
        let scripts = generators(in: folder)
        return urls.sorted { $0.path < $1.path }.map { url in
            let path = url.pathComponents.suffix(2)
            let script = scripts.first { $0.text.contains(url.lastPathComponent) && path.allSatisfy($0.text.contains) }
            return Found(url: url, generator: script?.name)
        }
    }

    /// The folder itself when it is a project, or each project inside when it only holds some (a Developer folder).
    public static func projects(in folder: URL) -> [URL] {
        if isRepository(folder) || !files(directlyIn: folder).isEmpty { return [folder] }
        var found: [URL] = []
        func search(_ url: URL, depth: Int) {
            for child in folders(in: url) where !skipped.contains(child.lastPathComponent) {
                if isRepository(child) {
                    if !files(in: child).isEmpty { found.append(child) }
                } else if depth < 3 {
                    search(child, depth: depth + 1)
                }
            }
        }
        search(folder, depth: 0)
        if found.isEmpty, !files(in: folder).isEmpty { return [folder] }
        return found.sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
    }

    private static func isRepository(_ url: URL) -> Bool { FileManager.default.fileExists(atPath: url.appending(path: ".git").path) }

    private static func contents(_ url: URL) -> [URL] {
        (try? FileManager.default.contentsOfDirectory(at: url, includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey], options: .skipsHiddenFiles)) ?? []
    }

    private static func isFolder(_ url: URL) -> Bool {
        let values = try? url.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
        return values?.isDirectory == true && values?.isSymbolicLink != true
    }

    private static func folders(in url: URL) -> [URL] { contents(url).filter(isFolder) }

    private static func files(directlyIn url: URL) -> [URL] { contents(url).filter { $0.pathExtension == "xcstrings" } }

    private static func walk(_ folder: URL, visit: (URL) -> Void) {
        for url in contents(folder) {
            if isFolder(url) {
                if !skipped.contains(url.lastPathComponent), !["app", "bundle", "framework"].contains(url.pathExtension) { walk(url, visit: visit) }
            } else {
                visit(url)
            }
        }
    }

    private static func generators(in folder: URL) -> [(name: String, text: String)] {
        contents(folder.appending(path: "tools")).filter { $0.lastPathComponent.hasPrefix("gen") }.compactMap { url in
            (try? String(contentsOf: url, encoding: .utf8)).map { ("tools/" + url.lastPathComponent, $0) }
        }
    }
}
