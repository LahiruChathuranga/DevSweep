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

## 3. Optional: Auto-Updates with Sparkle 2
1. Add `https://github.com/sparkle-project/Sparkle` (`from: "2.6.0"`) under `packages:` in `project.yml`.
2. Add `SUFeedURL` (pointing to your `appcast.xml`) and `SUPublicEDKey` to `DevSweep/Info.plist`.
3. Wire `SPUStandardUpdaterController` in `DevSweepApp.swift` and expose a "Check for Updates…" button in `SettingsView`.
