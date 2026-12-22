import SwiftUI
import TextCatalogKit

/// Where the code uses the text being edited, looked for once the person stays on it.
@Observable
final class CodeUses {
    enum State: Equatable {
        /// Nothing to look for, or not looked for yet.
        case none
        case found([CodeUse])
    }

    private(set) var state = State.none
    private var shown: TextID?
    private var task: Task<Void, Never>?

    func show(_ row: TextRow?, in record: FileRecord?) {
        guard row?.id != shown else { return }
        shown = row?.id
        task?.cancel()
        state = .none
        // macOS reads the texts of Info.plist, and a Godot resource is where its own words are used.
        guard let row, let record, record.file.format != .godotResource, !record.url.lastPathComponent.hasPrefix("InfoPlist") else { return }
        task = Task {
            try? await Task.sleep(for: .milliseconds(200))
            if Task.isCancelled { return }
            let uses = await Self.search(row, in: record)
            if !Task.isCancelled { state = .found(uses) }
        }
    }

    /// Looks again: the code may have changed.
    func forget() { shown = nil }

    @concurrent private static func search(_ row: TextRow, in record: FileRecord) async -> [CodeUse] { find(row, in: record) }

    nonisolated static func find(_ row: TextRow, in record: FileRecord) -> [CodeUse] {
        CodeSearch.uses(of: row.id.key, format: record.file.format, in: record.project.url, except: record.file.urls(at: record.url), limit: 20)
    }

    /// Xcode opens Swift at the line; the other files open in their own app.
    static func open(_ use: CodeUse) {
        if use.file.pathExtension == "swift" {
            let xed = Process()
            xed.executableURL = URL(filePath: "/usr/bin/xed")
            xed.arguments = ["--line", String(use.line), use.file.path]
            if (try? xed.run()) != nil { return }
        }
        NSWorkspace.shared.open(use.file)
    }
}

struct CodeUsesSection: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        if case .found(let uses) = model.codeUses.state {
            VStack(alignment: .leading, spacing: Space.sm) {
                Text("Used in the Code").font(.headline)
                if uses.isEmpty {
                    Text("Not found as it is written. The code may put its key together, or no longer use it.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                ForEach(uses) { use in
                    Button { CodeUses.open(use) } label: {
                        VStack(alignment: .leading, spacing: Space.xs) {
                            Text(verbatim: "\(use.file.lastPathComponent):\(use.line)")
                            Text(verbatim: use.text)
                                .font(.caption.monospaced())
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                                .truncationMode(.tail)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help(use.file.path)
                }
            }
        }
    }
}
