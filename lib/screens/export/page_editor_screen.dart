import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path/path.dart' as p;
import 'package:provider/provider.dart';
import '../../core/responsive.dart';
import '../../core/theme.dart';
import '../../models/scan_document.dart';
import '../../providers/library_provider.dart';
import '../../services/pdf_page_service.dart';
import '../../services/scanner_service.dart';
import '../../widgets/biometric_wrapper.dart';
import '../../widgets/pressable_scale.dart';

/// Full post-scan page editor: drag-and-drop reorder, rotate L/R, delete with
/// Undo, rescan any individual page in place, and append scanned pages or photos.
class PageEditorScreen extends StatefulWidget {
  final ScanDocument document;
  final ScannerService? scannerService;
  final PdfPageService? pdfPageService;

  const PageEditorScreen({
    super.key,
    required this.document,
    this.scannerService,
    this.pdfPageService,
  });

  @override
  State<PageEditorScreen> createState() => _PageEditorScreenState();
}

class _PageEditorScreenState extends State<PageEditorScreen> {
  static const int _maxUndoDepth = 25;

  late final ScannerService _scannerService;
  late final PdfPageService _pdfPageService;
  final ImagePicker _imagePicker = ImagePicker();

  List<EditablePage> _pages = [];
  final List<List<EditablePage>> _undoStack = [];
  final Set<String> _tempFiles = {};

  bool _isLoading = true;
  bool _isBusy = false;
  bool _isSaving = false;
  bool _isDirty = false;
  String? _loadError;
  int? _draggingIndex;
  int? _hoverTargetIndex;
  int? _busyPageIndex;

  @override
  void initState() {
    super.initState();
    _scannerService = widget.scannerService ?? ScannerService();
    _pdfPageService = widget.pdfPageService ?? PdfPageService();
    _loadPages();
  }

  @override
  void dispose() {
    _cleanupTempFiles();
    super.dispose();
  }

  void _cleanupTempFiles() {
    for (final path in _tempFiles) {
      try {
        final file = File(path);
        if (file.existsSync()) {
          file.deleteSync();
        }
      } catch (_) {
        // Best-effort cleanup of temp scan/photo files.
      }
    }
    _tempFiles.clear();
  }

  Future<void> _loadPages() async {
    setState(() {
      _isLoading = true;
      _loadError = null;
    });
    try {
      final loaded =
          await _pdfPageService.loadEditablePages(widget.document.filePath);
      if (!mounted) return;
      setState(() {
        _pages = loaded;
        _isLoading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loadError = e.toString();
        _isLoading = false;
      });
    }
  }

  void _pushUndoSnapshot() {
    _undoStack.add(List<EditablePage>.from(_pages));
    if (_undoStack.length > _maxUndoDepth) {
      _undoStack.removeAt(0);
    }
  }

  void _undoLastEdit() {
    if (_undoStack.isEmpty || _isBusy || _isSaving) return;
    HapticFeedback.selectionClick();
    setState(() {
      _pages = _undoStack.removeLast();
      _isDirty = _undoStack.isNotEmpty;
    });
  }

  void _rotatePage(int index, int deltaTurns) {
    if (_isBusy || _isSaving || index < 0 || index >= _pages.length) return;
    HapticFeedback.selectionClick();
    _pushUndoSnapshot();
    setState(() {
      final page = _pages[index];
      _pages[index] = page.copyWith(
        quarterTurns: (page.quarterTurns + deltaTurns) % 4,
      );
      _isDirty = true;
    });
  }

  void _movePage(int fromIndex, int toIndex) {
    if (fromIndex == toIndex ||
        fromIndex < 0 ||
        toIndex < 0 ||
        fromIndex >= _pages.length ||
        toIndex >= _pages.length) {
      return;
    }
    HapticFeedback.mediumImpact();
    _pushUndoSnapshot();
    setState(() {
      final item = _pages.removeAt(fromIndex);
      _pages.insert(toIndex, item);
      _isDirty = true;
    });
  }

  void _deletePage(int index) {
    if (_isBusy || _isSaving || index < 0 || index >= _pages.length) return;
    if (_pages.length <= 1) {
      ScaffoldMessenger.of(context)
        ..clearSnackBars()
        ..showSnackBar(
          SnackBar(
            persist: false,
            content: Text(
              'A document needs at least 1 page.',
              style: GoogleFonts.inter(color: Colors.white),
            ),
          ),
        );
      return;
    }
    HapticFeedback.lightImpact();
    _pushUndoSnapshot();
    setState(() {
      _pages.removeAt(index);
      _isDirty = true;
    });

    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(
        SnackBar(
          persist: false,
          duration: const Duration(seconds: 4),
          content: Text(
            'Removed page ${index + 1}',
            style: GoogleFonts.inter(color: Colors.white),
          ),
          action: SnackBarAction(
            label: 'UNDO',
            textColor: appAccent,
            onPressed: _undoLastEdit,
          ),
        ),
      );
  }

  Future<void> _rescanPage(int index) async {
    if (_isBusy || _isSaving || index < 0 || index >= _pages.length) return;
    setState(() {
      _isBusy = true;
      _busyPageIndex = index;
    });
    final messenger = ScaffoldMessenger.of(context);
    try {
      final outcome = await BiometricWrapper.runWithAuthBypass(
        () => _scannerService.scanWithDetails(maxPages: 1),
      );
      if (outcome == null || !mounted) return;

      final scanPath = outcome.document.filePath;
      _tempFiles.add(scanPath);

      final replacementPages = await _pdfPageService.loadEditablePages(
        scanPath,
        isReplacement: true,
      );
      if (!mounted) return;

      _pushUndoSnapshot();
      setState(() {
        _pages.removeAt(index);
        _pages.insertAll(index, replacementPages);
        _isDirty = true;
      });
      unawaited(HapticFeedback.selectionClick());
    } catch (e) {
      if (mounted) {
        messenger.clearSnackBars();
        messenger.showSnackBar(
          SnackBar(
            persist: false,
            content: Text(
              'Could not rescan page ${index + 1}: $e',
              style: GoogleFonts.inter(),
            ),
          ),
        );
      }
    } finally {
      if (mounted) {
        setState(() {
          _isBusy = false;
          _busyPageIndex = null;
        });
      }
    }
  }

  Future<void> _appendScannedPages() async {
    if (_isBusy || _isSaving) return;
    setState(() => _isBusy = true);
    final messenger = ScaffoldMessenger.of(context);
    try {
      final outcome = await BiometricWrapper.runWithAuthBypass(
        () => _scannerService.scanWithDetails(maxPages: 50),
      );
      if (outcome == null || !mounted) return;

      final scanPath = outcome.document.filePath;
      _tempFiles.add(scanPath);

      final newPages = await _pdfPageService.loadEditablePages(
        scanPath,
        isNew: true,
      );
      if (!mounted) return;

      _pushUndoSnapshot();
      setState(() {
        _pages.addAll(newPages);
        _isDirty = true;
      });
      unawaited(HapticFeedback.mediumImpact());
      messenger.clearSnackBars();
      messenger.showSnackBar(
        SnackBar(
          persist: false,
          content: Text(
            'Added ${newPages.length} page${newPages.length == 1 ? '' : 's'} — tap Save to apply.',
            style: GoogleFonts.inter(color: Colors.black),
          ),
          backgroundColor: appAccent,
        ),
      );
    } catch (e) {
      if (mounted) {
        messenger.clearSnackBars();
        messenger.showSnackBar(
          SnackBar(
            persist: false,
            content: Text(
              'Could not scan additional pages: $e',
              style: GoogleFonts.inter(),
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _isBusy = false);
    }
  }

  Future<void> _appendFromGallery() async {
    if (_isBusy || _isSaving) return;
    setState(() => _isBusy = true);
    final messenger = ScaffoldMessenger.of(context);
    try {
      final picked = await BiometricWrapper.runWithAuthBypass(
        () => _imagePicker.pickMultiImage(imageQuality: 92),
      );
      if (picked.isEmpty || !mounted) return;

      final newPages = <EditablePage>[];
      for (final xFile in picked) {
        final loaded = await _pdfPageService.loadEditablePages(
          xFile.path,
          isNew: true,
        );
        newPages.addAll(loaded);
      }
      if (!mounted || newPages.isEmpty) return;

      _pushUndoSnapshot();
      setState(() {
        _pages.addAll(newPages);
        _isDirty = true;
      });
      unawaited(HapticFeedback.mediumImpact());
      messenger.clearSnackBars();
      messenger.showSnackBar(
        SnackBar(
          persist: false,
          content: Text(
            'Added ${newPages.length} photo${newPages.length == 1 ? '' : 's'} — tap Save to apply.',
            style: GoogleFonts.inter(color: Colors.black),
          ),
          backgroundColor: appAccent,
        ),
      );
    } catch (e) {
      if (mounted) {
        messenger.clearSnackBars();
        messenger.showSnackBar(
          SnackBar(
            persist: false,
            content: Text(
              'Could not import photos: $e',
              style: GoogleFonts.inter(),
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _isBusy = false);
    }
  }

  Future<void> _saveChanges() async {
    if (!_isDirty || _isSaving || _pages.isEmpty) return;
    setState(() => _isSaving = true);
    final messenger = ScaffoldMessenger.of(context);
    final library = context.read<LibraryProvider>();
    final outDir = p.dirname(widget.document.filePath);

    try {
      final result = await _pdfPageService.applyPageEdits(
        pages: _pages,
        outputDirectory: outDir,
      );

      await library.replaceDocumentFile(
        widget.document.id,
        newFilePath: result.filePath,
        newPageCount: result.pageCount,
      );

      _cleanupTempFiles();
      if (!mounted) return;
      unawaited(HapticFeedback.mediumImpact());
      Navigator.pop(context, true);
    } catch (e) {
      if (mounted) {
        setState(() => _isSaving = false);
        messenger.clearSnackBars();
        messenger.showSnackBar(
          SnackBar(
            persist: false,
            content: Text(
              'Could not save changes: $e',
              style: GoogleFonts.inter(),
            ),
          ),
        );
      }
    }
  }

  Future<void> _confirmDiscardIfNeeded() async {
    if (!_isDirty || _isSaving) {
      Navigator.pop(context, false);
      return;
    }
    final discard = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: appSurface,
        title: Text(
          'Discard edits?',
          style: GoogleFonts.spaceGrotesk(
            color: Colors.white,
            fontWeight: FontWeight.bold,
          ),
        ),
        content: Text(
          'Your page order, rotations, and additions haven’t been saved yet.',
          style: GoogleFonts.inter(color: appTextMuted, height: 1.4),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(
              'Keep Editing',
              style: GoogleFonts.inter(color: Colors.white),
            ),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(
              'Discard',
              style: GoogleFonts.inter(
                color: Colors.redAccent,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
        ],
      ),
    );
    if (discard == true && mounted) {
      Navigator.pop(context, false);
    }
  }

  Future<void> _openPageOptions(int index) async {
    if (_isBusy || _isSaving || index < 0 || index >= _pages.length) return;
    final page = _pages[index];

    final action = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      backgroundColor: appSurface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 14, 20, 20),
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
              Text(
                'Page ${index + 1} of ${_pages.length}',
                style: GoogleFonts.spaceGrotesk(
                  color: Colors.white,
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 14),
              SizedBox(
                height: 220,
                child: Container(
                  padding: const EdgeInsets.all(6),
                  decoration: BoxDecoration(
                    color: appPaper,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: RotatedBox(
                    quarterTurns: page.normalizedTurns,
                    child: Image.memory(
                      page.previewBytes,
                      fit: BoxFit.contain,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 18),
              Wrap(
                spacing: 10,
                runSpacing: 10,
                alignment: WrapAlignment.center,
                children: [
                  _SheetActionChip(
                    icon: Icons.rotate_left_rounded,
                    label: 'Rotate Left',
                    onTap: () => Navigator.pop(ctx, 'rotate_left'),
                  ),
                  _SheetActionChip(
                    icon: Icons.rotate_right_rounded,
                    label: 'Rotate Right',
                    onTap: () => Navigator.pop(ctx, 'rotate_right'),
                  ),
                  _SheetActionChip(
                    icon: Icons.document_scanner_rounded,
                    label: 'Rescan',
                    accent: true,
                    onTap: () => Navigator.pop(ctx, 'rescan'),
                  ),
                  if (_pages.length > 1)
                    _SheetActionChip(
                      icon: Icons.swap_vert_rounded,
                      label: 'Move To...',
                      onTap: () => Navigator.pop(ctx, 'move'),
                    ),
                  if (_pages.length > 1)
                    _SheetActionChip(
                      icon: Icons.delete_outline_rounded,
                      label: 'Delete',
                      destructive: true,
                      onTap: () => Navigator.pop(ctx, 'delete'),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );

    if (!mounted || action == null) return;
    switch (action) {
      case 'rotate_left':
        _rotatePage(index, -1);
      case 'rotate_right':
        _rotatePage(index, 1);
      case 'rescan':
        await _rescanPage(index);
      case 'move':
        await _showMovePositionDialog(index);
      case 'delete':
        _deletePage(index);
    }
  }

  Future<void> _showMovePositionDialog(int currentIndex) async {
    final target = await showDialog<int>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: appSurface,
        title: Text(
          'Move Page ${currentIndex + 1} to...',
          style: GoogleFonts.spaceGrotesk(
            color: Colors.white,
            fontWeight: FontWeight.bold,
          ),
        ),
        content: SizedBox(
          width: double.maxFinite,
          child: Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (var i = 0; i < _pages.length; i++)
                ChoiceChip(
                  label: Text(
                    'Page ${i + 1}',
                    style: monoMetaStyle(
                      fontSize: 12.5,
                      color: i == currentIndex ? Colors.black : Colors.white,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  selected: i == currentIndex,
                  selectedColor: appAccent,
                  backgroundColor: appSurfaceElevated,
                  side: const BorderSide(color: appLine),
                  onSelected: (_) => Navigator.pop(ctx, i),
                ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(
              'Cancel',
              style: GoogleFonts.inter(color: appTextMuted),
            ),
          ),
        ],
      ),
    );
    if (target != null && target != currentIndex && mounted) {
      _movePage(currentIndex, target);
    }
  }

  @override
  Widget build(BuildContext context) {
    final layout = AppLayout.of(context);
    final crossAxisCount = layout.width >= 700 ? 3 : 2;

    return PopScope(
      canPop: !_isDirty && !_isSaving,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) {
          _confirmDiscardIfNeeded();
        }
      },
      child: Scaffold(
        appBar: AppBar(
          leading: IconButton(
            icon: const Icon(Icons.close_rounded),
            tooltip: 'Close',
            onPressed: _confirmDiscardIfNeeded,
          ),
          title: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Edit Pages',
                style: GoogleFonts.spaceGrotesk(
                  fontSize: 19,
                  fontWeight: FontWeight.bold,
                  color: Colors.white,
                ),
              ),
              if (!_isLoading && _loadError == null)
                Text(
                  '${_pages.length} page${_pages.length == 1 ? '' : 's'}'
                  '${_isDirty ? ' • unsaved' : ''}',
                  style: monoMetaStyle(
                    fontSize: 11,
                    color: _isDirty ? appAccent : appTextMuted,
                  ),
                ),
            ],
          ),
          actions: [
            IconButton(
              icon: const Icon(Icons.undo_rounded),
              tooltip: 'Undo',
              onPressed: _undoStack.isNotEmpty && !_isBusy && !_isSaving
                  ? _undoLastEdit
                  : null,
            ),
            Padding(
              padding: const EdgeInsets.only(right: 12),
              child: Center(
                child: FilledButton(
                  onPressed: _isDirty && !_isBusy && !_isSaving
                      ? _saveChanges
                      : null,
                  style: FilledButton.styleFrom(
                    backgroundColor: appAccent,
                    disabledBackgroundColor: appSurfaceElevated,
                    foregroundColor: Colors.black,
                    disabledForegroundColor: appTextMuted,
                    minimumSize: const Size(0, 36),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 0,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                  child: _isSaving
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.black,
                          ),
                        )
                      : Text(
                          'Save',
                          style: GoogleFonts.spaceGrotesk(
                            fontWeight: FontWeight.bold,
                            fontSize: 13.5,
                          ),
                        ),
                ),
              ),
            ),
          ],
        ),
        body: _buildBody(layout, crossAxisCount),
        bottomNavigationBar: _isLoading || _loadError != null
            ? null
            : _buildBottomBar(layout),
      ),
    );
  }

  Widget _buildBody(AppLayout layout, int crossAxisCount) {
    if (_isLoading) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const CircularProgressIndicator(color: appAccent),
            const SizedBox(height: 14),
            Text(
              'Preparing pages...',
              style: GoogleFonts.inter(color: appTextMuted),
            ),
          ],
        ),
      );
    }

    if (_loadError != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(
                Icons.broken_image_outlined,
                color: appTextMuted,
                size: 46,
              ),
              const SizedBox(height: 12),
              Text(
                'Couldn’t load pages for editing',
                style: GoogleFonts.spaceGrotesk(
                  color: Colors.white,
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                _loadError!,
                textAlign: TextAlign.center,
                style: GoogleFonts.inter(color: appTextMuted, fontSize: 13),
              ),
              const SizedBox(height: 16),
              OutlinedButton.icon(
                onPressed: _loadPages,
                icon: const Icon(Icons.refresh_rounded, color: appAccent),
                label: Text(
                  'Retry',
                  style: GoogleFonts.spaceGrotesk(color: Colors.white),
                ),
              ),
            ],
          ),
        ),
      );
    }

    return Column(
      children: [
        Padding(
          padding: EdgeInsets.fromLTRB(
            layout.horizontalPadding,
            4,
            layout.horizontalPadding,
            8,
          ),
          child: Row(
            children: [
              const Icon(
                Icons.drag_indicator_rounded,
                size: 16,
                color: appTextMuted,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  'Drag to reorder · Tap for options',
                  style: GoogleFonts.inter(
                    color: appTextMuted,
                    fontSize: 11.5,
                  ),
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: GridView.builder(
            padding: EdgeInsets.fromLTRB(
              layout.horizontalPadding,
              4,
              layout.horizontalPadding,
              20,
            ),
            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: crossAxisCount,
              crossAxisSpacing: 12,
              mainAxisSpacing: 14,
              childAspectRatio: 0.66,
            ),
            itemCount: _pages.length,
            itemBuilder: (context, index) => _buildDraggableTile(index),
          ),
        ),
      ],
    );
  }

  Widget _buildDraggableTile(int index) {
    final page = _pages[index];
    final isHover = _hoverTargetIndex == index && _draggingIndex != index;
    final isBeingDragged = _draggingIndex == index;
    final isBusyHere = _busyPageIndex == index;

    return DragTarget<int>(
      onWillAcceptWithDetails: (details) => details.data != index,
      onMove: (_) {
        if (_hoverTargetIndex != index) {
          setState(() => _hoverTargetIndex = index);
        }
      },
      onLeave: (_) {
        if (_hoverTargetIndex == index) {
          setState(() => _hoverTargetIndex = null);
        }
      },
      onAcceptWithDetails: (details) {
        setState(() {
          _hoverTargetIndex = null;
          _draggingIndex = null;
        });
        _movePage(details.data, index);
      },
      builder: (context, candidateData, _) {
        return LongPressDraggable<int>(
          data: index,
          delay: const Duration(milliseconds: 180),
          onDragStarted: () {
            HapticFeedback.selectionClick();
            setState(() => _draggingIndex = index);
          },
          onDragEnd: (_) => setState(() {
            _draggingIndex = null;
            _hoverTargetIndex = null;
          }),
          onDraggableCanceled: (_, __) => setState(() {
            _draggingIndex = null;
            _hoverTargetIndex = null;
          }),
          feedback: Material(
            color: Colors.transparent,
            child: SizedBox(
              width: 152,
              height: 224,
              child: Transform.scale(
                scale: 1.05,
                child: _PageCardContent(
                  page: page,
                  index: index,
                  totalCount: _pages.length,
                  isHighlighted: true,
                  isBusy: false,
                  onTap: () {},
                  onRotateLeft: () {},
                  onRotateRight: () {},
                  onRescan: () {},
                  onDelete: () {},
                ),
              ),
            ),
          ),
          childWhenDragging: AnimatedOpacity(
            duration: AppMotion.instant,
            opacity: 0.25,
            child: _PageCardContent(
              page: page,
              index: index,
              totalCount: _pages.length,
              isHighlighted: false,
              isBusy: false,
              onTap: () {},
              onRotateLeft: () {},
              onRotateRight: () {},
              onRescan: () {},
              onDelete: () {},
            ),
          ),
          child: AnimatedScale(
            duration: AppMotion.fast,
            scale: isHover ? 1.03 : 1.0,
            child: _PageCardContent(
              page: page,
              index: index,
              totalCount: _pages.length,
              isHighlighted: isHover || isBeingDragged,
              isBusy: isBusyHere,
              onTap: () => _openPageOptions(index),
              onRotateLeft: () => _rotatePage(index, -1),
              onRotateRight: () => _rotatePage(index, 1),
              onRescan: () => _rescanPage(index),
              onDelete: () => _deletePage(index),
            ),
          ),
        );
      },
    );
  }

  Widget _buildBottomBar(AppLayout layout) {
    return Container(
      decoration: const BoxDecoration(
        color: appSurface,
        border: Border(top: BorderSide(color: appLine)),
      ),
      child: SafeArea(
        child: Padding(
          padding: EdgeInsets.fromLTRB(
            layout.horizontalPadding,
            10,
            layout.horizontalPadding,
            10,
          ),
          child: Row(
            children: [
              Expanded(
                child: PressableScale(
                  pressedScale: 0.96,
                  haptic: true,
                  child: OutlinedButton.icon(
                    onPressed:
                        _isBusy || _isSaving ? null : _appendScannedPages,
                    icon: const Icon(
                      Icons.document_scanner_rounded,
                      color: appAccent,
                      size: 18,
                    ),
                    label: Text(
                      'Scan',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.spaceGrotesk(
                        color: Colors.white,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    style: OutlinedButton.styleFrom(
                      side: BorderSide(color: appAccent.withValues(alpha: 0.45)),
                      backgroundColor: appAccent.withValues(alpha: 0.08),
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: PressableScale(
                  pressedScale: 0.96,
                  haptic: true,
                  child: OutlinedButton.icon(
                    onPressed:
                        _isBusy || _isSaving ? null : _appendFromGallery,
                    icon: const Icon(
                      Icons.add_photo_alternate_outlined,
                      color: Colors.white,
                      size: 18,
                    ),
                    label: Text(
                      'Photo',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.spaceGrotesk(
                        color: Colors.white,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    style: OutlinedButton.styleFrom(
                      side: const BorderSide(color: appLineStrong),
                      backgroundColor: appSurfaceElevated,
                      padding: const EdgeInsets.symmetric(vertical: 12),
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
      ),
    );
  }
}

class _PageCardContent extends StatelessWidget {
  const _PageCardContent({
    required this.page,
    required this.index,
    required this.totalCount,
    required this.isHighlighted,
    required this.isBusy,
    required this.onTap,
    required this.onRotateLeft,
    required this.onRotateRight,
    required this.onRescan,
    required this.onDelete,
  });

  final EditablePage page;
  final int index;
  final int totalCount;
  final bool isHighlighted;
  final bool isBusy;
  final VoidCallback onTap;
  final VoidCallback onRotateLeft;
  final VoidCallback onRotateRight;
  final VoidCallback onRescan;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final badgeText = page.isNew
        ? 'NEW'
        : page.isReplacement
            ? 'RET'
            : null;

    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: AppMotion.fast,
        decoration: BoxDecoration(
          color: appSurface,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: isHighlighted ? appAccent : appLine,
            width: isHighlighted ? 2.0 : 1.0,
          ),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: isHighlighted ? 0.55 : 0.3),
              blurRadius: isHighlighted ? 16 : 8,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        child: Column(
          children: [
            Expanded(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(7, 7, 7, 4),
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(8),
                      child: Container(
                        color: appPaper,
                        child: RotatedBox(
                          quarterTurns: page.normalizedTurns,
                          child: Image.memory(
                            page.previewBytes,
                            fit: BoxFit.contain,
                            gaplessPlayback: true,
                          ),
                        ),
                      ),
                    ),
                    // Page number badge
                    Positioned(
                      top: 5,
                      left: 5,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 7,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: appBackground.withValues(alpha: 0.85),
                          borderRadius: BorderRadius.circular(7),
                          border: Border.all(color: appLine),
                        ),
                        child: Text(
                          '${index + 1}',
                          style: monoMetaStyle(
                            fontSize: 11,
                            color: Colors.white,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                    ),
                    // Optional NEW / RET badge
                    if (badgeText != null)
                      Positioned(
                        bottom: 5,
                        left: 5,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: appAccent,
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            badgeText,
                            style: monoMetaStyle(
                              fontSize: 9.5,
                              color: Colors.black,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                      ),
                    // Quick delete button
                    if (totalCount > 1)
                      Positioned(
                        top: 4,
                        right: 4,
                        child: Material(
                          color: appBackground.withValues(alpha: 0.82),
                          shape: const CircleBorder(),
                          child: InkWell(
                            customBorder: const CircleBorder(),
                            onTap: onDelete,
                            child: const Padding(
                              padding: EdgeInsets.all(5),
                              child: Icon(
                                Icons.close_rounded,
                                size: 14,
                                color: Colors.white,
                              ),
                            ),
                          ),
                        ),
                      ),
                    if (isBusy)
                      Container(
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.55),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: const Center(
                          child: SizedBox(
                            width: 24,
                            height: 24,
                            child: CircularProgressIndicator(
                              strokeWidth: 2.5,
                              color: appAccent,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
            // Compact per-page toolbar
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
              decoration: const BoxDecoration(
                border: Border(top: BorderSide(color: appLine)),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: [
                  _MiniIconBtn(
                    icon: Icons.rotate_left_rounded,
                    tooltip: 'Rotate left',
                    onPressed: onRotateLeft,
                  ),
                  _MiniIconBtn(
                    icon: Icons.rotate_right_rounded,
                    tooltip: 'Rotate right',
                    onPressed: onRotateRight,
                  ),
                  _MiniIconBtn(
                    icon: Icons.document_scanner_outlined,
                    tooltip: 'Rescan page',
                    color: appAccent,
                    onPressed: onRescan,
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

class _MiniIconBtn extends StatelessWidget {
  const _MiniIconBtn({
    required this.icon,
    required this.tooltip,
    required this.onPressed,
    this.color = Colors.white70,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback onPressed;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return IconButton(
      icon: Icon(icon, size: 18, color: color),
      tooltip: tooltip,
      visualDensity: VisualDensity.compact,
      padding: const EdgeInsets.all(6),
      constraints: const BoxConstraints(minWidth: 34, minHeight: 34),
      onPressed: onPressed,
    );
  }
}

class _SheetActionChip extends StatelessWidget {
  const _SheetActionChip({
    required this.icon,
    required this.label,
    required this.onTap,
    this.accent = false,
    this.destructive = false,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool accent;
  final bool destructive;

  @override
  Widget build(BuildContext context) {
    final fg = destructive
        ? Colors.redAccent
        : accent
            ? Colors.black
            : Colors.white;
    final bg = accent
        ? appAccent
        : destructive
            ? Colors.redAccent.withValues(alpha: 0.12)
            : appSurfaceElevated;
    final border = destructive
        ? Colors.redAccent.withValues(alpha: 0.4)
        : accent
            ? appAccent
            : appLineStrong;

    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: border),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 18, color: fg),
            const SizedBox(width: 7),
            Text(
              label,
              style: GoogleFonts.spaceGrotesk(
                color: fg,
                fontWeight: FontWeight.bold,
                fontSize: 13,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
