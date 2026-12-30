import 'dart:async';
import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:image/image.dart' as img;
import 'package:in_app_review/in_app_review.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:pdf/pdf.dart' as pdf_core;
import 'package:pdf/widgets.dart' as pw;
import 'package:pdfx/pdfx.dart' as pdfx;
import 'package:shared_preferences/shared_preferences.dart';
import 'pdf_encryption.dart';

/// Compression presets for exporting PDFs and JPG images.
enum ExportQualityPreset {
  original(
    key: 'original',
    label: 'Original',
    description: 'Unchanged scan quality',
    maxWidth: 0,
    jpegQuality: 95,
  ),
  balanced(
    key: 'balanced',
    label: 'Balanced',
    description: 'Crisp for email & chat',
    maxWidth: 1400,
    jpegQuality: 78,
  ),
  compact(
    key: 'compact',
    label: 'Compact',
    description: 'Ideal for web portals',
    maxWidth: 1050,
    jpegQuality: 55,
  ),
  tiny(
    key: 'tiny',
    label: 'Small',
    description: 'Strict upload limits',
    maxWidth: 800,
    jpegQuality: 36,
  );

  const ExportQualityPreset({
    required this.key,
    required this.label,
    required this.description,
    required this.maxWidth,
    required this.jpegQuality,
  });

  final String key;
  final String label;
  final String description;

  /// Max rendered pixel width (`0` preserves original width / file verbatim).
  final int maxWidth;

  /// JPEG compression quality (`1..100`).
  final int jpegQuality;
}

/// A rendered page ready for compression/export.
class ExportPageSource {
  const ExportPageSource({
    required this.bytes,
    required this.width,
    required this.height,
  });

  final Uint8List bytes;
  final double width;
  final double height;
}

/// Generated export output file metadata.
class ExportArtifact {
  const ExportArtifact({
    required this.path,
    required this.byteSize,
    required this.isTemp,
  });

  final String path;
  final int byteSize;
  final bool isTemp;
}

typedef ExportPageLoader = Future<List<ExportPageSource>> Function(
  String sourcePath, {
  required int maxWidth,
  int? singlePageIndex,
});

typedef ExportJpegCompressor = Future<Uint8List> Function(
  Uint8List bytes,
  int quality,
);

class _JpegEncodeRequest {
  const _JpegEncodeRequest(this.bytes, this.quality);

  final Uint8List bytes;
  final int quality;
}

Uint8List _reencodeJpegInIsolate(_JpegEncodeRequest request) {
  final decoded = img.decodeImage(request.bytes);
  if (decoded == null) return request.bytes;
  return Uint8List.fromList(
    img.encodeJpg(decoded, quality: request.quality.clamp(10, 100)),
  );
}

class ExportService {
  ExportService({
    ExportPageLoader? pageLoader,
    ExportJpegCompressor? jpegCompressor,
  })  : _pageLoader = pageLoader ?? _defaultLoadPages,
        _jpegCompressor = jpegCompressor ?? _defaultCompressJpeg;

  final ExportPageLoader _pageLoader;
  final ExportJpegCompressor _jpegCompressor;

  static const MethodChannel _platformChannel =
      MethodChannel('com.syeds.itscans/platform');

  /// Generates a PDF using [preset] and optional [password] (ISO 32000-1 RC4-128).
  ///
  /// For [ExportQualityPreset.original] on an existing PDF without a password,
  /// returns the source file directly without re-encoding.
  Future<ExportArtifact> exportPdfWithPreset({
    required String sourcePath,
    required ExportQualityPreset preset,
    String? password,
    String? outputDirectory,
  }) async {
    final sourceFile = File(sourcePath);
    if (!await sourceFile.exists()) {
      throw FileSystemException('Source file not found', sourcePath);
    }

    final cleanPassword = password?.trim() ?? '';
    final isPdf = sourcePath.toLowerCase().endsWith('.pdf');
    if (preset == ExportQualityPreset.original &&
        isPdf &&
        cleanPassword.isEmpty) {
      return ExportArtifact(
        path: sourcePath,
        byteSize: await sourceFile.length(),
        isTemp: false,
      );
    }

    final pages = await _pageLoader(
      sourcePath,
      maxWidth: preset.maxWidth > 0 ? preset.maxWidth : 1800,
    );
    if (pages.isEmpty) {
      throw StateError('No pages found to export in $sourcePath');
    }

    final doc = pw.Document(version: pdf_core.PdfVersion.pdf_1_4);
    if (cleanPassword.isNotEmpty) {
      doc.document.encryption = StandardPdfEncryption(
        doc.document,
        userPassword: cleanPassword,
        ownerPassword: cleanPassword,
      );
    }

    for (final page in pages) {
      final compressedBytes = preset == ExportQualityPreset.original
          ? page.bytes
          : await _jpegCompressor(page.bytes, preset.jpegQuality);
      final image = pw.MemoryImage(compressedBytes);
      final format = pdf_core.PdfPageFormat(
        page.width > 0 ? page.width : pdf_core.PdfPageFormat.a4.width,
        page.height > 0 ? page.height : pdf_core.PdfPageFormat.a4.height,
      );
      doc.addPage(
        pw.Page(
          pageFormat: format,
          margin: pw.EdgeInsets.zero,
          build: (_) => pw.Center(
            child: pw.Image(image, fit: pw.BoxFit.contain),
          ),
        ),
      );
    }

    final outDir = outputDirectory ?? (await getTemporaryDirectory()).path;
    final dir = Directory(outDir);
    if (!await dir.exists()) await dir.create(recursive: true);

    final suffix = cleanPassword.isNotEmpty ? '_locked' : '';
    final destPath = p.join(
      outDir,
      'export_${preset.key}${suffix}_${DateTime.now().microsecondsSinceEpoch}.pdf',
    );
    final tempPath = '$destPath.tmp';
    try {
      final pdfBytes = await doc.save();
      await File(tempPath).writeAsBytes(pdfBytes, flush: true);
      await File(tempPath).rename(destPath);
      final size = await File(destPath).length();
      return ExportArtifact(path: destPath, byteSize: size, isTemp: true);
    } catch (_) {
      final tmp = File(tempPath);
      if (await tmp.exists()) await tmp.delete();
      rethrow;
    }
  }

  /// Exports either all pages or [singlePageIndex] (0-based) as JPG files.
  Future<List<ExportArtifact>> exportPagesAsJpg({
    required String sourcePath,
    required ExportQualityPreset preset,
    int? singlePageIndex,
    String? outputDirectory,
  }) async {
    final sourceFile = File(sourcePath);
    if (!await sourceFile.exists()) {
      throw FileSystemException('Source file not found', sourcePath);
    }

    final pages = await _pageLoader(
      sourcePath,
      maxWidth: preset.maxWidth > 0 ? preset.maxWidth : 1800,
      singlePageIndex: singlePageIndex,
    );
    if (pages.isEmpty) {
      throw StateError('No pages found to export as JPG');
    }

    final outDir = outputDirectory ?? (await getTemporaryDirectory()).path;
    final dir = Directory(outDir);
    if (!await dir.exists()) await dir.create(recursive: true);

    final stamp = DateTime.now().microsecondsSinceEpoch;
    final artifacts = <ExportArtifact>[];
    for (var i = 0; i < pages.length; i++) {
      final bytes = await _jpegCompressor(pages[i].bytes, preset.jpegQuality);
      final pageNum = singlePageIndex != null ? singlePageIndex + 1 : i + 1;
      final destPath = p.join(outDir, 'export_${stamp}_p$pageNum.jpg');
      await File(destPath).writeAsBytes(bytes, flush: true);
      artifacts.add(
        ExportArtifact(
          path: destPath,
          byteSize: bytes.length,
          isTemp: true,
        ),
      );
    }
    return artifacts;
  }

  /// Saves multiple files (e.g. exported JPG pages) to Downloads/Documents.
  Future<List<String>> saveMultipleToDownloads(
    List<String> sourcePaths,
    String baseName,
  ) async {
    final saved = <String>[];
    for (var i = 0; i < sourcePaths.length; i++) {
      final preferred = sourcePaths.length == 1
          ? baseName
          : '${baseName}_p${i + 1}';
      final res = await saveToDownloads(sourcePaths[i], preferred);
      if (res != null) saved.add(res);
    }
    return saved;
  }

  /// Saves the file to the public Downloads directory on Android (via
  /// MediaStore on Android 10+), Downloads/Documents on Desktop, or Documents
  /// on iOS. Returns `null` if the user cancels the save picker on desktop.
  Future<String?> saveToDownloads(
    String sourceFilePath,
    String preferredName,
  ) async {
    try {
      final sourceFile = File(sourceFilePath);
      if (!await sourceFile.exists()) {
        throw Exception('Source file not found');
      }

      final extension = p.extension(sourceFilePath).isNotEmpty
          ? p.extension(sourceFilePath)
          : '.pdf';
      final safeName =
          preferredName.replaceAll(RegExp(r'[^a-zA-Z0-9_\-]'), '_');
      final fileName = '$safeName$extension';

      if (Platform.isAndroid) {
        final mimeType =
            extension.toLowerCase() == '.pdf' ? 'application/pdf' : 'image/jpeg';
        final savedLocation = await _platformChannel.invokeMethod<String>(
          'saveToDownloads',
          {
            'sourcePath': sourceFilePath,
            'fileName': fileName,
            'mimeType': mimeType,
          },
        );
        if (savedLocation != null && savedLocation.isNotEmpty) {
          unawaited(_checkAndRequestReview());
          return savedLocation;
        }
        throw Exception('MediaStore returned empty path');
      }

      if (Platform.isWindows || Platform.isMacOS || Platform.isLinux) {
        final bytes = await sourceFile.readAsBytes();
        final uri = await FilePicker.saveFile(
          fileName: fileName,
          bytes: bytes,
          mimeType: extension.toLowerCase() == '.pdf'
              ? 'application/pdf'
              : 'image/jpeg',
        );
        if (uri == null) {
          return null;
        }
        unawaited(_checkAndRequestReview());
        return uri.toString();
      }

      // iOS application documents directory (accessible via Files app)
      final directory = await getApplicationDocumentsDirectory();
      String destinationPath = p.join(directory.path, fileName);
      int counter = 1;
      while (await File(destinationPath).exists()) {
        destinationPath =
            p.join(directory.path, '${safeName}_$counter$extension');
        counter++;
      }

      await sourceFile.copy(destinationPath);
      unawaited(_checkAndRequestReview());
      return destinationPath;
    } catch (e) {
      throw Exception('Could not save file: $e');
    }
  }

  /// Calculates percentage reduction from [originalBytes] to [compressedBytes].
  static int savingsPercent(int originalBytes, int compressedBytes) {
    if (originalBytes <= 0 || compressedBytes >= originalBytes) return 0;
    return (((originalBytes - compressedBytes) / originalBytes) * 100)
        .round()
        .clamp(0, 99);
  }

  static Future<Uint8List> _defaultCompressJpeg(
    Uint8List bytes,
    int quality,
  ) {
    return compute(_reencodeJpegInIsolate, _JpegEncodeRequest(bytes, quality));
  }

  static Future<List<ExportPageSource>> _defaultLoadPages(
    String sourcePath, {
    required int maxWidth,
    int? singlePageIndex,
  }) async {
    if (!sourcePath.toLowerCase().endsWith('.pdf')) {
      final bytes = await File(sourcePath).readAsBytes();
      final decoded = img.decodeImage(bytes);
      final w = (decoded?.width.toDouble() ?? pdf_core.PdfPageFormat.a4.width);
      final h =
          (decoded?.height.toDouble() ?? pdf_core.PdfPageFormat.a4.height);
      final resized = (decoded != null && maxWidth > 0 && decoded.width > maxWidth)
          ? img.copyResize(decoded, width: maxWidth)
          : decoded;
      final outBytes = resized != null
          ? Uint8List.fromList(img.encodeJpg(resized, quality: 92))
          : bytes;
      return [ExportPageSource(bytes: outBytes, width: w, height: h)];
    }

    pdfx.PdfDocument? document;
    try {
      document = await pdfx.PdfDocument.openFile(sourcePath);
      final total = document.pagesCount;
      if (total == 0) return const [];

      final start = singlePageIndex != null
          ? (singlePageIndex + 1).clamp(1, total)
          : 1;
      final end = singlePageIndex != null ? start : total;

      final result = <ExportPageSource>[];
      for (var i = start; i <= end; i++) {
        pdfx.PdfPage? page;
        try {
          page = await document.getPage(i);
          final safeW =
              page.width > 0 ? page.width : pdf_core.PdfPageFormat.a4.width;
          final safeH =
              page.height > 0 ? page.height : pdf_core.PdfPageFormat.a4.height;
          final targetW = maxWidth > 0 ? maxWidth.toDouble() : safeW;
          final scale = (targetW / safeW).clamp(0.4, 2.5);
          final rendered = await page.render(
            width: safeW * scale,
            height: safeH * scale,
            format: pdfx.PdfPageImageFormat.jpeg,
            backgroundColor: '#FFFFFF',
          );
          if (rendered == null || rendered.bytes.isEmpty) continue;
          result.add(
            ExportPageSource(
              bytes: rendered.bytes,
              width: safeW,
              height: safeH,
            ),
          );
        } finally {
          await page?.close();
        }
      }
      return result;
    } finally {
      await document?.close();
    }
  }

  Future<void> _checkAndRequestReview() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final int count = (prefs.getInt('exports_count') ?? 0) + 1;
      await prefs.setInt('exports_count', count);

      if (count == 5 || count == 15) {
        final InAppReview inAppReview = InAppReview.instance;
        if (await inAppReview.isAvailable()) {
          await inAppReview.requestReview();
        }
      }
    } catch (_) {
      // Ignore errors for organic review prompts
    }
  }
}
