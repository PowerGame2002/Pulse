<p align="right">
  <b>English</b> · <a href="README.hu.md">🇭🇺 Magyar</a>
</p>

<p align="center">
  <img src="docs/logo.png" width="128" alt="Pulse">
</p>

<h1 align="center">Pulse</h1>

A hardware monitor made only for macOS. Native SwiftUI, Apple silicon and Intel,
no drivers, no telemetry. Monitoring needs no root; only the optional fan control
installs a small helper with your password.

<p align="center">
  <img src="docs/overview.png" alt="Overview">
</p>

## Download

1. Download `Pulse-<version>.zip` from the [latest release](https://github.com/PowerGame2002/Pulse/releases/latest)
   and unzip it.
2. Move `Pulse.app` to **Applications**.
3. Pulse is free and open source, but not signed with a paid Apple developer ID, so macOS
   asks once before the first launch:
   - macOS 14: right-click `Pulse.app` → **Open** → **Open**.
   - macOS 15 and later: open it once, close the warning, then go to
     **System Settings → Privacy & Security** and click **Open Anyway** next to Pulse.
   - Or in Terminal: `xattr -dr com.apple.quarantine /Applications/Pulse.app`

After that Pulse updates itself: it looks for a new release once a day (Settings → About,
where you can also check by hand or turn it off), downloads it and restarts.

## Screenshots

| Heat map | Sensors with the large chart |
|---|---|
| <img src="docs/heatmap.png" alt="Heat map"> | <img src="docs/sensors.png" alt="Sensors with the large chart"> |

<p align="center">
  <img src="docs/menubar.png" width="420" alt="Menu bar tiles"><br>
  <sub>Menu bar tiles</sub>
</p>

## Features

- **Overview cards**: CPU, every GPU, memory, internal SSD, system volume, battery, fans
  and network, each with a temperature tile, the main value and a live chart that
  draws continuously. Every number follows its own sensor, so values change one by
  one instead of all at once; fan speeds update live.
  Click a card for a large chart and pick which value it tracks.
- **Heat map**: a top view of the MacBook with a glow over every temperature sensor,
  coloured by its reading, the fans' live speeds and the three hottest places.
- **Sensor list**: device → type → sensor, with Value / Min / Max / Average, a range bar
  and a history sparkline. Hover a row for quick favourite and menu bar toggles; click
  it for a large, continuously drawn five-minute chart (Esc closes it).
  Per-core temperatures and per-thread load fold under their summary row.
  Type chips filter the list (⌥-click: only that type), search filters by any name.
- **Fan control** (Intel Macs): leave a fan to the system, let Pulse drive it from the
  CPU temperature, or set a fixed speed, per fan. Speed changes ramp gradually to
  spare the bearings, and an overheat guard takes over above 98 °C.
- **Fan profiles**: Quiet, Balanced, Full, System or Custom, switching automatically
  between charger and battery if you like.
- **Menu bar**: labelled, coloured tiles (CPU temperature, CPU load, RAM, fan speed, or
  any temperature, load, power or fan sensor via right-click → Show in Menu Bar), with a
  drop-down summary panel and fan profile buttons.
- **Favorites** (double-click a row) and **hidden sensors** (right-click).
- **Snapshot** (⌘S): the whole visible list as a PNG in `~/Pictures/Pulse`, also copied.
- **CSV log** (⌘L): every sensor to `~/Documents/Pulse/Logs`, Excel-friendly.
- **Crash Watch**: a ten-minute black box of key values flushed to disk every 3 s.
  After a kernel panic or a forced power-off, it shows the last and peak values and
  likely causes; app crashes and panics come from macOS's DiagnosticReports.
- **Battery health**: capacity left, wear, cycles and a plain verdict.
- **Light on the CPU**: charts animate on Core Animation from one shared 15 fps clock,
  only while the window is visible.
- **Hungarian and English**, following the system language; °C / °F; adjustable
  warm and hot thresholds; launch at login.

## Sensor sources

| | Intel Macs | Apple silicon |
|---|---|---|
| Temperatures | SMC (per core, die, GPU, SSD, memory, battery, palm rest, …) | IOHID sensors (P/E clusters, SoC, GPU, NAND, battery) |
| Fans | SMC, with name and % of range | SMC |
| Power, voltage, current | SMC (package, rails, adapter input, system total) | SMC where reported |
| CPU load | Mach `host_processor_info`, per thread | same, P/E cores labelled |
| GPU | IOAccelerator performance statistics | same |
| Memory | `host_statistics64`, Activity Monitor formula | same |
| Storage | IOBlockStorageDriver statistics, volume capacity | same |
| Battery | AppleSmartBattery | same |
| Network | routing socket 64-bit counters | same |

Monitoring is read-only. Only the fan control helper (a root LaunchDaemon you install
from the fan sheet, and can remove there) writes fan targets to the SMC; it hands every
fan back to the system when it stops.

## Build

Requires Xcode 16+ (Swift 6) on macOS 14 or later.

```bash
swift test                      # unit tests
tools/build-app.sh 0.8.0        # → build/Pulse.app (universal, ad-hoc signed)
build/Pulse.app/Contents/MacOS/Pulse --dump   # print every sensor once
```

The app is ad-hoc signed, not notarized: the first launch needs right-click → Open.

## Layout

```
Sources/CPulseSystem   C bridge: SMC user client, IOHID event system
Sources/PulseCore      sensor providers, sampler, store, formatting, CSV, crash watch, fan control logic
Sources/PulseFanHelper root helper that drives the fans
Sources/Pulse          SwiftUI app: views, settings, menu bar, snapshot
Tests/PulseCoreTests   unit tests (Swift Testing)
tools/                 app bundle build, icon drawing, release (tools/release.sh)
```
