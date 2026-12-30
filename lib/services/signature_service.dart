import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:pdf/pdf.dart' as pdf_core;
import 'package:pdf/widgets.dart' as pw;
import 'package:pdfx/pdfx.dart' as pdfx;

/// Normalized placement of a signature image on a PDF page (`0..1` coordinates).
class SignaturePlacement {
  const SignaturePlacement({
    required this.relX,
    required this.relY,
    required this.relWidth,
    this.dateLabel,
  });

  /// Left edge as a fraction of page width (`0..1`).
  final double relX;

  /// Top edge as a fraction of page height (`0..1`).
  final double relY;

  /// Signature width as a fraction of page width (`0.08..0.85`).
  final double relWidth;

  /// Optional crisp date string drawn directly beneath the signature.
  final String? dateLabel;
}

/// A rendered PDF/image page ready for signature stamping.
class SignablePageData {
  const SignablePageData({
    required this.bytes,
    required this.width,
    required this.height,
  });

  final Uint8List bytes;
  final double width;
  final double height;
}

/// Persists the user's drawn signature locally and stamps it cleanly onto any
/// PDF or image page at exact normalized coordinates.
class SignatureService {
  SignatureService({
    Future<Directory> Function()? storageDirProvider,
    Future<List<SignablePageData>> Function(String path, double maxWidth)?
        pageRenderer,
  })  : _storageDirProvider = storageDirProvider,
        _pageRenderer = pageRenderer ?? _defaultRenderPages;

  final Future<Directory> Function()? _storageDirProvider;
  final Future<List<SignablePageData>> Function(String path, double maxWidth)
      _pageRenderer;

  static const double _maxRenderWidth = 1800.0;

  Future<File> _signatureFile() async {
    final baseDir = _storageDirProvider != null
        ? await _storageDirProvider()
        : await getApplicationDocumentsDirectory();
    final sigDir = Directory(p.join(baseDir.path, 'signatures'));
    if (!await sigDir.exists()) {
      await sigDir.create(recursive: true);
    }
    return File(p.join(sigDir.path, 'default_signature.png'));
  }

  /// Returns saved signature PNG bytes, or `null` if none saved yet.
  Future<Uint8List?> loadSavedSignature() async {
    try {
      final file = await _signatureFile();
      if (!await file.exists()) return null;
      final bytes = await file.readAsBytes();
      return bytes.isEmpty ? null : bytes;
    } catch (_) {
      return null;
    }
  }

  /// Saves signature PNG bytes locally for instant reuse across documents.
  Future<void> saveSignature(Uint8List pngBytes) async {
    final file = await _signatureFile();
    await file.writeAsBytes(pngBytes, flush: true);
  }

  /// Deletes the saved default signature.
  Future<void> clearSavedSignature() async {
    final file = await _signatureFile();
    if (await file.exists()) {
      await file.delete();
    }
  }

  /// Renders smooth quadratic-Bezier strokes into a tightly cropped transparent PNG.
  static Future<Uint8List?> renderStrokesToPng({
    required List<List<Offset>> strokes,
    required Color inkColor,
    double strokeWidth = 4.2,
    double padding = 14.0,
    double pixelRatio = 2.5,
  }) async {
    final nonEmpty = strokes.where((s) => s.isNotEmpty).toList();
    if (nonEmpty.isEmpty) return null;

    var minX = double.infinity;
    var minY = double.infinity;
    var maxX = double.negativeInfinity;
    var maxY = double.negativeInfinity;
    for (final stroke in nonEmpty) {
      for (final pt in stroke) {
        minX = math.min(minX, pt.dx);
        minY = math.min(minY, pt.dy);
        maxX = math.max(maxX, pt.dx);
        maxY = math.max(maxY, pt.dy);
      }
    }

    final logicalW = math.max(maxX - minX + padding * 2, 48.0);
    final logicalH = math.max(maxY - minY + padding * 2, 32.0);
    final imgW = (logicalW * pixelRatio).ceil().clamp(64, 1600);
    final imgH = (logicalH * pixelRatio).ceil().clamp(48, 900);

    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    canvas.scale(imgW / logicalW, imgH / logicalH);
    canvas.translate(-minX + padding, -minY + padding);

    final paint = Paint()
      ..color = inkColor
      ..strokeWidth = strokeWidth
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..style = PaintingStyle.stroke
      ..isAntiAlias = true;

    for (final stroke in nonEmpty) {
      if (stroke.length == 1) {
        canvas.drawCircle(
          stroke.first,
          strokeWidth * 0.55,
          paint..style = PaintingStyle.fill,
        );
        paint.style = PaintingStyle.stroke;
        continue;
      }
      final path = Path()..moveTo(stroke.first.dx, stroke.first.dy);
      for (var i = 1; i < stroke.length - 1; i++) {
        final midX = (stroke[i].dx + stroke[i + 1].dx) / 2;
        final midY = (stroke[i].dy + stroke[i + 1].dy) / 2;
        path.quadraticBezierTo(stroke[i].dx, stroke[i].dy, midX, midY);
      }
      path.lineTo(stroke.last.dx, stroke.last.dy);
      canvas.drawPath(path, paint);
    }

    final picture = recorder.endRecording();
    final image = await picture.toImage(imgW, imgH);
    try {
      final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
      return byteData?.buffer.asUint8List();
    } finally {
      image.dispose();
    }
  }

  /// Stamps [signatureBytes] (with aspect ratio [signatureAspectRatio] = w/h)
  /// onto [pageIndex] of [sourcePath], writing a brand-new PDF atomically.
  Future<({String filePath, int pageCount})> stampSignatureOnPage({
    required String sourcePath,
    required int pageIndex,
    required Uint8List signatureBytes,
    required double signatureAspectRatio,
    required SignaturePlacement placement,
    String? outputDirectory,
  }) async {
    final sourceFile = File(sourcePath);
    if (!await sourceFile.exists()) {
      throw FileSystemException('Document not found', sourcePath);
    }

    final pages = await _pageRenderer(sourcePath, _maxRenderWidth);
    if (pages.isEmpty) {
      throw StateError('No readable pages found in $sourcePath');
    }
    if (pageIndex < 0 || pageIndex >= pages.length) {
      throw RangeError.range(pageIndex, 0, pages.length - 1, 'pageIndex');
    }

    final doc = pw.Document();
    final sigImage = pw.MemoryImage(signatureBytes);
    final safeAspect = signatureAspectRatio > 0.1 ? signatureAspectRatio : 2.5;

    for (var i = 0; i < pages.length; i++) {
      final page = pages[i];
      final rawW =
          page.width > 0 ? page.width : pdf_core.PdfPageFormat.a4.width;
      final rawH =
          page.height > 0 ? page.height : pdf_core.PdfPageFormat.a4.height;
      final bgImage = pw.MemoryImage(page.bytes);

      if (i != pageIndex) {
        doc.addPage(
          pw.Page(
            pageFormat: pdf_core.PdfPageFormat(rawW, rawH),
            margin: pw.EdgeInsets.zero,
            build: (_) => pw.Center(
              child: pw.Image(bgImage, fit: pw.BoxFit.contain),
            ),
          ),
        );
      } else {
        final sigW = (placement.relWidth.clamp(0.08, 0.85)) * rawW;
        final sigH = sigW / safeAspect;
        final left = (placement.relX * rawW)
            .clamp(0.0, math.max(0.0, rawW - sigW))
            .toDouble();
        final top = (placement.relY * rawH)
            .clamp(0.0, math.max(0.0, rawH - sigH))
            .toDouble();
        final dateText = placement.dateLabel?.trim();

        doc.addPage(
          pw.Page(
            pageFormat: pdf_core.PdfPageFormat(rawW, rawH),
            margin: pw.EdgeInsets.zero,
            build: (_) => pw.Stack(
              children: [
                pw.Positioned.fill(
                  child: pw.Image(bgImage, fit: pw.BoxFit.contain),
                ),
                pw.Positioned(
                  left: left,
                  top: top,
                  child: pw.Column(
                    crossAxisAlignment: pw.CrossAxisAlignment.center,
                    mainAxisSize: pw.MainAxisSize.min,
                    children: [
                      pw.Image(
                        sigImage,
                        width: sigW,
                        height: sigH,
                        fit: pw.BoxFit.contain,
                      ),
                      if (dateText != null && dateText.isNotEmpty)
                        pw.Padding(
                          padding: const pw.EdgeInsets.only(top: 2),
                          child: pw.Text(
                            dateText,
                            style: pw.TextStyle(
                              fontSize: (rawW * 0.018).clamp(8.0, 14.0),
                              color: pdf_core.PdfColors.grey800,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      }
    }

    final outDir = outputDirectory ?? p.dirname(sourcePath);
    final dir = Directory(outDir);
    if (!await dir.exists()) await dir.create(recursive: true);

    final destPath = p.join(
      outDir,
      'scan_${DateTime.now().microsecondsSinceEpoch}.pdf',
    );
    final tempPath = '$destPath.tmp';
    try {
      final bytes = await doc.save();
      await File(tempPath).writeAsBytes(bytes, flush: true);
      final tmp = File(tempPath);
      if (!await tmp.exists() || await tmp.length() == 0) {
        throw StateError('Generated signed PDF is empty');
      }
      await tmp.rename(destPath);
    } catch (_) {
      final tmp = File(tempPath);
      if (await tmp.exists()) await tmp.delete();
      rethrow;
    }

    return (filePath: destPath, pageCount: pages.length);
  }

  /// Formats a crisp date label like `Dec 30, 2026`.
  static String formatDateStamp(DateTime date) {
    const months = [
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sep',
      'Oct',
      'Nov',
      'Dec',
    ];
    return '${months[date.month - 1]} ${date.day}, ${date.year}';
  }

  static Future<List<SignablePageData>> _defaultRenderPages(
    String path,
    double maxWidth,
  ) async {
    if (!path.toLowerCase().endsWith('.pdf')) {
      final bytes = await File(path).readAsBytes();
      return [
        SignablePageData(
          bytes: bytes,
          width: pdf_core.PdfPageFormat.a4.width,
          height: pdf_core.PdfPageFormat.a4.height,
        ),
      ];
    }

    pdfx.PdfDocument? document;
    try {
      document = await pdfx.PdfDocument.openFile(path);
      final list = <SignablePageData>[];
      for (var i = 1; i <= document.pagesCount; i++) {
        pdfx.PdfPage? page;
        try {
          page = await document.getPage(i);
          final safeW =
              page.width > 0 ? page.width : pdf_core.PdfPageFormat.a4.width;
          final safeH =
              page.height > 0 ? page.height : pdf_core.PdfPageFormat.a4.height;
          final scale = (maxWidth / safeW).clamp(0.4, 2.5);
          final rendered = await page.render(
            width: safeW * scale,
            height: safeH * scale,
            format: pdfx.PdfPageImageFormat.jpeg,
            backgroundColor: '#FFFFFF',
          );
          if (rendered == null || rendered.bytes.isEmpty) continue;
          list.add(
            SignablePageData(
              bytes: rendered.bytes,
              width: safeW,
              height: safeH,
            ),
          );
        } finally {
          await page?.close();
        }
      }
      return list;
    } finally {
      await document?.close();
    }
  }
}
