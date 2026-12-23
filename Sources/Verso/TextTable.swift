import AppKit
import SwiftUI

/// The list of texts. AppKit's table, because it stays quick with twenty thousand lines.
struct TextTable: NSViewRepresentable {
    let model: AppModel

    func makeCoordinator() -> Coordinator { Coordinator(model: model) }

    func makeNSView(context: Context) -> NSScrollView {
        let table = KeyTable()
        table.style = .inset
        table.rowHeight = 28
        table.usesAlternatingRowBackgroundColors = true
        table.allowsMultipleSelection = true
        table.allowsColumnReordering = false
        table.columnAutoresizingStyle = .uniformColumnAutoresizingStyle
        table.autosaveName = "texts-2"  // a new name when the columns change: the saved order has no place for a new one
        for column in Coordinator.Column.allCases {
            let item = NSTableColumn(identifier: .init(column.rawValue))
            item.title = column.title(language: model.language)
            item.width = column.width
            item.minWidth = column.isNarrow ? 24 : 80
            if column.isNarrow { item.maxWidth = 24; item.resizingMask = [] }
            if column == .verified { item.headerToolTip = TextFilter.verifiedTitle }
            table.addTableColumn(item)
        }
        table.autosaveTableColumns = true
        table.dataSource = context.coordinator
        table.delegate = context.coordinator
        table.target = context.coordinator
        table.doubleAction = #selector(Coordinator.edit)
        table.onReturn = { [model] in model.focusEditor() }
        table.setAccessibilityLabel(String(localized: "Texts"))
        let menu = NSMenu()
        menu.delegate = context.coordinator
        table.menu = menu
        let scroll = NSScrollView()
        scroll.documentView = table
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.contentView.postsFrameChangedNotifications = true
        NotificationCenter.default.addObserver(context.coordinator, selector: #selector(Coordinator.fitColumns), name: NSView.frameDidChangeNotification, object: scroll.contentView)
        context.coordinator.table = table
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        context.coordinator.update(revision: model.revision, selection: model.selection, focus: model.tableFocus)
    }

    final class KeyTable: NSTableView {
        var onReturn: () -> Void = {}

        override func keyDown(with event: NSEvent) {
            if event.charactersIgnoringModifiers == "\r", event.modifierFlags.isDisjoint(with: [.command, .option, .control]) { onReturn() } else { super.keyDown(with: event) }
        }
    }

    final class Coordinator: NSObject, NSTableViewDataSource, NSTableViewDelegate, NSMenuDelegate {
        enum Column: String, CaseIterable {
            case verified, problem, key, english, translation, project

            var isNarrow: Bool { self == .verified || self == .problem }

            func title(language: String) -> String {
                switch self {
                case .verified, .problem: ""
                case .key: String(localized: "Key")
                case .english: String(localized: "English")
                case .translation: AppModel.name(of: language)
                case .project: String(localized: "Project")
                }
            }

            var width: CGFloat {
                switch self {
                case .verified, .problem: 24
                case .key: 140
                case .english, .translation: 260
                case .project: 110
                }
            }
        }

        let model: AppModel
        weak var table: KeyTable?
        private var revision = -1
        private var focus = 0
        private var isUpdating = false

        init(model: AppModel) { self.model = model }

        func update(revision: Int, selection: Set<TextID>, focus: Int) {
            guard let table else { return }
            isUpdating = true
            defer { isUpdating = false }
            if revision != self.revision {
                self.revision = revision
                table.reloadData()
                table.tableColumn(withIdentifier: .init(Column.translation.rawValue))?.title = Column.translation.title(language: model.language)
                let project = table.tableColumn(withIdentifier: .init(Column.project.rawValue))
                if project?.isHidden == model.showsProjects {
                    project?.isHidden = !model.showsProjects
                    fitColumns()
                }
            }
            let shown = IndexSet(table.selectedRowIndexes)
            if Set(shown.compactMap(id)) != selection || shown.count != selection.count {
                let wanted = selection.isEmpty ? IndexSet() : IndexSet(model.visible.indices.filter { selection.contains(model.library.rows[model.visible[$0]].id) })
                table.selectRowIndexes(wanted, byExtendingSelection: false)
                if wanted.count == 1, let first = wanted.first { table.scrollRowToVisible(first) }
            }
            if focus != self.focus {
                self.focus = focus
                table.window?.makeFirstResponder(table)
            }
        }

        /// The columns share the width there is, so the last one is never out of sight.
        @objc func fitColumns() { table?.sizeToFit() }

        private func id(_ line: Int) -> TextID? { row(line)?.id }

        private func row(_ line: Int) -> TextRow? {
            guard model.visible.indices.contains(line), model.library.rows.indices.contains(model.visible[line]) else { return nil }
            return model.library.rows[model.visible[line]]
        }

        func numberOfRows(in tableView: NSTableView) -> Int { model.visible.count }

        func tableViewSelectionDidChange(_ notification: Notification) {
            guard !isUpdating, let table else { return }
            model.select(Set(table.selectedRowIndexes.compactMap(id)))
        }

        @objc func edit() { if (table?.clickedRow ?? -1) >= 0 { model.focusEditor() } }

        func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row line: Int) -> NSView? {
            guard let tableColumn, let column = Column(rawValue: tableColumn.identifier.rawValue), let row = row(line) else { return nil }
            if column == .problem {
                let cell = tableView.makeView(withIdentifier: tableColumn.identifier, owner: nil) as? IconCell ?? IconCell(tableColumn.identifier)
                cell.show(row.problems)
                return cell
            }
            if column == .verified {
                let cell = tableView.makeView(withIdentifier: tableColumn.identifier, owner: nil) as? CheckCell ?? CheckCell(tableColumn.identifier, target: self, action: #selector(tick))
                cell.show(row)
                return cell
            }
            let cell = tableView.makeView(withIdentifier: tableColumn.identifier, owner: nil) as? LabelCell ?? LabelCell(tableColumn.identifier)
            switch column {
            case .key: cell.show(row.variationName.isEmpty ? row.id.key : row.id.key + " · " + row.variationName, color: .secondaryLabelColor)
            case .english: cell.show(row.english)
            case .translation: row.value.isEmpty ? cell.show(String(localized: "Not translated"), color: .tertiaryLabelColor) : cell.show(row.value)
            default: cell.show(row.project.name, color: .secondaryLabelColor)
            }
            return cell
        }

        @objc private func tick(_ box: NSButton) {
            guard let line = table?.row(for: box), let id = id(line) else { return }
            model.setVerified(box.state == .on, [id])
            // A text that couldn't be saved keeps the tick it had.
            box.state = model.library.row(id)?.isVerified == true ? .on : .off
        }

        // MARK: Context menu

        func menuNeedsUpdate(_ menu: NSMenu) {
            menu.removeAllItems()
            guard let line = table?.clickedRow, let row = row(line) else { return }
            func add(_ title: String, _ action: Selector) {
                let item = menu.addItem(withTitle: title, action: action, keyEquivalent: "")
                item.target = self
                item.representedObject = row.id.key.isEmpty ? nil : [row.id.key, row.english, model.library.records[row.id.file].map { $0.file.url(at: $0.url, language: model.language).path } ?? row.id.file]
            }
            add(String(localized: "Copy Key"), #selector(copyKey))
            add(String(localized: "Copy English"), #selector(copyEnglish))
            menu.addItem(.separator())
            add(String(localized: "Show File in Finder"), #selector(reveal))
        }

        private func words(_ item: NSMenuItem) -> [String] { item.representedObject as? [String] ?? ["", "", ""] }
        private func copy(_ text: String) { NSPasteboard.general.clearContents(); NSPasteboard.general.setString(text, forType: .string) }
        @objc private func copyKey(_ item: NSMenuItem) { copy(words(item)[0]) }
        @objc private func copyEnglish(_ item: NSMenuItem) { copy(words(item)[1]) }
        @objc private func reveal(_ item: NSMenuItem) { NSWorkspace.shared.activateFileViewerSelecting([URL(filePath: words(item)[2])]) }
    }
}

private final class LabelCell: NSTableCellView {
    private let label = NSTextField(labelWithString: "")

    init(_ identifier: NSUserInterfaceItemIdentifier) {
        super.init(frame: .zero)
        self.identifier = identifier
        label.lineBreakMode = .byTruncatingTail
        label.maximumNumberOfLines = 1
        label.cell?.usesSingleLineMode = true
        label.translatesAutoresizingMaskIntoConstraints = false
        addSubview(label)
        textField = label
        NSLayoutConstraint.activate([label.leadingAnchor.constraint(equalTo: leadingAnchor), label.trailingAnchor.constraint(equalTo: trailingAnchor),
                                     label.centerYAnchor.constraint(equalTo: centerYAnchor)])
    }

    required init?(coder: NSCoder) { nil }

    func show(_ text: String, color: NSColor = .labelColor) {
        label.stringValue = text.count > 300 || text.contains(where: \.isNewline) ? String(text.prefix(300)).split(whereSeparator: \.isNewline).joined(separator: " ") : text
        label.textColor = color
    }
}

/// The box that says a person verified the line. A text with no translation has none.
private final class CheckCell: NSTableCellView {
    private let box: NSButton

    init(_ identifier: NSUserInterfaceItemIdentifier, target: AnyObject, action: Selector) {
        box = NSButton(checkboxWithTitle: "", target: target, action: action)
        super.init(frame: .zero)
        self.identifier = identifier
        box.controlSize = .small
        box.refusesFirstResponder = true
        box.translatesAutoresizingMaskIntoConstraints = false
        box.setAccessibilityLabel(TextFilter.verifiedTitle)
        box.toolTip = TextFilter.verifiedTitle
        addSubview(box)
        NSLayoutConstraint.activate([box.centerXAnchor.constraint(equalTo: centerXAnchor), box.centerYAnchor.constraint(equalTo: centerYAnchor)])
    }

    required init?(coder: NSCoder) { nil }

    func show(_ row: TextRow) {
        box.isHidden = row.value.isEmpty
        box.state = row.isVerified ? .on : .off
    }
}

private final class IconCell: NSTableCellView {
    private let icon = NSImageView()

    init(_ identifier: NSUserInterfaceItemIdentifier) {
        super.init(frame: .zero)
        self.identifier = identifier
        icon.translatesAutoresizingMaskIntoConstraints = false
        icon.symbolConfiguration = .init(pointSize: 11, weight: .medium)
        addSubview(icon)
        NSLayoutConstraint.activate([icon.centerXAnchor.constraint(equalTo: centerXAnchor), icon.centerYAnchor.constraint(equalTo: centerYAnchor)])
    }

    required init?(coder: NSCoder) { nil }

    func show(_ problems: Problems) {
        let filter = [TextFilter.missing, .placeholders, .terms, .punctuation, .review, .versions].first { $0.problem.map(problems.contains) == true }
        let (symbol, color): (String, NSColor) = switch filter {
        case .missing: ("circle.dashed", .systemOrange)
        case .placeholders: ("exclamationmark.triangle.fill", .systemRed)
        case .terms: ("character.book.closed", .systemOrange)
        case .punctuation: ("textformat.abc.dottedunderline", .systemOrange)
        case .review: ("eye", .systemBlue)
        case .versions: ("square.on.square", .tertiaryLabelColor)
        default: ("", .clear)
        }
        icon.image = symbol.isEmpty ? nil : NSImage(systemSymbolName: symbol, accessibilityDescription: filter?.title)
        icon.contentTintColor = color
        toolTip = filter?.title
    }
}
