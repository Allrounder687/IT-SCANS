import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_doc_scanner/flutter_doc_scanner.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:pdfx/pdfx.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/scan_document.dart';

/// Controls which ML Kit Document Scanner feature tier is requested on Android.
enum ScannerMode {
  /// Full ML Kit pipeline: crop, rotate, filters, shadow & stain removal.
  full('full', 'Full'),

  /// Basic filters (auto/color/grayscale/B&W) without heavy shadow/stain ML cleanup.
  baseWithFilter('baseWithFilter', 'Basic Filters'),

  /// Original image only (crop/rotate/reorder — zero image filter processing).
  base('base', 'Original Only');

  const ScannerMode(this.key, this.label);

  final String key;
  final String label;

  static ScannerMode fromKey(String? key) {
    for (final mode in ScannerMode.values) {
      if (mode.key == key) return mode;
    }
    return ScannerMode.full;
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

  /// Persists the user's scanner mode preference.
  static Future<void> setPreferredMode(ScannerMode mode) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(preferredModePrefsKey, mode.key);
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
  /// fallback original page image) to permanent storage before returning.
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
  }) async {
    final requestedMode = preferredMode ?? await getPreferredMode();
    final chain = requestedMode.fallbackChain;
    ScannerFailureException? lastFailure;

    try {
      await _notifyAndroidScanStarted();
      for (final mode in chain) {
        try {
          final result = await _scanner.scanWithMode(
            maxPages: maxPages,
            mode: mode,
          );
          if (result == null) {
            return null;
          }

          final persisted = await _persistScanResult(result, mode);
          String? notice;
          if (mode != requestedMode) {
            notice =
                'Filter mode fell back to ${mode.label} after an error. Your scan was saved safely.';
          } else if (result.fellBackFromPdf) {
            notice =
                'PDF export failed inside the scanner, so the original page image was saved instead.';
          }

          if (mode != requestedMode || result.fellBackFromPdf) {
            await recordDiagnosticLog(
              'scan_fallback_succeeded',
              mode: mode,
              details: {
                'requestedMode': requestedMode.key,
                'usedMode': mode.key,
                'fellBackFromPdf': result.fellBackFromPdf,
                'pageCount': persisted.pageCount,
              },
            );
          }

          return ScanOutcome(
            document: persisted,
            requestedMode: requestedMode,
            usedMode: mode,
            fellBackFromPdf: result.fellBackFromPdf,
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
      final permanentPath = await _persistScannedFile(
        result.imageUris.first,
        defaultExtension: '.jpg',
      );
      return buildScanDocument(
        filePath: permanentPath,
        pageCount: result.pageCount > 0 ? result.pageCount : 1,
      );
    }

    throw ScannerFailureException(
      code: 'SCAN_RESULT_EMPTY',
      message: 'Could not extract a valid file path from the scan result',
      diagnostics: {'scannerMode': mode.key},
    );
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
        final pageCount = (item['pageCount'] as int?) ??
            (isPdf ? await _countPdfPages(permanentPath) : 1);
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
