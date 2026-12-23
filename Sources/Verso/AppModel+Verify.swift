import Foundation
import TextCatalogKit

extension TextRow {
    /// Verify All leaves the lines that have something to correct, choose or review: they are ticked one by one.
    var isReadyToVerify: Bool { !value.isEmpty && !isVerified && problems.isEmpty }
}

/// Lines a person read and ticked. The marks stay in Verso's list; a String Catalog's "to review" goes away in its file.
extension AppModel {
    func setVerified(_ isOn: Bool, _ ids: [TextID]) {
        guard saveDraft() else { return }
        let rows = ids.compactMap(library.row).filter { !$0.value.isEmpty && $0.isVerified != isOn }
        let toReview = isOn ? rows.filter { $0.problems.contains(.review) && !$0.isReadOnly } : []
        if !toReview.isEmpty { save(toReview.map { TextChange(id: $0.id, value: $0.value, expected: $0.value) }, mark: .reviewed) }
        // As they are after that save: one that failed stays to review.
        let ready = isOn ? rows.compactMap { library.row($0.id) }.filter { !$0.problems.contains(.review) } : rows
        let hasSaved = ready.contains { row in toReview.contains { $0.id == row.id } }
        changeVerified(ready, to: isOn, joinsLast: hasSaved)
        if !ready.isEmpty { log.post(.info, isOn ? "Verified \(ready.count) texts" : "\(ready.count) texts are no longer verified", source: "Files") }
    }

    /// The selected texts that have a translation.
    var tickable: [TextRow] { selectedRows.filter { !$0.value.isEmpty } }
    var isSelectionVerified: Bool { !tickable.isEmpty && tickable.allSatisfy(\.isVerified) }

    func toggleVerified() {
        guard saveDraft() else { return }
        setVerified(!isSelectionVerified, tickable.map(\.id))
    }

    /// Saves what was typed, ticks it, and goes to the next text.
    func verifyAndNext() {
        guard let id = current?.id, !draft.isEmpty, saveDraft() else { return }
        setVerified(true, [id])
        move(by: 1)
    }

    func verifyAll() {
        guard saveDraft() else { return }
        setVerified(true, scopeRows.filter(\.isReadyToVerify).map(\.id))
    }
}
