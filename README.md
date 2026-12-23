# MenuStat

MenuStat monitors CPU, unified memory, GPU, kernel memory pressure, fans, and app usage from the macOS menu bar and terminal. MenuStat 0.5 and later require **Apple Silicon (M1 or later) and macOS 26 or later**.

[Website](https://menustat.adhishthite.vercel.app/) · [Download the app](https://github.com/adhishthite/menustat/releases/latest/download/MenuStat.dmg) · [Download the CLI](https://github.com/adhishthite/menustat/releases/latest/download/MenuStatCLI.zip)

![MenuStat panel showing CPU, memory, GPU, pressure, and fan metrics with sample data](docs/screenshots/menustat-panel.png)

## Features

- **CPU and chip.** See the actual Apple chip model, user and system CPU load, and per-core activity. The responsive CorePlot fits displays with 16, 32, or more cores and labels performance and efficiency cores when topology is available.
- **Unified memory.** Memory Used follows Activity Monitor’s formula: App Memory + Wired Memory + Compressed Memory. App Memory is computed from internal pages less purgeable pages. Cached files and per-app memory rankings are shown separately.
- **Memory pressure.** The macOS kernel reports Normal, Warning, or Critical. The panel shows pressure alongside memory and swap details.
- **GPU and fans.** Read GPU activity from the AGX accelerator and per-fan RPM from AppleSMC. Where the SMC provides both bounds, the panel shows the fan’s position in its reported RPM range.
- **Adaptive panel.** The macOS 26 panel follows Light and Dark appearance. Use the settings popover to choose the menu-bar metric, visible sections, and refresh cadence of 1, 5, or 30 seconds.
- **Selective sampling.** During ordinary background residency, MenuStat samples the menu-bar metric. Opening the panel refreshes visible metrics and app usage. Structured Swift 6 concurrency keeps sampling off the UI actor.
- **Terminal telemetry.** The `menustat` CLI has a live TTY dashboard with gauges, plus snapshot, app ranking, and fan commands with JSON schema version 2.

## Install

1. Download [MenuStat.dmg](https://github.com/adhishthite/menustat/releases/latest/download/MenuStat.dmg).
2. Open the DMG and drag `MenuStat.app` into Applications.
3. Open the app and click the metric in the menu bar to open the panel.

Use the gear in the panel to change settings. Right-click the menu-bar item to enable **Launch at Login** or choose **Quit**. Published builds are Developer ID signed and notarized.

The app bundles `menustat`. You can run it from the installed app, or extract [MenuStatCLI.zip](https://github.com/adhishthite/menustat/releases/latest/download/MenuStatCLI.zip) and install the standalone binary in a directory on your `PATH`:

```bash
/Applications/MenuStat.app/Contents/MacOS/menustat snapshot --json

unzip MenuStatCLI.zip
mkdir -p ~/.local/bin
install -m 755 menustat ~/.local/bin/menustat
```

The CLI only reads telemetry. It does not launch or configure the app.

## CLI

```bash
menustat dashboard --interval 0.5
menustat snapshot --json --instant
menustat top --by impact --limit 5 --json
menustat fans --json
```

- `dashboard` is the default command. Its interval accepts 0.2 to 3600 seconds. Press `q` to quit. `NO_COLOR=1` keeps the gauges and removes color. Redirected output produces one plain-text snapshot.
- `top --by` accepts `cpu`, `memory`, or `impact`. Impact adds CPU usage and 0.35 times the app’s share of physical memory, both in percentage points. The row limit accepts 1 to 30 apps.
- `snapshot`, `top`, and `fans` emit `"schema_version": 2` with `--json`. CPU metadata includes `chip_name` and `core_types` when available. Snapshot output includes `apps.top_impact`.
- `snapshot --instant` skips warm-up. CPU and CPU-based app rankings can be `null` while warming. Memory rankings are available when the process scan succeeds.

## Build from source

Use Swift 6.2 or later and the Xcode command-line tools for macOS 26 or later. Homebrew installs SwiftLint and SwiftFormat through `make install-tools`.

```bash
git clone https://github.com/adhishthite/menustat.git
cd menustat
make install-tools
make verify
swift run menustat
```

Local and release builds use the same bundle layout:

```text
MenuStat.app/
└── Contents/
    ├── Info.plist
    ├── MacOS/
    │   ├── MenuStatApp
    │   └── menustat
    └── Resources/
        └── AppIcon.icns
```

`MenuStatApp` is the `LSUIElement` executable. It runs in the menu bar without a Dock icon.

| Target | Behavior |
|---|---|
| `make build` / `make release` | Compile debug or optimized products. |
| `make check` | Check formatting, lint, build release with warnings as errors, and run tests. |
| `make verify` | Run `make check`, build and sign `.build/bundle/MenuStat.app`, and smoke-test its metadata, signature, and CLI. A running app stays up. |
| `make run` / `make debug` / `make logs` | Build and sign a fresh bundle, stop verified MenuStat instances, replace the root bundle, then launch it, run under LLDB, or stream its logs. |
| `make kill` | Ask verified MenuStat instances to quit and wait up to five seconds. |
| `make clean` | Remove developer build artifacts from `.build`, `.swiftpm`, and `DerivedData`. |
| `make package-release` | Build and sign distribution artifacts. See [Releasing MenuStat](docs/releasing.md). |

Run `make help` for every target. The optional `make install-hooks` hook checks formatting and lint on the staged versions of Swift files. Fix any failures in the working tree and stage the intended changes again.

## Architecture

| Component | Responsibility |
|---|---|
| `Sources/MenuStatCore/Collectors` | CPU, VM, pressure, process, chip, GPU, and fan collection through Mach, `libproc`, sysctl, and IOKit. |
| `Sources/MenuStatCore/Seams` | Injectable host, process, sysctl, GPU registry, SMC, and clock interfaces. |
| `SystemSampler` and `TelemetryActor` | Selectively sample requested subsystems, manage delta baselines, and publish immutable snapshots through a serial actor. |
| `MenuStatStore` and `StatusPanelController` | Main-actor sampling plans and lifecycle for the status item and SwiftUI panel. |
| `Sources/MenuStatCLIKit` | Command parsing, terminal rendering, frame scheduling, and JSON schema v2. |
| `Sources/MenuStatCLI` | Entry point for the standalone CLI. |

## Testing and CI

```bash
make test
make test-verbose
```

XCTest covers collector behavior through injected seams, sampling plans, app and panel state, CLI parsing and JSON, and terminal behavior. Live Apple Silicon integration tests compare memory and pressure readings against system sources, measure CPU and uptime behavior, and check for Mach host send-right leaks. Optional hardware is handled explicitly.

CI runs on Apple Silicon with macOS 26. It resolves dependencies from `Package.resolved`, checks formatting and lint, runs `swift test --parallel -Xswiftc -warnings-as-errors`, and builds release products with `swift build -c release -Xswiftc -warnings-as-errors`.

## Troubleshooting

| Symptom | What to check |
|---|---|
| The menu bar shows a placeholder | Open the panel and allow the first sample to finish. CPU and app rankings need a counter baseline. |
| The fan tile is unavailable | Run `menustat fans --json` to inspect the fan state and reason. An Apple Silicon Mac may be fanless or expose only part of the SMC data. |
| A fan reads `0 RPM` | AppleSMC’s `F0Ac` can report zero when the fan is stopped. The minimum supported speed (`F0Mn`) is a separate reading. |
| Swift cannot import AppKit | Check that you are on macOS with the appropriate Xcode command-line tools selected. |
| Lint or formatting tools are missing | Run `make install-tools`. |

## Roadmap

- [x] Inject collectors for unit testing and add live Apple Silicon integration tests.
- [x] Ship Developer ID signed and notarized downloads.
- [x] Support Launch at Login through `SMAppService`.
- [x] Display GPU telemetry and provide a panel settings popover.
- [ ] Add battery and thermal-state telemetry.

## License

[MIT](LICENSE) © 2026 Adhish Thite.
