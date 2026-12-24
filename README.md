# IT-SCANS — Free Document Scanner, Scan to PDF, No Watermark

▶️ [Watch IT-SCANS scan to PDF (no watermark)](https://youtu.be/q8yc3JfNA5A) — auto edge detection, auto enhance, multi-page PDF. A CamScanner alternative / Microsoft Lens alternative for Android, built solo in Flutter by an Indian solo dev.

📱 Closed testing now: Need access? Visit the [IT-SCANS tester thread on Reddit](https://www.reddit.com/r/SideProject/comments/1yri39o/itscans_i_built_a_document_scanner_app_because/) and send me a private message with the email you use for Google Play so I can add you to the tester list. Please don't post your email in a public comment. Already approved? [Join the IT-SCANS closed test on Google Play](https://play.google.com/apps/testing/com.syeds.itscans).

🎬 More apps: [FaiXal Builds on YouTube](https://www.youtube.com/@FaiXalBuilds)

---
## Portfolio

Explore FaiXal's other software projects and product work:

## Premium Features
- **Flexible Monetization**: Offers 100 free scans before gracefully transitioning to a 3-tier choice (Ad-Supported, 400 Consumable Scans, or 1-Year VIP) to support the dev team.
- **Contextual Auto-Naming**: Uses offline ML Kit Text Recognition to read the first page of a scan and automatically names the document based on its content (e.g. "Invoice 2023").
- **Private Cloud Sync**: Securely backs up documents to the user's hidden Google Drive `appDataFolder` (zero external servers used).
- **Smart Deduplication**: Restores files with surgical precision by anchoring cloud IDs to local SQLite IDs, renaming conflicts instead of duplicating them.
- **Immersive UI**: Features a custom Fanned Stack layout, dynamic time-aware greetings, and UI elements that hide on scroll for maximum reading space.

## Current status

See `docs/STATE.md` — this is the living source of truth for what phase the
project is in and what's done vs. in progress.

## iOS (Jailbroken Devices)

We use a fully automated GitHub Actions pipeline to build an **unsigned `.ipa`** suitable for sideloading on jailbroken iOS devices (e.g., via Filza, TrollStore, or AppSync). 
Because the build is unsigned, it bypasses the need for an Apple Developer Account.

To download the latest build:
1. Go to the **Actions** tab on this repository.
2. Select the latest successful run of the **Build Unsigned iOS IPA** workflow.
3. Scroll down to the **Artifacts** section and download the `IT-SCANS-Unsigned-IPA`.
4. Transfer the zip to your device, extract it, and install the `.ipa` using your preferred jailbreak utility.

## Prerequisites

- Flutter SDK (stable channel) — [install guide](https://docs.flutter.dev/get-started/install)
- Android Studio or VS Code with the Flutter/Dart extensions
- An Android device or emulator running API 24+
- `adb` available on your PATH (ships with Android SDK platform-tools)

Verify your setup:

```bash
flutter doctor -v
```

Fix anything it flags before proceeding — especially Android toolchain and
license acceptance issues.

## Getting started

**First time only** — this repo is Dart source + config; the platform
folders aren't generated yet:

```bash
flutter create --org com.syeds --project-name itscans .
flutter pub get
./scripts/generate-icons.sh   # materializes assets/icon/ into android/app/src/main/res/
```

Then, day to day:

```bash
flutter pub get
flutter run
```

## Running on a real device

### USB

```bash
adb devices          # confirm the device shows up as "device", not "unauthorized"
flutter run
```

### Wireless (no cable needed after initial pairing)

See `scripts/adb-wireless.sh` — one command handles pairing and connecting.
Full explanation in `.claude/skills/adb-debugging/SKILL.md` if anything
doesn't "just work."

```bash
./scripts/adb-wireless.sh
```

## Common tasks

| Task | Command |
|---|---|
| Run in debug | `flutter run` |
| Run tests | `./scripts/run-tests.sh` |
| Analyze / lint | `flutter analyze` |
| Format | `dart format .` |
| Build release APK | `./scripts/build-release.sh` |
| Connect wireless ADB | `./scripts/adb-wireless.sh` |

## Project structure

See `docs/ARCHITECTURE.md` for the full layout and layering rules.

## Design

See `docs/DESIGN_SYSTEM.md` for color/type tokens and screen-specific rules —
implementations should match this exactly.

## Documentation map

```
CLAUDE.md               agent steering doc — read this first if you're an AI
docs/STATE.md           current phase, what's done, known issues
docs/PRODUCT.md         what this app is, target user, monetization, roadmap
docs/ARCHITECTURE.md    layering rules, directory layout, secrets handling
docs/DESIGN_SYSTEM.md   colors, type, screen-specific design rules
docs/DECISIONS.md       why non-obvious technical choices were made
.claude/skills/         step-by-step procedures (testing, release, ADB, etc.)
CHANGELOG.md            what shipped, in Keep a Changelog format
```

## Contributing

See `CONTRIBUTING.md`.

## Portfolio

Explore FaiXal's other software projects and product work:

- [Developer portfolio](https://allrounder687.github.io)
- [GitHub profile](https://github.com/Allrounder687)
