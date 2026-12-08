# DevSweep Release & Distribution Guide

DevSweep is distributed directly as a signed, notarized macOS `.dmg` (Hardened Runtime enabled, non-sandboxed for Full Disk Access & `simctl`).

## 1. Prerequisites
1. **Move out of iCloud-synced `~/Documents`:**
   For signed builds, clone or move the repo to a local non-iCloud folder such as `~/Developer/DevSweep` to avoid macOS resource-fork / detritus signing errors.
2. **Developer ID Application certificate:**
   Install your **Developer ID Application** certificate in Keychain Access and note your 10-character `DEVELOPMENT_TEAM` ID.
3. **Store notarytool credentials once:**
   ```bash
   xcrun notarytool store-credentials "devsweep-notary" \
     --apple-id "you@example.com" \
     --team-id "YOUR_TEAM_ID" \
     --password "app-specific-password"
   ```

## 2. Build, Sign, Notarize & Package DMG
```bash
chmod +x Scripts/release.sh
DEVELOPMENT_TEAM="YOUR_TEAM_ID" \
SIGNING_IDENTITY="Developer ID Application: Your Name (YOUR_TEAM_ID)" \
NOTARY_PROFILE="devsweep-notary" \
./Scripts/release.sh
```
The notarized, stapled image is written to `/tmp/devsweep-release/DevSweep.dmg`.

## 3. Publish to Homebrew Cask (One-Time Tap Setup)
1. Create a public GitHub repo named **`homebrew-tap`** under your GitHub account (`https://github.com/LahiruChathuranga/homebrew-tap`).
2. Tag and push a release in `DevSweep`:
   ```bash
   git tag v0.1.0
   git push origin v0.1.0
   ```
   GitHub Actions (`.github/workflows/release.yml`) automatically builds `DevSweep-0.1.0.dmg`, computes its SHA-256, and attaches a ready-to-copy `devsweep.rb` to the GitHub Release.
3. Copy `devsweep.rb` into `Casks/devsweep.rb` in your `homebrew-tap` repo and push.
4. Anyone on macOS 14+ can now install with:
   ```bash
   brew tap LahiruChathuranga/tap
   brew install --cask devsweep
   ```
   *(Note: if the DMG is unsigned/ad-hoc, users may need `brew install --cask --no-quarantine devsweep` until you sign & notarize with a Developer ID certificate.)*

## 4. Optional: Auto-Updates with Sparkle 2
1. Add `https://github.com/sparkle-project/Sparkle` (`from: "2.6.0"`) under `packages:` in `project.yml`.
2. Add `SUFeedURL` (pointing to your `appcast.xml`) and `SUPublicEDKey` to `DevSweep/Info.plist`.
3. Wire `SPUStandardUpdaterController` in `DevSweepApp.swift` and expose a "Check for Updates…" button in `SettingsView`.
