import DictationCore
import SwiftUI
import UniformTypeIdentifiers

/// Everything that was said, newest first. A tap opens one where it is, a swipe to the left shows what can be done with it.
struct HistoryView: View {
    @Environment(AppModel.self) private var model
    @State private var searched = ""
    @State private var open: UUID?
    @State private var showsNotes = false
    @State private var isKept = AppSettings.current.keepsHistory
    @State private var asksToClear = false
    @Environment(\.scenePhase) private var scenePhase

    /// Both are for pictures.
    init(opened: UUID? = nil, showsNotes: Bool = false) {
        _open = State(initialValue: opened)
        _showsNotes = State(initialValue: showsNotes)
    }

    private var hasNotes: Bool { model.records.contains { $0.isVoiceNote == true } }
    private var isOnNotes: Bool { showsNotes && hasNotes }
    /// Someone else's words are apart from what was said here.
    private var listed: [DictationRecord] { model.records.filter { ($0.isVoiceNote == true) == isOnNotes } }

    private var found: [DictationRecord] {
        let words = searched.trimmingCharacters(in: .whitespaces)
        return words.isEmpty ? listed : listed.filter {
            ($0.cleaned ?? "").localizedStandardContains(words) || ($0.raw ?? "").localizedStandardContains(words)
        }
    }

    /// One group for each day.
    private var days: [(day: Date, records: [DictationRecord])] {
        Dictionary(grouping: found) { Calendar.current.startOfDay(for: $0.createdAt) }.sorted { $0.key > $1.key }.map { ($0.key, $0.value) }
    }

    var body: some View {
        NavigationStack {
            List {
                if hasNotes {
                    Picker(Strings.History.title, selection: $showsNotes.animation(.app)) {
                        Text(Strings.VoiceNote.dictations).tag(false)
                        Text(Strings.VoiceNote.several).tag(true)
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets())
                }
                if !isKept, !model.records.isEmpty {
                    Section {
                        Toggle(Strings.History.keep, isOn: $isKept).tint(.green) // not in shared/design: as iOS shows it
                    } footer: {
                        Text(Strings.History.offNote)
                    }
                }
                ForEach(days, id: \.day) { day in
                    Section {
                        ForEach(day.records) { record in
                            DictationRow(record: record, isOpen: open == record.id) {
                                withAnimation(.app) { open = open == record.id ? nil : record.id }
                            }
                        }
                    }
                }
            }
            .scrollContentBackground(.hidden) // white when nothing is in it
            .background(Color(.systemGroupedBackground))
            .listSectionSpacing(20)
            .overlay {
                if model.records.isEmpty, !isKept {
                    ContentUnavailableView {
                        Label(Strings.History.off, systemImage: "clock.badge.xmark")
                    } description: {
                        Text(Strings.History.offHint)
                    } actions: {
                        Button(Strings.History.turnOn) { isKept = true }
                            .buttonStyle(.glassProminent)
                            .foregroundStyle(AppTheme.onAccent)
                            .controlSize(.large)
                    }
                } else if model.records.isEmpty {
                    ContentUnavailableView(Strings.History.empty, systemImage: "waveform", description: Text(Strings.History.emptyHint))
                } else if listed.isEmpty {
                    ContentUnavailableView(Strings.History.empty, systemImage: "waveform", description: Text(Strings.History.emptyHint))
                } else if found.isEmpty {
                    ContentUnavailableView.search(text: searched)
                }
            }
            .navigationTitle(Strings.History.title)
            .toolbar { ToolbarItem(placement: .topBarTrailing) { menu } }
            .modifier(Searchable(isOn: !model.records.isEmpty, prompt: isOnNotes ? Strings.VoiceNote.search : Strings.History.search, text: $searched))
        }
        .animation(.app, value: isKept)
        .onAppear(perform: reload)
        .onChange(of: scenePhase) { _, phase in if phase == .active { reload() } }
        .onChange(of: model.historyRevision) { model.reloadHistory() }
        .onChange(of: isKept) { AppSettings.save(keepsHistory: isKept) }
    }

    private var menu: some View {
        Menu(Strings.History.more, systemImage: "ellipsis") {
            Toggle(Strings.History.keep, systemImage: "clock", isOn: $isKept)
            Divider()
            DeleteButton(title: Strings.Settings.clearHistory) { asksToClear = true }
                .disabled(model.records.isEmpty)
        }
        .confirmationDialog(Strings.History.clearQuestion, isPresented: $asksToClear, titleVisibility: .visible) {
            Button(Strings.Settings.clear, role: .destructive) { 
                withAnimation { model.clearHistory() }
                searched = ""
            }
        }
    }

    /// Settings has the same switch.
    private func reload() {
        isKept = AppSettings.current.keepsHistory
        model.reloadHistory()
    }

    private struct Searchable: ViewModifier {
        let isOn: Bool, prompt: String
        @Binding var text: String
        func body(content: Content) -> some View {
            if isOn { content.searchable(text: $text, prompt: prompt) } else { content }
        }
    }
}

/// One dictation. Open, it shows all of it, and what was heard. Copy, Share and Delete are behind it on the right.
private struct DictationRow: View {
    let record: DictationRecord
    let isOpen: Bool
    let toggle: () -> Void
    @Environment(AppModel.self) private var model
    @State private var copies = 0
    @State private var showsCopied = false

    var body: some View {
        Button(action: toggle) { words }
            .buttonStyle(.plain)
            .accessibilityAddTraits(isOpen ? .isSelected : [])
            .swipeActions(edge: .trailing) {
                Group {
                    delete
                    share.tint(.green) // not in shared/design: as iOS shows it
                    copy(record.text).tint(.blue) // not in shared/design: as iOS shows it
                }
                .labelStyle(.iconOnly)
            }
            .contextMenu {
                copy(record.text)
                share
                Divider()
                delete
            }
            .sensoryFeedback(.success, trigger: copies)
        if isOpen {
            if record.isVoiceNote != true, let raw = record.raw, !raw.isEmpty, raw != record.text {
                VStack(alignment: .leading, spacing: 3) {
                    Text(Strings.History.youSaid).font(.footnote).foregroundStyle(.secondary)
                    Text(raw)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
                .accessibilityElement(children: .combine)
                .swipeActions(edge: .trailing) { copy(raw).tint(.blue).labelStyle(.iconOnly) } // not in shared/design: as iOS shows it
                .contextMenu { copy(raw) }
            }
            if record.isVoiceNote == true { copy(record.text) }
            if canRetry {
                Button(isBusy ? Strings.History.retrying : Strings.History.retry, systemImage: "arrow.clockwise") { model.retry(record.id) }
                    .disabled(isBusy)
            }
        }
    }

    private var words: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(record.summary)
                .lineLimit(isOpen ? nil : 2)
                .foregroundStyle(record.text == nil ? .secondary : .primary)
            HStack(spacing: 4) {
                if showsCopied { Image(systemName: "checkmark").fontWeight(.semibold).transition(.symbolEffect(.drawOn)) }
                Text(showsCopied ? Strings.History.copied : time).contentTransition(.interpolate)
            }
            .font(.footnote)
            .foregroundStyle(showsCopied ? .primary : .secondary)
            if isOpen, record.text != nil, let problem = record.lastError {
                Text(problem).font(.footnote).foregroundStyle(.red) // not in shared/design: as iOS shows it
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
    }

    private var time: String {
        Strings.History.row(date: Self.date.string(from: record.createdAt), seconds: Int(record.duration.rounded()))
    }

    /// Today at 14:02, 24 December 2026 at 9:15: in the phone's language.
    private static let date: DateFormatter = {
        let format = DateFormatter()
        format.dateStyle = .long
        format.timeStyle = .short
        format.doesRelativeDateFormatting = true
        return format
    }()

    private var canRetry: Bool { [.transcribeFailed, .pending, .rawOnly].contains(record.status) }
    /// Leased: the keyboard (or an earlier app run) is processing it right now.
    private var isBusy: Bool { model.inFlight.contains(record.id) || record.isLeased(at: Date()) }

    /// What was typed, or what was heard.
    @ViewBuilder private func copy(_ text: String?) -> some View {
        if let text {
            Button(Strings.History.copy, systemImage: "doc.on.doc") {
                // Local only: dictations never go to Universal Clipboard on other devices.
                UIPasteboard.general.setItems([[UTType.plainText.identifier: text]], options: [.localOnly: true])
                copies += 1
                withAnimation(.app) { showsCopied = true }
                Task {
                    try? await Task.sleep(for: .seconds(1.6))
                    withAnimation(.app) { showsCopied = false }
                }
            }
        }
    }

    @ViewBuilder private var share: some View {
        if let text = record.text { ShareLink(item: text) { Label(Strings.History.share, systemImage: "square.and.arrow.up") } }
    }

    private var delete: some View { DeleteButton(title: Strings.History.deleteSwipe, action: remove) }

    private func remove() { withAnimation { model.delete(record) } }
}

extension DictationRecord {
    /// What was typed, or else what was heard.
    var text: String? { [cleaned, raw].compactMap(\.self).first { !$0.isEmpty } }

    var summary: String {
        if let text { return text }
        return switch status {
        case .recording: Strings.History.recording
        case .pending: isVoiceNote == true ? Strings.History.writing : Strings.History.pending
        case .transcribeFailed: lastError.map(Strings.History.failedWhy) ?? Strings.History.failed
        case .rawOnly, .done: Strings.History.noText
        case .empty: Strings.History.nothingHeard
        }
    }
}
