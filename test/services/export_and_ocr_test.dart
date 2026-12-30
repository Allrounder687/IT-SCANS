import 'dart:io';
import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:itscans/services/export_service.dart';
import 'package:itscans/services/ocr_service.dart';
import 'package:path/path.dart' as p;

Uint8List _makeSyntheticJpeg(int width, int height) {
  final image = img.Image(width: width, height: height);
  for (var y = 0; y < height; y++) {
    for (var x = 0; x < width; x++) {
      image.setPixelRgb(x, y, (x * 7) % 255, (y * 11) % 255, ((x + y) * 3) % 255);
    }
  }
  return Uint8List.fromList(img.encodeJpg(image, quality: 98));
}

void main() {
  late Directory tempDir;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('export_ocr_test_');
  });

  tearDown(() async {
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  test('original preset on PDF returns source path directly without temp copy',
      () async {
    final pdf = File(p.join(tempDir.path, 'orig.pdf'))
      ..writeAsBytesSync([1, 2, 3, 4, 5]);
    final service = ExportService();

    final artifact = await service.exportPdfWithPreset(
      sourcePath: pdf.path,
      preset: ExportQualityPreset.original,
      outputDirectory: tempDir.path,
    );

    expect(artifact.path, equals(pdf.path));
    expect(artifact.byteSize, 5);
    expect(artifact.isTemp, isFalse);
  });

  test('compact & small presets actually shrink JPEG-backed PDF size',
      () async {
    final pdf = File(p.join(tempDir.path, 'orig.pdf'))
      ..writeAsBytesSync([1, 2, 3]);
    final samplePage = _makeSyntheticJpeg(600, 800);

    final service = ExportService(
      pageLoader: (_, {required int maxWidth, int? singlePageIndex}) async => [
        ExportPageSource(bytes: samplePage, width: 595, height: 842),
      ],
    );

    final balanced = await service.exportPdfWithPreset(
      sourcePath: pdf.path,
      preset: ExportQualityPreset.balanced,
      outputDirectory: tempDir.path,
    );
    final tiny = await service.exportPdfWithPreset(
      sourcePath: pdf.path,
      preset: ExportQualityPreset.tiny,
      outputDirectory: tempDir.path,
    );

    expect(balanced.isTemp, isTrue);
    expect(tiny.isTemp, isTrue);
    expect(await File(balanced.path).exists(), isTrue);
    expect(await File(tiny.path).exists(), isTrue);
    expect(tiny.byteSize, lessThan(balanced.byteSize));
  });

  test('exportPagesAsJpg creates single page or full stack JPGs', () async {
    final pdf = File(p.join(tempDir.path, 'stack.pdf'))
      ..writeAsBytesSync([1, 2, 3]);
    final p1 = _makeSyntheticJpeg(200, 260);
    final p2 = _makeSyntheticJpeg(200, 260);

    final service = ExportService(
      pageLoader: (_, {required int maxWidth, int? singlePageIndex}) async {
        final all = [
          ExportPageSource(bytes: p1, width: 595, height: 842),
          ExportPageSource(bytes: p2, width: 595, height: 842),
        ];
        if (singlePageIndex != null) return [all[singlePageIndex]];
        return all;
      },
    );

    final allArtifacts = await service.exportPagesAsJpg(
      sourcePath: pdf.path,
      preset: ExportQualityPreset.compact,
      outputDirectory: tempDir.path,
    );
    expect(allArtifacts.length, 2);
    expect(allArtifacts.every((a) => a.path.endsWith('.jpg')), isTrue);

    final singleArtifacts = await service.exportPagesAsJpg(
      sourcePath: pdf.path,
      preset: ExportQualityPreset.balanced,
      singlePageIndex: 1,
      outputDirectory: tempDir.path,
    );
    expect(singleArtifacts.length, 1);
    expect(singleArtifacts.single.path, endsWith('_p2.jpg'));
  });

  test('savingsPercent computes expected reductions cleanly', () {
    expect(ExportService.savingsPercent(1000, 250), 75);
    expect(ExportService.savingsPercent(1000, 1000), 0);
    expect(ExportService.savingsPercent(1000, 1200), 0);
    expect(ExportService.savingsPercent(0, 100), 0);
  });

  test('OcrService.countWords handles empty, multi-space, and multiline text',
      () {
    expect(OcrService.countWords(''), 0);
    expect(OcrService.countWords('   \n\t  '), 0);
    expect(OcrService.countWords('Total   Due:\n\$240.00'), 3);
  });
}
