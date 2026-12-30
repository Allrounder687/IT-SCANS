import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_doc_scanner/flutter_doc_scanner.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:pdf/pdf.dart' show PdfPageFormat;
import 'package:pdf/widgets.dart' as pw;
import 'package:pdfx/pdfx.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/scan_document.dart';

/// Controls which ML Kit Document Scanner feature tier is requested on Android.
enum ScannerMode {
  /// Full ML Kit pipeline: crop, rotate, filters, shadow & stain removal.
  full('full', 'Clean'),

  /// Fast filters (auto/color/grayscale/B&W) without heavy shadow/stain ML cleanup.
  baseWithFilter('baseWithFilter', 'Fast'),

  /// Original image only (crop/rotate/reorder — zero image filter processing).
  base('base', 'Raw');

  const ScannerMode(this.key, this.label);

  final String key;
  final String label;

  static ScannerMode fromKey(String? key) {
    for (final mode in ScannerMode.values) {
      if (mode.key == key) return mode;
    }
    return ScannerMode.baseWithFilter;
  }

  /// Ordered fallback chain starting from this mode down to [ScannerMode.base].
  List<ScannerMode> get fallbackChain {
    switch (this) {
      case ScannerMode.full:
        return const [
          ScannerMode.full,
          ScannerMode.baseWithFilter,
          ScannerMode.base,
        ];
      case ScannerMode.baseWithFilter:
        return const [ScannerMode.baseWithFilter, ScannerMode.base];
      case ScannerMode.base:
        return const [ScannerMode.base];
    }
  }
}

/// Raw result returned by a [DocumentScannerAdapter].
class RawScanResult {
  const RawScanResult({
    required this.pdfUri,
    required this.pageCount,
    this.imageUris = const [],
    this.fellBackFromPdf = false,
  });

  final String pdfUri;
  final List<String> imageUris;
  final int pageCount;
  final bool fellBackFromPdf;
}

/// Real stages of a scan, without invented percentages or timing estimates.
enum ScannerProgress { openingScanner, savingPages }

/// Successful scan outcome returned by [ScannerService.scanWithDetails].
class ScanOutcome {
  const ScanOutcome({
    required this.document,
    required this.requestedMode,
    required this.usedMode,
    this.fellBackFromPdf = false,
    this.fallbackNotice,
  });

  final ScanDocument document;
  final ScannerMode requestedMode;
  final ScannerMode usedMode;
  final bool fellBackFromPdf;
  final String? fallbackNotice;

  bool get didFallback => usedMode != requestedMode || fellBackFromPdf;
}

/// Structured exception carrying native diagnostic metadata for scanner failures.
class ScannerFailureException implements Exception {
  const ScannerFailureException({
    required this.message,
    required this.diagnostics,
    this.code = 'SCAN_FAILED',
    this.cause,
  });

  final String code;
  final String message;
  final Map<String, Object?> diagnostics;
  final Object? cause;

  String get formattedSummary {
    final buffer = StringBuffer('$code: $message');
    final mlkitCode = diagnostics['mlkitErrorCode'];
    final gmsVersion = diagnostics['gmsVersion'];
    final device = diagnostics['device'];
    final stage = diagnostics['stage'];
    final mode = diagnostics['scannerMode'];
    if (mode != null) buffer.write(' [mode=$mode]');
    if (stage != null) buffer.write(' [stage=$stage]');
    if (mlkitCode != null) buffer.write(' [mlkitCode=$mlkitCode]');
    if (gmsVersion != null) buffer.write(' [gms=$gmsVersion]');
    if (device != null) buffer.write(' [device=$device]');
    return buffer.toString();
  }

  @override
  String toString() => formattedSummary;
}

/// Safe, actionable scanner feedback for the UI. Technical details remain in
/// [ScannerFailureException.formattedSummary] and the diagnostic log.
class ScannerFailureFeedback {
  const ScannerFailureFeedback({
    required this.title,
    required this.message,
    this.allowRetryWithoutFilters = false,
    this.allowImportOriginalPhoto = false,
  });

  final String title;
  final String message;
  final bool allowRetryWithoutFilters;
  final bool allowImportOriginalPhoto;

  static const _beforeCapture = {
    'MODULE_UNAVAILABLE',
    'SCAN_CLIENT_INIT_FAILED',
    'SCAN_LAUNCH_FAILED',
    'SCAN_START_FAILED',
  };

  factory ScannerFailureFeedback.fromError(Object error) {
    final code = error is ScannerFailureException ? error.code : null;
    switch (code) {
      case 'SCAN_IMAGE_RESULT_INCOMPLETE':
      case 'SCAN_RESULT_EMPTY':
      case 'SCAN_RESULT_PARSE_FAILED':
        return const ScannerFailureFeedback(
          title: 'Scan incomplete',
          message: 'The scanner could not return a complete document. '
              'No incomplete scan was added. Start a new scan or import '
              'an original photo if you have it.',
          allowImportOriginalPhoto: true,
        );
      case 'SCAN_IMAGE_PERSIST_FAILED':
      case 'SCAN_PERSIST_FAILED':
        return const ScannerFailureFeedback(
          title: 'Scan could not be saved',
          message: 'Your scan could not be saved in full. Check available '
              'storage and your save location before starting another scan.',
        );
      case 'MODULE_UNAVAILABLE':
        return const ScannerFailureFeedback(
          title: 'Scanner setup unavailable',
          message: 'The scanner could not prepare its scanning tools. '
              'Check your connection and Google Play services updates, '
              'or import an original photo.',
          allowRetryWithoutFilters: true,
          allowImportOriginalPhoto: true,
        );
      case 'SCAN_CLIENT_INIT_FAILED':
      case 'SCAN_START_FAILED':
      case 'SCAN_LAUNCH_FAILED':
        return const ScannerFailureFeedback(
          title: 'Scanner could not open',
          message: 'The scanner could not start. You can try again without '
              'filters or import an original photo.',
          allowRetryWithoutFilters: true,
          allowImportOriginalPhoto: true,
        );
      case 'SCAN_IN_PROGRESS':
        return const ScannerFailureFeedback(
          title: 'Scanner already open',
          message: 'Finish or close the current scan before starting another.',
        );
      case 'NO_ACTIVITY':
        return const ScannerFailureFeedback(
          title: 'Scanner unavailable',
          message: 'Return to the app and try opening the scanner again.',
        );
      default:
        return const ScannerFailureFeedback(
          title: 'Scan could not finish',
          message: 'Check your library before starting another scan. '
              'You can copy diagnostics if you need help.',
        );
    }
  }
}

/// Abstraction over the underlying document scanner implementation for testability.
abstract class DocumentScannerAdapter {
  Future<PdfScanResult?> scanAsPdf({required int maxPages});

  /// Optional mode-aware scan method used on Android native ML Kit launcher.
  Future<RawScanResult?> scanWithMode({
    required int maxPages,
    required ScannerMode mode,
  }) async {
    final result = await scanAsPdf(maxPages: maxPages);
    if (result == null) return null;
    return RawScanResult(
      pdfUri: result.pdfUri,
      pageCount: result.pageCount,
    );
  }
}

/// Default iOS/non-Android adapter backed by `flutter_doc_scanner`.
class FlutterDocScannerAdapter implements DocumentScannerAdapter {
  final FlutterDocScanner _plugin;

  FlutterDocScannerAdapter([FlutterDocScanner? plugin])
      : _plugin = plugin ?? FlutterDocScanner();

  @override
  Future<PdfScanResult?> scanAsPdf({required int maxPages}) {
    return _plugin.getScannedDocumentAsPdf(page: maxPages);
  }

  @override
  Future<RawScanResult?> scanWithMode({
    required int maxPages,
    required ScannerMode mode,
  }) async {
    final result = await scanAsPdf(maxPages: maxPages);
    if (result == null) return null;
    return RawScanResult(
      pdfUri: result.pdfUri,
      pageCount: result.pageCount,
    );
  }
}

/// Android adapter calling IT-SCANS's native ML Kit launcher in `MainActivity.kt`.
/// Provides ModuleInstall checks, mode selection (`full` / `baseWithFilter` / `base`),
/// image fallback when PDF generation is omitted, and rich native diagnostics.
class NativeMlKitScannerAdapter implements DocumentScannerAdapter {
  static const MethodChannel _platformChannel =
      MethodChannel('com.syeds.itscans/platform');

  @override
  Future<PdfScanResult?> scanAsPdf({required int maxPages}) async {
    final raw = await scanWithMode(
      maxPages: maxPages,
      mode: ScannerMode.full,
    );
    if (raw == null) return null;
    return PdfScanResult(pdfUri: raw.pdfUri, pageCount: raw.pageCount);
  }

  @override
  Future<RawScanResult?> scanWithMode({
    required int maxPages,
    required ScannerMode mode,
  }) async {
    try {
      final result = await _platformChannel.invokeMapMethod<Object?, Object?>(
        'startDocumentScan',
        {
          'maxPages': maxPages,
          'scannerMode': mode.key,
        },
      );
      if (result == null) return null;

      final pdfUri = (result['pdfUri'] as String?) ?? '';
      final rawImages = result['imageUris'];
      // Do not discard malformed entries silently when JPEGs are the only
      // representation of the captured pages.
      if (pdfUri.isEmpty &&
          rawImages != null &&
          (rawImages is! List ||
              rawImages.any((entry) => entry is! String || entry.isEmpty))) {
        throw ScannerFailureException(
          code: 'SCAN_IMAGE_RESULT_INCOMPLETE',
          message: 'The scanner returned an invalid captured page list.',
          diagnostics: {'scannerMode': mode.key},
        );
      }
      final imageUris = rawImages is List
          ? rawImages.whereType<String>().where((s) => s.isNotEmpty).toList()
          : const <String>[];
      final pageCount = (result['pageCount'] as num?)?.toInt() ?? 1;
      final fellBackFromPdf = (result['fellBackFromPdf'] as bool?) ?? false;

      return RawScanResult(
        pdfUri: pdfUri,
        imageUris: imageUris,
        pageCount: pageCount,
        fellBackFromPdf: fellBackFromPdf,
      );
    } on PlatformException catch (e) {
      final details = <String, Object?>{};
      if (e.details is Map) {
        (e.details as Map).forEach((k, v) {
          if (k != null) details[k.toString()] = v;
        });
      }
      details.putIfAbsent('scannerMode', () => mode.key);
      throw ScannerFailureException(
        code: e.code,
        message: e.message ?? 'Document scanner failed',
        diagnostics: details,
        cause: e,
      );
    }
  }
}

/// Callback that resolves a permanent directory for saved scan PDFs/images.
typedef SaveDirectoryProvider = Future<Directory> Function();

/// Callback that counts pages in a PDF file.
typedef PdfPageCounter = Future<int> Function(String filePath);

class ScannerService {
  /// High ceiling so users can scan large multi-page documents without
  /// hitting flutter_doc_scanner's default 4-page limit.
  static const int defaultMaxPages = 100;

  static const String preferredModePrefsKey = 'preferred_scanner_mode';
  static const String diagnosticLogPrefsKey = 'scanner_diagnostic_logs';
  static const int maxDiagnosticLogEntries = 20;

  static const MethodChannel _platformChannel =
      MethodChannel('com.syeds.itscans/platform');

  final DocumentScannerAdapter _scanner;
  final SaveDirectoryProvider? _saveDirectoryProvider;
  final PdfPageCounter? _pdfPageCounter;

  ScannerService({
    DocumentScannerAdapter? scanner,
    SaveDirectoryProvider? saveDirectoryProvider,
    PdfPageCounter? pdfPageCounter,
  })  : _scanner = scanner ??
            (Platform.isAndroid
                ? NativeMlKitScannerAdapter()
                : FlutterDocScannerAdapter()),
        _saveDirectoryProvider = saveDirectoryProvider,
        _pdfPageCounter = pdfPageCounter;

  /// Loads the user's persisted scanner mode preference (defaults to [ScannerMode.full]).
  static Future<ScannerMode> getPreferredMode() async {
    final prefs = await SharedPreferences.getInstance();
    return ScannerMode.fromKey(prefs.getString(preferredModePrefsKey));
  }

  /// Persists the user's scanner mode preference and prewarms it on Android.
  static Future<void> setPreferredMode(ScannerMode mode) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(preferredModePrefsKey, mode.key);
    await prewarm(mode: mode);
  }

  /// Warms up the native Android ML Kit scanner client in the background so
  /// tapping Scan opens instantly without waiting on ModuleInstall IPC checks.
  static Future<void> prewarm({
    ScannerMode? mode,
    int maxPages = defaultMaxPages,
  }) async {
    if (!Platform.isAndroid) return;
    try {
      final targetMode = mode ?? await getPreferredMode();
      await _platformChannel.invokeMethod<void>(
        'prewarmScanner',
        {
          'scannerMode': targetMode.key,
          'maxPages': maxPages,
        },
      );
    } catch (_) {
      // Best-effort warmup only.
    }
  }

  /// Returns recent structured scanner error logs (newest first).
  static Future<List<String>> getDiagnosticLogs() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getStringList(diagnosticLogPrefsKey) ?? const [];
  }

  /// Clears saved scanner diagnostic logs.
  static Future<void> clearDiagnosticLogs() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(diagnosticLogPrefsKey);
  }

  /// Appends a structured diagnostic entry to the local ring buffer and prints it.
  static Future<void> recordDiagnosticLog(
    String event, {
    ScannerMode? mode,
    Object? error,
    StackTrace? stackTrace,
    Map<String, Object?>? details,
  }) async {
    final payload = <String, Object?>{
      'ts': DateTime.now().toIso8601String(),
      'event': event,
      if (mode != null) 'mode': mode.key,
      if (error != null) 'error': error.toString(),
      if (details != null && details.isNotEmpty) 'details': details,
      if (stackTrace != null)
        'stack': stackTrace.toString().split('\n').take(8).join('\n'),
    };
    final line = jsonEncode(payload);
    debugPrint('[ITSCANS_SCANNER] $line');
    try {
      final prefs = await SharedPreferences.getInstance();
      final existing = prefs.getStringList(diagnosticLogPrefsKey) ?? <String>[];
      final updated = [line, ...existing];
      if (updated.length > maxDiagnosticLogEntries) {
        updated.removeRange(maxDiagnosticLogEntries, updated.length);
      }
      await prefs.setStringList(diagnosticLogPrefsKey, updated);
    } catch (e) {
      debugPrint('[ITSCANS_SCANNER] Failed to persist diagnostic log: $e');
    }
  }

  /// Launches the native document scanner and persists the resulting PDF (or
  /// fallback original page image or rebuilt multipage PDF) to permanent
  /// storage before returning.
  ///
  /// OCR is intentionally NOT run synchronously here so a memory spike or
  /// lifecycle interruption can never prevent the scan from being saved.
  Future<ScanDocument?> scan({
    int maxPages = defaultMaxPages,
    ScannerMode? preferredMode,
  }) async {
    final outcome = await scanWithDetails(
      maxPages: maxPages,
      preferredMode: preferredMode,
    );
    return outcome?.document;
  }

  /// Same as [scan], plus metadata describing whether a fallback mode or
  /// original-image recovery was used.
  Future<ScanOutcome?> scanWithDetails({
    int maxPages = defaultMaxPages,
    ScannerMode? preferredMode,
    void Function(ScannerProgress)? onProgress,
  }) async {
    final requestedMode = preferredMode ?? await getPreferredMode();
    final chain = requestedMode.fallbackChain;
    ScannerFailureException? lastFailure;
    void emitProgress(ScannerProgress progress) {
      try {
        onProgress?.call(progress);
      } catch (_) {
        // Feedback is advisory; a UI callback must not interrupt persistence.
        debugPrint('[ITSCANS_SCANNER] Progress callback failed');
      }
    }

    try {
      await _notifyAndroidScanStarted();
      for (final mode in chain) {
        try {
          emitProgress(ScannerProgress.openingScanner);
          final result = await _scanner.scanWithMode(
            maxPages: maxPages,
            mode: mode,
          );
          if (result == null) {
            return null;
          }

          emitProgress(ScannerProgress.savingPages);
          final ScanDocument persisted;
          try {
            persisted = await _persistScanResult(result, mode);
          } on ScannerFailureException {
            rethrow;
          } catch (error) {
            throw ScannerFailureException(
              code: 'SCAN_PERSIST_FAILED',
              message: 'Could not persist the captured scan.',
              diagnostics: {
                'scannerMode': mode.key,
                'exceptionType': error.runtimeType.toString(),
              },
              cause: error,
            );
          }
          final fellBackFromPdf = result.fellBackFromPdf ||
              (result.pdfUri.isEmpty && result.imageUris.isNotEmpty);
          final notices = <String>[];
          if (mode != requestedMode) {
            notices.add('Saved using ${mode.label} instead of '
                '${requestedMode.label}.');
          }
          if (fellBackFromPdf) {
            notices.add(
              persisted.filePath.toLowerCase().endsWith('.pdf')
                  ? 'PDF export failed inside the scanner, but all ${persisted.pageCount} original pages were saved in a new PDF.'
                  : 'PDF export failed inside the scanner, so the original page image was saved instead.',
            );
          }
          final notice = notices.isEmpty ? null : notices.join(' ');

          if (mode != requestedMode || fellBackFromPdf) {
            await recordDiagnosticLog(
              'scan_fallback_succeeded',
              mode: mode,
              details: {
                'requestedMode': requestedMode.key,
                'usedMode': mode.key,
                'fellBackFromPdf': fellBackFromPdf,
                'pageCount': persisted.pageCount,
              },
            );
          }

          return ScanOutcome(
            document: persisted,
            requestedMode: requestedMode,
            usedMode: mode,
            fellBackFromPdf: fellBackFromPdf,
            fallbackNotice: notice,
          );
        } on ScannerFailureException catch (e, st) {
          lastFailure = e;
          await recordDiagnosticLog(
            'scan_mode_failed',
            mode: mode,
            error: e.formattedSummary,
            stackTrace: st,
            details: e.diagnostics,
          );
          // The scanner already returned captured pages. A storage/recovery
          // failure is not a scanner-mode error; reopening the scanner would
          // discard that capture and could disguise the failed save.
          if (!ScannerFailureFeedback._beforeCapture.contains(e.code)) {
            rethrow;
          }
          // Continue down fallback chain (full -> baseWithFilter -> base).
        } catch (e, st) {
          final wrapped = ScannerFailureException(
            message: e.toString(),
            diagnostics: {
              'scannerMode': mode.key,
              'exceptionType': e.runtimeType.toString(),
            },
            cause: e,
          );
          lastFailure = wrapped;
          await recordDiagnosticLog(
            'scan_mode_exception',
            mode: mode,
            error: wrapped.formattedSummary,
            stackTrace: st,
            details: wrapped.diagnostics,
          );
          // Unknown errors may occur after capture. Never assume it is safe
          // to reopen the scanner and discard the previous attempt.
          throw wrapped;
        }
      }

      throw lastFailure ??
          ScannerFailureException(
            message: 'Document scanner failed in all modes',
            diagnostics: {'requestedMode': requestedMode.key},
          );
    } finally {
      await _notifyAndroidScanFinished();
    }
  }

  Future<ScanDocument> _persistScanResult(
    RawScanResult result,
    ScannerMode mode,
  ) async {
    if (result.pdfUri.isNotEmpty) {
      final permanentPath = await _persistScannedFile(
        result.pdfUri,
        defaultExtension: '.pdf',
      );
      int pageCount = result.pageCount;
      if (pageCount <= 0) {
        pageCount = await _countPdfPages(permanentPath);
      }
      return buildScanDocument(
        filePath: permanentPath,
        pageCount: pageCount,
      );
    }

    if (result.imageUris.isNotEmpty) {
      return _persistImageFallback(result, mode);
    }

    throw ScannerFailureException(
      code: 'SCAN_RESULT_EMPTY',
      message: 'Could not extract a valid file path from the scan result',
      diagnostics: {'scannerMode': mode.key},
    );
  }

  /// Persist one JPEG as before, or rebuild a PDF from every returned page in
  /// scanner order. Never publish a partial PDF or claim more pages than exist.
  Future<ScanDocument> _persistImageFallback(
    RawScanResult result,
    ScannerMode mode,
  ) async {
    final images = result.imageUris;
    final diagnostics = <String, Object?>{
      'scannerMode': mode.key,
      'returnedImageCount': images.length,
      'reportedPageCount': result.pageCount,
    };
    if (result.pageCount > images.length) {
      throw ScannerFailureException(
        code: 'SCAN_IMAGE_RESULT_INCOMPLETE',
        message: 'The scanner did not return every captured page.',
        diagnostics: diagnostics,
      );
    }

    Directory? stagingDir;
    try {
      final saveDir = await _resolveSaveDirectory();
      // Stage inside the destination directory so the completed file can be
      // renamed on the same filesystem, including custom save locations.
      final staging = await saveDir.createTemp('.scan-recovery-');
      stagingDir = staging;
      final extension = images.length == 1 ? '.jpg' : '.pdf';
      final stagedOutput = File(p.join(staging.path, 'document$extension'));

      if (images.length == 1) {
        final source = await _resolveFallbackImage(images.single, staging, 0);
        final bytes = await source.readAsBytes();
        await _validateFallbackImage(bytes);
        if (p.equals(p.dirname(source.path), saveDir.path)) {
          return buildScanDocument(filePath: source.path, pageCount: 1);
        }
        await stagedOutput.writeAsBytes(bytes, flush: true);
      } else {
        final pdf = pw.Document();
        for (var index = 0; index < images.length; index++) {
          final source =
              await _resolveFallbackImage(images[index], staging, index);
          final bytes = await source.readAsBytes();
          await _validateFallbackImage(bytes);
          // No dpi override: preserve the original JPEG stream instead of
          // downsampling or re-encoding it. Size the page to its aspect ratio.
          final image = pw.MemoryImage(bytes);
          final width = image.width;
          final height = image.height;
          if (width == null || height == null || width <= 0 || height <= 0) {
            throw const FormatException('Invalid scan image dimensions');
          }
          final scale =
              PdfPageFormat.a4.height / (width > height ? width : height);
          final format = PdfPageFormat(
            width * scale,
            height * scale,
            marginAll: 0,
          );
          pdf.addPage(
            pw.Page(
              pageFormat: format,
              build: (_) => pw.Image(
                image,
                width: format.width,
                height: format.height,
                fit: pw.BoxFit.contain,
              ),
            ),
          );
        }
        await stagedOutput.writeAsBytes(await pdf.save(), flush: true);
      }

      final destination = p.join(
        saveDir.path,
        'scan_${DateTime.now().microsecondsSinceEpoch}_'
        '${p.basename(staging.path).substring('.scan-recovery-'.length)}'
        '$extension',
      );
      final complete = await stagedOutput.rename(destination);
      return buildScanDocument(
        filePath: complete.path,
        pageCount: images.length,
      );
    } catch (e) {
      throw ScannerFailureException(
        code: 'SCAN_IMAGE_PERSIST_FAILED',
        message: 'Could not save every captured page.',
        diagnostics: diagnostics,
        cause: e,
      );
    } finally {
      if (stagingDir != null) {
        try {
          await stagingDir.delete(recursive: true);
        } catch (_) {
          // Preserve the original save result if staging cleanup itself fails.
          await recordDiagnosticLog('scan_image_staging_cleanup_failed');
        }
      }
    }
  }

  Future<File> _resolveFallbackImage(
    String rawUriOrPath,
    Directory stagingDir,
    int index,
  ) async {
    if (rawUriOrPath.startsWith('content://') && Platform.isAndroid) {
      final staged = p.join(stagingDir.path, 'source_$index.jpg');
      final copiedPath = await _platformChannel.invokeMethod<String>(
        'copyUriToFile',
        {'uri': rawUriOrPath, 'destPath': staged},
      );
      if (copiedPath == null || !p.equals(copiedPath, staged)) {
        throw const FileSystemException('Failed to stage a captured page');
      }
      return File(staged);
    }
    final resolvedPath = rawUriOrPath.startsWith('file://')
        ? Uri.parse(rawUriOrPath).toFilePath()
        : rawUriOrPath;
    return File(resolvedPath);
  }

  Future<void> _validateFallbackImage(Uint8List bytes) async {
    if (bytes.length < 4 ||
        bytes[0] != 0xff ||
        bytes[1] != 0xd8 ||
        bytes[bytes.length - 2] != 0xff ||
        bytes.last != 0xd9) {
      throw const FormatException('Invalid JPEG scan page');
    }
    // Decode one frame before including it. Reading only image metadata would
    // allow many truncated/corrupt JPEGs to be embedded in a seemingly valid PDF.
    final codec = await ui.instantiateImageCodec(
      bytes,
      targetWidth: 1,
      targetHeight: 1,
    );
    try {
      final frame = await codec.getNextFrame();
      frame.image.dispose();
    } finally {
      codec.dispose();
    }
  }

  /// Checks Android native recovery storage for any scan whose Activity was
  /// killed by the OS while ML Kit Document Scanner was open.
  Future<List<ScanDocument>> consumeRecoveredScans() async {
    if (!Platform.isAndroid) return const [];
    try {
      final rawJson = await _platformChannel.invokeMethod<String>(
        'consumeRecoveredScans',
      );
      if (rawJson == null || rawJson.isEmpty || rawJson == '[]') {
        return const [];
      }

      final List<dynamic> items = jsonDecode(rawJson) as List<dynamic>;
      final List<ScanDocument> recovered = [];
      for (final item in items) {
        if (item is! Map<String, dynamic>) continue;
        final path = item['filePath'] as String?;
        if (path == null || path.isEmpty || !await File(path).exists()) {
          continue;
        }
        final ext = p.extension(path).isNotEmpty ? p.extension(path) : '.pdf';
        final permanentPath =
            await _persistScannedFile(path, defaultExtension: ext);
        final isPdf = permanentPath.toLowerCase().endsWith('.pdf');
        final reportedPageCount = item['pageCount'] as int?;
        if (!isPdf && reportedPageCount != null && reportedPageCount > 1) {
          // Old Android recovery versions only wrote one JPG even when their
          // metadata claimed multiple pages. Do not misrepresent that file.
          await recordDiagnosticLog(
            'legacy_recovery_page_count_mismatch',
            details: {
              'reportedPageCount': reportedPageCount,
              'actualPageCount': 1,
            },
          );
        }
        final pageCount = isPdf
            ? reportedPageCount ?? await _countPdfPages(permanentPath)
            : 1;
        final timestamp = item['timestamp'] as int?;
        final createdAt = timestamp != null
            ? DateTime.fromMillisecondsSinceEpoch(timestamp)
            : DateTime.now();
        recovered.add(
          buildScanDocument(
            filePath: permanentPath,
            pageCount: pageCount,
            createdAt: createdAt,
          ),
        );
      }
      return recovered;
    } catch (e, st) {
      await recordDiagnosticLog(
        'consume_recovered_scans_failed',
        error: e,
        stackTrace: st,
      );
      return const [];
    }
  }

  /// Builds a [ScanDocument] with a consistent timestamped fallback name.
  static ScanDocument buildScanDocument({
    required String filePath,
    required int pageCount,
    DateTime? createdAt,
  }) {
    final now = createdAt ?? DateTime.now();
    final safePages = pageCount < 1 ? 1 : pageCount;
    final formattedTime =
        now.toIso8601String().substring(0, 16).replaceAll('T', ' ');
    return ScanDocument(
      id: now.microsecondsSinceEpoch.toString(),
      name: 'Scan $formattedTime',
      pageCount: safePages,
      filePath: filePath,
      createdAt: now,
      category: 'Documents',
    );
  }

  Future<Directory> _resolveSaveDirectory() async {
    if (_saveDirectoryProvider != null) {
      final dir = await _saveDirectoryProvider();
      if (!await dir.exists()) {
        await dir.create(recursive: true);
      }
      return dir;
    }

    final prefs = await SharedPreferences.getInstance();
    final customPath = prefs.getString('customSaveLocation');
    if (customPath != null && customPath.isNotEmpty) {
      try {
        final customDir = Directory(customPath);
        if (!await customDir.exists()) {
          await customDir.create(recursive: true);
        }
        return customDir;
      } catch (e) {
        debugPrint(
          'Custom save location unavailable ($customPath), falling back: $e',
        );
      }
    }

    final appDocsDir = await getApplicationDocumentsDirectory();
    final scansDir = Directory(p.join(appDocsDir.path, 'scans'));
    if (!await scansDir.exists()) {
      await scansDir.create(recursive: true);
    }
    return scansDir;
  }

  Future<String> _persistScannedFile(
    String rawUriOrPath, {
    required String defaultExtension,
  }) async {
    final saveDir = await _resolveSaveDirectory();
    final ext = defaultExtension.startsWith('.')
        ? defaultExtension
        : '.$defaultExtension';
    final uniqueName = 'scan_${DateTime.now().microsecondsSinceEpoch}$ext';
    final destPath = p.join(saveDir.path, uniqueName);

    if (rawUriOrPath.startsWith('content://') && Platform.isAndroid) {
      final copiedPath = await _platformChannel.invokeMethod<String>(
        'copyUriToFile',
        {
          'uri': rawUriOrPath,
          'destPath': destPath,
        },
      );
      if (copiedPath != null && await File(copiedPath).exists()) {
        return copiedPath;
      }
      throw Exception('Failed to copy content URI to permanent storage');
    }

    final resolvedPath = rawUriOrPath.startsWith('file://')
        ? Uri.parse(rawUriOrPath).toFilePath()
        : rawUriOrPath;

    final sourceFile = File(resolvedPath);
    if (!await sourceFile.exists()) {
      throw Exception('Scanned file does not exist at $resolvedPath');
    }

    // If the file is already inside the target directory, keep it as-is.
    if (p.equals(p.dirname(resolvedPath), saveDir.path)) {
      return resolvedPath;
    }

    final copied = await sourceFile.copy(destPath);
    return copied.path;
  }

  Future<int> _countPdfPages(String filePath) async {
    if (_pdfPageCounter != null) {
      return _pdfPageCounter(filePath);
    }
    PdfDocument? doc;
    try {
      doc = await PdfDocument.openFile(filePath);
      return doc.pagesCount > 0 ? doc.pagesCount : 1;
    } catch (_) {
      return 1;
    } finally {
      await doc?.close();
    }
  }

  Future<void> _notifyAndroidScanStarted() async {
    if (!Platform.isAndroid) return;
    try {
      await _platformChannel.invokeMethod<void>('markScanStarted');
    } catch (_) {
      // Non-fatal in tests or unsupported contexts
    }
  }

  Future<void> _notifyAndroidScanFinished() async {
    if (!Platform.isAndroid) return;
    try {
      await _platformChannel.invokeMethod<void>('markScanFinished');
    } catch (_) {
      // Non-fatal in tests or unsupported contexts
    }
  }
}
