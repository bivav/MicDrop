import DictationCore
import SwiftUI

/// The names it should spell right, in the place of the settings. The newest is on top, right below the box it was typed in.
struct NamesView: View {
    static let height: CGFloat = 264
    @ObservedObject var model: CardModel
    @FocusState private var writing: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(MacText.Names.about).font(.system(size: 12)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 20)
            TextField(MacText.Names.field, text: $model.newName).textFieldStyle(.plain).focused($writing)
                .onSubmit { model.addName(); writing = true } // for the next one
                .onExitCommand { model.newName = ""; model.resetCard() }
                .padding(.horizontal, 12).padding(.vertical, 9).background(.quaternary, in: .rect(cornerRadius: 12))
                .padding(.horizontal, 20).padding(.top, 14)
            if model.names.isEmpty {
                Text(MacText.Names.empty).foregroundStyle(.secondary).padding(.horizontal, 20).padding(.top, 14).padding(.bottom, 20)
            } else {
                ScrollView {
                    LazyVStack(spacing: 0) { ForEach(model.names, id: \.self) { NameRow(name: $0, delete: model.deleteName) } }
                        .padding(.horizontal, 8).padding(.vertical, 8)
                }
                .scrollIndicators(.never)
                .frame(height: min(CGFloat(model.names.count) * NameRow.height + 16, Self.height))
                .padding(.bottom, 4)
            }
        }
        .animation(.smooth(duration: 0.24), value: model.names)
        .onAppear { model.takeKeyboard(); DispatchQueue.main.async { writing = true } }
    }
}

private struct NameRow: View {
    static let height: CGFloat = 34
    let name: String
    let delete: (String) -> Void
    @State private var hovering = false

    var body: some View {
        HStack(spacing: 10) {
            Text(name).lineLimit(1)
            Spacer(minLength: 0)
            if hovering {
                Button(MacText.Names.delete, line: .trash2) { delete(name) }.labelStyle(.iconOnly).buttonStyle(.plain)
                    .foregroundStyle(.secondary).frame(width: 31, height: Self.height).contentShape(.rect).help(MacText.Names.delete)
            }
        }
        .padding(.leading, 12).padding(.trailing, 4).frame(height: Self.height)
        .background(hovering ? AnyShapeStyle(.quaternary) : AnyShapeStyle(.clear), in: .rect(cornerRadius: 12))
        .contentShape(.rect)
        .onHover { hovering = $0 }
        .contextMenu { Button(MacText.Names.delete, role: .destructive) { delete(name) } }
    }
}
