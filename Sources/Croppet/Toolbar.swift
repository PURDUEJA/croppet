import SwiftUI

@MainActor
final class ToolState: ObservableObject {
    static let colors: [(name: String, color: NSColor)] = [
        ("Red", .systemRed), ("Yellow", .systemYellow), ("Green", .systemGreen),
        ("Blue", .systemBlue), ("White", .white), ("Black", .black),
    ]
    static let widths: [(name: String, width: CGFloat)] = [("Thin", 2), ("Medium", 4), ("Thick", 8)]

    @Published var tool: Tool?
    @Published var color = NSColor.systemRed
    @Published var width: CGFloat = 4
    let gifs: GifLibrary

    init(gifs: GifLibrary? = nil) { self.gifs = gifs ?? GifLibrary() }
}

enum Picker { case color, width, gif }

/// The column of drawing tools.
struct Toolbar: View {
    @ObservedObject var state: ToolState
    @AppStorage(GifLibrary.enabledSetting) private var hasGifs = true
    var picker: Picker?
    let toggle: (Picker) -> Void
    let changed: () -> Void

    /// How far the middle of the button that opens a picker is above the column's bottom edge.
    static func rise(of picker: Picker) -> CGFloat {
        switch picker {
        case .width: 19
        case .color: 49
        case .gif: 88
        }
    }

    var body: some View {
        VStack(spacing: 2) {
            button("Move selection", "arrow.up.and.down.and.arrow.left.and.right", on: state.tool == nil) {
                state.tool = nil
                changed()
            }
            ForEach(Tool.allCases, id: \.self) { tool in
                button(tool.rawValue.capitalized, tool.symbol, on: state.tool == tool) {
                    state.tool = tool
                    changed()
                }
            }
            if hasGifs {
                opener(.gif, "GIFs, stickers, emojis and memes") { Text("GIF").font(.system(size: 11, weight: .bold)).foregroundStyle(.white) }
            }
            separator
            opener(.color, "Color") { swatch(state.color) }
            opener(.width, "Size") { dot(state.width) }
        }
        .frame(width: 40)
        .padding(.vertical, 5)
        .modifier(Bar())
    }

    private func opener(_ kind: Picker, _ name: String, @ViewBuilder label: () -> some View) -> some View {
        chip(name, on: picker == kind, label: label) { toggle(kind) }
    }

    private var separator: some View {
        Rectangle().fill(.white.opacity(0.15)).frame(width: 22, height: 1).padding(.vertical, 3)
    }
}

/// The row of buttons that act on the whole screenshot.
struct ActionBar: View {
    let undo: () -> Void
    let save: () -> Void
    let copy: () -> Void
    let close: () -> Void

    var body: some View {
        HStack(spacing: 2) {
            button("Undo (\(Command.undo.shortcut.label))", "arrow.uturn.backward", action: undo)
            button("Save (\(Command.save.shortcut.label))", "square.and.arrow.down", action: save)
            button("Copy (\(Command.copy.shortcut.label))", "doc.on.doc", action: copy)
            button("Cancel (Esc)", "xmark", action: close)
        }
        .padding(5)
        .modifier(Bar())
    }
}

/// The choices for the colour, size or GIF button, shown beside the column.
struct PickerPanel: View {
    @ObservedObject var state: ToolState
    var picker: Picker?
    let toggle: (Picker) -> Void
    let changed: () -> Void
    let addGif: (GifClip) -> Void

    @ViewBuilder var body: some View {
        switch picker {
        case .color:
            HStack(spacing: 2) {
                ForEach(ToolState.colors, id: \.name) { item in
                    chip(item.name, on: state.color == item.color) { swatch(item.color) } action: {
                        state.color = item.color
                        toggle(.color)
                        changed()
                    }
                }
            }
            .padding(5)
            .modifier(Bar())
        case .width:
            HStack(spacing: 2) {
                ForEach(ToolState.widths, id: \.name) { item in
                    chip(item.name, on: state.width == item.width) { dot(item.width) } action: {
                        state.width = item.width
                        toggle(.width)
                        changed()
                    }
                }
            }
            .padding(5)
            .modifier(Bar())
        case .gif:
            GifPicker(library: state.gifs, add: addGif).foregroundStyle(.white).modifier(Bar())
        case nil:
            EmptyView()
        }
    }
}

@MainActor private func swatch(_ color: NSColor) -> some View {
    Circle().fill(Color(nsColor: color))
        .overlay(Circle().strokeBorder(.white.opacity(0.35), lineWidth: 1))
        .frame(width: 16, height: 16)
}

@MainActor private func dot(_ width: CGFloat) -> some View {
    Circle().fill(.white).frame(width: 3 + width, height: 3 + width)
}

@MainActor private func button(_ name: String, _ symbol: String, on: Bool = false, action: @escaping () -> Void) -> some View {
    Button(action: action) {
        Image(systemName: symbol)
            .font(.system(size: 14, weight: .medium))
            .foregroundStyle(.white)
            .frame(width: 30, height: 28)
            .background(on ? Color.accentColor : .clear, in: RoundedRectangle(cornerRadius: 7))
            .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .help(name)
    .accessibilityLabel(name)
    .accessibilityAddTraits(on ? .isSelected : [])
}

@MainActor private func chip(_ name: String, on: Bool, @ViewBuilder label: () -> some View, action: @escaping () -> Void) -> some View {
    Button(action: action) {
        label()
            .frame(width: 30, height: 28)
            .background(on ? .white.opacity(0.22) : .clear, in: RoundedRectangle(cornerRadius: 7))
            .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .help(name)
    .accessibilityLabel(name)
    .accessibilityAddTraits(on ? .isSelected : [])
}

private struct Bar: ViewModifier {
    func body(content: Content) -> some View {
        content
            .background(Color(white: 0.13), in: RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(.white.opacity(0.15)))
            .environment(\.colorScheme, .dark)
            .fixedSize()
    }
}
