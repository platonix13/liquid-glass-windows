# Liquid Glass for Windows 11

[Русский](README.ru.md) | **English**

A dark "liquid glass" look for Windows 11, installed in one click. A tray icon switches it off and back on.

![Start menu in the Liquid Glass style](docs/screenshots/start-menu-en.png)

What changes:

- **Taskbar** becomes a centred glass dock. Icons grow on hover, and the tray and clock sit on a separate glass plate on the right.
- **Start menu** gets the same glass style.
- **Quick Settings, the notification center and the calendar** are glass too. Switched-on tiles, the volume slider and the selected day are light grey instead of blue.
- **File Explorer** windows are glass: the background shows through, blurred.
- **Keyboard layout switcher** and **volume pop-up** match the same style.
- **Windows theme**: dark mode, transparency on, taskbar auto-hide.

| Liquid Glass | Plain Windows |
|---|---|
| ![Liquid Glass taskbar](docs/screenshots/taskbar-liquid-glass.png) | ![Plain taskbar](docs/screenshots/taskbar-classic.png) |

<p>
  <img src="docs/screenshots/quick-settings-en.png" alt="Quick Settings" width="370">
  <img src="docs/screenshots/tray-menu-en.png" alt="Tray icon menu" width="460">
</p>

## Install

1. Click **Code → Download ZIP** and unpack it into any folder.
2. Run **`install.cmd`** and accept the administrator prompt.
   If Windows shows "Windows protected your PC", click "More info" → "Run anyway".
3. Wait about a minute. The installer:
   - downloads and silently installs **Windhawk** if it is missing;
   - installs the five Windhawk mods with ready-made settings;
   - turns on the dark theme and adds the tray icon;
   - restarts Explorer and the shell menus, so everything shows up without a reboot.

Every download is checked against the SHA-256 checksums in `config`. Running the installer again is safe: it just brings everything back to the saved settings.

Options (add them after `install.cmd`):

| Option | What it does |
|---|---|
| `-KeepTaskbar` | do not turn on taskbar auto-hide |
| `-Lang en` / `-Lang ru` | language of the installer and the tray menu (default: the language of Windows) |

## Tray icon: switch on and off

After installing, a **drop** icon appears among the hidden tray icons (the button next to the clock).

- **Right click → "Switch off (plain Windows)"** turns every mod off, and Windows looks plain again right away. File Explorer windows turn plain after **"Restart Explorer"**.
- **Right click → "Switch Liquid Glass on"** brings everything back.
- **Double click** toggles.
- **"Restart Explorer"** applies the File Explorer look after switching, and helps if the taskbar is drawn wrong.

The icon starts at sign-in through the `LiquidGlassWindows` scheduled task with administrator rights, so switching never shows a UAC prompt. If you removed the icon, bring it back from Start → **Liquid Glass**.

## What gets installed

| Component | Version | Source |
|---|---|---|
| [Windhawk](https://windhawk.net) | 1.7.3 | GitHub release ramensoftware/windhawk |
| Windows 11 Taskbar Styler | 1.11.2 | mods.windhawk.net |
| Taskbar Dock Animation | 1.9.2 | mods.windhawk.net |
| Windows 11 Start Menu Styler | 1.4.1 | mods.windhawk.net |
| Windows 11 Notification Center Styler | 1.8 | mods.windhawk.net |
| Windows 11 File Explorer Styler | 1.7.2 | mods.windhawk.net |

The mods are the prebuilt files from the official Windhawk server, the same ones Windhawk installs itself. Their settings are in `config/windhawk/settings`. Earlier versions also installed ExplorerBlurMica for File Explorer. On current Windows builds it paints the command bar black, so the installer removes it when you update.

## Troubleshooting

If something looks wrong, run **`check.cmd`**. It changes nothing, opens one File Explorer window and saves `LiquidGlass-check.txt` to the desktop, without the user and computer names: the Windows build, whether the mods are loaded, and what may get in the way.

## Uninstall

Run **`uninstall.cmd`**. It switches the mods off and removes the icon, the scheduled task and the Start menu entry. Explorer restarts once.

- `uninstall.cmd -RemoveMods` also deletes the mods.
- Windhawk stays installed. Remove it in Settings → Apps if you do not need it.

## Your own changes

If you change mod settings in Windhawk and want to save them to the repository, run:

```powershell
powershell -ExecutionPolicy Bypass -File tools\export-config.ps1
```

The script updates the `config` folder; then commit the changes.

## Requirements

- Windows 11 x64.
- The latest Windows updates. Tested on clean Windows 11 in a virtual machine (install, switch off and on, uninstall): 22H2 (22621.6060), 23H2 (22631.7714), 24H2 (26100.10253), 25H2 (26200.10253), 26H2 (26300.10253).
- On 21H2 only Start, Quick Settings, notifications and the calendar are glass: the taskbar and File Explorer stay plain. 22H2 without updates has no dock. 26H1 has not been tested.
- Internet access during installation.

## Layout

```
install.cmd / uninstall.cmd   start install / uninstall
app/                          tray icon (LiquidGlass.ps1)
scripts/                      installer, uninstaller, shared helpers
config/                       versions, checksums, mod settings
tools/export-config.ps1       save the current settings into config
docs/screenshots/             images for this README
```

## Licenses

- The scripts in this repository are MIT licensed, see `LICENSE`.
- Windhawk and the mods belong to their authors and are downloaded from official sources during installation.
