# Marquee

A small screenshot tool for macOS that lives in the menu bar. Press a shortcut, drag over part of the screen, mark it up, then right-click and copy.

![Marking up a selected area, with the toolbar on the left and the colour picker open](docs/markup.png)

## What it does

- Captures any area of the screen from a shortcut you choose.
- Draws freehand lines, straight lines, arrows, boxes, ellipses, highlights and text, in six colours and three sizes.
- Copies the marked-up image at full resolution, or saves it as a PNG.
- Stays out of the way: no Dock icon and no window, only a menu bar icon.

## Requirements

- A Mac with Apple silicon (M1 or later)
- macOS 14 or later
- Apple's command line tools, which you can install with `xcode-select --install`

There is no ready-made download. You build the app on your own Mac with one command.

## Install

```bash
git clone https://github.com/PURDUEJA/marquee.git
cd marquee
scripts/install.sh
```

This builds Marquee, copies it to `/Applications` and starts it. Look for the square corner brackets in the menu bar.

The first time you capture, macOS asks for Screen Recording permission. Turn Marquee on in System Settings → Privacy & Security → Screen & System Audio Recording, then quit and reopen it.

## Use

1. Press ⇧⌘9, or click the menu bar icon and choose Capture Area.
2. Drag to select an area. Drag the dots to resize it, or drag inside it to move it.
3. Pick a tool from the toolbar and draw. The colour and size buttons open small pickers.
4. Right-click and choose Copy.

| Key | Action |
| --- | --- |
| ⌘C | Copy the image and close |
| ⌘S | Save as a PNG |
| ⌘Z | Undo the last mark |
| ⌘A | Select the whole screen |
| Esc | Finish typing, or cancel |

### Settings

<img src="docs/dropdown.png" width="240" alt="The menu bar dropdown: Capture Area, Shortcut, Open at login, Quit">

Click the menu bar icon to change the shortcut or open Marquee at login. If the icon is hidden, open Marquee from Applications to get the same dropdown.

To use one of macOS's own screenshot shortcuts, such as ⇧⌘4, first turn it off in System Settings → Keyboard → Keyboard Shortcuts → Screenshots.

## Permissions and privacy

- **Screen Recording** is the only permission Marquee asks for. It is used to take a picture of the screen when you start a capture.
- Marquee makes no network connections and collects nothing.
- Images go only to your clipboard, or to a file when you choose Save. The only things it stores are your shortcut and whether it has already asked for permission.

## Known limits

- After you update or rebuild Marquee, macOS may stop recognising it and block captures even though the permission looks switched on. Run `tccutil reset ScreenCapture io.github.purdueja.marquee`, then capture again and allow it.
- The app is not notarised by Apple, so a copy built on one Mac may be blocked if you send it to another. Build it on each Mac instead.
- A selection stays within one screen.

## Uninstall

Turn off "Open at login" and quit Marquee, move it from Applications to the Trash, then remove its permission and settings:

```bash
tccutil reset ScreenCapture io.github.purdueja.marquee
defaults delete io.github.purdueja.marquee
```

## Development

```bash
scripts/test.sh
```

`scripts/install.sh --keep-permission` signs the app so that the Screen Recording permission survives rebuilds. Use it only on your own development Mac: another app there could claim the same name and use that permission.

To redraw the pictures above, run `MARQUEE_SNAPSHOTS="$PWD/docs" scripts/test.sh`. To redraw the icon, run `swift scripts/make-icon.swift`.

## License

[MIT](LICENSE)
