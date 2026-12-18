# Pulse handoff (2026-12-18)
macOS-only SwiftUI rewrite of the DMonitor idea (Erik's request). Swift 6.2, macOS 14+, SwiftPM.
Done: CPulseSystem (SMC read-only + IOHID temps), PulseCore providers (CPU, memory, GPU, SMC temps/fans/power,
HID temps for Apple silicon, storage, network, battery), Sampler, SensorStore, History. Verified on Erik's MBP11,3.
Sources/Pulse/main.swift is a TEMPORARY dump CLI.
Next: ValueFormatter + thresholds, CSV logger, crash watch, localization hu/en, SwiftUI app (overview cards,
sensor table, detail chart, menu bar extra, snapshot PNG, settings, launch at login), app icon, tools/build-app.sh
(.app bundle, universal, ad-hoc sign), unit tests, private GitHub repo, Builderek project.
