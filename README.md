# Pulse

A hardware monitor made only for macOS. Native SwiftUI, Apple silicon and Intel,
no drivers, no root, no telemetry.

## Features

- **Overview cards**: CPU, every GPU, memory, internal SSD, system volume, battery, fans
  and network, each with a temperature tile, the main value and a live chart.
  Click a card for a large chart and pick which value it tracks.
- **Sensor list**: device → type → sensor, with Value / Min / Max / Average and a history
  sparkline. Per-core temperatures and per-thread load fold under their summary row.
  Type chips filter the list (⌥-click: only that type), search filters by any name.
- **Favorites** (double-click a row) and **hidden sensors** (right-click).
- **Menu bar**: coloured tiles for any temperature, load, power or fan sensor
  (right-click → Show in Menu Bar), with a drop-down summary panel.
- **Snapshot** (⌘S): the whole visible list as a PNG in `~/Pictures/Pulse`, also copied.
- **CSV log** (⌘L): every sensor to `~/Documents/Pulse/Logs`, Excel-friendly.
- **Crash Watch**: a ten-minute black box of key values flushed to disk every 3 s.
  After a kernel panic or a forced power-off, it shows the last and peak values and
  likely causes; app crashes and panics come from macOS's DiagnosticReports.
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

Everything is read-only: Pulse never writes to the SMC or any hardware.

## Build

Requires Xcode 16+ (Swift 6) on macOS 14 or later.

```bash
swift test                      # unit tests
tools/build-app.sh 0.1.0        # → build/Pulse.app (universal, ad-hoc signed)
build/Pulse.app/Contents/MacOS/Pulse --dump   # print every sensor once
```

The app is ad-hoc signed, not notarized: the first launch needs right-click → Open.

## Layout

```
Sources/CPulseSystem   C bridge: SMC user client, IOHID event system
Sources/PulseCore      sensor providers, sampler, store, formatting, CSV, crash watch
Sources/Pulse          SwiftUI app: views, settings, menu bar, snapshot
Tests/PulseCoreTests   unit tests (Swift Testing)
tools/                 app bundle build and icon drawing
```
