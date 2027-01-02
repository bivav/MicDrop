import DictationCore
import SwiftUI
import UniformTypeIdentifiers

/// What was copied, the favourites first. A tap copies one again, a swipe to the left shows what else can be done with it.
struct ClipboardView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.openURL) private var openURL
    @State private var asksToClear = false
    @State private var isAdding = false
    @State private var naming: Clip?
    /// What is written in the alert.
    @State private var name = ""
    /// The tab bar keeps the page while another one is shown.
    @State private var isShown = false

    private var copies: Copies { model.copies }

    var body: some View {
        NavigationStack {
            List {
                if !copies.isEmpty {
                    if copies.isAsked {
                        Section { asked }
                    } else if !copies.isOn {
                        Section { keep.tint(.green) } footer: { Text(Strings.Clipboard.offNote) } // not in shared/design: as iOS shows it
                    }
                }
                rows(copies.favourites)
                rows(copies.recent)
            }
            .scrollContentBackground(.hidden) // white when nothing is in it
            .background(Color(.systemGroupedBackground))
            .listSectionSpacing(20)
            .overlay { if copies.isEmpty { empty } }
            .navigationTitle(Strings.Clipboard.title)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) { add }
                ToolbarItem(placement: .topBarTrailing) { menu }
            }
        }
        .animation(.app, value: copies.isOn)
        .animation(.app, value: copies.isAsked)
        .onAppear { isShown = true }
        .onDisappear { isShown = false }
        .task { await copies.look(isOpening: true) }
        .onChange(of: scenePhase) { _, phase in if phase == .active { Task { await copies.look(isOpening: isShown) } } }
    }

    @ViewBuilder private func rows(_ clips: [Clip]) -> some View {
        if !clips.isEmpty { Section { ForEach(clips) { clip in ClipRow(clip: clip, copies: copies) { name = clip.name ?? ""; naming = clip } } } }
    }

    // MARK: - A text with a name

    /// A name is asked for in the system's own alert, as the key. A new text needs more room.
    private var add: some View {
        Button(Strings.Clipboard.add, line: .plus) { isAdding = true }
            .sheet(isPresented: $isAdding) { NewText { text, name in withAnimation { copies.save(text, name: name) } }.privacyBlur() }
            .alert(Strings.Clipboard.nameTitle, isPresented: Binding { naming != nil } set: { if !$0 { naming = nil } }, presenting: naming) { clip in
                TextField(Strings.Clipboard.nameField, text: $name)
                Button(role: .cancel) {}
                Button(Strings.Clipboard.save) { withAnimation { copies.setName(clip, name) } }
            } message: { clip in
                Text(clip.text.trimmingCharacters(in: .whitespacesAndNewlines).prefix(100))
            }
    }

    // MARK: - When iOS asks about every copy

    private var asked: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(Strings.Clipboard.askedTitle).font(.headline)
                Text(Strings.Clipboard.askedHint).font(.subheadline).foregroundStyle(.secondary)
            }
            openSettings.controlSize(.regular)
        }
        .padding(.vertical, 6)
    }

    private var openSettings: some View {
        Button(Strings.Clipboard.openSettings) {
            guard let page = URL(string: UIApplication.openSettingsURLString) else { return }
            copies.goesToSettings()
            openURL(page)
        }
        .buttonStyle(.glassProminent)
        .foregroundStyle(AppTheme.onAccent)
    }

    // MARK: - While nothing is there

    @ViewBuilder private var empty: some View {
        if !copies.isOn {
            page(Strings.Clipboard.off, .copy, Strings.Clipboard.offHint) {
                Button(Strings.Clipboard.turnOn) { copies.turn(on: true) }
                    .buttonStyle(.glassProminent)
                    .foregroundStyle(AppTheme.onAccent)
            }
        } else if copies.isAsked {
            page(Strings.Clipboard.askedTitle, .hand, Strings.Clipboard.askedHint) { openSettings }
        } else {
            page(Strings.Clipboard.emptyTitle, .copy, Strings.Clipboard.empty) {}
        }
    }

    private func page(_ title: String, _ icon: LineIcon, _ text: String, @ViewBuilder button: () -> some View) -> some View {
        ContentUnavailableView {
            Label(title, line: icon, size: Design.Size.iconLarge)
        } description: {
            Text(text)
        } actions: {
            button().controlSize(.large)
        }
    }

    // MARK: - Menu

    private var keep: some View {
        Toggle(isOn: Binding { copies.isOn } set: { copies.turn(on: $0) }) { Label(Strings.Settings.clipboardSwitch, line: .copy) }
    }

    private var menu: some View {
        Menu {
            Section(Strings.Clipboard.keepingHint) { keep }
            DeleteButton(title: Strings.Settings.clearClipboard) { asksToClear = true }
                .disabled(!copies.canClear)
        } label: {
            Label(Strings.History.more, line: .ellipsis)
        }
        .confirmationDialog(Strings.Clipboard.clearQuestion, isPresented: $asksToClear, titleVisibility: .visible) {
            Button(Strings.Settings.clear, role: .destructive) { withAnimation { copies.clear() } }
        }
    }
}

/// Writes a text to keep, with or without a name. An alert would do, but its fields have one line, and iOS makes a space of every
/// line break that is pasted there.
struct NewText: View {
    /// False for pictures.
    var opensKeyboard = true
    let save: (_ text: String, _ name: String) -> Void
    @State private var text = ""
    @State private var name = ""
    @FocusState private var isWriting: Bool
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    editor
                    TextField(Strings.Clipboard.nameOptional, text: $name)
                } footer: {
                    Text(Strings.Clipboard.addHint)
                }
            }
            .navigationTitle(Strings.Clipboard.add)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(role: .cancel) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(role: .confirm) {
                        save(text, name)
                        dismiss()
                    } label: { Label(Strings.Clipboard.save, line: .check) }
                        .disabled(!ClipList.isWorthKeeping(text))
                }
            }
        }
        .presentationDetents([.medium])
        .onAppear { isWriting = opensKeyboard }
    }

    /// Not a `TextField`: Return closes the keyboard there, after each line. It has no hint of its own, and a margin that isn't wanted.
    private var editor: some View {
        TextEditor(text: $text)
            .focused($isWriting)
            .fixedSize(horizontal: false, vertical: true) // grows with the text
            .overlay(alignment: .topLeading) {
                if text.isEmpty {
                    Text(Strings.Clipboard.textField)
                        .foregroundStyle(Color(.placeholderText))
                        .padding(EdgeInsets(top: 8, leading: 5, bottom: 0, trailing: 0)) // not in shared/design: where iOS begins the text
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
            }
            .accessibilityLabel(Strings.Clipboard.textField)
            .padding(EdgeInsets(top: -8, leading: -5, bottom: -8, trailing: -5)) // not in shared/design: the margin of iOS
    }
}

/// One text, with the start of it when it is long.
private struct ClipRow: View {
    let clip: Clip
    let copies: Copies
    let onName: @MainActor () -> Void
    @State private var count = 0
    @State private var showsCopied = false

    var body: some View {
        Button(action: copy) {
            VStack(alignment: .leading, spacing: 4) {
                if let name = clip.name { Text(name).font(.headline) }
                Text(clip.text.trimmingCharacters(in: .whitespacesAndNewlines).prefix(300)).lineLimit(3)
                HStack(spacing: 4) {
                    if showsCopied {
                        DrawnCheck()
                    } else if clip.isFavourite {
                        ScaledIcon(.star, isChosen: true)
                    }
                    Text(showsCopied ? Strings.History.copied : [kind?.title, clip.copiedAt.inWords].compactMap(\.self).joined(separator: " · ")).contentTransition(.interpolate)
                }
                .font(.footnote)
                .foregroundStyle(showsCopied ? .primary : .secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityHint(Strings.History.copy)
        .swipeActions(edge: .trailing) {
            Group {
                delete
                share.tint(.green) // not in shared/design: as iOS shows it
                favourite.tint(.blue) // not in shared/design: as iOS shows it
            }
            .labelStyle(.iconOnly)
        }
        .contextMenu {
            Button(Strings.History.copy, line: .copy, action: copy)
            share
            Button(Strings.Clipboard.name, line: .pencil, action: onName)
            favourite
            Divider()
            delete
        }
        .sensoryFeedback(.success, trigger: count)
    }

    /// So it is clear what can be asked for.
    private var kind: SavedKind? { clip.isFavourite ? SavedKind.of(clip.text) : nil }

    private var favourite: some View {
        Button(clip.isFavourite ? Strings.Clipboard.unfavourite : Strings.Clipboard.favourite, line: clip.isFavourite ? .starOff : .star) {
            withAnimation { copies.setFavourite(clip, !clip.isFavourite) }
        }
    }

    private var share: some View { ShareLink(item: clip.text) { Label(Strings.History.share, line: .share) } }

    private var delete: some View { DeleteButton(title: Strings.Clipboard.delete) { withAnimation { copies.delete(clip) } } }

    private func copy() {
        UIPasteboard.general.setItems([[UTType.plainText.identifier: clip.text]], options: [.localOnly: true])
        count += 1
        withAnimation(.app) { showsCopied = true }
        Task {
            try? await Task.sleep(for: .seconds(1.6))
            withAnimation(.app) { showsCopied = false }
        }
    }
}
