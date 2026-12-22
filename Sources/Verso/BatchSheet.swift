import SwiftUI
import TextCatalogKit

/// Many texts for Claude: how many before sending, then each answer to keep or refuse.
struct BatchSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let batch: ClaudeBatch

    var body: some View {
        VStack(alignment: .leading, spacing: Space.lg) {
            VStack(alignment: .leading, spacing: Space.xs) {
                Text("Translate with Claude").font(.title2.weight(.semibold))
                Text(summary)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            content
            if let failure = batch.failure {
                Label(failure.localizedDescription, systemImage: "exclamationmark.circle")
                    .foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
            }
            buttons
        }
        .padding(Space.margin)
        .frame(width: 640, height: 560)
        .interactiveDismissDisabled(batch.isRunning || !batch.answered.isEmpty)
        .onDisappear { batch.stop() }
    }

    private var summary: String {
        if !batch.isStarted {
            return String(localized: "\(batch.rows.count) texts will be sent, with their comments, your terms and similar translations. No file or project name is sent.")
        }
        if batch.isRunning { return String(localized: "\(batch.asked) of \(batch.rows.count) done. You can stop and keep the answers received.") }
        return String(localized: "Nothing is saved yet. Untick the answers you don’t want.")
    }

    @ViewBuilder
    private var content: some View {
        if !batch.isStarted {
            List(batch.rows) { row in
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: row.english).lineLimit(2)
                    if !row.value.isEmpty { Text(verbatim: row.value).foregroundStyle(.secondary).lineLimit(2) }
                }
            }
            .listStyle(.bordered(alternatesRowBackgrounds: true))
        } else if batch.answered.isEmpty {
            Group {
                if batch.isRunning {
                    ProgressView("Claude is writing…")
                } else {
                    ContentUnavailableView("No new translation", systemImage: "checkmark.circle",
                                           description: Text("Claude had no answer to use, or kept the translations you have."))
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            List(batch.answered) { row in
                Toggle(isOn: Binding(get: { !batch.refused.contains(row.id) }, set: { if $0 { batch.refused.remove(row.id) } else { batch.refused.insert(row.id) } })) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(verbatim: row.english).foregroundStyle(.secondary).lineLimit(3)
                        Text(verbatim: batch.answers[row.id] ?? "").lineLimit(4)
                        if !row.value.isEmpty {
                            Text("Now: \(row.value)").font(.caption).foregroundStyle(.secondary).lineLimit(2)
                        }
                    }
                }
                .toggleStyle(.checkbox)
            }
            .listStyle(.bordered(alternatesRowBackgrounds: true))
        }
    }

    private var buttons: some View {
        HStack {
            if batch.isRunning {
                ProgressView(value: Double(batch.asked), total: Double(batch.rows.count)).frame(width: 160)
                Button("Stop") { batch.stop() }
            } else if batch.isStarted, !batch.isFinished {
                Button("Continue") { model.start(batch) }
            }
            Spacer()
            Button("Cancel", role: .cancel) { dismiss() }
                .keyboardShortcut(.cancelAction)
            if batch.isStarted {
                Button("Save \(batch.chosen.count) Translations") {
                    model.accept(batch)
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(batch.isRunning || batch.chosen.isEmpty)
                .help("A String Catalog marks them to review")
            } else {
                Button("Send \(batch.rows.count) Texts") { model.start(batch) }
                    .keyboardShortcut(.defaultAction)
            }
        }
    }
}
