import DictationCore
import SwiftUI

/// The clipboard, in the place of the settings: favourites first. A click types one.
struct ClipsView: View {
    static let height: CGFloat = 392, emptyHeight: CGFloat = 132
    @ObservedObject var model: CardModel
    @ObservedObject var choices: ChoiceStore
    @FocusState private var writing: Bool

    var body: some View {
        Group {
            if model.editing != nil { editor } else { list }
        }
        .frame(height: model.editing == nil && model.clips.clips.isEmpty ? Self.emptyHeight : Self.height, alignment: .top)
    }

    // MARK: List

    private var list: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(Strings.Settings.clipboardSwitch)
                Spacer(minLength: 12)
                Toggle(Strings.Settings.clipboardSwitch, isOn: $choices.keepsClipboard).labelsHidden().toggleStyle(FlatSwitch())
            }
            .padding(.horizontal, 20)
            if choices.keepsClipboard, !model.clipsAllowed {
                HStack {
                    small(MacText.Clipboard.notAllowed)
                    Spacer(minLength: 12)
                    Button(MacText.Setup.openSettings, action: model.allowClips)
                }
                .padding(.horizontal, 20).padding(.top, 10)
            } else {
                small(choices.keepsClipboard ? MacText.Clipboard.about(count: ClipList.maxRecent) + " " + MacText.Clipboard.shortcut : MacText.Clipboard.offHint)
                    .padding(.horizontal, 20).padding(.top, 6)
            }
            Divider().padding(.horizontal, 20).padding(.top, 14)
            if model.clips.clips.isEmpty {
                Text(choices.keepsClipboard ? Strings.Clipboard.empty : "").foregroundStyle(.secondary).padding(.horizontal, 20).padding(.top, 14)
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        section(Strings.Clipboard.favourites, model.clips.favourites) { EmptyView() }
                        section(Strings.Clipboard.recent, model.clips.recent) {
                            ClearLink(question: Strings.Clipboard.clearQuestion, hint: MacText.Clipboard.clearHint, clear: model.clearClips)
                        }
                    }
                    .padding(.horizontal, 8).padding(.bottom, 12)
                }
                .scrollIndicators(.never)
                .animation(.smooth(duration: 0.24), value: model.clips)
            }
        }
    }

    private func small(_ text: String) -> some View {
        Text(text).font(.system(size: 12)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
    }

    @ViewBuilder private func section(_ title: String, _ clips: [DictationCore.Clip], @ViewBuilder _ end: () -> some View) -> some View {
        if !clips.isEmpty {
            HStack { Text(title).font(.system(size: 12, weight: .medium)).foregroundStyle(.secondary); Spacer(); end() }
                .padding(.leading, 12).padding(.trailing, 2).frame(height: 28).padding(.top, 8)
            ForEach(clips) { ClipRow(clip: $0, model: model) }
        }
    }

    // MARK: Edit

    private var editor: some View {
        VStack(alignment: .trailing, spacing: 12) {
            TextEditor(text: $model.draft).font(.system(size: 13.5)).scrollContentBackground(.hidden).focused($writing)
                .padding(10).background(.quaternary, in: .rect(cornerRadius: 12))
                .accessibilityLabel(Strings.Clipboard.field)
            HStack(spacing: 8) {
                Button(Strings.Clipboard.cancel, action: model.stopEditing).keyboardShortcut(.cancelAction)
                Button(Strings.Clipboard.save, action: model.saveEdit).keyboardShortcut(.return, modifiers: .command).disabled(!model.canSave)
            }
            .controlSize(.large)
        }
        .padding(.horizontal, 20).padding(.bottom, 18)
        .onAppear { DispatchQueue.main.async { writing = true } }
    }
}

/// One copied text, up to two lines of it.
private struct ClipRow: View {
    let clip: DictationCore.Clip
    @ObservedObject var model: CardModel
    @State private var hovering = false

    var body: some View {
        Button { model.typeClip(clip.text) } label: {
            // Only the start: a long text would be laid out whole for two lines
            Text(clip.text.prefix(300).trimmingCharacters(in: .whitespacesAndNewlines)).lineLimit(2).multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.leading, 12).padding(.trailing, 66).padding(.vertical, 8)
                .background(hovering ? AnyShapeStyle(.quaternary) : AnyShapeStyle(.clear), in: .rect(cornerRadius: 12))
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .overlay(alignment: .trailing) {
            HStack(spacing: 0) {
                if hovering { icon(Strings.Clipboard.edit, .pencil) { model.edit(clip) }.foregroundStyle(.secondary) }
                if hovering || clip.isFavourite {
                    icon(clip.isFavourite ? Strings.Clipboard.unfavourite : Strings.Clipboard.favourite, .star, isChosen: clip.isFavourite) {
                        model.favourClip(clip.id, !clip.isFavourite)
                    }
                    .foregroundStyle(clip.isFavourite ? AnyShapeStyle(Look.on) : AnyShapeStyle(.secondary))
                }
            }
        }
        .onHover { hovering = $0 }
        .help(MacText.Clipboard.typeHint)
        .contextMenu {
            Button(clip.isFavourite ? Strings.Clipboard.unfavourite : Strings.Clipboard.favourite) { model.favourClip(clip.id, !clip.isFavourite) }
            Button(Strings.Clipboard.edit) { model.edit(clip) }
            Button(MacText.Card.copy) { model.copy(clip.text) }
            Divider()
            Button(Strings.Clipboard.delete, role: .destructive) { model.deleteClip(clip.id) }
        }
    }

    private func icon(_ name: String, _ icon: LineIcon, isChosen: Bool = false, _ action: @escaping () -> Void) -> some View {
        Button(action: action) { Label(name, line: icon, isChosen: isChosen) }.labelStyle(.iconOnly).buttonStyle(.plain)
            .frame(width: 31, height: 34).contentShape(.rect).help(name)
    }
}
