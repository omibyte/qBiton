# qBiton - ProtonVPN + qBittorrent Port Sync for Windows

![Platform](https://img.shields.io/badge/Platform-Windows%2010%20%7C%2011-0078D6?logo=windows&logoColor=white)
![PowerShell](https://img.shields.io/badge/PowerShell-5.1%2B-5391FE?logo=powershell&logoColor=white)
![qBittorrent](https://img.shields.io/badge/qBittorrent-5.x%2B-2F67BA?logo=qbittorrent&logoColor=white)
![License](https://img.shields.io/badge/License-MIT-green)

A lightweight, dependency-free PowerShell utility with a System Tray icon that automatically syncs ProtonVPN's forwarded port to qBittorrent on Windows. It reliably restores your green connection globe even after switching VPN servers, changing countries, or waking from sleep. It works with qBittorrent 5.x onward (for both `libtorrent` 1.2 and 2.x). Initially tested with qBittorrent 5.3.1 on Windows 10.

---

## The Issue

When changing the forwarded port in qBittorrent—either manually or automatically via an API-based utility (see comparison below)—incoming connections frequently drop and the status stays stuck on an orange flame instead of turning into a green globe. Only a full restart of qBittorrent fixes it. This behavior is widely reported and stems from how qBittorrent's `libtorrent` engine handles virtual network interfaces on Windows when a VPN adapter reconnects.

**qBiton** solves this by cleanly restarting qBittorrent whenever the forwarded port changes. If you do not experience this issue, you do not need qBiton. Hopefully, this will eventually be resolved inside qBittorrent itself.

---

## Quick Start

1. Download the latest release. In the `qBiton` folder you find `qBiton.ps1` and `qBiton+qBittorrent launcher.bat`.
   - *Note:* The `%~dp0` variable inside the `.bat` file automatically resolves to the folder where the `.bat` file itself resides, so you do not need to edit that path—just keep both files in the same folder.
2. For a seamless experience, create shortcuts to both files:
   - **The `.bat` shortcut:** Right-click `qBiton+qBittorrent launcher.bat` -> **Create shortcut**. Open the shortcut's **Properties** and set **Run** to **Minimized** so you will not see a black console window on launch.
   - **The `.ps1` shortcut:** Because Windows blocks double-clicking `.ps1` files by default to prevent accidental execution, you need to adjust its shortcut target. Right-click `qBiton.ps1` -> **Create shortcut**, open **Properties**, and change **Target** from `"C:\Path\To\qBiton\qBiton.ps1"` to:
     ```text
     powershell.exe -WindowStyle Hidden -ExecutionPolicy Bypass -File "C:\Path\To\qBiton\qBiton.ps1"
     ```
     *(Replace `C:\Path\To` with your actual folder path.)* This allows you to relaunch qBiton silently in the background anytime.
3. If both ProtonVPN and qBittorrent are installed in their default locations, you are ready to go without editing anything. qBiton will prompt you with a warning if any required path or configuration entry is missing.

### Scenario 1 - Daily qBittorrent User
ProtonVPN launches automatically with Windows, and you want qBittorrent ready to use immediately:
- Because ProtonVPN can take up to 15 seconds to connect and receive a forwarded port, **disable** automatic startup inside qBittorrent (**Tools -> Options -> Behavior -> Start qBittorrent on Windows start up**).
- Place your shortcut of `qBiton+qBittorrent launcher.bat` inside the Windows Startup folder (press `Win + R`, type `shell:startup`, and press Enter).
- On login, the `.bat` file waits 17 seconds before launching qBiton, then waits another 3 seconds before launching qBittorrent. If qBittorrent happens to start before ProtonVPN finishes connecting, nothing breaks—qBiton will simply restart qBittorrent once the port is assigned.

### Scenario 2 - Occasional qBittorrent User
ProtonVPN launches automatically with Windows, and you open qBittorrent manually when needed:
- Do **not** put the `.bat` shortcut in the Windows Startup folder.
- You can either launch qBiton via its `.ps1` shortcut, wait a moment, and open qBittorrent—or use `qBiton+qBittorrent launcher.bat` as a one-click launcher by removing the initial 17-second delay (delete that `timeout` line or comment it out by putting `REM` or `::` at the start of the line).
- If you close qBittorrent and are done using it for the day, you can exit qBiton via its tray icon as well. Alternatively, leave qBiton running (or paused)—if you manually quit qBittorrent, qBiton will keep `qBittorrent.ini` updated silently in the background without popping qBittorrent back open.

### Scenario 3 - Manual Start of Everything
In practice, the launch order does not matter—qBiton will automatically sync the port and restart qBittorrent whenever needed. However, the cleanest order is launching **ProtonVPN**, waiting for it to connect, starting **qBiton**, and then opening **qBittorrent**.

---

## Features

- **System Tray Status Icon:**
  - **Green (`S`):** Connected and actively syncing.
  - **Orange (`S`):** Sync paused by user.
  - **Red (`S`):** ProtonVPN disconnected or reconnecting.
- **Smart State Awareness:**
  - If **qBittorrent is running**, it gracefully closes qBittorrent, updates `qBittorrent.ini` with the new port, and relaunches it so `libtorrent` binds cleanly to the active VPN adapter.
  - If **you manually quit qBittorrent**, the script leaves it closed and silently updates `qBittorrent.ini` in the background so the next time you open qBittorrent, the latest port is already set.
  - If you **restart qBiton**, it checks `qBittorrent.ini` first and skips restarting qBittorrent if the port has not changed.
- **Single-Instance Protection:** Prevents duplicate tray icons if launched more than once.
- **4-Second Tray Notification:** Displays a brief balloon notification showing the active port on startup and whenever the port changes.
- **Universal Protocol Detection:** Automatically detects ProtonVPN across WireGuard, Stealth, OpenVPN (TAP), and Wintun adapters out of the box.
- **Checks for new releases:** Notifies on startup if a new version is available (can be disabled).
- **Zero Dependencies:** Uses native Windows PowerShell and Windows Forms with no Python, Docker, or external runtimes required.

---

## Prerequisites

1. **Windows 10 / 11**
2. **ProtonVPN** (Paid plan with **Port Forwarding** enabled, connected to a **P2P** server)
3. **qBittorrent 5.x** (Configured at `C:\Program Files\qBittorrent\qbittorrent.exe` by default, or adjust the path in Configuration if installed elsewhere or using a portable build)
   - *Recommended:* Bind qBittorrent to the ProtonVPN interface under **Tools -> Options -> Advanced -> Network interface -> `ProtonVPN`** to prevent IP leaks.

---

## Configuration

If you use a portable installation or non-default paths, update the variables at the top of `qBiton.ps1`:

```text
$logDir                = "$env:LOCALAPPDATA\Proton\Proton VPN\Logs"
$qbitExe               = "C:\Program Files\qBittorrent\qbittorrent.exe"
$iniPath               = "$env:APPDATA\qBittorrent\qBittorrent.ini"
$autoUpdateOnStartup   = 1 
```

- **Startup Validation:** If any path is invalid or `qBittorrent.ini` is missing its `Session\Port=` entry, qBiton will immediately prompt you with a warning dialog explaining what needs to be fixed.
- **Custom qBittorrent Path:** If you change `$qbitExe` in `qBiton.ps1`, remember to update the qBittorrent executable path inside `qBiton+qBittorrent launcher.bat` as well.
- **Using Absolute Paths:** You do not have to use `$env:` environment variables—standard absolute paths (for example, `C:\Users\YourName\AppData\Local\Proton\Proton VPN\Logs` or `D:\Programs\qBittorrent\qbittorrent.exe`) work just as well.
- **$autoUpdateOnStartup:** 1 = Check GitHub for new releases on startup, 0 = Disabled.
---

## How It Compares to Other Tools

Different port-sync tools take different architectural approaches on Windows:

| Feature / Approach | qBiton (`.ps1`) | [fullerhkz/proton-qbit-port-sync](https://github.com/fullerhkz/proton-qbit-port-sync) | [UHAXM1/Quantum](https://github.com/UHAXM1/Quantum) | [omv421/ProtonPortSync](https://github.com/omv421/ProtonPortSync) | [martsg666/qbPortWeaver](https://github.com/martsg666/qbPortWeaver) |
| :--- | :--- | :--- | :--- | :--- | :--- |
| **Port Update Method** | Direct `qBittorrent.ini` edit + clean app restart | Direct `qBittorrent.ini` edit + app restart | qBittorrent WebUI HTTP API (live, no restart) | qBittorrent WebUI HTTP API (live, no restart) | WebUI API + optional client restart & NAT-PMP |
| **Fixes Stale WireGuard Bind (Orange Flame)** | **Yes** (forces `libtorrent` socket re-bind on restart) | **Yes** (restarts qBittorrent) | No (stuck orange if VPN adapter recreates) | No (stuck orange if VPN adapter recreates) | **Yes** (optional restart + interface mismatch detection) |
| **Requires qBittorrent WebUI Enabled** | **No** | **No** | Yes | Yes | Yes (for qBittorrent) |
| **Runtime / Setup** | Single native PowerShell script (portable, zero dependencies) | Multi-file setup (`.ps1` + `.vbs` wrapper + Task Scheduler installer) | Compiled binary (unmaintained since 2024) | Standalone executable or PowerShell script (`.ps1`) | Windows installer (MSI / Winget / Chocolatey) + C# service |
| **User Interface & Control** | Color-coded System Tray icon (Green/Orange/Red) + Pause/Exit menu + 4s notifications | Headless / invisible (no tray icon; managed via Task Scheduler) | Basic tray icon | Minimalist zero-config WebUI sync | Full tray app + reachability checks + VPN auto-recovery |
| **Extra Features** | Respects manual qBittorrent close; single-instance lock | Portuguese docs; Task Scheduler automation | Basic port sync | Zero-config WebUI sync | Multi-client support (Transmission, Deluge, etc.) + Plex/TMDB media importer |

### Why Choose This Script?

1. **Solves the Windows `libtorrent` Stale-Binding Bug:** WebUI API tools ([UHAXM1/Quantum](https://github.com/UHAXM1/Quantum), [omv421/ProtonPortSync](https://github.com/omv421/ProtonPortSync)) update the port in memory without restarting qBittorrent. That works well on 24/7 servers where the VPN tunnel never drops, but on desktop PCs—especially over WireGuard/Wintun—switching countries or reconnecting destroys and recreates the virtual adapter. qBittorrent's `libtorrent` engine often stays bound to the dead adapter's old socket/GUID (leaving you stuck on an orange flame) until qBittorrent restarts.
2. **Interactive Control Without Over-Complexity:** Unlike headless Task Scheduler setups ([fullerhkz/proton-qbit-port-sync](https://github.com/fullerhkz/proton-qbit-port-sync)), qBiton gives you immediate visual status in the System Tray, one-click Pause/Resume, and respects when you manually quit qBittorrent. Unlike API-based tools, it requires zero WebUI configuration, and unlike comprehensive multi-client suites ([martsg666/qbPortWeaver](https://github.com/martsg666/qbPortWeaver)), it remains a single, transparent PowerShell script you can inspect and customize in seconds.
3. **Handles qBittorrent v5.3.1's Shutdown Hang:** Uses a clean `taskkill` shutdown signal with an automatic force-kill fallback so newer qBittorrent builds never hang during a restart.


---

## Disclaimer

This is an independent community utility and is not affiliated with Proton AG or the qBittorrent project. Always verify your VPN binding and kill-switch settings independently.

---

## License

This project is licensed under the [MIT License](LICENSE).