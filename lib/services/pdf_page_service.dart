import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'package:path/path.dart' as p;
import 'package:pdf/pdf.dart' as pdf_core;
import 'package:pdf/widgets.dart' as pw;
import 'package:pdfx/pdfx.dart' as pdfx;

/// A single rendered page image along with its dimensions and clockwise rotation.
class RenderedPageImage {
  const RenderedPageImage({
    required this.bytes,
    required this.width,
    required this.height,
    this.quarterTurns = 0,
  });

  final Uint8List bytes;
  final double width;
  final double height;

  /// Clockwise 90-degree rotations (normalized to 0..3 when rendering PDFs).
  final int quarterTurns;
}

/// Lightweight editable page reference used by [PageEditorScreen].
///
/// Only thumbnail [previewBytes] are kept in memory while editing; full-resolution
/// page bytes are loaded lazily per source file when [PdfPageService.applyPageEdits]
/// saves the updated PDF.
class EditablePage {
  const EditablePage({
    required this.id,
    required this.previewBytes,
    required this.sourceFilePath,
    required this.sourcePageIndex,
    required this.width,
    required this.height,
    this.quarterTurns = 0,
    this.isNew = false,
    this.isReplacement = false,
  });

  final String id;
  final Uint8List previewBytes;
  final String sourceFilePath;
  final int sourcePageIndex;
  final double width;
  final double height;
  final int quarterTurns;
  final bool isNew;
  final bool isReplacement;

  int get normalizedTurns => ((quarterTurns % 4) + 4) % 4;

  double get effectiveWidth => normalizedTurns.isOdd ? height : width;
  double get effectiveHeight => normalizedTurns.isOdd ? width : height;

  EditablePage copyWith({
    String? id,
    Uint8List? previewBytes,
    String? sourceFilePath,
    int? sourcePageIndex,
    double? width,
    double? height,
    int? quarterTurns,
    bool? isNew,
    bool? isReplacement,
  }) {
    return EditablePage(
      id: id ?? this.id,
      previewBytes: previewBytes ?? this.previewBytes,
      sourceFilePath: sourceFilePath ?? this.sourceFilePath,
      sourcePageIndex: sourcePageIndex ?? this.sourcePageIndex,
      width: width ?? this.width,
      height: height ?? this.height,
      quarterTurns: quarterTurns ?? this.quarterTurns,
      isNew: isNew ?? this.isNew,
      isReplacement: isReplacement ?? this.isReplacement,
    );
  }
}

/// Result of saving an edited or page-replaced document.
class PageReplaceResult {
  const PageReplaceResult({
    required this.filePath,
    required this.pageCount,
  });

  final String filePath;
  final int pageCount;
}

/// Loads all pages from a PDF or image file as rasterized page images.
typedef DocumentPageRenderer = Future<List<RenderedPageImage>> Function(
  String filePath,
);

/// Loads pages from a PDF or image file capped at [maxWidth] pixels.
typedef SizedDocumentPageRenderer = Future<List<RenderedPageImage>> Function(
  String filePath,
  double maxWidth,
);

/// Builds a PDF file from an ordered list of page images and writes it to [outputPath].
typedef PdfPagesAssembler = Future<void> Function(
  List<RenderedPageImage> pages,
  String outputPath,
);

/// Manages post-scan page operations: single-page replacement in place,
/// loading preview pages for editing, rotating, deleting, reordering,
/// appending new scans/photos, and atomically rebuilding the PDF.
class PdfPageService {
  PdfPageService({
    DocumentPageRenderer? pageRenderer,
    SizedDocumentPageRenderer? sizedPageRenderer,
    PdfPagesAssembler? pdfAssembler,
  })  : _pageRenderer = pageRenderer,
        _sizedPageRenderer = sizedPageRenderer ??
            (pageRenderer != null
                ? ((path, _) => pageRenderer(path))
                : _defaultRenderAllPages),
        _pdfAssembler = pdfAssembler ?? _defaultAssemblePdf;

  final DocumentPageRenderer? _pageRenderer;
  final SizedDocumentPageRenderer _sizedPageRenderer;
  final PdfPagesAssembler _pdfAssembler;

  /// Target max pixel width when rasterizing full-res PDF pages (~220 DPI on A4).
  static const double maxRenderWidth = 1800.0;

  /// Target max pixel width for editor preview thumbnails (keeps RAM low).
  static const double previewRenderWidth = 640.0;

  static int _idCounter = 0;

  static String _nextPageId() {
    _idCounter++;
    return 'pg_${DateTime.now().microsecondsSinceEpoch}_$_idCounter';
  }

  /// Loads preview-resolution [EditablePage] entries from a PDF or image file.
  Future<List<EditablePage>> loadEditablePages(
    String filePath, {
    bool isNew = false,
    bool isReplacement = false,
    double previewWidth = previewRenderWidth,
  }) async {
    final file = File(filePath);
    if (!await file.exists()) {
      throw FileSystemException('Document not found', filePath);
    }

    final rendered = await _sizedPageRenderer(filePath, previewWidth);
    if (rendered.isEmpty) {
      throw StateError('No readable pages found in $filePath');
    }

    return [
      for (var i = 0; i < rendered.length; i++)
        EditablePage(
          id: _nextPageId(),
          previewBytes: rendered[i].bytes,
          sourceFilePath: filePath,
          sourcePageIndex: i,
          width: rendered[i].width,
          height: rendered[i].height,
          quarterTurns: rendered[i].quarterTurns,
          isNew: isNew,
          isReplacement: isReplacement,
        ),
    ];
  }

  /// Applies the full ordered [pages] edit list (order, deletions, additions,
  /// replacements, and rotations) into a brand-new PDF written atomically via
  /// a `.tmp` file before renaming.
  Future<PageReplaceResult> applyPageEdits({
    required List<EditablePage> pages,
    required String outputDirectory,
    double renderWidth = maxRenderWidth,
  }) async {
    if (pages.isEmpty) {
      throw ArgumentError.value(pages, 'pages', 'Must keep at least 1 page');
    }

    final outDir = Directory(outputDirectory);
    if (!await outDir.exists()) {
      await outDir.create(recursive: true);
    }

    // Lazily load high-resolution pages per unique source file (keeps memory bounded).
    final cache = <String, List<RenderedPageImage>>{};
    final assembledPages = <RenderedPageImage>[];

    for (final entry in pages) {
      var sourceList = cache[entry.sourceFilePath];
      if (sourceList == null) {
        final file = File(entry.sourceFilePath);
        if (!await file.exists()) {
          throw FileSystemException(
            'Source page file missing',
            entry.sourceFilePath,
          );
        }
        sourceList = _pageRenderer != null
            ? await _pageRenderer(entry.sourceFilePath)
            : await _sizedPageRenderer(entry.sourceFilePath, renderWidth);
        if (sourceList.isEmpty) {
          throw StateError(
            'No readable pages found in ${entry.sourceFilePath}',
          );
        }
        cache[entry.sourceFilePath] = sourceList;
      }

      if (entry.sourcePageIndex < 0 ||
          entry.sourcePageIndex >= sourceList.length) {
        throw RangeError.range(
          entry.sourcePageIndex,
          0,
          sourceList.length - 1,
          'sourcePageIndex',
        );
      }

      final base = sourceList[entry.sourcePageIndex];
      assembledPages.add(
        RenderedPageImage(
          bytes: base.bytes,
          width: base.width,
          height: base.height,
          quarterTurns: entry.normalizedTurns,
        ),
      );
    }

    final timestamp = DateTime.now().microsecondsSinceEpoch;
    final destPath = p.join(outputDirectory, 'scan_$timestamp.pdf');
    return _writePdfAtomically(assembledPages, destPath);
  }

  /// Replaces the 0-based [pageIndex] inside [sourcePath] with the content
  /// of [replacementPath], returning a new saved file path and updated page count.
  ///
  /// The original file at [sourcePath] is never modified in place; callers
  /// should persist the new path first and then delete the old file.
  Future<PageReplaceResult> replacePage({
    required String sourcePath,
    required int pageIndex,
    required String replacementPath,
    String? outputDirectory,
  }) async {
    final sourceFile = File(sourcePath);
    if (!await sourceFile.exists()) {
      throw FileSystemException('Source document not found', sourcePath);
    }

    final replacementFile = File(replacementPath);
    if (!await replacementFile.exists()) {
      throw FileSystemException('Replacement scan not found', replacementPath);
    }

    final outDir = outputDirectory ?? p.dirname(sourcePath);
    final dir = Directory(outDir);
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }

    final sourceIsPdf = _isPdfPath(sourcePath);
    final replacementIsPdf = _isPdfPath(replacementPath);
    final timestamp = DateTime.now().microsecondsSinceEpoch;

    // Fast path: replacing a single image document with another image file.
    if (!sourceIsPdf && !replacementIsPdf) {
      if (pageIndex != 0) {
        throw RangeError.range(pageIndex, 0, 0, 'pageIndex');
      }
      final ext = p.extension(replacementPath).isNotEmpty
          ? p.extension(replacementPath)
          : '.jpg';
      final destPath = p.join(outDir, 'scan_$timestamp$ext');
      await replacementFile.copy(destPath);
      return PageReplaceResult(filePath: destPath, pageCount: 1);
    }

    // Fast path: replacing a single image document with a PDF scan.
    if (!sourceIsPdf && replacementIsPdf) {
      if (pageIndex != 0) {
        throw RangeError.range(pageIndex, 0, 0, 'pageIndex');
      }
      final destPath = p.join(outDir, 'scan_$timestamp.pdf');
      await replacementFile.copy(destPath);
      final pages = _pageRenderer != null
          ? await _pageRenderer(destPath)
          : await _sizedPageRenderer(destPath, maxRenderWidth);
      return PageReplaceResult(
        filePath: destPath,
        pageCount: pages.isEmpty ? 1 : pages.length,
      );
    }

    // Standard path: replace page inside a PDF while preserving exact order.
    final originalPages = _pageRenderer != null
        ? await _pageRenderer(sourcePath)
        : await _sizedPageRenderer(sourcePath, maxRenderWidth);
    if (originalPages.isEmpty) {
      throw StateError('Source PDF has no readable pages: $sourcePath');
    }
    if (pageIndex < 0 || pageIndex >= originalPages.length) {
      throw RangeError.range(
        pageIndex,
        0,
        originalPages.length - 1,
        'pageIndex',
      );
    }

    final replacementPages = _pageRenderer != null
        ? await _pageRenderer(replacementPath)
        : await _sizedPageRenderer(replacementPath, maxRenderWidth);
    if (replacementPages.isEmpty) {
      throw StateError(
        'Replacement scan has no readable pages: $replacementPath',
      );
    }

    final updatedPages = <RenderedPageImage>[
      ...originalPages.sublist(0, pageIndex),
      ...replacementPages,
      ...originalPages.sublist(pageIndex + 1),
    ];

    final destPath = p.join(outDir, 'scan_$timestamp.pdf');
    return _writePdfAtomically(updatedPages, destPath);
  }

  /// Merges two or more PDF or image documents in the exact order given by
  /// [sourcePaths] into a single new PDF written atomically via `.tmp`.
  Future<PageReplaceResult> mergeDocuments({
    required List<String> sourcePaths,
    required String outputDirectory,
    double renderWidth = maxRenderWidth,
  }) async {
    if (sourcePaths.length < 2) {
      throw ArgumentError.value(
        sourcePaths,
        'sourcePaths',
        'Select at least 2 documents to merge',
      );
    }

    final outDir = Directory(outputDirectory);
    if (!await outDir.exists()) {
      await outDir.create(recursive: true);
    }

    final mergedPages = <RenderedPageImage>[];
    for (final path in sourcePaths) {
      final file = File(path);
      if (!await file.exists()) {
        throw FileSystemException('Document not found for merge', path);
      }
      final pages = _pageRenderer != null
          ? await _pageRenderer(path)
          : await _sizedPageRenderer(path, renderWidth);
      if (pages.isEmpty) {
        throw StateError('No readable pages found in $path');
      }
      mergedPages.addAll(pages);
    }

    final timestamp = DateTime.now().microsecondsSinceEpoch;
    final destPath = p.join(outputDirectory, 'scan_$timestamp.pdf');
    return _writePdfAtomically(mergedPages, destPath);
  }

  Future<PageReplaceResult> _writePdfAtomically(
    List<RenderedPageImage> pages,
    String destPath,
  ) async {
    final tempPath = '$destPath.tmp';
    try {
      await _pdfAssembler(pages, tempPath);
      final tempFile = File(tempPath);
      if (!await tempFile.exists() || await tempFile.length() == 0) {
        throw StateError('Generated PDF is empty');
      }
      await tempFile.rename(destPath);
    } catch (_) {
      final tempFile = File(tempPath);
      if (await tempFile.exists()) {
        await tempFile.delete();
      }
      rethrow;
    }

    return PageReplaceResult(
      filePath: destPath,
      pageCount: pages.length,
    );
  }

  static bool _isPdfPath(String filePath) =>
      filePath.toLowerCase().endsWith('.pdf');

  static Future<List<RenderedPageImage>> _defaultRenderAllPages(
    String filePath,
    double maxWidth,
  ) async {
    if (!_isPdfPath(filePath)) {
      final bytes = await File(filePath).readAsBytes();
      return [
        RenderedPageImage(
          bytes: bytes,
          width: pdf_core.PdfPageFormat.a4.width,
          height: pdf_core.PdfPageFormat.a4.height,
        ),
      ];
    }

    pdfx.PdfDocument? document;
    try {
      document = await pdfx.PdfDocument.openFile(filePath);
      final pages = <RenderedPageImage>[];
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
          if (rendered == null || rendered.bytes.isEmpty) {
            throw StateError('Failed to render page $i of $filePath');
          }
          pages.add(
            RenderedPageImage(
              bytes: rendered.bytes,
              width: safeW,
              height: safeH,
            ),
          );
        } finally {
          await page?.close();
        }
      }
      return pages;
    } finally {
      await document?.close();
    }
  }

  static Future<void> _defaultAssemblePdf(
    List<RenderedPageImage> pages,
    String outputPath,
  ) async {
    final doc = pw.Document();
    for (final page in pages) {
      final image = pw.MemoryImage(page.bytes);
      final rawW =
          page.width > 0 ? page.width : pdf_core.PdfPageFormat.a4.width;
      final rawH =
          page.height > 0 ? page.height : pdf_core.PdfPageFormat.a4.height;
      final turns = ((page.quarterTurns % 4) + 4) % 4;
      final pageFormat = turns.isOdd
          ? pdf_core.PdfPageFormat(rawH, rawW)
          : pdf_core.PdfPageFormat(rawW, rawH);

      final imageBox = pw.SizedBox(
        width: rawW,
        height: rawH,
        child: pw.Image(image, fit: pw.BoxFit.contain),
      );

      final content = turns == 0
          ? imageBox
          : pw.Transform.rotateBox(
              // PDF y-axis points up, so negative angle rotates clockwise.
              angle: -turns * math.pi / 2,
              // Lay out child at its original portrait/landscape dimensions
              // before rotating so it fills 100% of the rotated page.
              unconstrained: true,
              child: imageBox,
            );

      doc.addPage(
        pw.Page(
          pageFormat: pageFormat,
          margin: pw.EdgeInsets.zero,
          build: (_) => pw.Center(child: content),
        ),
      );
    }
    final bytes = await doc.save();
    await File(outputPath).writeAsBytes(bytes, flush: true);
  }
}
