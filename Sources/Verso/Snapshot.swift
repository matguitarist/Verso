import AppKit
import AppTestKit
import SwiftUI
import TextCatalogKit

/// What a sheet shows in a snapshot.
enum SnapshotSamples {
    static var replacement: Replacement?
}

/// Screenshot mode (tools/snap.sh): every page, state and Settings tab in light and dark.
/// APP_SNAPSHOT_PAGES=texts,suggestions,punctuation,several,project,log,empty,replace,settings limits them.
enum Snapshot {
    static func runIfRequested(model: AppModel, openSettings: OpenSettingsAction) {
        guard let run = SnapshotRun.requested(layoutData: { GridProbes.shared.layoutData(window: $0) }) else { return }
        Task {
            await run.start()
            await run.shootPages(["texts", "suggestions", "punctuation", "several", "project", "log", "empty"]) { name in
                model.sidebar = .all
                model.filter = .all
                model.select([])
                model.search = ""
                switch name {
                case "suggestions": select("ASK_SAVE", model)
                case "punctuation":
                    model.filter = .punctuation
                    select("Delete “%@”? This can’t be undone.", model)
                case "several":
                    model.filter = .versions
                    select("MENU_DONE", model)
                case "project":
                    model.sidebar = model.projects.first.map { .project($0.path) }
                    select("Choose a berth for %@", model)
                case "log": model.sidebar = .log
                case "empty": model.search = "zzz"
                default: break
                }
            }
            model.search = ""
            model.sidebar = .all
            await run.shoot("replace", window: { WindowShot.mainWindow()?.attachedSheet }, show: {
                SnapshotSamples.replacement = Replacement(find: "Ouvrir", with: "Afficher")
                model.showReplace = true
            }, hide: { model.showReplace = false })
            await run.shootSettings(tabs: SettingsTab.allCases.map(\.rawValue), open: { openSettings() },
                                    select: { tab in if let tab = SettingsTab(rawValue: tab) { model.settingsTab = tab } })
            run.finish()
        }
    }

    private static func select(_ key: String, _ model: AppModel) {
        if let row = model.library.rows.first(where: { $0.id.key == key }) { model.select([row.id]) }
    }
}
