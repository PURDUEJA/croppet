import SwiftUI

final class ToolState: ObservableObject {
    static let colors: [(name: String, color: NSColor)] = [
        ("Red", .systemRed), ("Yellow", .systemYellow), ("Green", .systemGreen),
        ("Blue", .systemBlue), ("White", .white), ("Black", .black),
    ]
    static let widths: [(name: String, width: CGFloat)] = [("Thin", 2), ("Medium", 4), ("Thick", 8)]

    @Published var tool: Tool?
    @Published var color = NSColor.systemRed
    @Published var width: CGFloat = 4
}

enum Picker { case color, width }

private extension VerticalAlignment {
    enum PickerRow: AlignmentID {
        static func defaultValue(in d: ViewDimensions) -> CGFloat { d[VerticalAlignment.center] }
    }
    static let pickerRow = VerticalAlignment(PickerRow.self)
}

/// A column of tools. The colour and size buttons open a small picker beside the column.
struct Toolbar: View {
    static let columnWidth: CGFloat = 40

    @ObservedObject var state: ToolState
    var picker: Picker?
    var pickerOnLeft = false
    let toggle: (Picker) -> Void
    let changed: () -> Void
    let undo: () -> Void
    let copy: () -> Void
    let save: () -> Void
    let close: () -> Void

    var body: some View {
        HStack(alignment: .pickerRow, spacing: 6) {
            if pickerOnLeft { pickerView }
            column
            if !pickerOnLeft { pickerView }
        }
        .environment(\.colorScheme, .dark)
        .fixedSize()
    }

    private var column: some View {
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
            separator
            opener(.color, "Color") { swatch(state.color) }
            opener(.width, "Size") { dot(state.width) }
            separator
            button("Undo (\(Command.undo.shortcut.label))", "arrow.uturn.backward", action: undo)
            button("Save (\(Command.save.shortcut.label))", "square.and.arrow.down", action: save)
            button("Copy (\(Command.copy.shortcut.label))", "doc.on.doc", action: copy)
            button("Cancel (Esc)", "xmark", action: close)
        }
        .frame(width: Self.columnWidth)
        .padding(.vertical, 5)
        .modifier(Bar())
    }

    @ViewBuilder private var pickerView: some View {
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
        case nil:
            EmptyView()
        }
    }

    // Only the open button may set the guide: SwiftUI averages it when several do.
    @ViewBuilder private func opener(_ kind: Picker, _ name: String, @ViewBuilder label: () -> some View) -> some View {
        let button = chip(name, on: picker == kind, label: label) { toggle(kind) }
        if picker == kind {
            button.alignmentGuide(.pickerRow) { $0[VerticalAlignment.center] }
        } else {
            button
        }
    }

    private func swatch(_ color: NSColor) -> some View {
        Circle().fill(Color(nsColor: color))
            .overlay(Circle().strokeBorder(.white.opacity(0.35), lineWidth: 1))
            .frame(width: 16, height: 16)
    }

    private func dot(_ width: CGFloat) -> some View {
        Circle().fill(.white).frame(width: 3 + width, height: 3 + width)
    }

    private var separator: some View {
        Rectangle().fill(.white.opacity(0.15)).frame(width: 22, height: 1).padding(.vertical, 3)
    }

    private func button(_ name: String, _ symbol: String, on: Bool = false, action: @escaping () -> Void) -> some View {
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

    private func chip(_ name: String, on: Bool, @ViewBuilder label: () -> some View, action: @escaping () -> Void) -> some View {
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
}

private struct Bar: ViewModifier {
    func body(content: Content) -> some View {
        content
            .background(Color(white: 0.13), in: RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(.white.opacity(0.15)))
    }
}
