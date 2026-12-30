import 'dart:convert';
import 'dart:io';
import 'package:flutter/services.dart';
import 'package:flutter_doc_scanner/flutter_doc_scanner.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:itscans/services/scanner_service.dart';
import 'package:path/path.dart' as p;
import 'package:pdf/widgets.dart' as pw;
import 'package:shared_preferences/shared_preferences.dart';

// Distinct synthetic FRONT/BACK JPEGs with different colors and dimensions.
// Keeping real image bytes means the scanner service exercises the actual decoder
// and PDF writer rather than an image-format stub.
const _frontJpeg =
    '/9j/4AAQSkZJRgABAQAAAQABAAD/2wBDAAYEBQYFBAYGBQYHBwYIChAKCgkJChQODwwQFxQYGBcU'
    'FhYaHSUfGhsjHBYWICwgIyYnKSopGR8tMC0oMCUoKSj/2wBDAQcHBwoIChMKChMoGhYaKCgoKCgo'
    'KCgoKCgoKCgoKCgoKCgoKCgoKCgoKCgoKCgoKCgoKCgoKCgoKCgoKCgoKCj/wAARCABLAGQDASIA'
    'AhEBAxEB/8QAGgABAAMAAwAAAAAAAAAAAAAAAAMFBwIGCP/EACgQAAEEAgICAQIHAAAAAAAAAAAB'
    'AgMEBRESIQYTFBUxIiMyQVFhkf/EABcBAQEBAQAAAAAAAAAAAAAAAAABAwX/xAAXEQEBAQEAAAAA'
    'AAAAAAAAAAAAEQES/9oADAMBAAIRAxEAPwD0SAZhJ5BkU8Y8uyLMvlvn0GZZYI3UGJVj9MszYuMi'
    'w6crUYzrmu1RdovaGMdLdjTwZnjc1lcj5k7AVMzkG0VgWwty3SjhtNezjziax8TU4qksTkcrF3qR'
    'EXraQXfKM5jvI4qzrnyaOJdcdkF9LOVqBiU1R/SdOjbacq8dI5Y167RERO8amDO7eSy1vxaPJV83'
    'arS/XXUNwRQOa+F2U+On6o3dpGukVP42uzv9WJ8FeOOSeSw9qaWWVGo5/wDa8URP8RAubUoAIoAA'
    'AAAAAAVr8Hjn4a7inV90Lvv98XN34/e5zpe97Tkr3L0qa31rosgBUZLxzF5G463agk+WqMRJ4p5I'
    'pG8OfHi5jkVq6keiqmtoul2iIcqPj2LoyQSVqqI+GKaJrnPc9VbK5jpOSuVeSudGxVc7a9fftd2o'
    'BMU1DxjD4/BV8NUqevG1522Iofa9eMjZvci8lXa/mJy0q6/b7dFyACQAAAAAAAAAAAAAAAAAAAAA'
    'AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAH//2Q==';

const _backJpeg =
    '/9j/4AAQSkZJRgABAQAAAQABAAD/2wBDAAYEBQYFBAYGBQYHBwYIChAKCgkJChQODwwQFxQYGBcU'
    'FhYaHSUfGhsjHBYWICwgIyYnKSopGR8tMC0oMCUoKSj/2wBDAQcHBwoIChMKChMoGhYaKCgoKCgo'
    'KCgoKCgoKCgoKCgoKCgoKCgoKCgoKCgoKCgoKCgoKCgoKCgoKCgoKCgoKCj/wAARCABkAEsDASIA'
    'AhEBAxEB/8QAGgABAAIDAQAAAAAAAAAAAAAAAAMHBAUGCP/EACUQAAIDAAIDAAEEAwAAAAAAAAAB'
    'AgMEBREGEiEiExQxYRUzQf/EABcBAQEBAQAAAAAAAAAAAAAAAAABAgT/xAAYEQEBAQEBAAAAAAAA'
    'AAAAAAAAARESMf/aAAwDAQACEQMRAD8A9LgFVYPMtGXlYW8jy++VP+R5Wq/Pfg9M6ozy0OCquVSU'
    'rFGqHxzl2lPv6jjk1wSatUFW+K+R83zWzHwG3fqxcj1dp0aZYlTa64xpkoQhbX0l73ygpOL7jQ/+'
    'v2MnyDynleA5Dg8Vm3Pss2UbaHojWnSro6c9VVtzivw9Y2SUkmoub9fnzq8rzfFkghx1WU5Karr5'
    '6LYQUZ3TjGMrGl9k1FJJv+kkTGWQAAAAAOcl4VwUp2uzLfZGy63Q67Nl0q42WSlKyUYOfrFyc59+'
    'qXyUl/DaOjBTWm5TxniuU3rdrz2fvVGEI6KdFlNkVD39UpQkmv8AZNfP5Umn2g/GOGdFVMsFcqas'
    't2KMJSk06rnCVsZJv8nJ1xbb7faf36+9yBq7UWWiGXLTnp9/06oKEfecpy6S6XcpNtv+222SgEQA'
    'AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAB//9k=';

String _pdfObject(String pdf, String id) {
  final match = RegExp('(?:^|\\n)$id 0 obj\\n(.*?)\\nendobj', dotAll: true)
      .firstMatch(pdf);
  expect(match, isNotNull, reason: 'PDF object $id must exist');
  return match!.group(1)!;
}

List<String> _reopenPdfPages(List<int> bytes) {
  final pdf = latin1.decode(bytes);
  expect(pdf, startsWith('%PDF-'));
  expect(pdf.trimRight(), endsWith('%%EOF'));
  final kids = RegExp(r'/Kids\s*\[([^\]]+)\]').firstMatch(pdf);
  expect(kids, isNotNull);
  final pageRefs = RegExp(r'(\d+) 0 R').allMatches(kids!.group(1)!);
  return pageRefs
      .map((reference) => _pdfObject(pdf, reference.group(1)!))
      .toList();
}

List<int> _pdfStream(String object) {
  final marker = object.indexOf('stream\n');
  expect(marker, greaterThanOrEqualTo(0));
  final start = marker + 'stream\n'.length;
  final end = object.lastIndexOf('\nendstream');
  expect(end, greaterThan(start));
  return latin1.encode(object.substring(start, end));
}

// Read the page tree from the persisted PDF, then follow each page's actual
// image-resource reference. This proves that distinct JPEG streams survived on
// the correct pages, rather than merely counting two image bytes in a file.
List<String> _reopenPdfPageImages(List<int> bytes) {
  final pdf = latin1.decode(bytes);
  return _reopenPdfPages(bytes).map((page) {
    final imageRef =
        RegExp(r'/XObject\s*<<\s*/\w+\s+(\d+) 0 R\s*>>').firstMatch(page);
    expect(imageRef, isNotNull);
    final image = _pdfObject(pdf, imageRef!.group(1)!);
    expect(image, contains('/DCTDecode'));
    return base64Encode(_pdfStream(image));
  }).toList();
}

List<double> _pageDimensions(String page) {
  final mediaBox = RegExp(r'/MediaBox\s*\[\s*0\s+0\s+([\d.]+)\s+([\d.]+)\s*\]')
      .firstMatch(page);
  expect(mediaBox, isNotNull);
  return [double.parse(mediaBox!.group(1)!), double.parse(mediaBox.group(2)!)];
}

List<double> _imageTransform(List<int> bytes, String page) {
  final contentRef = RegExp(r'/Contents\s+(\d+) 0 R').firstMatch(page);
  expect(contentRef, isNotNull);
  final object = _pdfObject(latin1.decode(bytes), contentRef!.group(1)!);
  final stream = _pdfStream(object);
  final content = latin1.decode(
    object.contains('/FlateDecode') ? zlib.decode(stream) : stream,
  );
  final transform = RegExp(
    r'([-\d.]+)\s+([-\d.]+)\s+([-\d.]+)\s+([-\d.]+)\s+([-\d.]+)\s+([-\d.]+)\s+cm\s+/I\d+\s+Do',
  ).firstMatch(content);
  expect(transform, isNotNull);
  return [for (var i = 1; i <= 6; i++) double.parse(transform!.group(i)!)];
}

List<int> _frontJpegWithExifRotation() {
  final front = base64Decode(_frontJpeg);
  // Insert an EXIF APP1 segment with orientation 6 (90 degrees clockwise).
  // The original JPEG pixel stream is otherwise unchanged.
  const exif = [
    0xff,
    0xe1,
    0x00,
    0x22,
    0x45,
    0x78,
    0x69,
    0x66,
    0x00,
    0x00,
    0x49,
    0x49,
    0x2a,
    0x00,
    0x08,
    0x00,
    0x00,
    0x00,
    0x01,
    0x00,
    0x12,
    0x01,
    0x03,
    0x00,
    0x01,
    0x00,
    0x00,
    0x00,
    0x06,
    0x00,
    0x00,
    0x00,
    0x00,
    0x00,
    0x00,
    0x00,
  ];
  return [...front.take(2), ...exif, ...front.skip(2)];
}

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
    SharedPreferences.setMockInitialValues({
      ScannerService.preferredModePrefsKey: ScannerMode.full.key,
    });
    tempRoot = await Directory.systemTemp.createTemp('scanner_service_test_');
    cacheDir = Directory(p.join(tempRoot.path, 'cache'))..createSync();
    saveDir = Directory(p.join(tempRoot.path, 'permanent'))..createSync();
  });

  tearDown(() async {
    if (await tempRoot.exists()) {
      await tempRoot.delete(recursive: true);
    }
  });

  test('defaults to Fast mode (baseWithFilter) when no preference is stored',
      () async {
    SharedPreferences.setMockInitialValues({});
    expect(await ScannerService.getPreferredMode(), ScannerMode.baseWithFilter);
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

    final progress = <ScannerProgress>[];
    final outcome = await service.scanWithDetails(onProgress: progress.add);

    expect(outcome, isNull);
    expect(adapter.requestedModes, equals([ScannerMode.full]));
    expect(progress, [ScannerProgress.openingScanner]);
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
      ..writeAsBytesSync(base64Decode(_frontJpeg));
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
    expect(outcome.document.pageCount, 1);
    final saved = File(outcome.document.filePath);
    expect(await saved.readAsBytes(), base64Decode(_frontJpeg));
  });

  test('preserves FRONT and BACK as ordered PDF pages when PDF is missing',
      () async {
    final front = File(p.join(cacheDir.path, 'front.jpg'))
      ..writeAsBytesSync(base64Decode(_frontJpeg));
    final back = File(p.join(cacheDir.path, 'back.jpg'))
      ..writeAsBytesSync(base64Decode(_backJpeg));
    final adapter = _FakeScannerAdapter(
      onScanWithMode: (_, __) async => RawScanResult(
        pdfUri: '',
        imageUris: [front.path, Uri.file(back.path).toString()],
        pageCount: 2,
        fellBackFromPdf: true,
      ),
    );
    final service = ScannerService(
      scanner: adapter,
      saveDirectoryProvider: () async => saveDir,
    );

    final outcome = (await service.scanWithDetails())!;
    expect(outcome.didFallback, isTrue);
    expect(outcome.fallbackNotice, contains('all 2 original pages'));
    expect(outcome.document.pageCount, 2);
    expect(outcome.document.filePath, endsWith('.pdf'));
    expect(p.dirname(outcome.document.filePath), saveDir.path);
    expect(adapter.requestedModes, [ScannerMode.full]);
    expect(await saveDir.list().length, 1, reason: 'no staged files remain');

    // Reopen after deleting the scanner cache: the recovered file is complete
    // on its own, and page 1/2 reference the original FRONT/BACK image bytes.
    await front.delete();
    await back.delete();
    final bytes = await File(outcome.document.filePath).readAsBytes();
    expect(_reopenPdfPageImages(bytes), [_frontJpeg, _backJpeg]);
    final pages = _reopenPdfPages(bytes);
    for (var index = 0; index < pages.length; index++) {
      final size = _pageDimensions(pages[index]);
      expect(size[0] / size[1], closeTo(index == 0 ? 4 / 3 : 3 / 4, 0.001));
      // The page content draws the image from (0, 0) to the full MediaBox.
      // This is a stronger margin check than merely checking the page count.
      final transform = _imageTransform(bytes, pages[index]);
      expect(transform[0], closeTo(size[0], 0.001));
      expect(transform[3], closeTo(size[1], 0.001));
      expect(transform[4], closeTo(0, 0.001));
      expect(transform[5], closeTo(0, 0.001));
    }
  });

  test('reports both fallbacks and truthful progress for a recovered PDF',
      () async {
    final front = File(p.join(cacheDir.path, 'front.jpg'))
      ..writeAsBytesSync(base64Decode(_frontJpeg));
    final back = File(p.join(cacheDir.path, 'back.jpg'))
      ..writeAsBytesSync(base64Decode(_backJpeg));
    final progress = <ScannerProgress>[];
    final adapter = _FakeScannerAdapter(
      onScanWithMode: (_, mode) async {
        if (mode == ScannerMode.full) {
          throw const ScannerFailureException(
            code: 'MODULE_UNAVAILABLE',
            message: 'internal diagnostic',
            diagnostics: {},
          );
        }
        return RawScanResult(
          pdfUri: '',
          imageUris: [front.path, back.path],
          pageCount: 2,
        );
      },
    );
    final service = ScannerService(
      scanner: adapter,
      saveDirectoryProvider: () async => saveDir,
    );
    final outcome = (await service.scanWithDetails(onProgress: progress.add))!;
    expect(progress, [
      ScannerProgress.openingScanner,
      ScannerProgress.openingScanner,
      ScannerProgress.savingPages,
    ]);
    expect(outcome.fallbackNotice, contains('Fast'));
    expect(outcome.fallbackNotice, contains('all 2 original pages'));
    expect(outcome.fallbackNotice, isNot(contains('internal diagnostic')));
    expect(outcome.document.pageCount, 2);
  });

  test('PDF persistence failure does not reopen the scanner after capture',
      () async {
    final source = File(p.join(cacheDir.path, 'missing.pdf'));
    final adapter = _FakeScannerAdapter(
      resultToReturn: PdfScanResult(pdfUri: source.path, pageCount: 2),
    );
    final service = ScannerService(
      scanner: adapter,
      saveDirectoryProvider: () async => saveDir,
    );
    await expectLater(
      service.scanWithDetails(),
      throwsA(
        isA<ScannerFailureException>()
            .having((e) => e.code, 'code', 'SCAN_PERSIST_FAILED'),
      ),
    );
    expect(adapter.requestedModes, [ScannerMode.full]);
    expect(await saveDir.list().isEmpty, isTrue);
  });

  test('post-capture parse failure is never retried automatically', () async {
    final adapter = _FakeScannerAdapter(
      onScanWithMode: (_, __) async {
        throw const ScannerFailureException(
          code: 'SCAN_RESULT_PARSE_FAILED',
          message: 'internal result',
          diagnostics: {},
        );
      },
    );
    final service = ScannerService(
      scanner: adapter,
      saveDirectoryProvider: () async => saveDir,
    );
    await expectLater(
      service.scanWithDetails(),
      throwsA(isA<ScannerFailureException>()),
    );
    expect(adapter.requestedModes, [ScannerMode.full]);
  });

  test('scanner feedback omits internals and offers only appropriate actions',
      () {
    ScannerFailureFeedback feedback(String code) =>
        ScannerFailureFeedback.fromError(
          ScannerFailureException(
            code: code,
            message: 'private /path/file.jpg',
            diagnostics: const {'device': 'SECRET'},
          ),
        );
    final incomplete = feedback('SCAN_IMAGE_RESULT_INCOMPLETE');
    expect(incomplete.title, 'Scan incomplete');
    expect(incomplete.message, contains('No incomplete scan was added'));
    expect(incomplete.allowRetryWithoutFilters, isFalse);
    expect(incomplete.allowImportOriginalPhoto, isTrue);
    final storage = feedback('SCAN_PERSIST_FAILED');
    expect(storage.message, contains('storage'));
    expect(storage.allowRetryWithoutFilters, isFalse);
    expect(storage.allowImportOriginalPhoto, isFalse);
    final module = feedback('MODULE_UNAVAILABLE');
    expect(module.message, contains('Google Play services'));
    expect(module.allowRetryWithoutFilters, isTrue);
    expect(module.allowImportOriginalPhoto, isTrue);
    final unknown =
        ScannerFailureFeedback.fromError(Exception('private /path/file.jpg'));
    for (final value in [incomplete, storage, module, unknown]) {
      expect(value.message, isNot(contains('private')));
      expect(value.message, isNot(contains('SECRET')));
    }
    expect(unknown.allowRetryWithoutFilters, isFalse);
    expect(unknown.allowImportOriginalPhoto, isFalse);
  });

  test('progress callback failure cannot discard a valid scan', () async {
    final source = File(p.join(cacheDir.path, 'valid.pdf'))
      ..writeAsBytesSync([1, 2, 3]);
    final service = ScannerService(
      scanner: _FakeScannerAdapter(
        resultToReturn: PdfScanResult(pdfUri: source.path, pageCount: 1),
      ),
      saveDirectoryProvider: () async => saveDir,
    );
    final outcome = (await service.scanWithDetails(
      onProgress: (_) => throw StateError('UI unavailable'),
    ))!;
    expect(await File(outcome.document.filePath).readAsBytes(), [1, 2, 3]);
  });

  test('retains EXIF orientation and full-page geometry in rebuilt PDF',
      () async {
    final rotatedBytes = _frontJpegWithExifRotation();
    final front = File(p.join(cacheDir.path, 'rotated-front.jpg'))
      ..writeAsBytesSync(rotatedBytes);
    final back = File(p.join(cacheDir.path, 'back.jpg'))
      ..writeAsBytesSync(base64Decode(_backJpeg));
    final service = ScannerService(
      scanner: _FakeScannerAdapter(
        onScanWithMode: (_, __) async => RawScanResult(
          pdfUri: '',
          imageUris: [front.path, back.path],
          pageCount: 2,
        ),
      ),
      saveDirectoryProvider: () async => saveDir,
    );

    final outcome = (await service.scanWithDetails())!;
    final bytes = await File(outcome.document.filePath).readAsBytes();
    expect(
      _reopenPdfPageImages(bytes),
      [base64Encode(rotatedBytes), _backJpeg],
    );
    final frontPage = _reopenPdfPages(bytes).first;
    final size = _pageDimensions(frontPage);
    expect(size[0] / size[1], closeTo(3 / 4, 0.001));
    final transform = _imageTransform(bytes, frontPage);
    expect(transform[0], closeTo(0, 0.001));
    expect(transform[1], closeTo(-size[1], 0.001));
    expect(transform[2], closeTo(size[0], 0.001));
    expect(transform[3], closeTo(0, 0.001));
    expect(transform[4], closeTo(0, 0.001));
    expect(transform[5], closeTo(size[1], 0.001));
  });

  test('uses actual JPEG count when reported page count is unknown', () async {
    final front = File(p.join(cacheDir.path, 'front.jpg'))
      ..writeAsBytesSync(base64Decode(_frontJpeg));
    final back = File(p.join(cacheDir.path, 'back.jpg'))
      ..writeAsBytesSync(base64Decode(_backJpeg));
    final service = ScannerService(
      scanner: _FakeScannerAdapter(
        onScanWithMode: (_, __) async => RawScanResult(
          pdfUri: '',
          imageUris: [front.path, back.path],
          pageCount: 0,
        ),
      ),
      saveDirectoryProvider: () async => saveDir,
    );
    final outcome = (await service.scanWithDetails())!;
    expect(outcome.document.pageCount, 2);
    expect(outcome.fellBackFromPdf, isTrue);
    expect(
      _reopenPdfPageImages(await File(outcome.document.filePath).readAsBytes()),
      [_frontJpeg, _backJpeg],
    );
  });

  test('copies a normal two-page PDF unmodified', () async {
    final original = pw.Document()
      ..addPage(
        pw.Page(
          build: (_) => pw.Image(pw.MemoryImage(base64Decode(_frontJpeg))),
        ),
      )
      ..addPage(
        pw.Page(
          build: (_) => pw.Image(pw.MemoryImage(base64Decode(_backJpeg))),
        ),
      );
    final source = File(p.join(cacheDir.path, 'normal.pdf'));
    final bytes = await original.save();
    await source.writeAsBytes(bytes);
    final service = ScannerService(
      scanner: _FakeScannerAdapter(
        resultToReturn: PdfScanResult(pdfUri: source.path, pageCount: 2),
      ),
      saveDirectoryProvider: () async => saveDir,
    );
    final outcome = (await service.scanWithDetails())!;
    expect(outcome.document.pageCount, 2);
    expect(outcome.fellBackFromPdf, isFalse);
    final saved = await File(outcome.document.filePath).readAsBytes();
    expect(saved, bytes);
    expect(_reopenPdfPageImages(saved), [_frontJpeg, _backJpeg]);
  });

  test('does not silently save one image when two pages were reported',
      () async {
    final front = File(p.join(cacheDir.path, 'front.jpg'))
      ..writeAsBytesSync(base64Decode(_frontJpeg));
    final adapter = _FakeScannerAdapter(
      onScanWithMode: (_, __) async => RawScanResult(
        pdfUri: '',
        imageUris: [front.path],
        pageCount: 2,
        fellBackFromPdf: true,
      ),
    );
    final service = ScannerService(
      scanner: adapter,
      saveDirectoryProvider: () async => saveDir,
    );
    await expectLater(
      service.scanWithDetails(),
      throwsA(
        isA<ScannerFailureException>().having(
          (e) => e.code,
          'code',
          'SCAN_IMAGE_RESULT_INCOMPLETE',
        ),
      ),
    );
    expect(adapter.requestedModes, [ScannerMode.full]);
    expect(await saveDir.list().isEmpty, isTrue);
    expect(await front.exists(), isTrue);
  });

  test('does not discard invalid image URI entries from the native callback',
      () async {
    const channel = MethodChannel('com.syeds.itscans/platform');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    var requests = 0;
    messenger.setMockMethodCallHandler(channel, (call) async {
      expect(call.method, 'startDocumentScan');
      requests++;
      return {
        'pdfUri': '',
        'imageUris': ['content://scanner/front', null],
        'pageCount': 1,
      };
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    final service = ScannerService(
      scanner: NativeMlKitScannerAdapter(),
      saveDirectoryProvider: () async => saveDir,
    );

    await expectLater(
      service.scanWithDetails(),
      throwsA(
        isA<ScannerFailureException>().having(
          (error) => error.code,
          'code',
          'SCAN_IMAGE_RESULT_INCOMPLETE',
        ),
      ),
    );
    expect(requests, 1);
    expect(await saveDir.list().isEmpty, isTrue);
  });

  for (final missing in [true, false]) {
    test(
        'fails atomically when the second page is ${missing ? 'missing' : 'corrupt'}',
        () async {
      final front = File(p.join(cacheDir.path, 'front.jpg'))
        ..writeAsBytesSync(base64Decode(_frontJpeg));
      final back = File(p.join(cacheDir.path, 'back.jpg'));
      if (!missing) {
        await back.writeAsBytes([0xff, 0xd8, 0xff]);
      }
      final adapter = _FakeScannerAdapter(
        onScanWithMode: (_, __) async => RawScanResult(
          pdfUri: '',
          imageUris: [front.path, back.path],
          pageCount: 2,
          fellBackFromPdf: true,
        ),
      );
      final service = ScannerService(
        scanner: adapter,
        saveDirectoryProvider: () async => saveDir,
      );
      await expectLater(
        service.scanWithDetails(),
        throwsA(
          isA<ScannerFailureException>().having(
            (e) => e.code,
            'code',
            'SCAN_IMAGE_PERSIST_FAILED',
          ),
        ),
      );
      expect(adapter.requestedModes, [ScannerMode.full]);
      expect(await saveDir.list().isEmpty, isTrue);
      expect(await front.exists(), isTrue);
      expect(await back.exists(), !missing);
    });
  }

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
