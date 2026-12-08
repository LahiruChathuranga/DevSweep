<p align="left">
  <img src="DevSweep/Assets.xcassets/AppIcon.appiconset/AppIcon-256.png" width="80" height="80" alt="DevSweep App Icon" />
</p>

# DevSweep

**A calm, native macOS disk-cleanup and storage-intelligence app built exclusively for developers.**

![macOS 14+](https://img.shields.io/badge/macOS-14.0%2B-0A84FF?style=flat-square)
![Swift 6](https://img.shields.io/badge/Swift-6.0-F05138?style=flat-square)
![License: MIT](https://img.shields.io/badge/License-MIT-30D158?style=flat-square)
![CI](https://github.com/LahiruChathuranga/DevSweep/actions/workflows/ci.yml/badge.svg)

DevSweep helps you see exactly where developer gigabytes go — Xcode DerivedData, Archives, Simulator Devices & Runtimes, `node_modules`, CocoaPods, Gradle, Flutter, SwiftPM, Python `.venv`, large files, and byte-identical duplicates — and clear them safely without ever touching your source code.

### Dark Mode
![DevSweep Dark Mode](Docs/screenshots/overview-dark.png)

### Light Mode
![DevSweep Light Mode](Docs/screenshots/overview-light.png)

---

## Install

### Homebrew (macOS 14+)
```bash
brew tap LahiruChathuranga/devsweep https://github.com/LahiruChathuranga/DevSweep
brew trust lahiruchathuranga/devsweep
brew install --cask devsweep
```

> **Note:** Until builds are notarized with a Developer ID certificate, if macOS Gatekeeper warns on first launch, run `xattr -cr /Applications/DevSweep.app` (or right-click `DevSweep.app` → **Open**).

Or download the latest `.dmg` directly from [GitHub Releases](https://github.com/LahiruChathuranga/DevSweep/releases).

---

## Safety Guarantees

Disk cleaners earn trust through restraint. DevSweep is engineered around strict invariants:

- **Read-only by default:** Scanning never modifies files.
- **Nothing is preselected:** You explicitly choose every item and review every path in a confirmation sheet before anything moves.
- **Trash first, always:** Caches, project artifacts, Archives, large files, and duplicates move to the macOS Trash (`FileManager.trashItem`) so you can restore anything with **Put Back**.
- **Allow-list guards before every removal:** `SafetyGuard`, `ProjectArtifactGuard`, `LargeFileGuard`, and `DuplicateFileGuard` re-validate every item right before removal — rejecting symlinks, `..` traversal, missing project marker files, `~/Library`, `.git`, and app bundles.
- **No shell execution:** Simulator devices and deletable runtimes are removed exclusively via an allow-listed `SimctlCommand` (`xcrun simctl delete` / `xcrun simctl runtime delete`) with strict UUID validation and permanent-deletion warnings.
- **100% local:** Zero telemetry, zero analytics, zero network calls.

---

## Features

- **Overview:** Disk capacity ring, Safe-vs-Review split bar, and an interactive two-ring **Radial Sunburst** (categories on inner ring, individual locations on outer ring) with click-to-open navigation.
- **Smart Scan:** Finds regenerable toolchain caches (`DerivedData`, `iOS/watchOS DeviceSupport`, `SwiftPM`, `npm`, `Yarn`, `CocoaPods`, `Gradle`, `Flutter/Dart Pub`, `pip`).
- **Xcode Cleaner:**
  - *Build Files & Archives:* DerivedData (with live Xcode-running detection), Device Support, SwiftPM cache, and `.xcarchive` bundles with crash-symbolication warnings.
  - *Simulators:* Lists available & unavailable simulator devices plus installed runtimes, with one-click unavailable selection and deletable runtime removal via `simctl`.
- **Developer Tools:** Scans global toolchain caches + marker-verified project build folders (`node_modules`, `.next`, `Pods`, Flutter `build`/`.dart_tool`, Gradle `build`/`.gradle`, SwiftPM `.build`, Python `.venv`/`venv`) across your configured project roots, with `30d+ idle` / `90d+ idle` staleness badges.
- **Large Files:** Finds oversized regular files above a configurable threshold (`50 MB` – `1 GB`) with interactive file-type breakdown charts and native macOS file icons.
- **Duplicates:** Three-stage finder (exact byte size → 8 KB edge hash → full streaming **SHA-256** via `CryptoKit`) with one-click **Select Extra Copies (Keep Oldest)** and full-group selection warnings.
- **Cleanup History:** SwiftData-backed log with KPI cards, cumulative/per-run recovery timeline chart, and category breakdown.
- **Native Studio UI:** SwiftUI + Swift Charts, Light/Dark/System appearance toggle, and zero third-party dependencies.

---

## Architecture

```text
DevSweep/
├── Packages/DevSweepKit/     # Pure Swift 6 core (scanners, guards, cleanup engine, SwiftData history)
├── DevSweep/                 # Native macOS SwiftUI + Swift Charts app
├── DevSweepTests/            # App ViewModel & layout unit tests
├── Casks/devsweep.rb         # Self-hosted Homebrew Cask definition
├── Scripts/release.sh        # Signed Release archive, DMG & notarization pipeline
└── Docs/                     # Screenshots, progress log, and release guide
```

---

## Building from Source

### Requirements
- macOS 14.0+ (Sonoma or newer)
- Xcode 16+ (Swift 6)
- [XcodeGen](https://github.com/yonaskolb/XcodeGen) (`brew install xcodegen`)

### Run Tests & Build
```bash
# 1. Run core package tests (118 tests)
swift test --package-path Packages/DevSweepKit

# 2. Generate the Xcode project and run app tests (45 tests)
xcodegen generate
xcodebuild test -project DevSweep.xcodeproj -scheme DevSweep CODE_SIGNING_ALLOWED=NO

# 3. Open in Xcode
open DevSweep.xcodeproj
```

> **Note on iCloud-synced folders:** If you clone inside an iCloud-synced `~/Documents` folder, pass `-derivedDataPath /tmp/devsweep-dd` to `xcodebuild` (or clone into a local folder like `~/Developer/DevSweep`).

---

## Contributing & Security

- See [CONTRIBUTING.md](CONTRIBUTING.md) for development guidelines and safety invariants.
- See [SECURITY.md](SECURITY.md) for reporting safety or path-validation vulnerabilities.
- See [Docs/RELEASE.md](Docs/RELEASE.md) for signing, notarizing, and packaging a `.dmg`.

## License

MIT — see [LICENSE](LICENSE).
