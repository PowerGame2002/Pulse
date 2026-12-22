<p align="right">
  <b>English</b> · <a href="README.hu.md">🇭🇺 Magyar</a>
</p>

<p align="center">
  <img src="docs/logo.png" width="120" alt="Pulse">
</p>

<h1 align="center">Pulse</h1>

<p align="center">
  <b>A native hardware monitor and fan control for macOS.</b><br>
  Temperatures, load, power, fans, battery and crashes, in one fast SwiftUI app.
</p>

<p align="center">
  <a href="https://github.com/PowerGame2002/Pulse/releases/latest"><img src="https://img.shields.io/github/v/release/PowerGame2002/Pulse?label=download&style=for-the-badge&color=2ea44f" alt="Download"></a>
</p>

<p align="center">
  <img src="https://img.shields.io/badge/macOS-14%2B-black?logo=apple" alt="macOS 14+">
  <img src="https://img.shields.io/badge/Apple%20silicon%20%2B%20Intel-universal-blue" alt="Universal">
  <img src="https://img.shields.io/badge/Swift-6-orange?logo=swift&logoColor=white" alt="Swift 6">
  <img src="https://img.shields.io/badge/telemetry-none-lightgrey" alt="No telemetry">
</p>

<p align="center">
  <img src="docs/overview.png" alt="Pulse overview">
</p>

---

## ✨ Highlights

| | |
|---|---|
| 🌡️ **Every sensor** | CPU cores, GPU, memory, SSD, battery, palm rest and more, live, with min / max / average |
| 🌀 **Fan control** | Quiet, Balanced, Full or your own curve, per fan, with an overheat guard |
| 🗺️ **Heat map** | A top view of the Mac that glows where it is hot |
| 📊 **Menu bar tiles** | CPU temperature, CPU load, RAM and fan speed at a glance |
| 🧯 **Crash Watch** | A black box that shows what happened before a freeze or forced power-off |
| 🔋 **Battery health** | Capacity left, wear, cycles and a plain verdict |
| 🔄 **Updates itself** | Checks once a day, downloads and restarts on one click |

## 🌀 Fan control

<img src="docs/fans.png" width="440" align="right" alt="Fan control">

Your Mac keeps its fans slow until it is already hot. Pulse can step in earlier:

- **Profiles**: System, Quiet, Balanced, Full or Custom, with automatic switching
  between charger and battery.
- **Per fan**: leave it to the Mac, let Pulse follow the CPU and GPU temperature
  on a curve you set, or pick a fixed speed.
- **Gentle on the hardware**: speed changes ramp gradually, never jump.
- **Overheat guard**: above 98 °C every fan Pulse drives goes to full speed until
  the Mac is back under 90 °C.
- **Always reversible**: one click hands every fan back to the Mac, and so does
  quitting the helper.

Fan control is optional and works on Intel Macs. It installs a small helper once,
with your password; monitoring alone never needs it.

<br clear="right">

## 📸 Screenshots

| Heat map | Sensors with the large chart |
|:---:|:---:|
| <img src="docs/heatmap.png" alt="Heat map"> | <img src="docs/sensors.png" alt="Sensors"> |

<p align="center">
  <img src="docs/menubar.png" width="460" alt="Menu bar"><br>
  <sub>Menu bar: caption, value and a level bar</sub>
</p>

## ⬇️ Install

1. Download **`Pulse-<version>.zip`** from the [latest release](https://github.com/PowerGame2002/Pulse/releases/latest) and unzip it.
2. Move **Pulse.app** to **Applications**.
3. Open it. Pulse is not signed with a paid Apple developer ID, so macOS asks once:

   | macOS 14 | macOS 15 and later |
   |---|---|
   | Right-click Pulse.app → **Open** → **Open** | Open it once, close the warning, then **System Settings → Privacy & Security → Open Anyway** |

   <sub>Or in Terminal: <code>xattr -dr com.apple.quarantine /Applications/Pulse.app</code></sub>

From then on Pulse updates itself (Settings → About, where you can also check by hand).

## 🧩 All features

<details>
<summary><b>Overview, sensors and charts</b></summary>

- **Overview cards** for CPU, every GPU, memory, internal SSD, system volume, battery,
  fans and network: a temperature tile, the main value and a continuously drawn chart.
  Click a card for a large chart and pick the value it tracks.
- **Sensor list**: device → type → sensor with Value / Min / Max / Average, a range bar
  and a sparkline. Hover a row for quick favourite and menu bar toggles, click it for a
  five-minute chart (Esc closes it). Per-core temperatures and per-thread load fold
  under their summary row. Type chips filter the list (⌥-click: only that type).
- **Favorites** (double-click a row) and **hidden sensors** (right-click).
</details>

<details>
<summary><b>Tools</b></summary>

- **Snapshot** (⌘S): the visible list as a PNG in `~/Pictures/Pulse`, also copied.
- **CSV log** (⌘L): every sensor to `~/Documents/Pulse/Logs`, Excel-friendly.
- **Crash Watch**: a ten-minute record of key values saved every 3 s. After a kernel
  panic or forced power-off it shows the last and peak values and likely causes.
- **Processes**: what is using the CPU and memory right now.
</details>

<details>
<summary><b>Settings</b></summary>

- Hungarian and English, following the system language.
- °C / °F, adjustable warm and hot thresholds, launch at login, keep running in the menu bar.
- Light on the CPU: charts animate from one shared 15 fps clock, only while visible.
</details>

<details>
<summary><b>Sensor sources</b></summary>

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
from the fan sheet and can remove there) writes fan targets to the SMC, and it hands
every fan back to the system when it stops.
</details>

<details>
<summary><b>Build from source</b></summary>

Requires Xcode 16+ (Swift 6) on macOS 14 or later.

```bash
swift test                      # unit tests
tools/build-app.sh 0.8.0        # → build/Pulse.app (universal, ad-hoc signed)
tools/release.sh 0.8.1          # build, zip and publish a GitHub release
build/Pulse.app/Contents/MacOS/Pulse --dump   # print every sensor once
```

```
Sources/CPulseSystem   C bridge: SMC user client, IOHID event system
Sources/PulseCore      sensor providers, sampler, store, formatting, CSV, crash watch, fan logic
Sources/PulseFanHelper root helper that drives the fans
Sources/Pulse          SwiftUI app: views, settings, menu bar, snapshot, updater
Tests/PulseCoreTests   unit tests (Swift Testing)
tools/                 app bundle build, icon drawing, release
```
</details>
