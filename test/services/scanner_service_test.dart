import 'dart:io';
import 'package:flutter_doc_scanner/flutter_doc_scanner.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:itscans/services/scanner_service.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';

class _FakeScannerAdapter implements DocumentScannerAdapter {
  int? capturedMaxPages;
  final List<ScannerMode> requestedModes = [];
  PdfScanResult? resultToReturn;
  final Future<RawScanResult?> Function(int maxPages, ScannerMode mode)?
      onScanWithMode;

  _FakeScannerAdapter({this.resultToReturn, this.onScanWithMode});

  @override
  Future<PdfScanResult?> scanAsPdf({required int maxPages}) async {
    capturedMaxPages = maxPages;
    return resultToReturn;
  }

  @override
  Future<RawScanResult?> scanWithMode({
    required int maxPages,
    required ScannerMode mode,
  }) async {
    capturedMaxPages = maxPages;
    requestedModes.add(mode);
    if (onScanWithMode != null) {
      return onScanWithMode!(maxPages, mode);
    }
    if (resultToReturn == null) return null;
    return RawScanResult(
      pdfUri: resultToReturn!.pdfUri,
      pageCount: resultToReturn!.pageCount,
    );
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempRoot;
  late Directory cacheDir;
  late Directory saveDir;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    tempRoot = await Directory.systemTemp.createTemp('scanner_service_test_');
    cacheDir = Directory(p.join(tempRoot.path, 'cache'))..createSync();
    saveDir = Directory(p.join(tempRoot.path, 'permanent'))..createSync();
  });

  tearDown(() async {
    if (await tempRoot.exists()) {
      await tempRoot.delete(recursive: true);
    }
  });

  test('passes high page limit (>= 100) instead of plugin default 4', () async {
    final sourcePdf = File(p.join(cacheDir.path, 'mlkit_temp.pdf'))
      ..writeAsBytesSync([1, 2, 3, 4]);
    final adapter = _FakeScannerAdapter(
      resultToReturn: PdfScanResult(pdfUri: sourcePdf.path, pageCount: 15),
    );
    final service = ScannerService(
      scanner: adapter,
      saveDirectoryProvider: () async => saveDir,
    );

    final doc = await service.scan();

    expect(adapter.capturedMaxPages, greaterThanOrEqualTo(100));
    expect(doc, isNotNull);
    expect(doc!.pageCount, 15);
  });

  test('copies scanned PDF out of temp cache into permanent directory',
      () async {
    final sourcePdf = File(p.join(cacheDir.path, 'mlkit_temp.pdf'))
      ..writeAsBytesSync([10, 20, 30]);
    final adapter = _FakeScannerAdapter(
      resultToReturn: PdfScanResult(
        pdfUri: Uri.file(sourcePdf.path).toString(),
        pageCount: 7,
      ),
    );
    final service = ScannerService(
      scanner: adapter,
      saveDirectoryProvider: () async => saveDir,
    );

    final doc = await service.scan();

    expect(doc, isNotNull);
    expect(p.dirname(doc!.filePath), equals(saveDir.path));
    expect(await File(doc.filePath).exists(), isTrue);
    expect(await File(doc.filePath).readAsBytes(), [10, 20, 30]);

    // Deleting the temp ML Kit cache file must not affect the saved scan.
    await sourcePdf.delete();
    expect(await File(doc.filePath).exists(), isTrue);
  });

  test('falls back to PDF page counter when plugin returns pageCount 0',
      () async {
    final sourcePdf = File(p.join(cacheDir.path, 'ios_scan.pdf'))
      ..writeAsBytesSync([5, 6, 7]);
    final adapter = _FakeScannerAdapter(
      resultToReturn: PdfScanResult(pdfUri: sourcePdf.path, pageCount: 0),
    );
    final service = ScannerService(
      scanner: adapter,
      saveDirectoryProvider: () async => saveDir,
      pdfPageCounter: (_) async => 12,
    );

    final doc = await service.scan();

    expect(doc, isNotNull);
    expect(doc!.pageCount, 12);
  });

  test('returns null without retrying fallback modes when user cancels',
      () async {
    final adapter = _FakeScannerAdapter(resultToReturn: null);
    final service = ScannerService(
      scanner: adapter,
      saveDirectoryProvider: () async => saveDir,
    );

    final outcome = await service.scanWithDetails();

    expect(outcome, isNull);
    expect(adapter.requestedModes, equals([ScannerMode.full]));
  });

  test('falls back full -> baseWithFilter -> base and logs diagnostics',
      () async {
    final sourcePdf = File(p.join(cacheDir.path, 'fallback.pdf'))
      ..writeAsBytesSync([1, 2, 3]);
    final adapter = _FakeScannerAdapter(
      onScanWithMode: (_, mode) async {
        if (mode == ScannerMode.full || mode == ScannerMode.baseWithFilter) {
          throw ScannerFailureException(
            code: 'MODULE_UNAVAILABLE',
            message: 'Filter module failed for ${mode.key}',
            diagnostics: {
              'scannerMode': mode.key,
              'mlkitErrorCode': 14,
              'gmsVersion': 250000000,
              'device': 'samsung SM-M346B',
            },
          );
        }
        return RawScanResult(pdfUri: sourcePdf.path, pageCount: 2);
      },
    );
    final service = ScannerService(
      scanner: adapter,
      saveDirectoryProvider: () async => saveDir,
    );

    final outcome = await service.scanWithDetails();

    expect(outcome, isNotNull);
    expect(
      adapter.requestedModes,
      equals([
        ScannerMode.full,
        ScannerMode.baseWithFilter,
        ScannerMode.base,
      ]),
    );
    expect(outcome!.requestedMode, ScannerMode.full);
    expect(outcome.usedMode, ScannerMode.base);
    expect(outcome.didFallback, isTrue);
    expect(outcome.fallbackNotice, isNotNull);
    expect(await File(outcome.document.filePath).exists(), isTrue);

    final logs = await ScannerService.getDiagnosticLogs();
    expect(logs.length, greaterThanOrEqualTo(3));
    expect(logs.any((l) => l.contains('MODULE_UNAVAILABLE')), isTrue);
    expect(logs.any((l) => l.contains('SM-M346B')), isTrue);
  });

  test('recovers original page image when PDF output is empty', () async {
    final sourceImg = File(p.join(cacheDir.path, 'page1.jpg'))
      ..writeAsBytesSync([0xFF, 0xD8, 0xFF]);
    final adapter = _FakeScannerAdapter(
      onScanWithMode: (_, __) async => RawScanResult(
        pdfUri: '',
        imageUris: [sourceImg.path],
        pageCount: 1,
        fellBackFromPdf: true,
      ),
    );
    final service = ScannerService(
      scanner: adapter,
      saveDirectoryProvider: () async => saveDir,
    );

    final outcome = await service.scanWithDetails();

    expect(outcome, isNotNull);
    expect(outcome!.fellBackFromPdf, isTrue);
    expect(outcome.didFallback, isTrue);
    expect(outcome.document.filePath.endsWith('.jpg'), isTrue);
    expect(await File(outcome.document.filePath).exists(), isTrue);
  });

  test('throws structured ScannerFailureException if all modes fail', () async {
    final adapter = _FakeScannerAdapter(
      onScanWithMode: (_, mode) async {
        throw ScannerFailureException(
          code: 'SCAN_START_FAILED',
          message: 'Play Services failed on ${mode.key}',
          diagnostics: {'scannerMode': mode.key, 'mlkitErrorCode': 13},
        );
      },
    );
    final service = ScannerService(
      scanner: adapter,
      saveDirectoryProvider: () async => saveDir,
    );

    await expectLater(
      () => service.scanWithDetails(),
      throwsA(
        isA<ScannerFailureException>()
            .having((e) => e.code, 'code', 'SCAN_START_FAILED')
            .having(
              (e) => e.formattedSummary,
              'summary',
              contains('mlkitCode=13'),
            ),
      ),
    );
    expect(
      adapter.requestedModes,
      equals([
        ScannerMode.full,
        ScannerMode.baseWithFilter,
        ScannerMode.base,
      ]),
    );
  });

  test('persists preferred scanner mode and caps diagnostic ring buffer',
      () async {
    await ScannerService.setPreferredMode(ScannerMode.baseWithFilter);
    expect(
      await ScannerService.getPreferredMode(),
      ScannerMode.baseWithFilter,
    );

    for (var i = 0; i < ScannerService.maxDiagnosticLogEntries + 5; i++) {
      await ScannerService.recordDiagnosticLog('evt_$i');
    }
    final logs = await ScannerService.getDiagnosticLogs();
    expect(logs.length, ScannerService.maxDiagnosticLogEntries);
    expect(
      logs.first,
      contains('evt_${ScannerService.maxDiagnosticLogEntries + 4}'),
    );
  });
}
