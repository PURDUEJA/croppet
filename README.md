# Marquee

A screenshot tool for macOS that lives in the menu bar. Press a shortcut, drag over an area, mark it up, right-click, Copy.

## Install

Works on every Apple silicon Mac (M1 and later) running macOS 14 or later. Needs Apple's command line tools (`xcode-select --install`).

```bash
scripts/install.sh
```

This builds the app, puts it in `/Applications` and starts it. On the first capture, macOS asks for Screen Recording permission: turn Marquee on, then quit and reopen it.

## Use

1. Press ⇧⌘9, or click the menu bar icon and choose Capture Area.
2. Drag to select. Drag the dots to resize, or drag inside to move.
3. Pick a tool: pen, line, arrow, box, ellipse, highlighter or text. The colour and size buttons open small pickers.
4. Right-click and choose Copy, or press ⌘C.

| Key | Does |
| --- | --- |
| ⌘C | Copy the image and close |
| ⌘S | Save as PNG |
| ⌘Z | Undo the last mark |
| ⌘A | Select the whole screen |
| Esc | Finish typing, or cancel |

Change the shortcut and "Open at login" from the menu bar icon. If the icon is ever hidden, open Marquee from Applications to get the same dropdown. To use one of macOS's own screenshot shortcuts, such as ⇧⌘4, first turn it off in System Settings → Keyboard → Keyboard Shortcuts → Screenshots.

## Test

```bash
scripts/test.sh
```
