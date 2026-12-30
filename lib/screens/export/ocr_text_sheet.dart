import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart';
import '../../core/theme.dart';
import '../../models/scan_document.dart';
import '../../providers/library_provider.dart';
import '../../services/ocr_service.dart';
import '../../widgets/pressable_scale.dart';

/// Shows a document's extracted OCR text with selection, copy, share, and
/// on-demand multi-page OCR re-extraction.
class OcrTextSheet extends StatefulWidget {
  const OcrTextSheet({
    super.key,
    required this.document,
    this.ocrService,
  });

  final ScanDocument document;
  final OcrService? ocrService;

  static Future<void> show(
    BuildContext context,
    ScanDocument document, {
    OcrService? ocrService,
  }) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => OcrTextSheet(
        document: document,
        ocrService: ocrService,
      ),
    );
  }

  @override
  State<OcrTextSheet> createState() => _OcrTextSheetState();
}

class _OcrTextSheetState extends State<OcrTextSheet> {
  late final OcrService _ocrService;
  late String _text;
  bool _isRunning = false;
  int _progressPage = 0;
  int _progressTotal = 0;
  String? _error;

  @override
  void initState() {
    super.initState();
    _ocrService = widget.ocrService ?? OcrService();
    _text = (widget.document.extractedText ?? '').trim();
  }

  Future<void> _runOcr() async {
    if (_isRunning) return;
    final library = context.read<LibraryProvider>();
    final messenger = ScaffoldMessenger.of(context);
    setState(() {
      _isRunning = true;
      _error = null;
      _progressPage = 0;
      _progressTotal = widget.document.pageCount;
    });

    try {
      final extracted = await _ocrService.extractFullText(
        widget.document.filePath,
        onProgress: (current, total) {
          if (mounted) {
            setState(() {
              _progressPage = current;
              _progressTotal = total;
            });
          }
        },
      );

      await library.updateExtractedText(widget.document.id, extracted);
      if (!mounted) return;
      unawaited(HapticFeedback.selectionClick());
      setState(() {
        _text = extracted;
        _isRunning = false;
      });
      if (extracted.isEmpty) {
        messenger
          ..clearSnackBars()
          ..showSnackBar(
            SnackBar(
              persist: false,
              content: Text(
                'No readable text detected in this scan.',
                style: GoogleFonts.inter(color: Colors.white),
              ),
            ),
          );
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isRunning = false;
        _error = e.toString();
      });
    }
  }

  Future<void> _copyAll() async {
    if (_text.isEmpty) return;
    await Clipboard.setData(ClipboardData(text: _text));
    unawaited(HapticFeedback.mediumImpact());
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(
        SnackBar(
          persist: false,
          duration: const Duration(seconds: 2),
          backgroundColor: appAccent,
          content: Text(
            'Copied ${OcrService.countWords(_text)} words to clipboard.',
            style: GoogleFonts.inter(
              color: Colors.black,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      );
  }

  Future<void> _shareText() async {
    if (_text.isEmpty) return;
    await SharePlus.instance.share(
      ShareParams(
        text: _text,
        subject: widget.document.name,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final words = OcrService.countWords(_text);
    final chars = _text.length;

    return DraggableScrollableSheet(
      initialChildSize: 0.68,
      minChildSize: 0.42,
      maxChildSize: 0.92,
      expand: false,
      builder: (context, scrollController) {
        return Container(
          decoration: const BoxDecoration(
            color: appSurface,
            borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
            border: Border(top: BorderSide(color: appLine)),
          ),
          child: SafeArea(
            top: false,
            child: Column(
              children: [
                const SizedBox(height: 10),
                Container(
                  width: 38,
                  height: 4,
                  decoration: BoxDecoration(
                    color: appLineStrong,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 14, 12, 10),
                  child: Row(
                    children: [
                      const Icon(
                        Icons.text_snippet_rounded,
                        color: appAccent,
                        size: 22,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Extracted Text',
                              style: GoogleFonts.spaceGrotesk(
                                color: Colors.white,
                                fontSize: 19,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            Text(
                              _text.isEmpty
                                  ? 'No text extracted yet'
                                  : '$words word${words == 1 ? '' : 's'} • $chars chars',
                              style: monoMetaStyle(
                                fontSize: 11.5,
                                color: appTextMuted,
                              ),
                            ),
                          ],
                        ),
                      ),
                      IconButton(
                        tooltip: 'Re-run OCR',
                        onPressed: _isRunning ? null : _runOcr,
                        icon: _isRunning
                            ? const SizedBox(
                                width: 18,
                                height: 18,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: appAccent,
                                ),
                              )
                            : const Icon(
                                Icons.refresh_rounded,
                                color: Colors.white70,
                              ),
                      ),
                    ],
                  ),
                ),
                const Divider(color: appLine, height: 1),
                Expanded(
                  child: _buildBody(scrollController),
                ),
                if (_text.isNotEmpty && !_isRunning)
                  Container(
                    padding: const EdgeInsets.fromLTRB(20, 12, 20, 14),
                    decoration: const BoxDecoration(
                      color: appSurface,
                      border: Border(top: BorderSide(color: appLine)),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: PressableScale(
                            pressedScale: 0.96,
                            haptic: true,
                            child: OutlinedButton.icon(
                              onPressed: _shareText,
                              icon: const Icon(
                                Icons.share_rounded,
                                color: Colors.white,
                                size: 18,
                              ),
                              label: Text(
                                'Share Text',
                                style: GoogleFonts.spaceGrotesk(
                                  color: Colors.white,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                              style: OutlinedButton.styleFrom(
                                side: const BorderSide(color: appLineStrong),
                                backgroundColor: appSurfaceElevated,
                                padding:
                                    const EdgeInsets.symmetric(vertical: 13),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(12),
                                ),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: PressableScale(
                            pressedScale: 0.96,
                            haptic: true,
                            child: ElevatedButton.icon(
                              onPressed: _copyAll,
                              icon: const Icon(
                                Icons.copy_rounded,
                                color: Colors.black,
                                size: 18,
                              ),
                              label: Text(
                                'Copy All',
                                style: GoogleFonts.spaceGrotesk(
                                  color: Colors.black,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                              style: ElevatedButton.styleFrom(
                                backgroundColor: appAccent,
                                elevation: 0,
                                padding:
                                    const EdgeInsets.symmetric(vertical: 13),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(12),
                                ),
                              ),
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
      },
    );
  }

  Widget _buildBody(ScrollController scrollController) {
    if (_isRunning) {
      final total = _progressTotal > 0 ? _progressTotal : 1;
      final value =
          _progressPage > 0 ? (_progressPage / total).clamp(0.0, 1.0) : null;
      return Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(
                Icons.document_scanner_rounded,
                color: appAccent,
                size: 38,
              ),
              const SizedBox(height: 16),
              Text(
                _progressPage > 0 && total > 1
                    ? 'Reading page $_progressPage of $total...'
                    : 'Reading text with on-device OCR...',
                textAlign: TextAlign.center,
                style: GoogleFonts.spaceGrotesk(
                  color: Colors.white,
                  fontSize: 16,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 14),
              ClipRRect(
                borderRadius: BorderRadius.circular(6),
                child: LinearProgressIndicator(
                  value: value,
                  minHeight: 6,
                  backgroundColor: appSurfaceElevated,
                  color: appAccent,
                ),
              ),
            ],
          ),
        ),
      );
    }

    if (_error != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(
                Icons.error_outline_rounded,
                color: Colors.redAccent,
                size: 40,
              ),
              const SizedBox(height: 12),
              Text(
                'Couldn’t extract text',
                style: GoogleFonts.spaceGrotesk(
                  color: Colors.white,
                  fontSize: 17,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                _error!,
                textAlign: TextAlign.center,
                style: GoogleFonts.inter(color: appTextMuted, fontSize: 12.5),
              ),
              const SizedBox(height: 14),
              OutlinedButton.icon(
                onPressed: _runOcr,
                icon: const Icon(Icons.refresh_rounded, color: appAccent),
                label: Text(
                  'Try Again',
                  style: GoogleFonts.spaceGrotesk(color: Colors.white),
                ),
              ),
            ],
          ),
        ),
      );
    }

    if (_text.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: appBackground,
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(color: appLine),
                ),
                child: const Icon(
                  Icons.text_fields_rounded,
                  color: appAccent,
                  size: 36,
                ),
              ),
              const SizedBox(height: 16),
              Text(
                'No OCR text saved yet',
                style: GoogleFonts.spaceGrotesk(
                  color: Colors.white,
                  fontSize: 17,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                'Run offline on-device OCR across every page to copy, share, and search text.',
                textAlign: TextAlign.center,
                style: GoogleFonts.inter(
                  color: appTextMuted,
                  fontSize: 13,
                  height: 1.45,
                ),
              ),
              const SizedBox(height: 18),
              ElevatedButton.icon(
                onPressed: _runOcr,
                icon: const Icon(
                  Icons.document_scanner_rounded,
                  color: Colors.black,
                  size: 18,
                ),
                label: Text(
                  'Extract Text (OCR)',
                  style: GoogleFonts.spaceGrotesk(
                    color: Colors.black,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                style: ElevatedButton.styleFrom(
                  backgroundColor: appAccent,
                  elevation: 0,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 20,
                    vertical: 13,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    }

    return ListView(
      controller: scrollController,
      padding: const EdgeInsets.all(18),
      children: [
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: appBackground,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: appLine),
          ),
          child: SelectableText(
            _text,
            style: GoogleFonts.inter(
              color: Colors.white.withValues(alpha: 0.92),
              fontSize: 14.5,
              height: 1.58,
            ),
          ),
        ),
      ],
    );
  }
}
