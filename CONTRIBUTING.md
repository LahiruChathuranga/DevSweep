# Contributing to DevSweep

Thanks for your interest in contributing to **DevSweep**!

## Development Setup
1. Install Xcode 16+ (Swift 6) and XcodeGen (`brew install xcodegen`).
2. Clone the repository into a non-iCloud directory (e.g. `~/Developer/DevSweep`).
3. Run the full test suite before making changes:
   ```bash
   swift test --package-path Packages/DevSweepKit
   xcodegen generate
   xcodebuild test -project DevSweep.xcodeproj -scheme DevSweep CODE_SIGNING_ALLOWED=NO
   ```

## Non-Negotiable Safety Invariants
Because DevSweep removes files on a developer's Mac, every PR must preserve these rules:
1. **No deletion without `CleanupValidating`:** Every removable item must pass an explicit allow-list guard immediately before removal.
2. **Trash only for filesystem items:** Use `FileManagerTrasher` (`FileManager.trashItem`). Never add permanent `rm -rf` or `FileManager.removeItem` paths for user files.
3. **No shell invocations:** External commands (like `xcrun simctl`) must use fixed argument arrays via `ProcessRunner` with validated inputs — never `sh -c`.
4. **Nothing preselected:** Scanners must never auto-select items for deletion on completion.
5. **Tests required:** Any new scanner, rule, or guard must include unit tests proving both valid matches and rejected unsafe paths (symlinks, `..` traversal, missing markers, `~/Library`).

## Pull Request Checklist
- [ ] Zero compiler warnings in Debug and Release (`-configuration Release`).
- [ ] `swift test --package-path Packages/DevSweepKit` passes.
- [ ] `xcodebuild test -project DevSweep.xcodeproj -scheme DevSweep CODE_SIGNING_ALLOWED=NO` passes.
- [ ] Run `xcodegen generate` if you added or moved source files.
