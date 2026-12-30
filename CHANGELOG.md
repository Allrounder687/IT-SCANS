# Changelog

All notable changes to this project are documented here. Format follows
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/). Every change that
alters app behavior gets an entry under `[Unreleased]` at the time it's
made — not batched later.

## [Unreleased]

## [1.1.0] - 2026-12-30

### Changed
- **IT SCANS identity** — The folded-paper S and amber beam now appear on the launcher and splash screen. Android also has a matching themed icon. The existing home reveal and reduced-motion behavior are unchanged.
- **Zero Cognitive Overload UI Polish:**
  - Redesigned [export_screen.dart](lib/screens/export/export_screen.dart) so the document preview owns the canvas: minimal AppBar with document name + cloud-sync icon, a single quiet icon tool rail (`Rescan`, `Pages`, `Sign`, `Text`, `Send`), and only 2 primary buttons (`Share` | `Export`).
  - Streamlined [export_options_sheet.dart](lib/screens/export/export_options_sheet.dart) into icon-paired format pills (`PDF`, `JPGs`, `p.X`), a compact 4-tile quality bar (`Max`, `Crisp`, `Lite`, `Tiny`) with live size/% saved pill, a concise `Lock PDF` toggle (removing technical jargon), and `Share` icon + `Save` CTA.
  - Tightened copy across [ocr_text_sheet.dart](lib/screens/export/ocr_text_sheet.dart), [page_editor_screen.dart](lib/screens/export/page_editor_screen.dart) (`Scan` / `Photo`, shorter hint), [settings_screen.dart](lib/screens/settings/settings_screen.dart) (icon-paired **`Fast`** / **`Clean`** / **`Raw`** `Scan Speed` control), and [home_screen.dart](lib/screens/home/home_screen.dart) (compact cloud-upload count badge).
- **Faster Effortless Scanning (Android Native Performance):**
  - Cached `GmsDocumentScanner` clients and persisted verified ML Kit modes per GMS APK version in [MainActivity.kt](android/app/src/main/kotlin/com/syeds/itscans/MainActivity.kt) so warm launches skip the blocking `ModuleInstall.areModulesAvailable()` IPC check and skip heavyweight `collectDiagnostics()` calls on the happy path.
  - Added background `prewarmScanner` / `ScannerService.prewarm()` in [scanner_service.dart](lib/services/scanner_service.dart) and [home_screen.dart](lib/screens/home/home_screen.dart) so the camera intent is ready before tapping Scan.
  - Switched the default `ScannerMode` to `baseWithFilter` (**Fast** — crisp filters without slow shadow/stain ML cleanup); **Clean** (`full`) and **Raw** (`base`) remain 1 tap away in Settings.

### Added
- **Password-Protected PDF Export (ISO 32000-1 RC4-128):**
  - Promoted `crypto: ^3.0.7` in [pubspec.yaml](pubspec.yaml) and implemented [pdf_encryption.dart](lib/services/pdf_encryption.dart) (`StandardPdfEncryption`, Standard Security Handler `V=2, R=3, Length=128`, RC4, Algorithms 1/2/3/5) attached cleanly to `pw.Document(version: PdfVersion.pdf_1_4)`.
  - Added optional `password` support to `ExportService.exportPdfWithPreset` in [export_service.dart](lib/services/export_service.dart) and a **Password protect PDF** toggle + show/hide field in [export_options_sheet.dart](lib/screens/export/export_options_sheet.dart) (handles keyboard insets cleanly).
- **Edited / Unsynced Badges & In-Place Google Drive Re-backup:**
  - Added `ScanDocument.needsResync` in [scan_document.dart](lib/models/scan_document.dart) to distinguish edited cloud-backed docs from fresh local scans and synced docs.
  - Updated `CloudSyncService.uploadDocument` in [cloud_sync_service.dart](lib/services/cloud_sync_service.dart) to update existing Drive files via `driveApi.files.update` (preventing duplicates, falling back to `create` on `404`).
  - Added crisp amber **Edited** badges in [document_card.dart](lib/widgets/document_card.dart) and [document_grid_card.dart](lib/widgets/document_grid_card.dart), a **Re-sync Edited Scan to Drive** / **Synced to Drive** state in [export_screen.dart](lib/screens/export/export_screen.dart), and a one-tap **Re-sync (N)** header chip in [home_screen.dart](lib/screens/home/home_screen.dart).
  - Added unit tests in [pdf_encryption_and_sync_test.dart](test/services/pdf_encryption_and_sync_test.dart).
- **Merge Multiple Scans (`Select` → `Merge`):**
  - Added `PdfPageService.mergeDocuments` in [pdf_page_service.dart](lib/services/pdf_page_service.dart) to combine 2+ PDF or image scans in exact user-specified order into an atomic `.tmp`-written PDF.
  - Upgraded the Home multi-select bar and added `_MergeDocumentsDialog` in [home_screen.dart](lib/screens/home/home_screen.dart) with custom naming, page-order up/down arrows, combined OCR text, optional **Delete originals after merge** toggle (off by default), and auto-open in `ExportScreen`.
- **Sign PDF / Stamp Saved Signature (`SignPageScreen`):**
  - Added [signature_service.dart](lib/services/signature_service.dart) to render smooth quadratic-Bezier signature strokes into a tightly cropped transparent PNG, save/reuse it locally, and stamp it onto any PDF page at exact normalized coordinates (`0..1`) with an optional date stamp (`Dec 30, 2026`).
  - Added [sign_page_screen.dart](lib/screens/export/sign_page_screen.dart) with a fountain-pen drawing pad (Obsidian black, legal royal blue, crimson), Undo/Clear, multi-page switcher, drag-and-drop placement, corner resize handle + `-/+` sizing, date-stamp chip, and **Redraw** action; wired via a crisp **Sign** pill in the [export_screen.dart](lib/screens/export/export_screen.dart) AppBar.
  - Added unit tests in [merge_and_signature_test.dart](test/services/merge_and_signature_test.dart).
- **PDF Compression Presets & JPG Export (`ExportOptionsSheet`):**
  - Promoted `image: ^4.8.0` to a direct dependency in [pubspec.yaml](pubspec.yaml) and expanded [export_service.dart](lib/services/export_service.dart) with `ExportQualityPreset` (`Original`, `Balanced`, `Compact`, `Small`), isolate-based JPEG re-encoding (`compute`), atomic `.tmp` PDF export, single-page or full-stack JPG export, and `saveMultipleToDownloads`.
  - Added [export_options_sheet.dart](lib/screens/export/export_options_sheet.dart) with `PDF` / `JPG (All)` / `JPG (p.X)` format pills, live generated file size & `% smaller` reduction badge per preset, and **Share** / **Save to Downloads** actions.
- **View, Copy & Multi-Page Re-run OCR (`OcrTextSheet`):**
  - Added `OcrService.extractFullText` (multi-page PDF + single-image OCR with per-page progress callbacks and `countWords`) in [ocr_service.dart](lib/services/ocr_service.dart) and `LibraryProvider.updateExtractedText` in [library_provider.dart](lib/providers/library_provider.dart).
  - Added [ocr_text_sheet.dart](lib/screens/export/ocr_text_sheet.dart) with `SelectableText`, word/character counter, **Copy All**, **Share Text**, empty-state prompt, and live **Re-run OCR** progress bar that saves extracted text back to SQLite for search.
  - Reorganized [export_screen.dart](lib/screens/export/export_screen.dart) into three balanced 2-column action rows (`Share` / `Export`, `Rescan p.X` / `Edit Pages`, `Text / OCR` / `Direct Send`).
  - Added unit tests in [export_and_ocr_test.dart](test/services/export_and_ocr_test.dart).
- **Full Post-Scan Page Editing (`PageEditorScreen`):**
  - Expanded [pdf_page_service.dart](lib/services/pdf_page_service.dart) with `EditablePage`, `quarterTurns` clockwise rotation support (`pw.Transform.rotateBox` with landscape/portrait page-format swap), lazy preview/full-res loading (`loadEditablePages` / `applyPageEdits`), and atomic `.tmp` PDF assembly.
  - Added [page_editor_screen.dart](lib/screens/export/page_editor_screen.dart) with a 2/3-column drag-and-drop thumbnail grid, live page badges, rotate left/right, per-page rescan, delete with Undo snackbar, Move To position picker, Append Scan, Add Photo from gallery, Undo stack, unsaved-changes guard, and temp-file cleanup.
  - Added an **Edit Pages** action alongside **Rescan p.X** in [export_screen.dart](lib/screens/export/export_screen.dart).
  - Expanded unit tests in [pdf_page_service_test.dart](test/services/pdf_page_service_test.dart) covering reorder, rotate, delete, append across sources, lazy rendering cache, and empty-list guards.
- **Offline Bundled Fonts (Zero Network Errors):**
  - Bundled SHA-256-verified static TTFs for `Inter`, `Space Grotesk`, and `JetBrains Mono` (`400`, `500`, `600`, `700`) under `assets/fonts/` in [pubspec.yaml](pubspec.yaml) and disabled runtime HTTP fetching (`GoogleFonts.config.allowRuntimeFetching = false`) in [main.dart](lib/main.dart).
- **Rescan / Replace Single Page in Place:**
  - Added [pdf_page_service.dart](lib/services/pdf_page_service.dart) to replace any 0-based page inside a saved multi-page PDF (or single-image scan) with a freshly scanned page while preserving exact page order and writing atomically via a `.tmp` file before replacing.
  - Added `LibraryProvider.replaceDocumentFile` in [library_provider.dart](lib/providers/library_provider.dart) to persist the updated file path/page count, invalidate `FileSizeCache`, reset `isSynced` to `false`, and clean up the old file after the DB update succeeds.
  - Added `initialPage` and `onPageChanged` support to [app_pdf_viewer.dart](lib/widgets/app_pdf_viewer.dart) on both mobile (`PDFView`) and desktop (`pdfx.PdfView`).
  - Converted [export_screen.dart](lib/screens/export/export_screen.dart) to track the currently viewed page and added a **Rescan Page X of Y** (**Rescan Document** for single-page scans) button that launches `ScannerService` with `maxPages: 1`, swaps just that page in place, and keeps the viewer on the same page.
  - Added unit tests in [pdf_page_service_test.dart](test/services/pdf_page_service_test.dart) and [library_provider_test.dart](test/providers/library_provider_test.dart).

## [1.0.14] - 2026-12-28

### Improved
- Scanner feedback distinguishes opening, saving captured pages, and adding to the library. Recovery dialogs show actionable language first and reveal technical diagnostics only on request; cancellation is quiet and only pre-capture scanner failures offer automatic filter fallback.
- Export keeps recovery notices visible, labels PDF and image actions accurately, prevents overlapping taps during save/share/send/backup, and distinguishes cancellation, uncertain sharing, success, and safe retry. The direct-send PDF flow is disabled for JPEGs rather than naming them as PDFs.
- Compact home layouts with large text use a scrollable empty state; scan progress is accessible and respects reduced motion.

### Fixed
- Preserve every returned JPEG page, in scan order, in a rebuilt PDF when the Android scanner supplies multiple images but no PDF. Apply the same rule after Activity recreation. Preserve single-image and normal PDF results, reject incomplete multipage recovery rather than publishing a partial document, and correct the page count of previously queued single-JPEG recoveries.

## [1.0.13] - 2026-12-27

### Fixed
- **ML Kit Document Scanner R8 Rules & Filter Error Resilience:**
  - Added ProGuard/R8 keep rules for `com.google.mlkit.vision.documentscanner.**` and `com.google.android.gms.internal.mlkit_vision_document_scanner.**` in [proguard-rules.pro](android/app/proguard-rules.pro) because `play-services-mlkit-document-scanner:16.0.0` ships no consumer `proguard.txt`.
  - Replaced hardcoded `flutter_doc_scanner` `SCANNER_MODE_FULL` invocation on Android with a native ML Kit launcher in [MainActivity.kt](android/app/src/main/kotlin/com/syeds/itscans/MainActivity.kt) and [scanner_service.dart](lib/services/scanner_service.dart) that checks/installs modules via `ModuleInstallClient`, automatically falls back `Full -> Basic Filters -> Original Only` on failure, preserves returned page image(s) if PDF generation fails, and logs structured diagnostics (`MlKitException` code, GMS version, device model, RAM, storage, stack trace) to Logcat and a capped local ring buffer.
  - Added a scan recovery dialog in [home_screen.dart](lib/screens/home/home_screen.dart) offering **Retry No Filters**, **Import Original** (straight to `ExportScreen`), and **Copy Error** so a scanner/filter failure never dead-ends the user's scan.
  - Added `onError`/`onPageError` logging and fallback UI in [app_pdf_viewer.dart](lib/widgets/app_pdf_viewer.dart), plus **Scanner Filter Mode** (`Full` / `Basic` / `Original`) and **Scanner Diagnostics** viewer/copy in [settings_screen.dart](lib/screens/settings/settings_screen.dart).
  - Logged native Activity-recreation scan recovery failures in `MainActivity.recoverMlKitResult` instead of swallowing them silently.
- **Google Play Billing Hardening:**
  - Removed the free-unlock fallback in [monetization_provider.dart](lib/providers/monetization_provider.dart) where `purchaseYearly()` unlocked Pro for free when `yearly_subscription` was missing from Google Play.
  - Added proper handling for `pending`, `canceled`, and `error` purchase states, checked checkout launch return booleans, cleared `isAdSupported` upon subscribing to Pro, added duplicate-credit protection (`processed_purchase_ids`) in [monetization_service.dart](lib/services/monetization_service.dart), and consolidated product IDs (`scan_pack_400`, `yearly_subscription`) in [constants.dart](lib/core/constants.dart).
  - Updated [paywall_screen.dart](lib/screens/paywall/paywall_screen.dart) to display real Google Play prices only (never mismatched discount/fallback prices), added **Restore** purchases and store **Retry** controls, and surfaced **IT SCANS Pro** in [settings_screen.dart](lib/screens/settings/settings_screen.dart) so users can always upgrade or restore.

### Changed
- **Premium UI Polish, Micro-Animations & Scroll Latency Pass (Same Obsidian/Amber Palette):**
  - Added `AppMotion`, `AppPageRoute` (~220ms fade-slide route transitions honoring reduced motion), `appSurfaceElevated`/`appLineStrong`/`appAccentSoft` tokens, and `monoMetaStyle` (`tabularFigures`) in [theme.dart](lib/core/theme.dart), plus `InkSparkle` and unified dark `DialogTheme`/`SnackBarTheme`.
  - Eliminated synchronous `File.existsSync()`/`lengthSync()` calls during card scrolling via async cached [file_size_cache.dart](lib/core/file_size_cache.dart).
  - Added GPU-composited [pressable_scale.dart](lib/widgets/pressable_scale.dart) micro-interactions (`0.97` down-press with reduced-motion support) across `ScanButton`, `DocumentCard`, `DocumentGridCard`, category pills, `ExportScreen` CTAs, and `PaywallScreen` choice cards.
  - Refined [beam_wipe_overlay.dart](lib/widgets/beam_wipe_overlay.dart) (420ms optical trailing gradient sweep, `IgnorePointer`, `RepaintBoundary`, reduced-motion skip), [scan_button.dart](lib/widgets/scan_button.dart) (warm specular gradient + busy-only optical shimmer), [fanned_stack_layout.dart](lib/widgets/fanned_stack_layout.dart) (animated scale/rotation/depth + clear expand pill), [rotating_subtitle.dart](lib/widgets/rotating_subtitle.dart) (`RepaintBoundary`, reduced-motion safe, slide-fade), [home_screen.dart](lib/screens/home/home_screen.dart) (viewfinder empty-state motif, animated focus border on search bar, smooth `AnimatedSwitcher` feed/view-mode swaps, `150ms` post-scan debounce, multi-stop dock scrim), [export_screen.dart](lib/screens/export/export_screen.dart) (sheet entrance motion + metadata pill), [settings_screen.dart](lib/screens/settings/settings_screen.dart) (`AnimatedSize` expandable controls), and [inbox_screen.dart](lib/screens/inbox/inbox_screen.dart) (card rows with unread amber border).
- **Faster Cold Start:** Fired `MobileAds.instance.initialize()` via `unawaited` with error logging in [main.dart](lib/main.dart) so ad SDK initialization no longer blocks first-frame rendering.

## [1.0.12] - 2026-12-24

### Fixed
- **Android Release Crash on Launch (R8 + AGP 9):** Added targeted ProGuard keep rules in [proguard-rules.pro](android/app/proguard-rules.pro) for `androidx.room.RoomDatabase` subclasses and `androidx.work.impl.WorkDatabase_Impl` `<init>()` constructors. Under AGP 9's strict R8 full mode (enabled in `v1.0.11+11`), Room 2.2.5 (pulled transitively by `google_mobile_ads` -> `play-services-ads` -> `work-runtime:2.7.0`) lost the reflective no-arg constructor, crashing immediately inside `androidx.startup.InitializationProvider` before Flutter launched (`googleads-mobile-flutter#1444`, `#1532`).
- **Startup Guard:** Wrapped `MobileAds.instance.initialize()` in `lib/main.dart` with `try/catch` (matching `Firebase.initializeApp()`) so ad SDK initialization errors cannot abort startup before `runApp()`.

## [1.0.11] - 2026-12-23

### Changed
- **Google Play DEX Code Optimization (R8):** Enabled `isMinifyEnabled = true` and `isShrinkResources = true` with `proguard-android-optimize.txt` and targeted [proguard-rules.pro](android/app/proguard-rules.pro) keep rules (`io.flutter.**`, `com.shockwave.**`, Play Core optional `-dontwarn`, reflection attributes) to push obfuscation well above Play Console's 25% threshold and reduce APK/AAB size & memory usage.

## [1.0.10] - 2026-12-23

### Fixed
- **Undo Delete Overlay Stuck Permanently:** Explicitly set `persist: false` on delete Undo `SnackBar`s (Flutter 3.44+ defaults `persist` to `true` when an `action` is present) and clear queued snackbars before showing a new one. Shared `LibraryProvider.undoWindow` (4s) between the UI and the delete timer so both stay in sync.
- **Word Wrapping & Large Font Size Layouts (1.3x–1.75x):**
  - Replaced fixed-height search bar, category pills, subfolder pills, and recent contacts list with flexible min-height/scrollable containers so text never clips vertically.
  - Stacked the `HomeScreen` header actions above the greeting and wrapped the section header when text scaling is active on narrow screens so words are not squeezed or broken letter-by-letter.
  - Allowed multi-line word wrapping (`maxLines: 2, softWrap: true`) on greeting, section titles, document titles (`DocumentCard`, `DocumentGridCard`, `ExportScreen`, `InboxScreen`, `CloudManagementScreen`), account details, and `ScanButton`.
  - Scaled `GridView` card aspect ratio dynamically with `AppLayout.gridAspectRatioForTextScale` to avoid overflows at large font sizes.
  - Stacked `PaywallScreen` choice card prices underneath titles/subtitles and `ExportScreen` Share/Save PDF buttons vertically at large font sizes on narrow screens; switched paywall footer actions to `Wrap`.
  - Moved `MediaQuery` `textScaler` above `BiometricWrapper` so the App Lock screen respects the Large Text setting.
  - Wrapped `PopupMenuItem` labels in `Flexible` and added `TextOverflow.ellipsis` in `MoveDocumentDialog` dropdowns.
  - Clamped `AccessibilityProvider.textScaleFactor` on the Settings `Slider` (`1.1..1.75`) to prevent assertion crashes.
- **Other Bug Fixes & Leak Cleanup:**
  - Restored soft-deleted documents in chronological (`createdAt DESC`) order on `undoDelete`.
  - Replaced inline `TextEditingController`s in `HomeScreen`, `ExportScreen`, and `PaywallScreen` dialogs with stateful dialog widgets that dispose controllers cleanly and support keyboard submit.
  - Shared `AuthProvider.syncService` with `FirebaseShareService` so Direct Send to User uses the authenticated Google Drive client.
  - Disposed banner/interstitial ads immediately when leaving the ad-supported tier (e.g. upgrading to Pro or redeeming a promo code).
  - Tightened startup `_runOcrSweep` to match only auto-generated `Scan YYYY-MM-DD...` names across `library.allDocuments`.
  - Added user feedback when manual AI auto-naming finds no better name and cleared stale snackbars first.
  - Guarded `Image.file` previews with `errorBuilder`, `recentContacts` avatar indexing against empty strings, and `InboxScreen` sender email against `null`.
  - Replaced uncancellable `Future.delayed` in `RotatingSubtitle` with a cancellable `Timer` to prevent pending-timer leaks on card disposal.
  - Made the entire `PaywallScreen` scrollable via `CustomScrollView` + `SliverFillRemaining(hasScrollBody: false)` so compact screens never overflow at 1.75x text scale.

## [1.0.6] - 2026-11-27

### Changed
- **Horizontal PDF Swiping:** Switched PDF viewing in `AppPdfViewer` to horizontal left/right page swiping (`swipeHorizontal: true` on mobile, `Axis.horizontal` on desktop) with a live page indicator pill (`current / total`).
- **Responsive Phone Optimization & Real-Estate Recovery:**
  - Introduced `AppLayout` (`lib/core/responsive.dart`) to replace hardcoded paddings, gaps, card dimensions, and grid column counts with screen-size-adaptive values across `HomeScreen`, `ExportScreen`, `PaywallScreen`, `SettingsScreen`, `InboxScreen`, `CloudManagementScreen`, and `BiometricWrapper`.
  - Removed the double-padded opaque `bottomNavigationBar` dead zone behind `ScanButton` and floated the scan CTA cleanly over the document feed, reclaiming vertical screen height.
  - Compacted the `HomeScreen` greeting row, search bar (with clear button), category pills, and section header, and fixed `RotatingSubtitle` metadata overlap.

## [1.0.5] - 2026-11-27

### Fixed
- **Multi-Page Scan Limit (4-Page Cap):** Passed explicit `page: 100` to `flutter_doc_scanner` (`getScannedDocumentAsPdf`) and counted PDF pages on platforms that return `0` (iOS), resolving the 3–5 page ceiling.
- **Scan Loss & App Refresh After Scanning:**
  - Always copy scanned PDFs out of temporary ML Kit cache into permanent app storage (`<AppDocs>/scans` or custom save folder) and resolve `content://` URIs natively on Android before returning.
  - Added native Android Activity-recreation scan recovery in `MainActivity.kt` so OS process/Activity kills during ML Kit scanning no longer drop the resulting PDF.
  - Persist scanned documents to SQLite & `LibraryProvider` immediately before opening `ExportScreen`, and serialize `OcrService` in the background at 1024px max resolution after `ExportScreen` closes to eliminate simultaneous PDF rendering OOM crashes.
  - Replaced live `PDFView` PlatformViews on Home screen cards with lightweight serialized JPEG thumbnail caching in `AppPdfViewer` to prevent `Pdfium` surface OOMs and `Hero` flicker.
  - Added `BiometricWrapper.runWithAuthBypass` around scanner, image/file pickers, sign-in, and share sheets so returning to the app does not immediately re-lock and bounce lifecycle state.
- **Dependency Upgrade Compile Errors & Runtime Faults:**
  - Migrated `CloudSyncService` to `google_sign_in` v7 (`GoogleSignIn.instance`, `authenticate`, `attemptLightweightAuthentication`, `authorizationClient`), `SettingsScreen` to `FilePicker.getDirectoryPath()`, and `ExportScreen` to `SharePlus.instance.share`.
  - Restored `MonetizationService.freeScanLimit` to `AppConstants.freeScanLimit` (`400`, removing the `0` debug override), fixed `MonetizationProvider` `LateInitializationError` on desktop/tests, and re-enabled `Firebase.initializeApp` in `main.dart`.
  - Fixed `LibraryProvider.renameDocument` and `updateSyncStatus` dropping `isSynced`/`driveId`/`subfolder`, guarded startup initialization race via `ready`, and enabled Android 10+ `MediaStore.Downloads` export in `ExportService`.

### Added
- **Zero Cognitive Load - Auto-Download Magic:** App silently listens for incoming documents via Firestore, downloads them from Google Drive, and instantly adds them to the library without manual intervention.
- **Zero Cognitive Load - Unread Badges:** Inbox icon displays a red notification badge for unread documents.
- **Zero Cognitive Load - Recent Contacts:** Direct sending now displays a sliding bottom sheet with recent contacts to avoid re-typing email addresses.
- **Zero Cognitive Load - Social Media Sharing:** One-tap export to native OS share sheet for social media platforms (WhatsApp, Telegram, etc).
- **Delightful UX - Instant AI Naming:** ML Kit OCR now runs instantly in the background after scanning to automatically rename documents without needing to press an "Auto-Name" button.
- **Delightful UX - Long-Press Quick Actions:** Removed 3-dot menus in favor of intuitive, Apple-style long-press quick action menus for Open/Share, Rename, and Delete.
- **Delightful UX - Instant Deletion & Undo:** Removed deletion confirmation dialogs. Deletions are now instant with a satisfying haptic thud, followed by a non-intrusive Snackbar allowing a quick "Undo".
- **Unsigned iOS Build Pipeline**: Implemented a fully automated GitHub Actions workflow (`build_ios.yml`) that bypasses Xcode codesigning requirements. This allows building and packaging an unsigned `.ipa` for jailbroken devices directly from the repository without a paid Apple Developer account.
- **3-Tier Monetization Model**: Pivoted from a single premium unlock to a flexible Freemium model featuring 100 free scans, followed by a choice of Ad-Supported access, a 400 Scan Pack, or a 1-Year VIP Subscription.
- **AdMob Integration**: Added Google Mobile Ads SDK. Ad-supported users now see a banner on the home screen and an interstitial ad every 2 scans.
- **Custom Promo Codes**: Added an internal coupon system to the Paywall, allowing the redemption of secret codes (e.g., `FREE`, `SYEDS`) for instant Premium unlocks or discounts.
- **Biometric Privacy Lock:** Added a new Security section in Settings. Toggle the lock to require Face ID or Fingerprint authentication to open the app, ensuring your sensitive documents remain completely private.
- **Full-Text AI Search:** Search now scans the *inside* text of all your documents, not just their titles!
- **Smart Folders (Auto-Categorization):** Documents are now automatically sorted into categories like Receipts, Invoices, and IDs right after you scan them based on their content!
- **ML Kit OCR Auto-Naming**: Scans are now automatically named based on the most prominent text found on the first page using offline machine learning.
- **Swipe Actions**: Added Apple-style swipe-to-delete with red backgrounds and heavy haptics.
- **Dynamic Greetings**: The Home Screen header now greets the user based on their local time and connected Google account.
- **Kebab Menus**: Added explicit 3-dot menus to all document cards to improve discoverability for renaming and deleting.
- **Immersive Scrolling**: The top header and bottom scan button now smoothly animate away when scrolling down to maximize screen real estate.
- **Google Drive Sync**: Complete backup and restore functionality using the private `appDataFolder` in Google Drive.
- **Smart Deduplication**: Upgraded SQLite database to v3 to store Drive IDs, allowing the app to perfectly anchor and rename conflicting files upon restoration without duplicating them.
- **Haptic Grouping**: Deployed granular tactile feedback across the entire app interface.
- **Fanned Stack Layout**: A visually striking, overlapping stack layout for recent documents.

### Changed
- Moved the main "Scan Document" button to the `bottomNavigationBar` for easier one-handed reachability.
- Upgraded `compileSdk` to 36 and `minSdk` to 24 to support modern ML Kit libraries.
- Removed the Settings View Mode popup in favor of a zero-cognitive-load instant toggle button.
- Removed manual Auto-Name buttons from Document Cards as naming is now handled automatically.
- Completely removed Kebab (3-dot) menus from Document Cards to reduce UI clutter, replaced by Long-Press.

### Fixed
- Fixed build failures caused by outdated Kotlin Gradle Plugins in external dependencies by injecting a global SDK override script.

---

<!--
Template for a release entry, when the time comes:

## [0.1.0] - YYYY-MM-DD
### Added
- ...
### Changed
- ...
### Fixed
- ...
-->
