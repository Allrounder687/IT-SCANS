import 'dart:io';
import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:itscans/services/pdf_page_service.dart';
import 'package:path/path.dart' as p;

RenderedPageImage _fakePage(int tag) {
  return RenderedPageImage(
    bytes: Uint8List.fromList([tag]),
    width: 595,
    height: 842,
  );
}

void main() {
  late Directory tempDir;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('pdf_page_service_test_');
  });

  tearDown(() async {
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  test('replaces middle page inside a multi-page PDF in exact order', () async {
    final source = File(p.join(tempDir.path, 'stack.pdf'))
      ..writeAsBytesSync([1, 2, 3]);
    final replacement = File(p.join(tempDir.path, 'retake.pdf'))
      ..writeAsBytesSync([9]);

    List<RenderedPageImage>? assembled;
    final service = PdfPageService(
      pageRenderer: (path) async {
        if (path == source.path) {
          return [_fakePage(1), _fakePage(2), _fakePage(3)];
        }
        return [_fakePage(99)];
      },
      pdfAssembler: (pages, outPath) async {
        assembled = pages;
        await File(outPath).writeAsBytes(pages.map((e) => e.bytes.first).toList());
      },
    );

    final result = await service.replacePage(
      sourcePath: source.path,
      pageIndex: 1,
      replacementPath: replacement.path,
    );

    expect(result.pageCount, 3);
    expect(assembled!.map((e) => e.bytes.first).toList(), [1, 99, 3]);
    expect(await File(result.filePath).exists(), isTrue);
    expect(await source.exists(), isTrue);
    expect(result.filePath, isNot(equals(source.path)));
    expect(result.filePath.endsWith('.tmp'), isFalse);
  });

  test('replaces first and last pages accurately', () async {
    final source = File(p.join(tempDir.path, 'stack.pdf'))
      ..writeAsBytesSync([1, 2, 3]);
    final replacement = File(p.join(tempDir.path, 'retake.pdf'))
      ..writeAsBytesSync([9]);

    final service = PdfPageService(
      pageRenderer: (path) async {
        if (path == source.path) {
          return [_fakePage(10), _fakePage(20), _fakePage(30)];
        }
        return [_fakePage(88)];
      },
      pdfAssembler: (pages, outPath) async {
        await File(outPath).writeAsBytes(pages.map((e) => e.bytes.first).toList());
      },
    );

    final firstRes = await service.replacePage(
      sourcePath: source.path,
      pageIndex: 0,
      replacementPath: replacement.path,
    );
    expect(await File(firstRes.filePath).readAsBytes(), [88, 20, 30]);

    final lastRes = await service.replacePage(
      sourcePath: source.path,
      pageIndex: 2,
      replacementPath: replacement.path,
    );
    expect(await File(lastRes.filePath).readAsBytes(), [10, 20, 88]);
  });

  test('replaces single image document with another image', () async {
    final source = File(p.join(tempDir.path, 'doc.jpg'))
      ..writeAsBytesSync([1, 2, 3]);
    final replacement = File(p.join(tempDir.path, 'fresh.jpg'))
      ..writeAsBytesSync([4, 5, 6, 7]);

    final service = PdfPageService();
    final result = await service.replacePage(
      sourcePath: source.path,
      pageIndex: 0,
      replacementPath: replacement.path,
    );

    expect(result.pageCount, 1);
    expect(result.filePath.endsWith('.jpg'), isTrue);
    expect(await File(result.filePath).readAsBytes(), [4, 5, 6, 7]);
  });

  test('throws RangeError for out-of-bounds pageIndex', () async {
    final source = File(p.join(tempDir.path, 'stack.pdf'))
      ..writeAsBytesSync([1, 2]);
    final replacement = File(p.join(tempDir.path, 'retake.pdf'))
      ..writeAsBytesSync([9]);

    final service = PdfPageService(
      pageRenderer: (path) async => [_fakePage(1), _fakePage(2)],
      pdfAssembler: (_, outPath) async {
        await File(outPath).writeAsBytes([1]);
      },
    );

    await expectLater(
      () => service.replacePage(
        sourcePath: source.path,
        pageIndex: 2,
        replacementPath: replacement.path,
      ),
      throwsRangeError,
    );
  });

  test('cleans up temp file if PDF assembly fails', () async {
    final source = File(p.join(tempDir.path, 'stack.pdf'))
      ..writeAsBytesSync([1, 2]);
    final replacement = File(p.join(tempDir.path, 'retake.pdf'))
      ..writeAsBytesSync([9]);

    final service = PdfPageService(
      pageRenderer: (_) async => [_fakePage(1), _fakePage(2)],
      pdfAssembler: (_, outPath) async {
        await File(outPath).writeAsBytes([42]);
        throw StateError('Disk error');
      },
    );

    await expectLater(
      () => service.replacePage(
        sourcePath: source.path,
        pageIndex: 0,
        replacementPath: replacement.path,
      ),
      throwsStateError,
    );

    final leftoverTmps = tempDir
        .listSync()
        .where((e) => e.path.endsWith('.tmp'))
        .toList();
    expect(leftoverTmps, isEmpty);
  });

  test(
      'loadEditablePages + applyPageEdits supports reorder, rotate, delete, and append across sources',
      () async {
    final original = File(p.join(tempDir.path, 'orig.pdf'))
      ..writeAsBytesSync([1, 2, 3]);
    final extra = File(p.join(tempDir.path, 'extra.pdf'))
      ..writeAsBytesSync([4]);

    final renderCounts = <String, int>{};
    List<RenderedPageImage>? assembled;
    final service = PdfPageService(
      sizedPageRenderer: (path, maxWidth) async {
        renderCounts[path] = (renderCounts[path] ?? 0) + 1;
        if (path == original.path) {
          return [_fakePage(1), _fakePage(2), _fakePage(3)];
        }
        return [_fakePage(99)];
      },
      pdfAssembler: (pages, outPath) async {
        assembled = pages;
        await File(outPath).writeAsBytes(
          pages.map((e) => e.bytes.first).toList(),
        );
      },
    );

    final origPages = await service.loadEditablePages(original.path);
    final extraPages =
        await service.loadEditablePages(extra.path, isNew: true);
    expect(origPages.length, 3);
    expect(extraPages.single.isNew, isTrue);

    // Delete page 2, rotate page 3 clockwise (+1) and page 1 CCW (-1 -> 3),
    // append extra page, and place page 3 first.
    final edited = [
      origPages[2].copyWith(quarterTurns: 1),
      origPages[0].copyWith(quarterTurns: -1),
      extraPages.single,
    ];

    final result = await service.applyPageEdits(
      pages: edited,
      outputDirectory: tempDir.path,
    );

    expect(result.pageCount, 3);
    expect(assembled!.map((e) => e.bytes.first).toList(), [3, 1, 99]);
    expect(assembled!.map((e) => e.quarterTurns).toList(), [1, 3, 0]);
    // Lazy cache: original.path loaded once during load and once during save.
    expect(renderCounts[original.path], 2);
    expect(renderCounts[extra.path], 2);
    expect(await File(result.filePath).exists(), isTrue);
  });

  test('applyPageEdits rejects empty page list', () async {
    final service = PdfPageService();
    await expectLater(
      () => service.applyPageEdits(
        pages: const [],
        outputDirectory: tempDir.path,
      ),
      throwsArgumentError,
    );
  });
}
