# DevSweep Progress

## Phase 1, Week 1 (2026-11-29)

### Decisions (confirmed by owner)
- Direct distribution first (Developer ID, notarized). No Mac App Store build for now.
- Minimum macOS 14. Swift 6 language mode.
- Lifetime price to be tested (not the monthly/annual hypotheses).
- Duplicates, Docker actions and the AI model manager come after the MVP.

### Built and tested
| Item | Status | Evidence |
|---|---|---|
| Xcode project (XcodeGen `project.yml`) | Done | `xcodebuild test` succeeds |
| `DevSweepKit` package: domain models, location catalog, `FileSystemService`, `StorageAnalyticsService`, logging | Done | 9 unit tests pass (`swift test`) |
| `AppEnvironment` (DI), `AppRoute`, sidebar navigation | Done | builds |
| Overview dashboard (capacity ring, development storage, potential cleanup, category breakdown) | Done | `OverviewViewModel` test passes |
| Real-data check | Done | After hard-link dedupe, scanner equals `du -sk` exactly for DerivedData, Archives, npm, SwiftPM and Gradle. Simulators differ by 2.4 MB of 56 GB (0.004%); files were changing while the apps ran, so this is probably live churn (not confirmed). |

### Not built yet (placeholders say so in the UI)
Smart Scan, Xcode Cleaner, Developer Tools, Large Files, Duplicates, History, Settings, Onboarding, Cleanup Engine, SafetyGuard, Permissions Manager, Licensing.

### Known limitations and notes
- Hard-linked files are now counted once (fixed in Week 2).
- **Docker** size is the Docker Desktop data folder only, not `docker system df`.
- **Full Disk Access** isn't detected yet (Week 5). The UI shows a hint if any folder had read errors.
- **Visual check:** the dashboard has not been visually inspected in a running window yet. Only build and logic tests have been run.
- **Build location:** the project sits in an iCloud-synced `~/Documents`, which breaks code signing with "resource fork / detritus" errors. Build with `-derivedDataPath /tmp/...` and `swift test --scratch-path /tmp/...`. Consider moving the project out of Documents.
- Package keeps a single `DevSweepKit` target with subfolders instead of one target per layer. Split it if build times or boundaries require it.
- Signing is currently disabled for CI-style builds (`CODE_SIGNING_ALLOWED=NO`). A Team ID is needed for signed builds.

### Next: Week 2
Scanning engine protocol, Smart Scan UI, SafetyGuard, Cleanup Engine (Trash only), confirmation sheet, SwiftData cleanup history. Tests must prove that deletes outside the allow-list are rejected.

## Phase 1, Week 2 (2026-11-29)

### Built
- `SafetyGuard`: allow-list per location. Only `.regenerable` locations. Whole-mode items must equal the location folder, children-mode items must be direct children. Rejects symlinks, `..`, symlinked parent folders leading outside, missing items, unknown locations.
- `CleanupEngine`: executes only a user-confirmed plan, re-validates each item with `SafetyGuard` right before removal, and moves to the Trash only (`FileManager.trashItem`). No permanent delete path exists.
- `SmartScanService`: read-only scan of regenerable locations (per-project DerivedData / DeviceSupport items, whole-folder items for caches).
- `SwiftDataCleanupHistoryStore`: persists date, categories, item count, bytes recovered, failures and paths.
- UI: Smart Scan screen (grouped results, nothing preselected, Reveal in Finder), confirmation sheet listing every path, Cleanup History screen.

### Tests
- Package (`swift test`): 57 tests pass, covering the guard, engine, scan service, history store, file system service and models.
- App (`xcodebuild test`): 20 tests pass, covering Smart Scan and History view models and routing.
- One engine test moves a fixture folder to the real Trash and removes it again.

### Not verified yet
- Smart Scan and the confirmation sheet have **not been run in a window**, and a real cleanup on this Mac's actual DerivedData has not been run. Only fixtures and fakes were used for deletion.
- Xcode running while DerivedData is cleaned is not detected yet (Week 3).
- Free-tier limits are not applied yet (Week 5).
- Project is still under iCloud-synced `~/Documents`; builds go to `/tmp`.

### Next: Week 3
Xcode Cleaner: simulators via allow-listed `xcrun simctl`, archives with an explicit warning, DeviceSupport by version, SPM cache, Xcode-running detection.

## Phase 2, Week 3: Xcode Cleaner (2026-11-29)

### Built
- Xcode Cleaner screen with two tabs: **Build Files & Archives** (DerivedData, iOS/watchOS Device Support, Swift Package cache, Archives) and **Simulators**.
- Archives are offered only in the Xcode Cleaner (never in Smart Scan), exactly two levels down (`Archives/<date>/<name>.xcarchive`), never preselected, trashed (recoverable), with a crash-symbolication warning.
- `SafetyGuard` now supports per-instance opt-in classes, a `.grandchildren` depth rule and a required path extension. The default guard still allows regenerable locations only.
- `SimulatorService`: lists devices and runtimes with `xcrun simctl ... -j`. Deletion uses only `simctl delete <UUID>` built by a fixed `SimctlCommand` allow-list (UUID-validated, no shell). Devices not fully shut down are never deleted, and state is re-read right before each delete.
- Simulator deletion is **permanent** (not recoverable from the Trash). The UI and confirmation sheet say so, and history records it as a permanent deletion.
- Xcode-running detection (`NSWorkspace`) with a banner and a confirmation-sheet warning for DerivedData.
- Runtimes are **listed only** (size, version, last used). Deleting runtimes is not built.

### Tests
- Package: 102 tests pass. App: 33 tests pass. Simulator tests use a fake process runner, so no real simulator was deleted by tests.

### Verified on this Mac (read-only, nothing deleted)
- 46 simulator devices, 6 in use: matches `simctl`.
- 7 runtimes, 52,583,699,604 bytes: identical to `simctl runtime list`.
- Archives: 181 found, equal to `find`; 12,923,156 KB equals `du`.
- Xcode detected as running (it was).
- Simulator device sizes (57.8 GB) count the whole device folder and agree with `du`; `simctl`'s own `dataPathSize` (50.1 GB) covers only the `data` subfolder.

### Not verified
- The Xcode Cleaner and Simulators screens have not been run in a window.
- No real `simctl delete` or Archive trashing has been run on real data.
- Runtime deletion is not implemented (it is about 52 GB here, so likely the highest-value Xcode item). It needs `simctl runtime delete`, and its behaviour on cryptex-mounted runtimes must be tested on a throwaway runtime first.
- Watch Device Support folder does not exist on this machine, so only the empty case was exercised on real data.

## Phase 2, Week 4: Developer Tools & Large Files (2026-12-07)

### Built
- **Validation & scan composition**: extracted `CleanupValidating` protocol, `CompositeValidator`, `CompositeScanEngine`, and shared `PathSafety` helpers.
- **Scan roots**: `ScanRootValidator` (blocks `/`, home itself, `~/Library`, non-directories, and system folders; allows subfolders of home and external volumes) and `UserDefaultsScanRootsStore` with automatic re-validation on read.
- **Project artifact scanner & guard**: `ProjectArtifactRules` (`node_modules`, `.next`, `Pods`, Flutter `build`/`.dart_tool`, Gradle `build`/`.gradle`, SwiftPM `.build`, Python `.venv`/`venv`), `ProjectArtifactScanner` (marker-verified, never descends into matched artifacts, skips `.git`, `Library`, and app/library packages), and `ProjectArtifactGuard` (re-checks marker file, configured roots, symlinks, and forbidden ancestors right before Trash removal).
- **Large files scanner & guard**: `LargeFileKind` (extension classification including video, audio, image, archive, disk image, document, developer, AI models), `LargeFileSettings` (thread-safe size threshold), `LargeFileScanner` (skips hidden files/folders, `~/Library`, `node_modules`, and packages; fixed symlinked-`Library` path resolution mismatch), and `LargeFileGuard` (regular files only, never directories/symlinks/hidden/Library/packages/`node_modules`).
- **UI**:
  - **Developer Tools** (`DevToolsView`, `DevToolsViewModel`): combines regenerable global toolchain caches (npm, Yarn, CocoaPods, Gradle, Pub, pip) with marker-verified project artifacts, plus a Project Folders bar to add/remove roots with inline validation errors. Project artifact rows display the project folder name and abbreviated path.
  - **Large Files** (`LargeFilesView`, `LargeFilesViewModel`): configurable minimum size threshold (50 MB – 1 GB), file-kind filter chips, Reveal in Finder, nothing preselected, and Trash-only cleanup via the shared confirmation sheet.

### Tests
- Package (`swift test`): 111 tests in 17 suites pass (added `ScanRoots`, `ProjectArtifactScanner and Guard`, and `LargeFileScanner and Guard` suites).
- App (`xcodebuild test`): 35 tests in 8 suites pass (added `DevToolsViewModel` and `LargeFilesViewModel` suites).

### Not verified yet
- Developer Tools and Large Files screens have not been visually inspected in a running window yet, and no real project artifact or large file has been trashed on real user data (only sandbox fixtures and fakes).
- Full Disk Access detection, onboarding, settings, and licensing remain for Week 5.

## Phase 2, Week 5: Permissions, Settings & Onboarding (2026-12-08)

### Built
- **Permissions Manager**: `PermissionStatus`, `PermissionChecking`, and `LocalPermissionChecker` (probes TCC-protected paths with `open(..., O_RDONLY)` without reading contents to report `.granted`, `.denied`, or `.unknown`, plus deep-link URL to macOS Full Disk Access settings).
- **App Preferences**: `AppPreferencesStoring` and `UserDefaultsAppPreferencesStore` persisting onboarding completion and default Large Files size threshold.
- **Settings screen** (`SettingsView`, `SettingsViewModel`): Full Disk Access status & one-click System Settings link, Project Folders management (shared with Developer Tools), default Large Files size threshold, safety summary, onboarding replay, and Clear Cleanup History with confirmation.
- **Onboarding flow** (`OnboardingView`): 3-step first-launch sheet (Safety guarantees, optional Full Disk Access check/grant, Ready to scan) wired into `RootView`.
- **Overview**: upgraded access-error hint with a direct "Grant Access…" button when Full Disk Access is not granted.

### Tests
- Package (`swift test`): 113 tests in 18 suites pass (added `Permissions and AppPreferences` suite).
- App (`xcodebuild test`): 37 tests in 9 suites pass (added `SettingsViewModel` suite).

### Not verified yet
- Full Disk Access detection, Settings, and Onboarding have not been visually inspected in a running window yet.
- Licensing / free-tier gating, Duplicates, Docker actions, and AI model manager remain post-MVP / next phase.

## 1.0 Release Prep: Visual Studio UI, Runtime Deletion, Duplicates & Release Pipeline (2026-12-08)

### Built
- **Visual & Charts Suite**: Interactive two-ring DaisyDisk-style `StorageSunburstView`, Swift Charts `RankedBarChart`, `ProportionalRowBar`, `SelectionImpactBar`, `StalenessBucket` pills, native file icons, and History `RecoveryTimelineChart` + KPI cards.
- **SwiftDen Floating-Pane & Liquid Glass Studio UI**: Hidden-titlebar draggable window, floating rounded `StudioPane` cards, `GlassPill` top toolbar with Light/Dark/System appearance toggle, `StudioPaneHeader` strips, `DotGridBackground`, and custom `AppIcon` asset catalog.
- **Simulator Runtime Deletion**: Allow-listed `SimctlCommand.deleteRuntime(identifier:)` (UUID-validated, no shell), `SimulatorService.deleteRuntimes` (re-verifies `deletable == true` right before deleting), checkboxes in `SimulatorsView` with Protected badges on non-deletable runtimes, and permanent-delete confirmation sheet.
- **Duplicate File Finder**: 3-stage `DuplicateScanner` (exact size → 8 KB edge hash → full streaming SHA-256 via `CryptoKit`), `DuplicateFileGuard`, and `DuplicatesView` / `DuplicatesViewModel` with one-click "Select Extra Copies (Keep Oldest)" — replacing the last placeholder route in the sidebar.
- **Real-Trash End-to-End QA**: Automated test exercising `ProjectArtifactScanner` + `DuplicateScanner` + `CompositeValidator` + real `FileManagerTrasher`, verifying Trash delivery and untouched originals while cleaning up test Trash items.
- **Release Pipeline**: Added `Scripts/release.sh` (test, `xcodegen`, signed Release archive, `codesign --verify`, DMG creation, `notarytool` submission, `stapler`) and `Docs/RELEASE.md`.
