# Croppet

A small screenshot tool for macOS that lives in the menu bar. Press a shortcut, drag over part of the screen, mark it up, then right-click and copy.

Try it in your browser: https://purdueja.github.io/croppet/

![Marking up a selected area, with the toolbar on the right and the colour picker open](docs/markup.png)

## What it does

- Captures any area of the screen with shortcuts you choose.
- Draws freehand lines, straight lines, arrows, boxes, ellipses, highlights and text, in six colours and three sizes.
- Copies the marked-up image at full resolution, or saves it as a PNG.
- Stays out of the way: no Dock icon and no window, only a menu bar icon.

## Requirements

- A Mac with Apple silicon (M1 or later)
- macOS 14 or later

## Install

1. Download `Croppet.dmg` from the [latest release](https://github.com/PURDUEJA/croppet/releases/latest).
2. Open it and drag Croppet to Applications.
3. Open Croppet from Applications. macOS blocks it the first time, because the app is not registered with Apple. Choose Done.
4. Go to System Settings → Privacy & Security, scroll down and choose Open Anyway next to Croppet. You only do this once per version.

Look for the square corner brackets in the menu bar.

The first time you capture, macOS asks for Screen Recording permission. Turn Croppet on in System Settings → Privacy & Security → Screen & System Audio Recording, then quit and reopen it.

### Check the download

Apple has not checked this app for malware, so only download it from this repository. GitHub builds each release from the code here and signs a record of it. With the [GitHub CLI](https://cli.github.com) you can confirm your copy is that build:

```bash
gh attestation verify ~/Downloads/Croppet.dmg --repo PURDUEJA/croppet
```

### Build it yourself

This avoids the macOS warning. You need Apple's command line tools (`xcode-select --install`).

```bash
git clone https://github.com/PURDUEJA/croppet.git
cd croppet
scripts/install.sh
```

## Use

1. Press ⇧⌘9, or click the menu bar icon and choose Capture Area.
2. Drag to select an area. Drag the dots to resize it, or drag inside it to move it.
3. Pick a tool from the toolbar and draw. The colour and size buttons open small pickers.
4. Right-click and choose Copy.

| Standard key | Action |
| --- | --- |
| ⌘C | Copy the image and close |
| ⌘S | Save as a PNG |
| ⌘Z | Undo the last mark |
| ⌘A | Select the whole screen |
| Esc | Finish typing, or cancel |

### Settings

<img src="docs/dropdown.png" width="280" alt="The menu bar dropdown: Capture Area, five shortcuts, Open at login, Quit">

Click the menu bar icon to change shortcuts or open Croppet at login. To change one, click it and press the new keys. Esc always cancels and cannot be changed. If the icon is hidden, open Croppet from Applications to get the same dropdown.

To use one of macOS's own screenshot shortcuts, such as ⇧⌘4, first turn it off in System Settings → Keyboard → Keyboard Shortcuts → Screenshots.

## Permissions and privacy

- **Screen Recording** is the only permission Croppet asks for. It is used to take a picture of the screen when you start a capture.
- Croppet makes no network connections and collects nothing.
- Images go only to your clipboard, or to a file when you choose Save. The only things it stores are your shortcuts and whether it has already asked for permission.

## Known limits

- After you update or rebuild Croppet, macOS may stop recognising it and block captures even though the permission looks switched on. Run `tccutil reset ScreenCapture io.github.purdueja.croppet`, then capture again and allow it.
- A selection stays within one screen.

## Uninstall

Turn off "Open at login" and quit Croppet, move it from Applications to the Trash, then remove its permission and settings:

```bash
tccutil reset ScreenCapture io.github.purdueja.croppet
defaults delete io.github.purdueja.croppet
```

## Development

```bash
scripts/test.sh
```

To publish a version, set `VERSION` in `scripts/build.sh`, commit, then push a matching tag such as `v0.3.0`. GitHub tests, builds and releases it.

`scripts/install.sh --keep-permission` signs the app so that the Screen Recording permission survives rebuilds. Use it only on your own development Mac: another app there could claim the same name and use that permission.

To redraw the pictures above, run `CROPPET_SNAPSHOTS="$PWD/docs" scripts/test.sh`. To redraw the icon, run `swift scripts/make-icon.swift`.

## License

[MIT](LICENSE)
