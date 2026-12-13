# System Monitor — Windows Desktop Widget

A compact widget floating above all windows that live-displays:

| Row | What It Shows |
|-----|-----------|
| **CPU** | Total CPU load (%) |
| **RAM** | Used / Total RAM (GB) and % |
| **SSD** | Used / Total on C: drive (GB) and % |
| **POWER** | Actual watt draw on battery; ≈ estimate from CPU load on charger |

No Python, Node, or installer required — runs on Windows' built-in PowerShell 5.1.

---

## How to Run

**Easiest:** Double-click `SystemMonitor.vbs`.
(No black console window appears; the widget goes straight to the bottom-right of the screen.)

From the command line if preferred:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\SystemMonitor.ps1
```

## Usage

- **Drag:** Grab the widget with your mouse and move it anywhere — releasing snaps it to the nearest corner.
- **Right-click menu:**
  - `Position` — Place it in any of the four corners
  - `Opacity` — Transparency from 100% down to 60%
  - `Start with Windows` — Auto-starts on login (creates/removes the shortcut)
  - `Exit` — Closes the widget
- **✕ button** — Top-right corner; clicking closes the widget.
- Position and opacity are saved at: `%APPDATA%\SystemMonitorWidget\settings.json`

## The Truth About Watt (POWER)

- **On battery:** Windows reports the actual `DischargeRate` — so it shows real wattage, such as `9.8 W · 87%`.
- **On charger:** This laptop (i5-1235U) has no wall-power sensor — the `Power Meter` counter always returns `0`. So it shows an **estimated** wattage calculated from CPU load and TDP: `AC · ≈11.4 W`. The `≈` sign means it is an estimate, not a measured value.
- For 100% accurate measurement, plug into a wall power meter, or unplug the charger and run on battery to see actual wattage.

## Autostart (Currently Enabled)

The widget starts automatically when you turn on the laptop and log in. This is set up via a shortcut in the Startup folder:

```
C:\Users\<Your Name>\AppData\Roaming\Microsoft\Windows\Start Menu\Programs\Startup\System Monitor Widget.lnk
```

- To disable: Right-click the widget → uncheck `Start with Windows` (deletes the shortcut).
- To re-enable: Check it from the same menu, or press `Win + R` → `shell:startup` → keep the shortcut there.
- ⚠️ If you move the `SystemMonitor` folder elsewhere, uncheck and re-check `Start with Windows` once in the right-click menu — otherwise the shortcut will still point to the old path.

## Files

```
SystemMonitor\
├── SystemMonitor.ps1   Main app (WPF UI + all logic)
├── SystemMonitor.vbs   Launcher to run without a console window
└── README.md           This file
```
