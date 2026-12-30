import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:path/path.dart' as p;
import 'package:provider/provider.dart';
import '../../core/theme.dart';
import '../../models/scan_document.dart';
import '../../providers/library_provider.dart';
import '../../services/pdf_page_service.dart';
import '../../services/signature_service.dart';
import '../../widgets/pressable_scale.dart';

/// Interactive signature drawing pad + exact page-placement stamp editor.
class SignPageScreen extends StatefulWidget {
  const SignPageScreen({
    super.key,
    required this.document,
    this.initialPageIndex = 0,
    this.signatureService,
    this.pdfPageService,
  });

  final ScanDocument document;
  final int initialPageIndex;
  final SignatureService? signatureService;
  final PdfPageService? pdfPageService;

  @override
  State<SignPageScreen> createState() => _SignPageScreenState();
}

class _SignPageScreenState extends State<SignPageScreen> {
  late final SignatureService _signatureService;
  late final PdfPageService _pdfPageService;

  List<EditablePage> _pages = [];
  int _pageIndex = 0;
  bool _isLoading = true;
  bool _isApplying = false;
  String? _loadError;

  Uint8List? _sigBytes;
  double _sigAspect = 2.6;

  // Normalized signature box position on the displayed page (0..1).
  double _relX = 0.50;
  double _relY = 0.76;
  double _relWidth = 0.34;
  bool _includeDate = true;

  @override
  void initState() {
    super.initState();
    _signatureService = widget.signatureService ?? SignatureService();
    _pdfPageService = widget.pdfPageService ?? PdfPageService();
    _pageIndex = widget.initialPageIndex;
    unawaited(_init());
  }

  Future<void> _init() async {
    setState(() {
      _isLoading = true;
      _loadError = null;
    });
    try {
      final results = await Future.wait([
        _pdfPageService.loadEditablePages(
          widget.document.filePath,
          previewWidth: 1080,
        ),
        _signatureService.loadSavedSignature(),
      ]);
      final pages = results[0] as List<EditablePage>;
      final savedSig = results[1] as Uint8List?;
      var aspect = 2.6;
      if (savedSig != null) {
        aspect = await _decodeAspectRatio(savedSig);
      }

      if (!mounted) return;
      setState(() {
        _pages = pages;
        _pageIndex = _pageIndex.clamp(0, math.max(0, pages.length - 1));
        _sigBytes = savedSig;
        _sigAspect = aspect;
        _isLoading = false;
      });

      if (savedSig == null && mounted) {
        // Open drawing pad automatically on first visit.
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && _sigBytes == null) {
            unawaited(_openDrawingPad());
          }
        });
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loadError = e.toString();
        _isLoading = false;
      });
    }
  }

  Future<double> _decodeAspectRatio(Uint8List pngBytes) async {
    final codec = await ui.instantiateImageCodec(pngBytes);
    final frame = await codec.getNextFrame();
    final ratio = frame.image.width / math.max(1, frame.image.height);
    frame.image.dispose();
    codec.dispose();
    return ratio.clamp(0.4, 8.0);
  }

  Future<void> _openDrawingPad() async {
    final drawn = await showModalBottomSheet<Uint8List>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => const _SignaturePadSheet(),
    );
    if (drawn == null || !mounted) return;

    await _signatureService.saveSignature(drawn);
    final aspect = await _decodeAspectRatio(drawn);
    if (!mounted) return;
    setState(() {
      _sigBytes = drawn;
      _sigAspect = aspect;
      _relX = ((1.0 - _relWidth) / 2).clamp(0.0, 1.0);
    });
  }

  Future<void> _applySignature() async {
    if (_sigBytes == null || _isApplying || _pages.isEmpty) return;
    setState(() => _isApplying = true);
    final messenger = ScaffoldMessenger.of(context);
    final library = context.read<LibraryProvider>();

    try {
      final result = await _signatureService.stampSignatureOnPage(
        sourcePath: widget.document.filePath,
        pageIndex: _pageIndex,
        signatureBytes: _sigBytes!,
        signatureAspectRatio: _sigAspect,
        placement: SignaturePlacement(
          relX: _relX,
          relY: _relY,
          relWidth: _relWidth,
          dateLabel: _includeDate
              ? SignatureService.formatDateStamp(DateTime.now())
              : null,
        ),
        outputDirectory: p.dirname(widget.document.filePath),
      );

      await library.replaceDocumentFile(
        widget.document.id,
        newFilePath: result.filePath,
        newPageCount: result.pageCount,
      );

      if (!mounted) return;
      unawaited(HapticFeedback.mediumImpact());
      Navigator.pop(context, _pageIndex);
    } catch (e) {
      if (!mounted) return;
      setState(() => _isApplying = false);
      messenger
        ..clearSnackBars()
        ..showSnackBar(
          SnackBar(
            persist: false,
            content: Text(
              'Couldn’t apply signature: $e',
              style: GoogleFonts.inter(),
            ),
          ),
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Sign Document',
              style: GoogleFonts.spaceGrotesk(
                color: Colors.white,
                fontSize: 19,
                fontWeight: FontWeight.bold,
              ),
            ),
            if (!_isLoading && _pages.isNotEmpty)
              Text(
                _pages.length > 1
                    ? 'Page ${_pageIndex + 1} of ${_pages.length} • drag to place'
                    : 'Drag signature to position',
                style: monoMetaStyle(fontSize: 11),
              ),
          ],
        ),
        actions: [
          if (_sigBytes != null)
            TextButton.icon(
              onPressed: _isApplying ? null : _openDrawingPad,
              icon: const Icon(Icons.edit_rounded, size: 17, color: appAccent),
              label: Text(
                'Redraw',
                style: GoogleFonts.spaceGrotesk(
                  color: appAccent,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
        ],
      ),
      body: _buildBody(),
      bottomNavigationBar: _isLoading || _loadError != null
          ? null
          : _buildBottomBar(),
    );
  }

  Widget _buildBody() {
    if (_isLoading) {
      return const Center(
        child: CircularProgressIndicator(color: appAccent),
      );
    }
    if (_loadError != null || _pages.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(
            _loadError ?? 'No pages available to sign.',
            textAlign: TextAlign.center,
            style: GoogleFonts.inter(color: appTextMuted),
          ),
        ),
      );
    }

    final page = _pages[_pageIndex];
    final pageAspect = (page.width > 0 && page.height > 0)
        ? page.width / page.height
        : 595 / 842;

    return Column(
      children: [
        if (_pages.length > 1)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                IconButton(
                  onPressed: _pageIndex > 0 && !_isApplying
                      ? () => setState(() => _pageIndex--)
                      : null,
                  icon: const Icon(Icons.chevron_left_rounded),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 5,
                  ),
                  decoration: BoxDecoration(
                    color: appSurface,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: appLine),
                  ),
                  child: Text(
                    'Page ${_pageIndex + 1} / ${_pages.length}',
                    style: monoMetaStyle(
                      fontSize: 12,
                      color: Colors.white,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                IconButton(
                  onPressed: _pageIndex < _pages.length - 1 && !_isApplying
                      ? () => setState(() => _pageIndex++)
                      : null,
                  icon: const Icon(Icons.chevron_right_rounded),
                ),
              ],
            ),
          ),
        Expanded(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(18, 6, 18, 12),
            child: Center(
              child: AspectRatio(
                aspectRatio: pageAspect,
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final pageW = constraints.maxWidth;
                    final pageH = constraints.maxHeight;
                    final sigW = (_relWidth.clamp(0.08, 0.85)) * pageW;
                    final sigH = sigW / _sigAspect;
                    final maxLeft = math.max(0.0, pageW - sigW);
                    final maxTop = math.max(0.0, pageH - sigH);
                    final left = (_relX * pageW).clamp(0.0, maxLeft);
                    final top = (_relY * pageH).clamp(0.0, maxTop);

                    return Container(
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(8),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withValues(alpha: 0.45),
                            blurRadius: 16,
                            offset: const Offset(0, 6),
                          ),
                        ],
                      ),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(8),
                        child: Stack(
                          children: [
                            Positioned.fill(
                              child: Image.memory(
                                page.previewBytes,
                                fit: BoxFit.contain,
                              ),
                            ),
                            if (_sigBytes != null)
                              Positioned(
                                left: left,
                                top: top,
                                child: GestureDetector(
                                  onPanUpdate: (details) {
                                    setState(() {
                                      final nx =
                                          (left + details.delta.dx) / pageW;
                                      final ny =
                                          (top + details.delta.dy) / pageH;
                                      _relX = nx.clamp(
                                        0.0,
                                        math.max(0.0, 1.0 - _relWidth),
                                      );
                                      _relY = ny.clamp(
                                        0.0,
                                        math.max(0.0, 1.0 - (sigH / pageH)),
                                      );
                                    });
                                  },
                                  child: Stack(
                                    clipBehavior: Clip.none,
                                    children: [
                                      Container(
                                        padding: const EdgeInsets.all(2),
                                        decoration: BoxDecoration(
                                          border: Border.all(
                                            color: appAccent,
                                            width: 1.5,
                                          ),
                                          borderRadius:
                                              BorderRadius.circular(4),
                                          color: appAccent.withValues(
                                            alpha: 0.06,
                                          ),
                                        ),
                                        child: Column(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            Image.memory(
                                              _sigBytes!,
                                              width: sigW,
                                              height: sigH,
                                              fit: BoxFit.contain,
                                            ),
                                            if (_includeDate)
                                              Text(
                                                SignatureService
                                                    .formatDateStamp(
                                                  DateTime.now(),
                                                ),
                                                style: TextStyle(
                                                  fontSize: (pageW * 0.020)
                                                      .clamp(8.0, 13.0),
                                                  color: Colors.black87,
                                                  fontWeight: FontWeight.w500,
                                                ),
                                              ),
                                          ],
                                        ),
                                      ),
                                      // Corner resize handle
                                      Positioned(
                                        right: -10,
                                        bottom: -10,
                                        child: GestureDetector(
                                          onPanUpdate: (details) {
                                            setState(() {
                                              _relWidth = (_relWidth +
                                                      details.delta.dx / pageW)
                                                  .clamp(0.14, 0.78);
                                            });
                                          },
                                          child: Container(
                                            width: 22,
                                            height: 22,
                                            decoration: const BoxDecoration(
                                              color: appAccent,
                                              shape: BoxShape.circle,
                                            ),
                                            child: const Icon(
                                              Icons.open_in_full_rounded,
                                              size: 12,
                                              color: Colors.black,
                                            ),
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildBottomBar() {
    final dateStamp = SignatureService.formatDateStamp(DateTime.now());
    return Container(
      decoration: const BoxDecoration(
        color: appSurface,
        border: Border(top: BorderSide(color: appLine)),
      ),
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (_sigBytes != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Row(
                    children: [
                      FilterChip(
                        selected: _includeDate,
                        onSelected: (v) => setState(() => _includeDate = v),
                        label: Text(
                          'Date: $dateStamp',
                          style: monoMetaStyle(
                            fontSize: 11,
                            color: _includeDate ? Colors.black : Colors.white,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        selectedColor: appAccent,
                        checkmarkColor: Colors.black,
                        backgroundColor: appSurfaceElevated,
                        side: BorderSide(
                          color: _includeDate ? appAccent : appLine,
                        ),
                      ),
                      const Spacer(),
                      IconButton(
                        tooltip: 'Smaller',
                        onPressed: () => setState(
                          () => _relWidth = (_relWidth - 0.05).clamp(0.14, 0.78),
                        ),
                        icon: const Icon(
                          Icons.remove_circle_outline_rounded,
                          color: Colors.white70,
                        ),
                      ),
                      Text(
                        '${(_relWidth * 100).round()}%',
                        style: monoMetaStyle(fontSize: 11.5, color: Colors.white),
                      ),
                      IconButton(
                        tooltip: 'Larger',
                        onPressed: () => setState(
                          () => _relWidth = (_relWidth + 0.05).clamp(0.14, 0.78),
                        ),
                        icon: const Icon(
                          Icons.add_circle_outline_rounded,
                          color: Colors.white70,
                        ),
                      ),
                    ],
                  ),
                ),
              SizedBox(
                width: double.infinity,
                child: PressableScale(
                  pressedScale: 0.97,
                  haptic: true,
                  child: ElevatedButton.icon(
                    onPressed: _isApplying
                        ? null
                        : (_sigBytes == null
                            ? _openDrawingPad
                            : _applySignature),
                    icon: _isApplying
                        ? const SizedBox(
                            width: 17,
                            height: 17,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.black,
                            ),
                          )
                        : Icon(
                            _sigBytes == null
                                ? Icons.draw_rounded
                                : Icons.check_rounded,
                            color: Colors.black,
                            size: 20,
                          ),
                    label: Text(
                      _isApplying
                          ? 'Stamping signature...'
                          : (_sigBytes == null
                              ? 'Draw Signature'
                              : 'Apply Signature'),
                      style: GoogleFonts.spaceGrotesk(
                        color: Colors.black,
                        fontWeight: FontWeight.bold,
                        fontSize: 15,
                      ),
                    ),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: appAccent,
                      elevation: 0,
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(13),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SignaturePadSheet extends StatefulWidget {
  const _SignaturePadSheet();

  @override
  State<_SignaturePadSheet> createState() => _SignaturePadSheetState();
}

class _SignaturePadSheetState extends State<_SignaturePadSheet> {
  static const List<Color> _inkOptions = [
    Color(0xFF111827), // Obsidian black
    Color(0xFF1D4ED8), // Legal royal blue
    Color(0xFFB91C1C), // Crimson
  ];

  final List<List<Offset>> _strokes = [];
  List<Offset>? _currentStroke;
  Color _inkColor = _inkOptions[0];
  bool _saving = false;

  Future<void> _save() async {
    if (_strokes.isEmpty || _saving) return;
    setState(() => _saving = true);
    final png = await SignatureService.renderStrokesToPng(
      strokes: _strokes,
      inkColor: _inkColor,
    );
    if (!mounted) return;
    Navigator.pop(context, png);
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(
        color: appSurface,
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
        border: Border(top: BorderSide(color: appLine)),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 10, 20, 18),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 38,
                height: 4,
                decoration: BoxDecoration(
                  color: appLineStrong,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  const Icon(Icons.draw_rounded, color: appAccent, size: 21),
                  const SizedBox(width: 9),
                  Expanded(
                    child: Text(
                      'Draw Your Signature',
                      style: GoogleFonts.spaceGrotesk(
                        color: Colors.white,
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                  for (final color in _inkOptions)
                    Padding(
                      padding: const EdgeInsets.only(left: 8),
                      child: GestureDetector(
                        onTap: () => setState(() => _inkColor = color),
                        child: Container(
                          width: 24,
                          height: 24,
                          decoration: BoxDecoration(
                            color: color,
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: _inkColor == color
                                  ? appAccent
                                  : Colors.white38,
                              width: _inkColor == color ? 2.5 : 1.0,
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 14),
              Container(
                height: 210,
                width: double.infinity,
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: appLineStrong),
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(14),
                  child: Stack(
                    children: [
                      // Subtle baseline guide
                      Positioned(
                        left: 24,
                        right: 24,
                        bottom: 48,
                        child: Container(
                          height: 1,
                          color: Colors.black12,
                        ),
                      ),
                      if (_strokes.isEmpty)
                        Center(
                          child: Text(
                            'Sign above the line',
                            style: GoogleFonts.inter(
                              color: Colors.black26,
                              fontSize: 15,
                            ),
                          ),
                        ),
                      GestureDetector(
                        onPanStart: (details) {
                          setState(() {
                            _currentStroke = [details.localPosition];
                            _strokes.add(_currentStroke!);
                          });
                        },
                        onPanUpdate: (details) {
                          setState(() {
                            _currentStroke?.add(details.localPosition);
                          });
                        },
                        onPanEnd: (_) => _currentStroke = null,
                        child: CustomPaint(
                          size: Size.infinite,
                          painter: _SignatureCanvasPainter(
                            strokes: _strokes,
                            inkColor: _inkColor,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  TextButton.icon(
                    onPressed: _strokes.isEmpty
                        ? null
                        : () => setState(() => _strokes.removeLast()),
                    icon: const Icon(Icons.undo_rounded, size: 18),
                    label: const Text('Undo'),
                  ),
                  TextButton.icon(
                    onPressed: _strokes.isEmpty
                        ? null
                        : () => setState(_strokes.clear),
                    icon: const Icon(Icons.clear_rounded, size: 18),
                    label: const Text('Clear'),
                  ),
                  const Spacer(),
                  ElevatedButton.icon(
                    onPressed: _strokes.isEmpty || _saving ? null : _save,
                    icon: _saving
                        ? const SizedBox(
                            width: 15,
                            height: 15,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.black,
                            ),
                          )
                        : const Icon(
                            Icons.check_rounded,
                            color: Colors.black,
                            size: 18,
                          ),
                    label: Text(
                      'Use Signature',
                      style: GoogleFonts.spaceGrotesk(
                        color: Colors.black,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: appAccent,
                      elevation: 0,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 18,
                        vertical: 12,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(11),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SignatureCanvasPainter extends CustomPainter {
  _SignatureCanvasPainter({
    required this.strokes,
    required this.inkColor,
  });

  final List<List<Offset>> strokes;
  final Color inkColor;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = inkColor
      ..strokeWidth = 3.8
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..style = PaintingStyle.stroke
      ..isAntiAlias = true;

    for (final stroke in strokes) {
      if (stroke.isEmpty) continue;
      if (stroke.length == 1) {
        canvas.drawCircle(stroke.first, 2.0, paint..style = PaintingStyle.fill);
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
  }

  @override
  bool shouldRepaint(covariant _SignatureCanvasPainter oldDelegate) => true;
}
