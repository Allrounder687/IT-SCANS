# IT SCANS · Phase 8 identity

## Integration complete · 2026-12-30

Owner approved the preview. Checkout `D:\Organized_Downloads\Projects\Kreo Projects\IT SCANS`, master at `b44d7d2`. Changes remain uncommitted alongside the existing app, tests, fonts and showcase work. Preserve that tree. The store release is still open.

[Android launcher](../brand/afterimage/android/launcher.png) · [Native splash](../brand/afterimage/android/splash.png) · [Home](../brand/afterimage/android/home.png)

- [Production masters](../assets/icon/) include the transparent S with the Space Grotesk wordmark for launch, plus the themed Android silhouette. The static native splash uses solid graphite. The Flutter beam and reduced-motion handling are unchanged. No extra startup timer.
- [Configuration](../pubspec.yaml) uses flutter_launcher_icons 0.14.4 for monochrome support with zero additional inset. Native masters are excluded from Flutter's asset bundle. Use [the Bash wrapper](../scripts/generate-icons.sh) to regenerate both sets. It protects unrelated Xcode settings that the launcher generator rewrites. Ran both generators and corrected the Xcode diff. Syntax-checked the wrapper separately.
- Passed `flutter analyze --no-pub`, all 54 tests with `flutter test --no-pub --concurrency=1 --reporter expanded` and `flutter build apk --debug --no-pub --target-platform android-x64`. Build emitted existing plugin Kotlin and SDK XML compatibility warnings. Verified packaged resources, 35 Android images, Apple catalog dimensions, iOS splash scales, web images and Windows ICO. Other platforms were not run.
- Android API 37 isolated emulator, 720 × 1600. First install interrupted by Android system process restart. Retry succeeded. System UI stalled during first launch. After recovery, tapping the launcher icon showed the complete lockup then home without a dialog. No startup speed claim. Themed mode was checked at resource level only. Emulator shut down. No physical install, signing changes or publishing.
- Proposed next step if requested — use PhoneDeck for S21 acceptance. Check launcher masks, themed mode and native splash through home. Preserve app data and signing identity. Stop before distribution.

## Original design preview · historical

Design milestone complete for review. Store release remains open. Checkout `D:\Organized_Downloads\Projects\Kreo Projects\IT SCANS`, master at `b44d7d2`. Existing edits to app, platform, tests, fonts, showcase, pubspec and docs were left in place. This pass adds only this note and [the seven PNG files](../brand/afterimage/).

[Preview](../brand/afterimage/preview.png) · [transparent logo](../brand/afterimage/logo.png) · [icon](../brand/afterimage/icon.png) · [portrait splash](../brand/afterimage/splash.png) · [foreground](../brand/afterimage/foreground.png) · [background](../brand/afterimage/background.png) · [native splash mark](../brand/afterimage/splash-mark.png)

Astra Afterimage uses a folded S with an amber scan beam. The same transparent original appears throughout. Chromium rendered the static layouts with local Space Grotesk Bold. The portrait image shows the intended lockup. Use the separate transparent mark on graphite #121214 for an OS splash. Keep the existing Flutter beam wipe and reduced-motion behavior.

Verified PNG dimensions and alpha. Inspected rendered round and rounded-square samples at 32–64 px. With alpha ≥32/255, no pixels fell outside centered circles measuring 66/108 of the adaptive foreground or 2/3 of the splash mark canvas. These checks cover the source artwork only. No changes to shipped assets, builds, device tests or installs.

If selected for integration, inspect `pubspec.yaml`, `assets/icon/`, `docs/DESIGN_SYSTEM.md` and `lib/widgets/beam_wipe_overlay.dart`. Prepare the matching Android themed monochrome asset and check generated insets and masks before accepting output. Verify native launch through home and stop before deployment or publishing.

## Original logo prompt · built-in ImageGen

Use case: logo-brand. Create one original, instantly recognizable premium mobile app emblem for IT SCANS, a document scanner. Deliver a single isolated cutout on true transparent background, square, centered, front view. It will sit on dark graphite so design for high contrast on dark, leave the negative spaces fully transparent.
One bold capital S sculpted from a single broad folded sheet of paper, like a graphic designer's dazzlingly simple origami monogram. The outer silhouette is compact, upright, almost rectangular like a portrait document with very softly rounded bends. The upper half is warm ivory paper white with a small unmistakable triangular dog-eared folded page corner at top right. The lower half is rich saturated scanner amber gold #FFB020. The S must read immediately, with chunky strokes and clean wide opposing cutouts. A single razor-straight horizontal luminous amber scan bar cuts across the exact middle where ivory becomes gold, projects a little beyond both sides, with a hot pale gold core and very restrained optical bloom hugging the line. This is a paper document being digitized. Precise subtle gradient shading at the folds gives the paper tactile depth. Effortless optical balance, memorable Swiss graphic design, luxury stationery meets high-end Apple app icon. Crisp graphic contours, vivid, beautiful and simple even at 32px. Large mark occupying about 78 percent height, leave margins around all elements. No other letters, text, words, lines of writing, no frame, no brackets, no backdrop, no app tile, no bevel border, no drop shadow outside, no sparkles, no extra objects, no perspective, no mockup.
