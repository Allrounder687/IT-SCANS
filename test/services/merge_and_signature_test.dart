import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:itscans/services/pdf_page_service.dart';
import 'package:itscans/services/signature_service.dart';
import 'package:path/path.dart' as p;

RenderedPageImage _fakeRendered(int tag) => RenderedPageImage(
      bytes: Uint8List.fromList([tag]),
      width: 595,
      height: 842,
    );

Uint8List _solidPng(int w, int h) {
  final i = img.Image(width: w, height: h);
  img.fill(i, color: img.ColorRgba8(20, 40, 180, 255));
  return Uint8List.fromList(img.encodePng(i));
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempDir;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('merge_sig_test_');
  });

  tearDown(() async {
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  test('mergeDocuments merges multiple PDFs in exact order atomically',
      () async {
    final docA = File(p.join(tempDir.path, 'a.pdf'))..writeAsBytesSync([1]);
    final docB = File(p.join(tempDir.path, 'b.pdf'))..writeAsBytesSync([2]);
    final docC = File(p.join(tempDir.path, 'c.jpg'))..writeAsBytesSync([3]);

    List<RenderedPageImage>? assembled;
    final service = PdfPageService(
      sizedPageRenderer: (path, _) async {
        if (path == docA.path) return [_fakeRendered(10), _fakeRendered(11)];
        if (path == docB.path) return [_fakeRendered(20)];
        return [_fakeRendered(30)];
      },
      pdfAssembler: (pages, outPath) async {
        assembled = pages;
        await File(outPath).writeAsBytes(
          pages.map((e) => e.bytes.first).toList(),
        );
      },
    );

    final result = await service.mergeDocuments(
      sourcePaths: [docB.path, docA.path, docC.path],
      outputDirectory: tempDir.path,
    );

    expect(result.pageCount, 4);
    expect(assembled!.map((e) => e.bytes.first).toList(), [20, 10, 11, 30]);
    expect(await File(result.filePath).exists(), isTrue);
  });

  test('mergeDocuments rejects fewer than 2 source documents', () async {
    final docA = File(p.join(tempDir.path, 'a.pdf'))..writeAsBytesSync([1]);
    final service = PdfPageService();
    await expectLater(
      () => service.mergeDocuments(
        sourcePaths: [docA.path],
        outputDirectory: tempDir.path,
      ),
      throwsArgumentError,
    );
  });

  test('SignatureService saves, loads, and clears default signature', () async {
    final service = SignatureService(storageDirProvider: () async => tempDir);
    expect(await service.loadSavedSignature(), isNull);

    final png = _solidPng(120, 40);
    await service.saveSignature(png);
    expect(await service.loadSavedSignature(), equals(png));

    await service.clearSavedSignature();
    expect(await service.loadSavedSignature(), isNull);
  });

  test('SignatureService.renderStrokesToPng produces non-empty PNG bytes',
      () async {
    final png = await SignatureService.renderStrokesToPng(
      strokes: const [
        [Offset(10, 40), Offset(40, 20), Offset(80, 50), Offset(120, 30)],
      ],
      inkColor: const Color(0xFF1D4ED8),
    );

    expect(png, isNotNull);
    expect(png!.length, greaterThan(100));
    // PNG magic signature: 89 50 4E 47
    expect(png.sublist(0, 4), [0x89, 0x50, 0x4E, 0x47]);
  });

  test('SignatureService.stampSignatureOnPage builds valid signed PDF',
      () async {
    final src = File(p.join(tempDir.path, 'contract.pdf'))
      ..writeAsBytesSync([1, 2, 3]);
    final bgBytes = Uint8List.fromList(
      img.encodeJpg(img.Image(width: 200, height: 280)),
    );
    final sigBytes = _solidPng(120, 40);

    final service = SignatureService(
      storageDirProvider: () async => tempDir,
      pageRenderer: (_, __) async => [
        SignablePageData(bytes: bgBytes, width: 595, height: 842),
        SignablePageData(bytes: bgBytes, width: 595, height: 842),
      ],
    );

    final res = await service.stampSignatureOnPage(
      sourcePath: src.path,
      pageIndex: 1,
      signatureBytes: sigBytes,
      signatureAspectRatio: 3.0,
      placement: const SignaturePlacement(
        relX: 0.5,
        relY: 0.78,
        relWidth: 0.34,
        dateLabel: 'Dec 30, 2026',
      ),
      outputDirectory: tempDir.path,
    );

    expect(res.pageCount, 2);
    final outFile = File(res.filePath);
    expect(await outFile.exists(), isTrue);
    expect(await outFile.length(), greaterThan(500));
  });

  test('formatDateStamp returns clean human date', () {
    expect(SignatureService.formatDateStamp(DateTime(2026, 12, 30)), 'Dec 30, 2026');
    expect(SignatureService.formatDateStamp(DateTime(2026, 1, 5)), 'Jan 5, 2026');
  });
}
