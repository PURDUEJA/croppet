# Croppet

Edit and design your screenshots before you send them. Croppet is a small, free screenshot tool for Windows and Mac. Press a shortcut, drag over part of the screen, point things out or add a GIF, then copy. You never have to open another app to edit it.

Try it in your browser: https://purdueja.github.io/croppet/

![A finished screenshot of a made-up report, with a dancing lemon, a WOW sticker, a red box and the words Best week yet](docs/result.gif)

![The same screenshot being made, with the tools on the right and the GIF menu open beside them](docs/markup.png)

## What it does

- Captures any area of the screen with shortcuts you choose: a box, a perfect square or any shape you draw.
- Copies an area or the whole screen in one go, without the tools, if you give that a shortcut.
- Shows a small, silent "Copied" note in the corner when you copy, and updates itself from a button in its dropdown when a new version is out.
- Draws freehand lines, straight lines, arrows, boxes, ellipses, highlights and text, in six colours and three sizes. Click finished text with the text tool to edit it. Long text wraps at the edge of the selected area.
- Adds GIFs, stickers, emojis and memes. KLIPY is the search engine behind them, so you see what is new and popular. Nobody needs an account or a key.
- Copies or saves a moving GIF when something in the screenshot moves, and a full-resolution PNG when nothing does.
- Stays out of the way: no window and no taskbar or Dock button, only a small icon.

## Requirements

- **Windows:** Windows 11, or Windows 10 version 1803 or later
- **Mac:** Apple silicon (M1 or later) and macOS 14 or later

## Install on Windows

1. Download the Windows installer, which ends in `.msi`, from the [latest release](https://github.com/PURDUEJA/croppet/releases/latest) and open it. It installs for you only and needs no administrator rights.
2. Windows may say it protected your PC, because the app is not registered with Microsoft. Choose More info, then Run anyway. You only do this when you install from a download, not when Croppet updates itself.

Look for the square corner brackets beside the clock. Windows may hide them behind the ^ arrow; drag them onto the taskbar to keep them in view.

## Install on a Mac

1. Download the Mac installer, which ends in `.dmg`, from the [latest release](https://github.com/PURDUEJA/croppet/releases/latest).
2. Open it and drag Croppet to Applications.
3. Open Croppet from Applications. macOS blocks it the first time, because the app is not registered with Apple. Choose Done.
4. Go to System Settings → Privacy & Security, scroll down and choose Open Anyway next to Croppet. You only do this when you install from a download, not when Croppet updates itself.

Look for the square corner brackets in the menu bar.

The first time you capture, macOS asks for Screen Recording permission. Turn Croppet on in System Settings → Privacy & Security → Screen & System Audio Recording, then quit and reopen it.

## Check the download

Neither Apple nor Microsoft has checked this app for malware, so only download it from this repository. GitHub builds each release from the code here and signs a record of it. With the [GitHub CLI](https://cli.github.com) you can confirm your copy is that build. Change `1.4.0` to the version you downloaded:

```bash
gh attestation verify Croppet-1.4.0-Installer.msi --repo PURDUEJA/croppet
gh attestation verify Croppet-1.4.0-Installer.dmg --repo PURDUEJA/croppet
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
2. Drag to select an area. Hold Shift for a perfect square, or drag with the right button to draw around any shape. Drag the dots to resize it, or drag inside it to move it.
3. Press GIF to add a picture, or pick a tool and draw. The colour and size buttons open small pickers.
4. Right-click and choose Copy. A small "Copied" note appears in the corner for a moment.

When you draw around a shape, everything outside the line is see-through in the copied or saved picture. Apps that take only plain pictures from the clipboard may show it as white or black.

| Windows | Mac | Action |
| --- | --- | --- |
| Ctrl+C | ⌘C | Copy the image and close |
| Ctrl+S | ⌘S | Save as a GIF if anything moves, or a PNG |
| Ctrl+Z | ⌘Z | Undo the last mark |
| Ctrl+A | ⌘A | Select the whole screen |
| Esc | Esc | Finish typing, or cancel |

### Settings

<img src="docs/dropdown-windows.png" width="280" alt="The dropdown on Windows: Capture Area, seven shortcuts, Open on startup, GIFs and stickers, How to use Croppet, Quit"> <img src="docs/dropdown.png" width="280" alt="The same dropdown on a Mac, with ⌘ shortcuts">

Click the icon to change shortcuts, open Croppet on startup, turn GIFs off or read "How to use Croppet", which explains everything step by step. To change a shortcut, click it and press the new keys, or press Esc to leave it without any. Click it again to keep the old keys. While capturing, Esc always cancels. If a newer version is out, a button there installs it and reopens Croppet. If the icon is hidden, open Croppet again from the Start menu or Applications to get the same dropdown.

Two more shortcuts skip the tools. They have no keys until you set them:

- **Copy area instantly** copies the area as soon as you let go of the mouse.
- **Copy screen instantly** copies the whole screen the pointer is on.

Your system may already use the keys you want for its own screenshots:

- **Windows:** to use Print Screen, first search Windows Settings for "Print Screen" and turn off the option that opens screen capture.
- **Mac:** to use ⇧⌘4, first turn it off in System Settings → Keyboard → Keyboard Shortcuts → Screenshots.

### GIFs, stickers, emojis and memes

1. Select an area and press GIF in the toolbar.
2. Search, or pick from what is popular. The tabs switch between GIFs, stickers, emojis and memes. Press the star on one to keep it; the star tab shows the ones you kept.
3. Drag the picture to move it, or drag a corner to resize it. Right-click it to remove it.

If anything in the screenshot moves, it is copied and saved as a GIF, otherwise as a PNG. GIFs show at most 256 colours a frame, and large areas are made smaller so the file is not huge. Some apps take only still pictures from the clipboard. For those, save the GIF and attach the file.

The pictures come from [KLIPY](https://klipy.com) and need an internet connection. To hide them, click the icon and turn off GIFs and stickers.

## Permissions and privacy

- On a Mac, **Screen Recording** is the only permission Croppet asks for. It is used to take a picture of the screen when you start a capture. On Windows it needs no permission.
- Your screenshots are never uploaded, and Croppet collects nothing about you.
- Croppet goes online for two things. When you open its dropdown, at most once an hour, it asks GitHub which version is the newest. If you press the update button, it downloads that version from GitHub too. GitHub sees your IP address, and nothing else about you is sent.
- The other is the GIF menu, and only when you open it. What you search for goes straight to KLIPY, which also supplies the pictures, so KLIPY sees it and your IP address, as any website does. No cookies are kept.
- Images go only to your clipboard, or to a file when you choose Save. On Windows, copied images are marked so that clipboard sync does not send them to your other devices.
- It stores your shortcuts, whether to open on startup, whether GIFs are on, the web addresses of the pictures you starred and, on a Mac, which build last asked for permission. The last GIF you copied is kept as a temporary file so that you can paste it.

## Known limits

- A selection stays within one screen.
- **Windows 11:** Smart App Control, if it is on, can block apps that are not registered with Microsoft, with no way to allow just one.
- **Mac:** the first time you update from version 1.3.0 or older, macOS asks for Screen Recording once more. Later updates keep the permission. If you build Croppet yourself, macOS asks again after each build. If captures stay blocked although the permission looks switched on, run `tccutil reset ScreenCapture io.github.purdueja.croppet`, then capture again and allow it.

## Uninstall

**Windows:** remove Croppet in Settings → Apps. Its settings go with it.

**Mac:** turn off "Open on startup" and quit Croppet, move it from Applications to the Trash, then remove its permission and settings:

```bash
tccutil reset ScreenCapture io.github.purdueja.croppet
defaults delete io.github.purdueja.croppet
```

## License

[MIT](LICENSE). The "Powered by KLIPY" logo belongs to KLIPY and is not covered by it.
