# IT SCANS

<p align="center">
  <strong>Scan. Refine. Save. Share.</strong><br />
  A thoughtfully designed document scanner for turning paper into clean, searchable, shareable digital files.
</p>

<p align="center">
  <a href="https://github.com/Allrounder687/IT-SCANS"><img src="https://img.shields.io/badge/platform-Android%20%7C%20iOS-20232A?style=for-the-badge&logo=flutter&logoColor=55C5F8" alt="Platforms: Android and iOS" /></a>
  <img src="https://img.shields.io/badge/Flutter-Dart-02569B?style=for-the-badge&logo=flutter&logoColor=white" alt="Built with Flutter and Dart" />
  <img src="https://img.shields.io/badge/version-1.0.8%2B8-FFB020?style=for-the-badge" alt="Version 1.0.8 build 8" />
  <img src="https://img.shields.io/badge/license-see%20repository-555?style=for-the-badge" alt="License information in repository" />
</p>

---

## ✦ About

**IT SCANS** is a clean, low-friction document scanning app built with **Flutter**. It helps you digitize everyday paperwork—receipts, forms, notes, and other documents—then keep the results organized and ready to export.

The experience follows one simple principle: **zero cognitive load**. The app keeps the next useful action obvious, avoids unnecessary interface clutter, and lets the document stay at the center of attention.

## ✨ Highlights

| Feature | What it does |
| --- | --- |
| **Document capture** | Uses the platform's document-scanning experience for edge detection, cropping, and image enhancement. |
| **PDF export** | Save scanned pages as PDF files and share them through the device share sheet. |
| **Smart document naming** | On-device text recognition can identify document content and suggest a useful filename. |
| **Scan filters** | Choose color, grayscale, or black-and-white output during review. |
| **Google Drive backup** | Back up app-managed documents to a dedicated **IT SCANS** folder in your Drive. |
| **Document sharing** | Share documents with a specified recipient through the Firebase-powered inbox flow and recipient-specific Drive access. |
| **Smart restore** | Uses stable document IDs to avoid creating duplicate records when restoring backups. |
| **Thoughtful interface** | A distinctive fanned document stack, focused scan action, subtle motion, and a graphite-and-amber visual identity. |

## 🎨 Interface & visual identity

IT SCANS uses a restrained visual language inspired by paper, scanning hardware, and precision tools.

- **Graphite canvas** keeps the app calm and reduces visual noise.
- **Scanner amber** highlights the primary action and signature scan-beam moments.
- **Fanned document stack** gives the home screen depth while keeping recent scans easy to recognize.
- **Focused screens** keep capture, review, and export steps clear and uncluttered.
- **Space Grotesk + Inter** provide expressive headings and readable supporting text.

| Design token | Value | Role |
| --- | --- | --- |
| Graphite | `#121214` | Main app background |
| Surface | `#1B1C1F` | Cards and sheets |
| Divider | `#2A2B2F` | Borders and separators |
| Scanner amber | `#FFB020` | Primary action and scan beam |
| Paper | `#F5F4F0` | Document preview surfaces |
| Muted text | `#8B8D93` | Secondary information |

> The complete design specification lives in [docs/DESIGN_SYSTEM.md](docs/DESIGN_SYSTEM.md).

## 🧰 Built with

- **Flutter & Dart** — cross-platform application UI and app logic
- **ML Kit Text Recognition** — on-device OCR for contextual naming
- **SQLite (sqflite)** — local document metadata and persistence
- **Provider** — application state management
- **Google Drive API** — user-controlled document backup and sharing
- **Firebase Authentication & Cloud Firestore** — inbox and sharing metadata
- **PDF package** — PDF generation and export

## 🚀 Get started

### Requirements

- Flutter SDK (stable channel; Dart SDK `>=3.3.0 <4.0.0`)
- Android Studio or VS Code with Flutter and Dart extensions
- Android device or emulator (minimum Android API 24)
- Android SDK Platform Tools with `adb` on your PATH

Check your local toolchain:

```bash
flutter doctor -v
```

### Install and run

Clone the repository and install dependencies:

```bash
git clone https://github.com/Allrounder687/IT-SCANS.git
cd IT-SCANS
flutter pub get
```

If platform folders have not yet been generated in your checkout, create them using the project configuration:

```bash
flutter create --org com.syeds --project-name itscans .
```

Generate launcher icons, then run the app:

```bash
./scripts/generate-icons.sh
flutter run
```

### Run on a device

**USB**

```bash
adb devices
flutter run
```

**Wireless ADB**

```bash
./scripts/adb-wireless.sh
```

## 🛠️ Developer commands

| Task | Command |
| --- | --- |
| Install dependencies | `flutter pub get` |
| Run the app | `flutter run` |
| Run tests | `./scripts/run-tests.sh` |
| Static analysis | `flutter analyze` |
| Format Dart code | `dart format .` |
| Build release APK | `./scripts/build-release.sh` |
| Connect wireless ADB | `./scripts/adb-wireless.sh` |

## 📦 iOS build artifact

This repository includes a GitHub Actions workflow for producing an **unsigned iOS IPA** intended for supported sideloading workflows. It is not an App Store-ready signed release.

To retrieve an artifact:

1. Open the repository's **Actions** tab.
2. Select a successful **Build Unsigned iOS IPA** workflow run.
3. Find the `IT-SCANS-Unsigned-IPA` artifact and download it.
4. Extract the archive and use a compatible sideloading method on your device.

## 🗂️ Project guide

| File | Purpose |
| --- | --- |
| [docs/STATE.md](docs/STATE.md) | Current project phase, progress, and known issues |
| [docs/PRODUCT.md](docs/PRODUCT.md) | Product goals, audience, and roadmap |
| [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) | Code structure, architecture, and security notes |
| [docs/DESIGN_SYSTEM.md](docs/DESIGN_SYSTEM.md) | UI tokens, typography, and interaction principles |
| [docs/DECISIONS.md](docs/DECISIONS.md) | Key technical decisions and their rationale |
| [CHANGELOG.md](CHANGELOG.md) | Release and change history |
| [CONTRIBUTING.md](CONTRIBUTING.md) | Contribution guidelines |

## 🧭 Project status

IT SCANS is actively being developed. Features and release readiness may change; check [docs/STATE.md](docs/STATE.md) for the latest project status and outstanding work.

## 👨‍💻 Developer

Created by **FaiXal**.

- Portfolio: [allrounder687.github.io](https://allrounder687.github.io)
- GitHub: [@Allrounder687](https://github.com/Allrounder687)

---

<p align="center">
  <strong>IT SCANS</strong><br />
  <sub>Less paperwork. More done.</sub>
</p>
