# Croppet

A small screenshot tool for Windows and Mac that lives beside the clock or in the menu bar. Press a shortcut, drag over part of the screen, mark it up, then right-click and copy.

Try it in your browser: https://purdueja.github.io/croppet/

![Marking up a selected area, with the tools on the right, undo, save, copy and close below, and the colour picker open](docs/markup.png)

## What it does

- Captures any area of the screen with shortcuts you choose.
- Draws freehand lines, straight lines, arrows, boxes, ellipses, highlights and text, in six colours and three sizes. Click finished text with the text tool to edit it. Long text wraps at the edge of the selected area.
- Copies the marked-up image at full resolution, or saves it as a PNG.
- Stays out of the way: no window and no taskbar or Dock button, only a small icon.

## Requirements

- **Windows:** Windows 11, or Windows 10 version 1803 or later
- **Mac:** Apple silicon (M1 or later) and macOS 14 or later

## Install on Windows

1. Download the Windows installer, which ends in `.msi`, from the [latest release](https://github.com/PURDUEJA/croppet/releases/latest) and open it. It installs for you only and needs no administrator rights.
2. Windows may say it protected your PC, because the app is not registered with Microsoft. Choose More info, then Run anyway. You only do this once per version.

Look for the square corner brackets beside the clock. Windows may hide them behind the ^ arrow; drag them onto the taskbar to keep them in view.

## Install on a Mac

1. Download the Mac installer, which ends in `.dmg`, from the [latest release](https://github.com/PURDUEJA/croppet/releases/latest).
2. Open it and drag Croppet to Applications.
3. Open Croppet from Applications. macOS blocks it the first time, because the app is not registered with Apple. Choose Done.
4. Go to System Settings → Privacy & Security, scroll down and choose Open Anyway next to Croppet. You only do this once per version.

Look for the square corner brackets in the menu bar.

The first time you capture, macOS asks for Screen Recording permission. Turn Croppet on in System Settings → Privacy & Security → Screen & System Audio Recording, then quit and reopen it.

## Check the download

Neither Apple nor Microsoft has checked this app for malware, so only download it from this repository. GitHub builds each release from the code here and signs a record of it. With the [GitHub CLI](https://cli.github.com) you can confirm your copy is that build. Change `0.8.0` to the version you downloaded:

```bash
gh attestation verify Croppet-0.8.0-Installer.msi --repo PURDUEJA/croppet
gh attestation verify Croppet-0.8.0-Installer.dmg --repo PURDUEJA/croppet
```

## Build it yourself

This avoids the warnings above.

On Windows you need [Git](https://git-scm.com/downloads/win). The compiler comes with Windows:

```powershell
git clone https://github.com/PURDUEJA/croppet.git
cd croppet
powershell -ExecutionPolicy Bypass -File windows\install.ps1
```

On a Mac you need Apple's command line tools (`xcode-select --install`):

```bash
git clone https://github.com/PURDUEJA/croppet.git
cd croppet
scripts/install.sh
```

## Use

1. Press Ctrl+Shift+9 on Windows or ⇧⌘9 on a Mac, or click the icon and choose Capture Area.
2. Drag to select an area. Drag the dots to resize it, or drag inside it to move it.
3. Pick a tool from the toolbar and draw. The colour and size buttons open small pickers.
4. Right-click and choose Copy.

| Windows | Mac | Action |
| --- | --- | --- |
| Ctrl+C | ⌘C | Copy the image and close |
| Ctrl+S | ⌘S | Save as a PNG |
| Ctrl+Z | ⌘Z | Undo the last mark |
| Ctrl+A | ⌘A | Select the whole screen |
| Esc | Esc | Finish typing, or cancel |

### Settings

<img src="docs/dropdown-windows.png" width="280" alt="The dropdown on Windows: Capture Area, five shortcuts, Open at login, Quit"> <img src="docs/dropdown.png" width="280" alt="The same dropdown on a Mac, with ⌘ shortcuts">

Click the icon to change shortcuts or open Croppet at login. To change a shortcut, click it and press the new keys. Esc always cancels and cannot be changed. If the icon is hidden, open Croppet again from the Start menu or Applications to get the same dropdown.

Your system may already use the keys you want for its own screenshots:

- **Windows:** to use Print Screen, first search Windows Settings for "Print Screen" and turn off the option that opens screen capture.
- **Mac:** to use ⇧⌘4, first turn it off in System Settings → Keyboard → Keyboard Shortcuts → Screenshots.

## Permissions and privacy

- On a Mac, **Screen Recording** is the only permission Croppet asks for. It is used to take a picture of the screen when you start a capture. On Windows it needs no permission.
- Croppet makes no network connections and collects nothing.
- Images go only to your clipboard, or to a file when you choose Save. On Windows, copied images are marked so that clipboard sync does not send them to your other devices.
- The only things it stores are your shortcuts, whether to open at login and, on a Mac, whether it has already asked for permission.

## Known limits

- A selection stays within one screen.
- **Windows 11:** Smart App Control, if it is on, can block apps that are not registered with Microsoft, with no way to allow just one.
- **Mac:** after you update or rebuild Croppet, macOS may stop recognising it and block captures even though the permission looks switched on. Run `tccutil reset ScreenCapture io.github.purdueja.croppet`, then capture again and allow it.

## Uninstall

**Windows:** remove Croppet in Settings → Apps. Its settings go with it.

**Mac:** turn off "Open at login" and quit Croppet, move it from Applications to the Trash, then remove its permission and settings:

```bash
tccutil reset ScreenCapture io.github.purdueja.croppet
defaults delete io.github.purdueja.croppet
```

## Development

The Windows app is in `windows/Croppet` and the Mac app in `Sources/Croppet`. Run the tests with:

```bash
scripts/test.sh
```

```powershell
powershell -ExecutionPolicy Bypass -File windows\test.ps1
```

To publish a version, set `VERSION` in `scripts/build.sh`, which both apps use, commit, then push a matching tag such as `v1.2.3`. GitHub tests, builds and releases both. The release notes list the `feat` and `fix` commits since the last version, so word those for the people who use the app.

On a Mac, `scripts/install.sh --keep-permission` signs the app so that the Screen Recording permission survives rebuilds. Use it only on your own development Mac: another app there could claim the same name and use that permission.

To redraw the pictures above, run `CROPPET_SNAPSHOTS="$PWD/docs" scripts/test.sh` on a Mac, or `powershell -ExecutionPolicy Bypass -File windows\test.ps1 -Pictures docs` on Windows. To redraw the icons, run `swift scripts/make-icon.swift` or `powershell -ExecutionPolicy Bypass -File windows\make-icon.ps1`.

## License

[MIT](LICENSE)
