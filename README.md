# Liquid Glass for Windows 11

[Русский](README.ru.md) | **English**

A dark "liquid glass" look for Windows 11, installed by an ordinary program, without a command line. A tray icon switches it off and back on.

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

1. Download **[LiquidGlassSetup.exe](https://github.com/platonix13/liquid-glass-windows/releases/latest/download/LiquidGlassSetup.exe)** and run it.
2. Press **Install** and accept the administrator prompt.
3. Wait about a minute. The program:
   - downloads and installs **Windhawk** if it is missing;
   - installs the five Windhawk mods with ready-made settings;
   - turns on the dark theme and adds the tray icon;
   - restarts Explorer and the shell menus, so everything shows up without a reboot.

<img src="docs/screenshots/setup-en.png" alt="Setup window" width="420">

No command line or PowerShell window opens, and the program does not use them. Only Windhawk's own official setup runs them for a moment, hidden. Every program file it downloads is checked against the SHA-256 checksums in `config`. Installing again is safe: it just brings everything back to the saved settings.

### What Windows will ask

- **"Windows protected your PC"** (SmartScreen). The program is not signed with a paid certificate, so Windows does not know the publisher. Click "More info" → "Run anyway".
- **Administrator rights**, once, with "Unknown publisher". Windhawk and its mods cannot be installed without them.
- **Smart App Control**, if it is on, blocks unsigned programs completely and has no button to allow just one. Use the way below, but it may block the mods too.

The program is built from the source code in this repository by [GitHub Actions](.github/workflows/release.yml), and its SHA-256 is on the [release page](https://github.com/platonix13/liquid-glass-windows/releases/latest).

### Without this program

You can set up the same look by hand, using only Windhawk:

1. Install [Windhawk](https://windhawk.net).
2. Install each mod from the table in Windhawk. On the page of the mod open **Advanced**, find **Mod settings**, replace the text with the contents of the settings file, and press **Save**.
3. In Windows settings turn on the dark theme and transparency effects.

| Mod | Settings file |
|---|---|
| [Windows 11 Taskbar Styler](https://windhawk.net/mods/windows-11-taskbar-styler) | [windows-11-taskbar-styler.json](config/windhawk/settings/windows-11-taskbar-styler.json) |
| [Taskbar Dock Animation](https://windhawk.net/mods/taskbar-dock-animation) | [taskbar-dock-animation.json](config/windhawk/settings/taskbar-dock-animation.json) |
| [Windows 11 Start Menu Styler](https://windhawk.net/mods/windows-11-start-menu-styler) | [windows-11-start-menu-styler.json](config/windhawk/settings/windows-11-start-menu-styler.json) |
| [Windows 11 Notification Center Styler](https://windhawk.net/mods/windows-11-notification-center-styler) | [windows-11-notification-center-styler.json](config/windhawk/settings/windows-11-notification-center-styler.json) |
| [Windows 11 File Explorer Styler](https://windhawk.net/mods/windows-11-file-explorer-styler) | [windows-11-file-explorer-styler.json](config/windhawk/settings/windows-11-file-explorer-styler.json) |

Windhawk installs the latest versions of the mods, which may differ from the tested ones below. There is no drop icon this way: switch the mods off and on in Windhawk.

## Tray icon: switch on and off

After installing, a **drop** icon appears among the hidden tray icons (the button next to the clock).

- **Right click → "Switch off (plain Windows)"** turns every mod off, and Windows looks plain again right away. File Explorer windows turn plain after **"Restart Explorer"**.
- **Right click → "Switch Liquid Glass on"** brings everything back.
- **Double click** toggles.
- **"Restart Explorer"** applies the File Explorer look after switching, and helps if the taskbar is drawn wrong.
- **"Save a report"** writes a report for troubleshooting to the desktop.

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

If something looks wrong, right click the drop → **"Save a report"**. It changes nothing, opens one File Explorer window and saves `LiquidGlass-check.txt` to the desktop, without the user and computer names: the Windows build, whether the mods are loaded, and what may get in the way.

## Uninstall

Open **Settings → Apps → Installed apps**, find **Liquid Glass** and press **Uninstall**. The mods are switched off, and the icon, the scheduled task, the Start menu entry and the program are removed. Explorer restarts once.

- Tick "Also delete the five mods from Windhawk" to delete the mods too.
- Windhawk stays installed. Remove it in the same list if you do not need it.

If you installed a version made of `.cmd` files, run the new program over it: it replaces the old one.

## Your own changes

If you change mod settings in Windhawk and want to save them to the repository, run:

```powershell
powershell -ExecutionPolicy Bypass -File tools\export-config.ps1
```

The script updates the `config` folder; then commit the changes. A new `<Version>` in `src/LiquidGlass/LiquidGlass.csproj` on `main` publishes a new release.

## Requirements

- Windows 11 x64.
- The latest Windows updates. Tested on clean Windows 11 in a virtual machine (install, switch off and on, uninstall): 22H2 (22621.6060), 23H2 (22631.7714), 24H2 (26100.10253), 25H2 (26200.10253), 26H2 (26300.10253).
- On 21H2 only Start, Quick Settings, notifications and the calendar are glass: the taskbar and File Explorer stay plain. 22H2 without updates has no dock. 26H1 has not been tested.
- Internet access during installation.

## Layout

```
src/LiquidGlass/              the program: setup window, tray icon, uninstaller (C#)
config/                       versions, checksums, mod settings; built into the program
tools/export-config.ps1       save the current settings into config
tests/vm/                     tests on clean Windows 11 releases
docs/screenshots/             images for this README
```

Build: `dotnet build src/LiquidGlass -c Release -o out` (.NET SDK 8 or newer). The program runs on .NET Framework 4.8, which is a part of Windows 11.

Options for automation: `/install /silent`, `/uninstall /silent`, `/keep-taskbar`, `/remove-mods`, `/lang en`, `/lang ru`.

## Licenses

- The code in this repository is MIT licensed, see `LICENSE`.
- Windhawk and the mods belong to their authors and are downloaded from official sources during installation.
