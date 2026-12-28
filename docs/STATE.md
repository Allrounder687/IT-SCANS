# Project State

> Update this file whenever project phase, scope, or status changes.
> This is the single source of truth for "where are we right now" —
> an agent should be able to read only this file and know what to do next.

**Last updated:** 2026-12-28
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
- Google Drive Backup & Restore fully implemented and battle-tested for deduplication.
- On-device Machine Learning (Google ML Kit) integrated for offline OCR contextual auto-naming.
- Monetization fully implemented with a 3-Tier Freemium pivot (Ad-Supported, Consumables, and Subscriptions) + Custom Promo Codes.

## What's in progress

- Finalizing tests and preparing the app bundle for the Google Play Store submission.
- 1.0.14+14 candidate scan and export UX follow-up: actual progress states, clearer recoverable failures and preserved inline recovery notices, safe export busy/result states, and compact large-text empty layout. Flutter 3.44.8 analyzer clean, all 52 Flutter tests pass (21 scanner service, 5 export feedback, 10 general widget tests, plus other tests). Full device acceptance remains pending; prepared for the existing closed-testing alpha track, upload and tester delivery not yet verified.
- The 1.0.13+13 Android alpha upload job completed on 2026-12-27; tester delivery and in-place device acceptance remain unverified.
- 1.0.14+14 JPEG-only multipage recovery patch: Flutter 3.44.8 analyzer clean, all 39 Flutter tests passed (16 scanner tests). Independent PDF extraction/rendering confirmed FRONT/BACK page order, exact JPEG byte preservation and EXIF rotation. Native recovery helper, four instrumentation tests and changed ML Kit API bindings compiled against Android API 36/Kotlin 2.3.20. A separately installed QA harness, using byte-identical helper and test sources from commit `72d2007`, passed all four Android instrumentation tests on a physical Galaxy S21 (`OK (4 tests)`, 0.436 s). This verifies native storage and PDF rendering, not the full app's scanner callback or recovery UI. Full Android app build and integrated device acceptance remain required. Prior native helper evidence is from the earlier isolated build. The reported intermittent generic error has not been reproduced; record exact app version, device/Android, scanner stage, and privacy-safe diagnostics if it recurs.

## Known issues / open questions

- App size has increased slightly due to the bundled ML Kit text recognition models.
- Minimum Android SDK was bumped to API 24 (Android 7) and compileSdk to API 36 to support the latest ML models.
- Before promoting the recovery patch: native `RecoveredScanStoreTest` has passed in an isolated Android harness. Verify normal and JPEG-only FRONT/BACK through the full application's save/reopen/export flow (including Activity recreation and no duplicate on reopen), and measure high-page-count memory/latency. The new fallback rejects incomplete output rather than publishing a misleading page count; already-missing JPEG pages cannot be reconstructed. The native file/queue handoff is not a general crash-atomic transaction.

## How to update this file

When you finish a session of work: move finished items from "in progress" to "what's done," add anything newly started to "in progress," check off phase boxes above when a phase is genuinely complete, and add anything you discovered mid-work to "known issues" so the next agent doesn't rediscover it the hard way.
