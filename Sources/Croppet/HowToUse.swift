import SwiftUI

/// The instructions, written for someone who has never used a screenshot tool. The Windows app has the same ones in HowToUse.cs.
@MainActor
enum HowToUse {
    /// With a name it is one of several things to choose from; without, it is the next numbered step.
    struct Line {
        var symbol: String?
        var name: String?
        let text: String
    }
    struct Part {
        let title: String
        let lines: [Line]
    }

    private static func step(_ text: String) -> Line { Line(text: text) }
    private static func item(_ name: String, _ text: String, _ symbol: String? = nil) -> Line { Line(symbol: symbol, name: name, text: text) }

    /// Uses the shortcuts as they are now, and does without them where they have been cleared.
    static var parts: [Part] {
        let open = "click the Croppet icon (square corner brackets in the menu bar, at the top of the screen) and choose Capture Area"
        func or(_ command: Command) -> String { command.shortcut.map { ", or press \($0.spoken)" } ?? "" }
        return [
            Part(title: "Take a screenshot", lines: [
                step((Command.capture.shortcut.map { "Press \($0.spoken) in any app, or \(open)." } ?? "C\(open.dropFirst()).") + " The screen goes darker and stops moving."),
                step("Hold down the left mouse button and drag across the part you want."),
                step("Let go. The tools appear beside the part you chose."),
                step("Click the Copy button\(or(.copy)). A small note says “Copied”."),
                step("Go to your email, chat or document and press Command + V to paste the picture."),
                item("Changed your mind?", "Press Esc to leave without taking anything.", "xmark"),
            ]),
            Part(title: "Choose the part you want", lines: [
                item("A box", "Drag with the left mouse button.", "rectangle.dashed"),
                item("A perfect square", "Hold down Shift while you drag.", "square.dashed"),
                item("Any shape", "Hold down the right mouse button and draw around it. Everything outside your line is left out.", "lasso"),
                item("The whole screen", "Right-click while the screen is dark and choose Select Entire Screen\(or(.selectAll)).", "display"),
                item("Adjust it", "Drag one of the dots on the edge to change the size. Drag inside to move it.", "arrow.up.and.down.and.arrow.left.and.right"),
                item("Start again", "Drag somewhere outside the part you chose. If you have already added something, undo that first.", "arrow.counterclockwise"),
            ]),
            Part(title: "Point things out", lines: [
                step("Click one of the tools beside your screenshot."),
                step("Drag across the picture to draw with it."),
                item("Pen", "Draw freely, like on paper.", Tool.pen.symbol),
                item("Line", "Drag from one end to the other.", Tool.line.symbol),
                item("Arrow", "Drag toward the thing you want to point at.", Tool.arrow.symbol),
                item("Box", "Drag from corner to corner to put a frame around something.", Tool.box.symbol),
                item("Ellipse", "Like the box, but round.", Tool.ellipse.symbol),
                item("Highlighter", "Drag over words to color them, like a marker.", Tool.highlighter.symbol),
                item("Text", "Click where the words should go and type. To change them later, click them with this tool.", Tool.text.symbol),
                item("Color and size", "Use the last two buttons in the column of tools, before you draw.", "paintpalette"),
                item("Undo", "Click the curved arrow\(or(.undo)) to take away the last thing you added.", "arrow.uturn.backward"),
            ]),
            Part(title: "Add a GIF, sticker, emoji or meme", lines: [
                step("Click the GIF button in the column of tools."),
                step("Look through the tabs or type what you are looking for, then click a picture to add it."),
                step("Drag the picture to move it. Drag one of its corners to change its size."),
                item("Remove it", "Right-click the picture and choose Remove Picture.", "trash"),
                item("Keep a favorite", "Click the star on a picture. The star tab shows the ones you kept.", "star"),
                item("No GIF button?", "Click the Croppet icon and turn on GIFs and stickers. They need the internet.", "questionmark"),
            ]),
            Part(title: "Copy or save it", lines: [
                item("Copy", "Click the Copy button\(or(.copy)). Then paste the picture wherever you need it.", "doc.on.doc"),
                item("Save", "Click the Save button\(or(.save)) to keep it as a file. You choose the name and the folder.", "square.and.arrow.down"),
                item("Does the GIF stand still?", "Some apps paste only a still picture. Save the screenshot and attach the file instead.", "photo"),
            ]),
            Part(title: "Copy without the tools", lines: [
                step("Click the Croppet icon and choose keys for one of these two. They have none until you do."),
                item("Copy area instantly", "Drag across the part you want. It is copied as soon as you let go.", "rectangle.dashed"),
                item("Copy screen instantly", "Copies the whole screen at once.", "display"),
            ]),
            Part(title: "Change the shortcuts", lines: [
                step("Click the Croppet icon, then click the shortcut you want to change."),
                step("Press the new keys together. Press Esc if you want no keys for it."),
                item("Put them back", "Click “Reset all” to return every shortcut to how it was.", "arrow.counterclockwise"),
            ]),
            Part(title: "Get the newest version", lines: [
                item("Update", "Click the Croppet icon. When there is a new version, an Update button appears at the top. Click it, and Croppet installs it and opens again.", "arrow.down.circle"),
            ]),
            Part(title: "If something goes wrong", lines: [
                item("Your Mac asks for permission", "Open System Settings, then Privacy & Security, then Screen & System Audio Recording. Turn on Croppet, then quit and reopen it. Your Mac asks again after each update.", "lock"),
                item("The keys do nothing", "Another app may be using them. Choose different ones.", "keyboard"),
                item("The icon is missing", "Open Croppet again from your Applications folder to see its menu.", "viewfinder"),
            ]),
        ]
    }
}

struct HowToUseView: View {
    let parts: [HowToUse.Part]

    var body: some View {
        VStack(alignment: .leading, spacing: 28) {
            ForEach(parts, id: \.title) { part in
                VStack(alignment: .leading, spacing: 8) {
                    Text(part.title).font(.title2.bold()).accessibilityAddTraits(.isHeader)
                    ForEach(Array(part.lines.enumerated()), id: \.offset) { index, line in
                        HStack(alignment: .top, spacing: 12) {
                            badge(line, number: index + 1)
                            text(line).font(.system(size: 14)).lineSpacing(2).padding(.vertical, 5)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
            }
        }
        .textSelection(.enabled)
        .padding(28)
        .frame(maxWidth: 620, alignment: .leading)
        .frame(maxWidth: .infinity)
    }

    private func text(_ line: HowToUse.Line) -> Text {
        line.name.map { Text($0).bold() + Text("  " + line.text) } ?? Text(line.text)
    }

    /// Tools look as they do beside the screenshot.
    @ViewBuilder private func badge(_ line: HowToUse.Line, number: Int) -> some View {
        if line.name == nil {
            Text("\(number)").font(.system(size: 14, weight: .semibold)).foregroundStyle(.white)
                .frame(width: 28, height: 28).background(Color.accentColor, in: Circle())
        } else if let symbol = line.symbol {
            Image(systemName: symbol).font(.system(size: 13, weight: .medium)).foregroundStyle(.white)
                .frame(width: 28, height: 28).background(Color(white: 0.13), in: RoundedRectangle(cornerRadius: 7))
                .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(.white.opacity(0.15)))
                .accessibilityHidden(true)
        }
    }
}

/// An ordinary window, so it can stay open beside other apps while following along.
final class HowToUseWindow: NSWindow {
    init() {
        super.init(contentRect: CGRect(x: 0, y: 0, width: 580, height: 680), styleMask: [.titled, .closable, .miniaturizable, .resizable],
                   backing: .buffered, defer: false)
        title = "How to use Croppet"
        isReleasedWhenClosed = false
        contentMinSize = CGSize(width: 380, height: 300)
        contentView = NSHostingView(rootView: ScrollView { HowToUseView(parts: HowToUse.parts) })
        setContentSize(CGSize(width: 580, height: 680))
        center()
    }

    override func cancelOperation(_ sender: Any?) { close() }

    /// Croppet has no menus, so ⌘W needs handling here.
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        guard event.modifierFlags.intersection(.deviceIndependentFlagsMask) == .command,
              event.charactersIgnoringModifiers == "w" else { return super.performKeyEquivalent(with: event) }
        close()
        return true
    }
}
