import DictationCore
import SwiftUI

/// The card is one pane of Liquid Glass with a hairline of light around it. It is the only glass there is: everything on
/// it is flat or a control of the system.
struct CardWindow: View {
    @ObservedObject var model: CardModel
    @ObservedObject var choices: ChoiceStore
    @ObservedObject var setup: SetupModel
    /// How tall the card is, so clicks next to it can go to the app below.
    var onSize: (CGSize) -> Void = { _ in }
    @Environment(\.accessibilityReduceMotion) private var still

    static let width: CGFloat = 384

    var body: some View {
        GlassEffectContainer {
            if model.isOpen {
                CardView(model: model, choices: choices, setup: setup).frame(width: Self.width)
                    .clipShape(.rect(cornerRadius: 28))
                    .glassEffect(.regular, in: .rect(cornerRadius: 28))
                    .overlay { Hairline(radius: 28) }
                    .background { Shade(radius: 28) }
                    .onGeometryChange(for: CGSize.self) { $0.size } action: { onSize($0) }
                    .glassEffectTransition(.materialize)
                    .transition(.opacity)
            }
        }
        .padding(.top, Card.margin).padding(.bottom, Card.below)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: model.hangs ? .top : .bottom)
        .animation(still ? .easeOut(duration: 0.15) : .smooth(duration: 0.26), value: model.isOpen)
        .animation(.smooth(duration: 0.24), value: model.searching)
        .animation(.smooth(duration: 0.24), value: model.changingKey)
        .animation(.smooth(duration: 0.24), value: model.showsClips)
        .animation(.smooth(duration: 0.24), value: model.showsNames)
        .animation(.smooth(duration: 0.24), value: model.showsAdvanced)
        .animation(.smooth(duration: 0.24), value: model.editing)
        .animation(.smooth(duration: 0.24), value: setup.isReady)
        .animation(.smooth(duration: 0.24), value: model.entries)
    }
}

/// The edge of a Mac menu: a thin line of light, brightest at the top where the light comes from, and a thinner dark one
/// outside it that keeps it apart from a bright background.
private struct Hairline: View {
    var radius: CGFloat
    @Environment(\.displayScale) private var scale
    @Environment(\.colorScheme) private var look
    var body: some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous), dark = look == .dark, thin = max(1 / scale, 0.75)
        ZStack {
            shape.inset(by: -0.5 / scale).stroke(.black.opacity(dark ? 0.45 : 0.14), lineWidth: 1 / scale)
            shape.strokeBorder(LinearGradient(stops: [.init(color: .white.opacity(dark ? 0.42 : 0.95), location: 0), .init(color: .white.opacity(dark ? 0.16 : 0.5), location: 0.35),
                                                      .init(color: .white.opacity(dark ? 0.13 : 0.4), location: 0.75), .init(color: .white.opacity(dark ? 0.26 : 0.7), location: 1)],
                                              startPoint: .top, endPoint: .bottom), lineWidth: thin)
        }
        .allowsHitTesting(false)
    }
}

/// The shadow around the card. Only around it: under the glass it would make the glass dirty.
private struct Shade: View {
    var radius: CGFloat
    var body: some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        ZStack {
            shape.fill(.black).shadow(color: .black.opacity(0.34), radius: 16, y: 9).shadow(color: .black.opacity(0.2), radius: 2, y: 1)
            shape.fill(.black).blendMode(.destinationOut)
        }
        .compositingGroup()
        .allowsHitTesting(false)
    }
}

/// The settings, and what you said. Nothing to navigate.
struct CardView: View {
    @ObservedObject var model: CardModel
    @ObservedObject var choices: ChoiceStore
    @ObservedObject var setup: SetupModel
    @FocusState private var finding: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            top.padding(.horizontal, 20).padding(.top, 17).padding(.bottom, 14)
            if model.showsClips { ClipsView(model: model, choices: choices) } else if model.showsNames { NamesView(model: model) } else { main }
        }
        .font(.system(size: 13.5))
    }

    @ViewBuilder private var main: some View {
        if !model.searching {
            if setup.isReady, !model.changingKey { settings } else { SetupRows(model: setup, onlyKey: setup.isReady) }
        }
        if !model.searching {
            Divider().padding(.horizontal, 20)
            row(MacText.Settings.history) {
                if !model.entries.isEmpty { ClearLink(clear: model.clear).transition(.opacity) }
                Toggle(MacText.Settings.history, isOn: $choices.savesHistory).labelsHidden().toggleStyle(FlatSwitch())
            }
                .padding(.horizontal, 20).padding(.top, 11)
        }
        said
    }

    // MARK: Top

    private var top: some View {
        HStack(spacing: 14) {
            if model.showsClips {
                Text(model.editing == nil ? Strings.Clipboard.title : Strings.Clipboard.edit).font(.system(size: 16, weight: .semibold))
                Spacer(minLength: 0)
                if model.editing == nil { Button(Strings.Clipboard.close, line: .x) { model.resetCard() } }
            } else if model.showsNames {
                Text(MacText.Settings.names).font(.system(size: 16, weight: .semibold))
                Spacer(minLength: 0)
                Button(MacText.Names.close, line: .x) { model.resetCard() }
            } else if model.searching {
                Image(line: .search).foregroundStyle(.secondary)
                TextField(MacText.Card.searchField, text: $model.search).textFieldStyle(.plain).focused($finding)
                    .onExitCommand { model.resetCard() }
                Button(MacText.Card.closeSearch, line: .x) { model.resetCard() }
            } else {
                VStack(alignment: .leading, spacing: 1) {
                    Text(title).font(.system(size: 16, weight: .semibold))
                    if let detail { Text(detail).font(.system(size: 12)).foregroundStyle(.secondary) }
                }
                Spacer(minLength: 0)
                if !model.entries.isEmpty {
                    Button(MacText.Card.search, line: .search) { model.searching = true; model.takeKeyboard(); DispatchQueue.main.async { finding = true } }
                }
                Button(Strings.Clipboard.title, line: .copy) { model.showsClips = true }.help(Strings.Clipboard.title)
                more
            }
        }
        .labelStyle(.iconOnly).buttonStyle(.plain).font(.system(size: 14.5, weight: .medium))
    }

    private var title: String {
        if !setup.isReady { return MacText.Setup.title }
        if model.unusable { return MacText.Card.unusable(key: choices.shortcut.name) }
        return model.paused ? MacText.Card.paused(key: choices.shortcut.name) : MacText.Card.title(key: choices.shortcut.name)
    }

    private var detail: String? {
        if !setup.isReady { return MacText.Setup.explanation }
        if model.unusable { return MacText.Card.unusableWhy }
        if model.paused { return MacText.Card.pausedWhy }
        return model.entries.isEmpty && choices.savesHistory ? MacText.Card.firstTime : nil
    }

    private var more: some View {
        Menu {
            if let old = model.replaced { Button(MacText.Card.copyReplaced) { model.copy(old) } }
            Toggle(MacText.Card.startAtLogin, isOn: Binding(get: { setup.startsAtLogin }, set: setup.setLogin))
            if setup.isReady { Button(MacText.Card.changeKey) { model.changingKey = true } }
            Divider()
            Button(MacText.Card.turnOff, action: model.turnOff)
        } label: {
            Label(MacText.Card.more, line: .ellipsis)
        }
        .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
    }

    // MARK: Settings

    private var settings: some View {
        VStack(alignment: .leading, spacing: 14) {
            row(MacText.Settings.english) {
                Toggle(MacText.Settings.english, isOn: $choices.now.english).labelsHidden().toggleStyle(FlatSwitch())
            }
            VStack(alignment: .leading, spacing: 8) {
                Text(MacText.Settings.shorten)
                Picker(MacText.Settings.shorten, selection: $choices.now.shortening) {
                    ForEach(Shortening.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented).labelsHidden().controlSize(.large).buttonSizing(.flexible)
                Text(choices.now.shortening.explanation).font(.system(size: 12)).foregroundStyle(.secondary)
                    .contentTransition(.opacity).animation(.smooth(duration: 0.2), value: choices.now)
            }
            row(MacText.Settings.names) {
                Button { model.showsNames = true } label: {
                    Text(model.names.isEmpty ? MacText.Settings.addNames : model.names.joined(separator: ", ")).lineLimit(1)
                        .fontWeight(.medium).padding(.horizontal, 12).padding(.vertical, 5)
                        .background(.quaternary, in: .rect(cornerRadius: 8)).contentShape(.rect)
                }
                .buttonStyle(.plain).help(MacText.Names.about)
            }
            VStack(alignment: .leading, spacing: 4) {
                row(MacText.Settings.shortcut) {
                    Button(action: model.pick) {
                        Text(model.picking ? MacText.Settings.picking : choices.shortcut.name)
                            .fontWeight(.medium).padding(.horizontal, 12).padding(.vertical, 5)
                            .background(.quaternary, in: .rect(cornerRadius: 8)).contentShape(.rect)
                    }
                    .buttonStyle(.plain).help(MacText.Settings.pickHint)
                }
                if model.picking {
                    Text(model.pickNote ?? MacText.Settings.keepsOld(key: choices.shortcut.name)).font(.system(size: 12)).foregroundStyle(.secondary)
                }
            }
            advanced
        }
        .padding(.horizontal, 20).padding(.bottom, 16)
    }

    @ViewBuilder private var advanced: some View {
        Button { model.showsAdvanced.toggle() } label: {
            row(MacText.Settings.advanced) {
                Image(line: .chevronDown, size: Design.Size.iconSmall).foregroundStyle(.secondary).rotationEffect(.degrees(model.showsAdvanced ? 180 : 0))
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityValue(model.showsAdvanced ? MacText.Settings.advancedOpen : MacText.Settings.advancedClosed)
        if model.showsAdvanced {
            VStack(alignment: .leading, spacing: 14) {
                explained(MacText.Settings.boxes, choices.isDropped ? MacText.Settings.boxesDropped(key: choices.shortcut.name) : MacText.Settings.boxesHint, $choices.listensInBoxes)
                explained(MacText.Settings.whistle, MacText.Settings.whistleHint, $choices.whistleSends)
                explained(MacText.Settings.along, MacText.Settings.alongHint, $choices.typesAlong)
                if choices.typesAlong { explained(MacText.Settings.fix, MacText.Settings.fixHint, $choices.fixesAtPause) }
            }
            .transition(.opacity)
        }
    }

    private func explained(_ title: String, _ hint: String, _ isOn: Binding<Bool>) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            row(title) { Toggle(title, isOn: isOn).labelsHidden().toggleStyle(FlatSwitch()) }
            Text(hint).font(.system(size: 12)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
    }

    private func row(_ title: String, @ViewBuilder _ control: () -> some View) -> some View {
        HStack { Text(title); Spacer(minLength: 12); control() }
    }

    // MARK: What you said

    private var said: some View {
        let found = model.found, rows = model.searching ? 7.5 : 2.5
        return ScrollView {
            LazyVStack(spacing: 0) { ForEach(Array(found.prefix(60).enumerated()), id: \.element.id) { place, entry in
                EntryRow(entry: entry, model: model).modifier(Leaving(gone: model.leaving, place: place))
            } }.padding(8)
        }
        .overlay(alignment: .topLeading) {
            if found.isEmpty {
                Text(model.searching ? MacText.Card.nothingFound : choices.savesHistory ? MacText.Card.empty : MacText.Card.notKept)
                    .foregroundStyle(.secondary).padding(.horizontal, 20).padding(.top, 14)
            }
        }
        .scrollIndicators(.never)
        .mask { VStack(spacing: 0) { Color.black; LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom).frame(height: 6); Color.clear.frame(height: model.searching ? 0 : 11) } }
        // Two whole rows, and the rest by scrolling. The card always has the same size.
        .frame(height: model.searching ? min(CGFloat(max(1, found.count)) * EntryRow.height + 16, EntryRow.height * rows + 8) : EntryRow.height * rows + 8)
    }
}

/// A switch that keeps its colour. The system's turns grey here, on and off alike, because the card doesn't take the keyboard.
/// Flat, as it lies on glass.
struct FlatSwitch: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        Capsule().fill(configuration.isOn ? AnyShapeStyle(Look.on) : AnyShapeStyle(.tertiary))
            .frame(width: 42, height: 23)
            .overlay(alignment: configuration.isOn ? .trailing : .leading) {
                Capsule().fill(.white).frame(width: 25, height: 18.5).padding(2.25).shadow(color: .black.opacity(0.2), radius: 1.5, y: 0.5)
            }
            .contentShape(.capsule)
            .onTapGesture { configuration.isOn.toggle() }
            .animation(.snappy(duration: 0.22), value: configuration.isOn)
            .accessibilityRepresentation { Toggle(isOn: configuration.$isOn) { configuration.label } }
    }
}

/// A link that only says "Clear". Under the pointer it becomes a button. The first click asks, and the question runs out by
/// itself; the second one deletes.
struct ClearLink: View {
    var question = MacText.Card.clearQuestion
    var hint = MacText.Card.clearHint
    var clear: () -> Void
    static let time = 3.0
    private static let red = MacDesign.Color.delete.onMac
    @State var hovering = false
    @State var asking = false
    @State private var left = 1.0

    var body: some View {
        Button {
            if asking { asking = false; clear() } else { left = 1; asking = true }
        } label: {
            Text(asking ? question : MacText.Card.clear)
                .font(.system(size: 12.5, weight: .medium))
                .foregroundStyle(asking ? AnyShapeStyle(Self.red) : hovering ? AnyShapeStyle(.primary) : AnyShapeStyle(.secondary))
                .contentTransition(.interpolate)
                .padding(.horizontal, 10).padding(.vertical, 4.5)
                .background {
                    ZStack(alignment: .leading) {
                        Capsule().fill(asking ? AnyShapeStyle(Self.red.opacity(0.16)) : AnyShapeStyle(.quaternary))
                        if asking { Rectangle().fill(Self.red.opacity(0.19)).scaleEffect(x: left, anchor: .leading) }
                    }
                    .clipShape(.capsule)
                    .scaleEffect(x: hovering || asking ? 1 : 0.55, y: hovering || asking ? 1 : 0.3)
                    .opacity(hovering || asking ? 1 : 0)
                }
                .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .animation(.spring(duration: 0.3, bounce: 0.35), value: hovering)
        .animation(.spring(duration: 0.3, bounce: 0.2), value: asking)
        .task(id: asking) {
            guard asking else { return }
            withAnimation(.linear(duration: Self.time)) { left = 0 }
            try? await Task.sleep(for: .seconds(Self.time))
            if !Task.isCancelled { asking = false }
        }
        .help(hint)
    }
}

/// The lines blow away one after the other when the history is cleared.
private struct Leaving: ViewModifier {
    var gone: Bool
    var place: Int
    @Environment(\.accessibilityReduceMotion) private var still
    func body(content: Content) -> some View {
        content.opacity(gone ? 0 : 1).blur(radius: gone && !still ? 7 : 0).offset(x: gone && !still ? 46 : 0)
            .animation(gone ? .easeIn(duration: 0.26).delay(Double(min(place, 6)) * 0.055) : nil, value: gone)
    }
}

/// One dictation. A click copies it.
struct EntryRow: View {
    static let height: CGFloat = 34
    let entry: Entry
    @ObservedObject var model: CardModel
    @State private var hovering = false
    @State private var copied = false

    var body: some View {
        Button {
            if entry.failure != nil { model.retry(entry.id); return }
            model.copy(entry.text)
            copied = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.4) { copied = false }
        } label: {
            HStack(spacing: 10) {
                Text(entry.when()).monospacedDigit().foregroundStyle(.secondary).frame(width: 44, alignment: .leading)
                if let failure = entry.failure { Label(failure, line: .triangleAlert, size: Design.Size.iconSmall) }
                else { Text(entry.text.replacingOccurrences(of: "\n", with: "  ")) }
                Spacer(minLength: 0)
                if copied { Label(MacText.Card.copied, line: .check, size: Design.Size.iconSmall).foregroundStyle(Look.on) }
                else if entry.failure != nil || hovering { Text(entry.failure == nil ? MacText.Card.copy : MacText.Card.retry).foregroundStyle(.secondary) }
            }
            .lineLimit(1)
            .padding(.horizontal, 12).frame(height: Self.height)
            .background(hovering ? AnyShapeStyle(.quaternary) : AnyShapeStyle(.clear), in: .rect(cornerRadius: 12))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help(entry.text)
        .contextMenu {
            Button(MacText.Card.copy) { model.copy(entry.text) }
            if !entry.said.isEmpty { Button(MacText.Card.copySaid) { model.copy(entry.said) } }
            Button(MacText.Card.delete, role: .destructive) { model.delete(entry.id) }
        }
    }
}
