# Project State

> Update this file whenever project phase, scope, or status changes.
> This is the single source of truth for "where are we right now" —
> an agent should be able to read only this file and know what to do next.

**Last updated:** 2026-12-19
**Current phase:** 8 — Polish & Store Release

## Phase map

- [x] **Phase 0 — Scaffolding:** repo structure, docs, CI, lint config, skills, app identity, icon.
- [x] **Phase 1 — Core scan loop:** `flutter_doc_scanner` wired end-to-end, local SQLite persistence.
- [x] **Phase 2 — Designed UI:** Advanced animations, beam wipe, Fanned Stack layout, zero cognitive load.
- [x] **Phase 3 — Monetization:** 3-Tier Freemium pivot, AdMob integration, and Coupon system.
- [x] **Phase 4 — Store readiness:** Settings screen, privacy policy, release builds.
- [x] **Phase 5 — Cloud Sync:** Complete Google Drive API integration, seamless backup and restore.
- [x] **Phase 6 — Cloud Deduplication:** Advanced local SQLite DB vs Drive ID matching for perfect restore parity.
- [x] **Phase 7 — Personalization & Discoverability:** ML Kit OCR auto-naming, Swipe to Delete, Kebab Menus, Dynamic Greeting, Hide UI on Scroll, Haptic Grouping.
- [ ] **Phase 8 — Store Release:** Ship to Play Store.

## What's done

- Massive UI/UX overhaul successfully completed. The app now features a "Zero Cognitive Load" aesthetic.
- Google Drive backup/restore and ID-based deduplication are implemented; release validation remains outstanding.
- On-device Machine Learning (Google ML Kit) integrated for offline OCR contextual auto-naming.
- Monetization fully implemented with a 3-Tier Freemium pivot (Ad-Supported, Consumables, and Subscriptions) + Custom Promo Codes.

## What's in progress

- Finalizing tests and preparing the app bundle for the Google Play Store submission.
- Reviewing Firebase Firestore rules, Drive permissions, purchase validation, and release credential rotation before store submission.

## Known issues / open questions

- App size has increased slightly due to the bundled ML Kit text recognition models.
- Minimum Android SDK was bumped to API 24 (Android 7) and compileSdk to API 36 to support the latest ML models.
- A desktop OAuth client secret was present in tracked source. It has been removed on this branch, but must be revoked/rotated in Google Cloud Console.
- Firestore security rules were not found at the repository root during this review; verify deployed rules and add a version-controlled rules file before launch.
- Google Drive backup uses the `drive.file` scope and a visible `IT SCANS` folder; older docs incorrectly described hidden `appDataFolder` storage.

## How to update this file

When you finish a session of work: move finished items from "in progress" to "what's done," add anything newly started to "in progress," check off phase boxes above when a phase is genuinely complete, and add anything you discovered mid-work to "known issues" so the next agent doesn't rediscover it the hard way.
