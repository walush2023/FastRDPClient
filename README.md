# Fast RDP Client

**An open-source Remote Desktop (RDP) client for the Mac, tuned for high frame rates.**

For Apple Silicon Macs running macOS 14 or later, connecting to Windows PCs.

English | [繁體中文](README.zh-TW.md)

Fast RDP Client looks and works like Windows App (saved PCs, groups, the same per-PC settings), but it exposes the performance options Windows App keeps hidden: **UDP transport**, **H.264 AVC444**, and **uncapped frame rate**. Together with a few Windows-side tweaks, a 1080p desktop that Windows caps at about 30 fps runs at **75+ fps** on a LAN.

## Measured

1920×1080, a full-screen animation on Windows 11 (QEMU VM, no GPU), Mac mini on wired LAN:

| Setup | Average fps | Codec |
|---|---|---|
| Windows defaults | 32 | ClearCodec |
| Windows tweaks applied, TCP | 78 | AVC444 |
| Windows tweaks applied, UDP | 75 | AVC444 |
| Windows tweaks applied, UDP through Fast RDP Client's local relay (default) | 72 | AVC444 |

On a sub-millisecond LAN, UDP and TCP perform about the same. UDP helps on links with latency or packet loss, such as Wi-Fi or connecting from outside your home.

## Features

- **Saved PCs**: grid or list view, groups, search, recently used, duplicate, delete
- **Per-PC settings**, following Windows App's "Add PC" dialog:

| Tab | Settings |
|---|---|
| General | Host / IP, port, friendly name, group, user name, domain, password (in Keychain), reconnect automatically, admin session |
| Display | Resolution (match display / match window / presets / custom), update resolution on resize, scale, full screen, use all monitors, fit session to window, color quality |
| Devices & Audio | Clipboard (text/images and files, each both / to remote / to Mac / off), printers, smart cards, microphone, where sound plays |
| Folders | Redirect any folder, share your home folder |
| Performance | UDP preferred or TCP only, codec, uncapped frame rate, network type, wallpaper / themes / ClearType / animations |
| Gateway | RD Gateway host, port, separate credentials, bypass for local addresses |
| Advanced | Certificate policy, security protocol (NLA / TLS / RDP), RemoteApp, alternate shell, load-balance info, keyboard layout, extra FreeRDP arguments |

- Passwords stay in the macOS Keychain and reach FreeRDP through stdin, never in a file or the process list
- Open `.rdp` files from Finder, or import and export them
- If the network drops, the session reconnects by itself (retrying after 1, 2, 4, 8, then every 10 s) and shows a native "Reconnecting…" window you can cancel; connecting shows the same kind of native window instead of FreeRDP's own dialog
- `"Fast RDP Client.app/Contents/MacOS/FastRDPClient" --connect "<name or host>"` connects straight away
- Interface in English, Traditional and Simplified Chinese, Japanese, Korean, German, French, Spanish, Italian, Brazilian Portuguese and Russian, following the macOS language setting

## Download

Get the notarized DMG from [Releases](https://github.com/walush2023/FastRDPClient/releases). It runs on Apple Silicon Macs with macOS 14 or later; Homebrew is not needed.

The first time you connect to a PC on your network, macOS asks whether Fast RDP Client may access the local network. Click **Allow**. If you denied it, turn Fast RDP Client on in System Settings → Privacy & Security → Local Network.

## Windows setup

Fast RDP Client uses UDP, AVC444 and an uncapped frame rate by default, but **Windows caps Remote Desktop at about 30 fps and may not use H.264 unless you change it**.

### One click

Run [`tools/windows-setup.ps1`](tools/windows-setup.ps1) in PowerShell **as Administrator** on the Windows PC:

```powershell
Set-ExecutionPolicy -Scope Process Bypass
.\windows-setup.ps1          # apply
.\windows-setup.ps1 -Undo    # remove the performance tweaks
```

Then **sign out of Windows (or reboot)** so the next session picks the changes up.

### What the script changes

1. **Turns on Remote Desktop.** Needs Windows Pro, Enterprise or Education; Windows Home cannot host RDP.
2. **Firewall**: allows inbound **TCP 3389** and **UDP 3389**. If the PC sits behind a router, Docker or a VM, **forward UDP 3389 too**, or sessions fall back to TCP.
3. **UDP**: Group Policy `Computer Configuration → Administrative Templates → Windows Components → Remote Desktop Services → Remote Desktop Session Host → Connections → Select RDP transport protocols` = **Use both UDP and TCP**
   (registry: `HKLM\SOFTWARE\Policies\Microsoft\Windows NT\Terminal Services\SelectTransport = 0`)
4. **Lifts the 30 fps cap**:
   `HKLM\SYSTEM\CurrentControlSet\Control\Terminal Server\WinStations\DWMFRAMEINTERVAL` (DWORD) = **15**
5. **Prefers H.264/AVC 4:4:4**: `… Remote Desktop Session Host → Remote Session Environment → Prioritize H.264/AVC 444 graphics mode for Remote Desktop Connections` = Enabled
   (registry: `…\Terminal Services\AVC444ModePreferred = 1`)
6. **GPU encoding** (with a dedicated GPU): `… Remote Session Environment → Configure H.264/AVC hardware encoding for Remote Desktop Connections` = Enabled, and `Use hardware graphics adapters for all Remote Desktop Services sessions` = Enabled
   (registry: `AVCHardwareEncodePreferred = 1`, `bEnumerateHWBeforeSW = 1`)

The account you sign in with needs a password. For a Microsoft account, use its email address and the Microsoft account password, not the PIN.

### Check that UDP is in use

Right-click a PC → Show Connection Log (`~/Library/Logs/FastRDPClient/<id>.log`). This line means the session runs over UDP:

```
UDP multitransport tunnel ready
```

To measure fps yourself, open [`tools/fps-test.html`](tools/fps-test.html) full screen in a browser on Windows.

## Build from source

Requirements: macOS 14+, Apple Silicon, Xcode Command Line Tools (`xcode-select --install`; full Xcode isn't needed), [Homebrew](https://brew.sh).

```bash
git clone https://github.com/walush2023/FastRDPClient.git
cd FastRDPClient
scripts/build-freerdp.sh   # FreeRDP with UDP and the macOS patches, 3–5 minutes
scripts/build-app.sh       # builds "build/Fast RDP Client.app" with FreeRDP inside
open "build/Fast RDP Client.app"
```

- `build-app.sh` runs `FastRDPClient --self-test` (argument and `.rdp` checks) and copies the Homebrew libraries FreeRDP needs (ffmpeg, SDL3, OpenSSL, about 46 files) into the app ([`scripts/bundle-dylibs.sh`](scripts/bundle-dylibs.sh)). Only building needs Homebrew.
- It signs with a Developer ID or Apple Development certificate from your keychain (choose one with `SIGN_IDENTITY=<identity>`). A stable signature lets the Keychain keep trusting Fast RDP Client; with ad-hoc signing macOS asks for your Keychain password again after every rebuild.

**Why the local relay?** macOS grants Local Network access per executable, and a self-built `sdl-freerdp` is denied silently, without a prompt (`Couldn't get socket ip address`). So FreeRDP connects to `127.0.0.1` and Fast RDP Client forwards TCP and UDP to the real host. You can turn this off in Settings; sessions through an RD Gateway don't use it.

## Project layout

```
Sources/FastRDPClient/
  FastRDPClientApp.swift         app entry, menus, opening .rdp files
  Model/                        Connection (all settings), ConnectionStore (JSON), Keychain, RDPFile
  Session/FreeRDPCommand.swift  settings → FreeRDP arguments
  Session/SessionManager.swift  starts and tracks sdl-freerdp, reachability check, error messages
  Session/LocalRelay.swift      TCP + UDP relay on 127.0.0.1
  Views/                        main window, PC editor, password prompt
  SelfTest.swift                `--self-test` checks
Resources/                      app icon, en.lproj / zh-Hant.lproj translations
patches/                        FreeRDP patch (native full screen, flicker-free start, reconnect backoff and events)
scripts/                        build-freerdp.sh, build-app.sh, bundle-dylibs.sh, release.sh, make-icon.swift
tools/                          windows-setup.ps1, fps-test.html
```

Settings live in `~/Library/Application Support/FastRDPClient/connections.json`; passwords live in the Keychain under the service name `FastRDPClient`.

## License

Apache License 2.0, the same as FreeRDP. See [LICENSE](LICENSE).
