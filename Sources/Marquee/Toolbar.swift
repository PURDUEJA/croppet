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

struct Toolbar: View {
    @ObservedObject var state: ToolState
    let changed: () -> Void
    let undo: () -> Void
    let copy: () -> Void
    let save: () -> Void
    let close: () -> Void

    var body: some View {
        HStack(spacing: 2) {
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
            ForEach(ToolState.colors, id: \.name) { item in
                chip(item.name, on: state.color == item.color) {
                    Circle().fill(Color(nsColor: item.color))
                        .overlay(Circle().strokeBorder(.white.opacity(0.35), lineWidth: 1))
                        .frame(width: 14, height: 14)
                } action: {
                    state.color = item.color
                    changed()
                }
            }
            separator
            ForEach(ToolState.widths, id: \.name) { item in
                chip(item.name, on: state.width == item.width) {
                    Circle().fill(.white).frame(width: 3 + item.width, height: 3 + item.width)
                } action: {
                    state.width = item.width
                    changed()
                }
            }
            separator
            button("Undo (⌘Z)", "arrow.uturn.backward", action: undo)
            button("Save (⌘S)", "square.and.arrow.down", action: save)
            button("Copy (⌘C)", "doc.on.doc", action: copy)
            button("Cancel (Esc)", "xmark", action: close)
        }
        .padding(5)
        .background(Color(white: 0.13), in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(.white.opacity(0.15)))
        .environment(\.colorScheme, .dark)
        .fixedSize()
    }

    private var separator: some View {
        Rectangle().fill(.white.opacity(0.15)).frame(width: 1, height: 18).padding(.horizontal, 4)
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
                .frame(width: 22, height: 28)
                .background(on ? .white.opacity(0.22) : .clear, in: RoundedRectangle(cornerRadius: 7))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(name)
        .accessibilityLabel(name)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}
