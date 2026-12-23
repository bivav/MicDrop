import DictationCore
import SwiftUI
import UniformTypeIdentifiers

struct HistoryView: View {
    @Environment(AppModel.self) private var model
    @State private var records: [DictationRecord] = []
    @State private var askToClear = false

    var body: some View {
        NavigationStack {
            Group {
                if records.isEmpty {
                    ContentUnavailableView("No dictations yet", systemImage: "clock")
                } else {
                    List {
                        Section {
                            ForEach(records) { record in
                                NavigationLink(value: record.id) { row(record) }
                            }
                            .onDelete(perform: delete)
                        } footer: {
                            Text("Kept for 30 days, up to the last \(HistoryStore.maxEntries). Swipe left on one to delete it.")
                        }
                        .themedCard()
                    }
                    .themedBackground()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(AppTheme.background)
            .navigationTitle("History")
            .toolbar {
                if !records.isEmpty { Button("Clear") { askToClear = true } }
            }
            .confirmationDialog("Delete every dictation in History?", isPresented: $askToClear, titleVisibility: .visible) {
                Button("Delete all", role: .destructive) {
                    try? HistoryStore.shared()?.clear()
                    reload()
                }
            } message: {
                Text("This can't be undone. Messages you already sent stay where they are.")
            }
            .navigationDestination(for: UUID.self) { id in
                HistoryDetailView(id: id, onChange: reload)
            }
        }
        .onAppear(perform: reload)
        .onChange(of: model.historyRevision) { reload() }
    }

    private func delete(_ offsets: IndexSet) {
        for i in offsets { try? HistoryStore.shared()?.delete(id: records[i].id) }
        reload()
    }

    private func reload() { records = HistoryStore.shared()?.all() ?? [] }

    private func row(_ r: DictationRecord) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(summary(r)).lineLimit(2)
            Text("\(r.createdAt.formatted(date: .abbreviated, time: .shortened)) · \(Int(r.duration.rounded())) s")
                .font(.caption).foregroundStyle(.secondary)
        }
    }

    private func summary(_ r: DictationRecord) -> String {
        if let t = r.cleaned, !t.isEmpty { return t }
        if let t = r.raw, !t.isEmpty { return t }
        switch r.status {
        case .recording: return "Recording…"
        case .pending: return "Pending"
        case .transcribeFailed: return "Transcription failed" + (r.lastError.map { " — \($0)" } ?? "")
        case .rawOnly, .done: return "(no text)"
        case .empty: return "Nothing heard"
        }
    }
}

struct HistoryDetailView: View {
    @Environment(AppModel.self) private var model
    let id: UUID
    let onChange: () -> Void
    @State private var record: DictationRecord?
    @State private var retrying = false

    var body: some View {
        List {
            if let record {
                if let cleaned = record.cleaned { textSection("Cleaned", cleaned) }
                if let raw = record.raw { textSection("Raw", raw) }
                if let err = record.lastError { Section("Error") { Text(err) }.themedCard() }
                if [.transcribeFailed, .pending, .rawOnly].contains(record.status) {
                    Button(retrying ? "Retrying…" : "Retry", action: retry)
                        // Leased: the keyboard (or an earlier app run) is processing it right now.
                        .disabled(retrying || model.inFlight.contains(id) || record.isLeased(at: Date()))
                        .themedCard()
                }
            }
        }
        .themedBackground()
        .navigationTitle("Dictation")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear(perform: load)
        .onChange(of: model.historyRevision) { load() }
    }

    private func textSection(_ title: String, _ text: String) -> some View {
        Section(title) {
            Text(text).textSelection(.enabled)
            Button("Copy") {
                // Local only: dictations never go to Universal Clipboard on other devices.
                UIPasteboard.general.setItems([[UTType.plainText.identifier: text]], options: [.localOnly: true])
            }
        }
        .themedCard()
    }

    private func load() { record = HistoryStore.shared()?.all().first { $0.id == id } }

    private func retry() {
        guard let history = HistoryStore.shared(), model.claim(id) else { return }
        let settings = UserDefaults.appGroup.map(AppSettings.load(from:)) ?? AppSettings()
        let pipeline = DictationPipeline(client: OpenAIClient(secrets: KeychainStore.shared()),
                                         history: history, settings: settings)
        retrying = true
        Task {
            _ = await pipeline.process(id)   // result goes to History only
            model.release(id)
            retrying = false
            load()
            onChange()
        }
    }
}
