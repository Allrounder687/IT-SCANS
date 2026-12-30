import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../core/responsive.dart';
import '../../core/theme.dart';
import '../../models/scan_document.dart';
import '../../providers/auth_provider.dart';
import '../../providers/library_provider.dart';
import '../../services/export_service.dart';
import '../../services/firebase_share_service.dart';
import '../../services/pdf_page_service.dart';
import '../../services/scanner_service.dart';
import '../../widgets/app_pdf_viewer.dart';
import '../../widgets/biometric_wrapper.dart';
import '../../widgets/pressable_scale.dart';
import 'export_options_sheet.dart';
import 'ocr_text_sheet.dart';
import 'page_editor_screen.dart';
import 'sign_page_screen.dart';

class ExportScreen extends StatefulWidget {
  final ScanDocument document;
  final ScannerService? scannerService;
  final PdfPageService? pdfPageService;
  final ExportService? exportService;
  final Future<ShareResult> Function(ScanDocument doc)? shareDocument;
  final String? scanNotice;

  const ExportScreen({
    super.key,
    required this.document,
    this.scannerService,
    this.pdfPageService,
    this.exportService,
    this.shareDocument,
    this.scanNotice,
  });

  @override
  State<ExportScreen> createState() => _ExportScreenState();
}

class _ExportScreenState extends State<ExportScreen> {
  late final ExportService _exportService;
  late final ScannerService _scannerService;
  late final PdfPageService _pdfPageService;

  int _currentPageIndex = 0;
  int _viewerRevision = 0;
  bool _isReplacingPage = false;
  bool _isSyncing = false;
  bool _isSharing = false;

  @override
  void initState() {
    super.initState();
    _exportService = widget.exportService ?? ExportService();
    _scannerService = widget.scannerService ?? ScannerService();
    _pdfPageService = widget.pdfPageService ?? PdfPageService();
  }

  Future<void> _rescanCurrentPage(
    BuildContext context,
    ScanDocument doc,
  ) async {
    if (_isReplacingPage) return;

    final maxIndex = (doc.pageCount - 1).clamp(0, 9999);
    final targetIndex = _currentPageIndex.clamp(0, maxIndex);
    final pageNumber = targetIndex + 1;
    final library = context.read<LibraryProvider>();
    final messenger = ScaffoldMessenger.of(context);

    setState(() => _isReplacingPage = true);
    String? tempScanPath;

    try {
      final outcome = await BiometricWrapper.runWithAuthBypass(
        () => _scannerService.scanWithDetails(maxPages: 1),
      );
      if (outcome == null || !mounted) return;

      tempScanPath = outcome.document.filePath;

      final result = await _pdfPageService.replacePage(
        sourcePath: doc.filePath,
        pageIndex: targetIndex,
        replacementPath: tempScanPath,
      );

      await library.replaceDocumentFile(
        doc.id,
        newFilePath: result.filePath,
        newPageCount: result.pageCount,
      );

      if (mounted) {
        setState(() {
          _currentPageIndex = targetIndex.clamp(0, result.pageCount - 1);
          _viewerRevision++;
        });
        messenger
          ..clearSnackBars()
          ..showSnackBar(
            SnackBar(
              persist: false,
              content: Text(
                doc.pageCount > 1
                    ? 'Page $pageNumber replaced'
                    : 'Rescanned',
                style: GoogleFonts.inter(
                  color: Colors.black,
                  fontWeight: FontWeight.w600,
                ),
              ),
              backgroundColor: appAccent,
            ),
          );
      }
    } catch (e) {
      if (mounted) {
        messenger
          ..clearSnackBars()
          ..showSnackBar(
            SnackBar(
              persist: false,
              content: Text(
                'Couldn’t replace page $pageNumber',
                style: GoogleFonts.inter(),
              ),
            ),
          );
      }
    } finally {
      if (tempScanPath != null) {
        try {
          final tempFile = File(tempScanPath);
          if (await tempFile.exists()) {
            await tempFile.delete();
          }
        } catch (_) {}
      }
      if (mounted) {
        setState(() => _isReplacingPage = false);
      }
    }
  }

  Future<void> _openPageEditor(
    BuildContext context,
    ScanDocument doc,
  ) async {
    if (_isReplacingPage) return;
    final messenger = ScaffoldMessenger.of(context);
    final saved = await Navigator.push<bool>(
      context,
      AppPageRoute(
        builder: (_) => PageEditorScreen(
          document: doc,
          scannerService: _scannerService,
          pdfPageService: _pdfPageService,
        ),
      ),
    );
    if (saved == true && mounted) {
      setState(() {
        _currentPageIndex = 0;
        _viewerRevision++;
      });
      messenger
        ..clearSnackBars()
        ..showSnackBar(
          SnackBar(
            persist: false,
            content: Text(
              'Pages updated',
              style: GoogleFonts.inter(
                color: Colors.black,
                fontWeight: FontWeight.w600,
              ),
            ),
            backgroundColor: appAccent,
          ),
        );
    }
  }

  Future<void> _openExportOptions(BuildContext context, ScanDocument doc) {
    return ExportOptionsSheet.show(
      context,
      document: doc,
      currentPageIndex: _currentPageIndex,
      exportService: _exportService,
    );
  }

  Future<void> _openOcrText(BuildContext context, ScanDocument doc) {
    return OcrTextSheet.show(context, doc);
  }

  Future<void> _openSignScreen(BuildContext context, ScanDocument doc) async {
    if (_isReplacingPage) return;
    final messenger = ScaffoldMessenger.of(context);
    final signedPage = await Navigator.push<int>(
      context,
      AppPageRoute(
        builder: (_) => SignPageScreen(
          document: doc,
          initialPageIndex: _currentPageIndex.clamp(
            0,
            (doc.pageCount - 1).clamp(0, 9999),
          ),
          pdfPageService: _pdfPageService,
        ),
      ),
    );
    if (signedPage != null && mounted) {
      setState(() {
        _currentPageIndex = signedPage;
        _viewerRevision++;
      });
      messenger
        ..clearSnackBars()
        ..showSnackBar(
          SnackBar(
            persist: false,
            backgroundColor: appAccent,
            content: Text(
              'Signed',
              style: GoogleFonts.inter(
                color: Colors.black,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        );
    }
  }

  Future<void> _syncToDrive(
    BuildContext context,
    AuthProvider auth,
    ScanDocument doc,
  ) async {
    if (_isSyncing || doc.isSynced) return;
    setState(() => _isSyncing = true);
    final library = context.read<LibraryProvider>();
    final messenger = ScaffoldMessenger.of(context);
    try {
      final driveId = await auth.syncService.uploadDocument(doc);
      if (driveId != null) {
        await library.updateSyncStatus(doc.id, true, driveId: driveId);
      }
      if (!mounted) return;
      messenger
        ..clearSnackBars()
        ..showSnackBar(
          SnackBar(
            persist: false,
            backgroundColor: driveId != null ? appAccent : Colors.redAccent,
            content: Text(
              driveId != null
                  ? (doc.needsResync ? 'Drive updated' : 'Backed up')
                  : 'Sync failed',
              style: GoogleFonts.inter(
                color: driveId != null ? Colors.black : Colors.white,
                fontWeight: FontWeight.w600,
              ),
            ),
            duration: const Duration(seconds: 2),
          ),
        );
    } finally {
      if (mounted) setState(() => _isSyncing = false);
    }
  }

  Future<void> _shareDocument(BuildContext context, ScanDocument doc) async {
    if (_isSharing) return;
    setState(() => _isSharing = true);
    final messenger = ScaffoldMessenger.of(context);
    try {
      final result = await BiometricWrapper.runWithAuthBypass(
        () => widget.shareDocument != null
            ? widget.shareDocument!(doc)
            : SharePlus.instance.share(
                ShareParams(
                  files: [XFile(doc.filePath)],
                  text: doc.name,
                ),
              ),
      );
      if (!mounted) return;
      if (result.status == ShareResultStatus.dismissed) {
        messenger
          ..clearSnackBars()
          ..showSnackBar(
            SnackBar(
              persist: false,
              content: Text('Share cancelled', style: GoogleFonts.inter()),
            ),
          );
      } else if (result.status == ShareResultStatus.unavailable) {
        messenger
          ..clearSnackBars()
          ..showSnackBar(
            SnackBar(
              persist: false,
              content: Text(
                'Share closed. Delivery unconfirmed.',
                style: GoogleFonts.inter(),
              ),
            ),
          );
      }
    } finally {
      if (mounted) setState(() => _isSharing = false);
    }
  }

  Future<void> _sendToUser(BuildContext context, ScanDocument doc) async {
    final prefs = await SharedPreferences.getInstance();
    List<String> recentContacts = prefs.getStringList('recent_contacts') ?? [];

    if (!context.mounted) return;

    final email = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: appSurface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (context) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(20.0),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Send',
                  style: GoogleFonts.spaceGrotesk(
                    color: Colors.white,
                    fontSize: 20,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 16),
                if (recentContacts.isNotEmpty) ...[
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        for (var index = 0;
                            index < recentContacts.length;
                            index++)
                          Padding(
                            padding: EdgeInsets.only(
                              left: index == 0 ? 0 : 16,
                            ),
                            child: GestureDetector(
                              onTap: () =>
                                  Navigator.pop(context, recentContacts[index]),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  CircleAvatar(
                                    backgroundColor:
                                        appAccent.withValues(alpha: 0.2),
                                    child: Text(
                                      recentContacts[index].isNotEmpty
                                          ? recentContacts[index][0]
                                              .toUpperCase()
                                          : '?',
                                      style: const TextStyle(color: appAccent),
                                    ),
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    recentContacts[index].length > 10
                                        ? '${recentContacts[index].substring(0, 8)}...'
                                        : recentContacts[index],
                                    maxLines: 1,
                                    softWrap: false,
                                    style: GoogleFonts.inter(
                                      color: Colors.white,
                                      fontSize: 12,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 20),
                ],
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    onPressed: () => Navigator.pop(context, 'NEW_CONTACT'),
                    icon: const Icon(Icons.person_add, color: appAccent),
                    label: Text(
                      'New Email',
                      style: GoogleFonts.spaceGrotesk(
                        color: Colors.white,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    style: OutlinedButton.styleFrom(
                      side: const BorderSide(color: appLine),
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );

    String? finalEmail;

    if (email == 'NEW_CONTACT' && context.mounted) {
      finalEmail = await showDialog<String>(
        context: context,
        builder: (context) => const _EmailRecipientDialog(),
      );
    } else {
      finalEmail = email;
    }

    if (finalEmail != null && finalEmail.isNotEmpty && context.mounted) {
      final shareService = FirebaseShareService(
        syncService: context.read<AuthProvider>().syncService,
      );
      if (!recentContacts.contains(finalEmail)) {
        recentContacts.insert(0, finalEmail);
        if (recentContacts.length > 5) {
          recentContacts = recentContacts.sublist(0, 5);
        }
        await prefs.setStringList('recent_contacts', recentContacts);
      }

      if (!context.mounted) return;
      final messenger = ScaffoldMessenger.of(context);
      messenger
        ..clearSnackBars()
        ..showSnackBar(
          SnackBar(
            persist: false,
            content: Text('Sending...', style: GoogleFonts.inter()),
          ),
        );

      try {
        await shareService.shareDocument(
          doc.filePath,
          '${doc.name}.pdf',
          finalEmail,
        );

        if (context.mounted) {
          messenger
            ..clearSnackBars()
            ..showSnackBar(
              SnackBar(
                persist: false,
                content: Text(
                  'Sent to $finalEmail',
                  style: GoogleFonts.inter(
                    color: Colors.black,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                backgroundColor: appAccent,
              ),
            );
        }
      } catch (e) {
        if (context.mounted) {
          final errorMsg = e.toString().replaceAll('Exception: ', '');
          messenger
            ..clearSnackBars()
            ..showSnackBar(
              SnackBar(
                persist: false,
                content: Text('Failed: $errorMsg', style: GoogleFonts.inter()),
              ),
            );
        }
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final layout = AppLayout.of(context);
    final liveDoc = context.select<LibraryProvider, ScanDocument>(
      (library) => library.findById(widget.document.id) ?? widget.document,
    );
    final isPdf = liveDoc.filePath.toLowerCase().endsWith('.pdf');
    final hasText = (liveDoc.extractedText ?? '').trim().isNotEmpty;
    final safePageNum = _currentPageIndex.clamp(
          0,
          (liveDoc.pageCount - 1).clamp(0, 9999),
        ) +
        1;

    return Scaffold(
      appBar: AppBar(
        title: Text(
          liveDoc.name,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: GoogleFonts.spaceGrotesk(
            fontSize: 18,
            fontWeight: FontWeight.bold,
            color: Colors.white,
          ),
        ),
        actions: [
          Consumer<AuthProvider>(
            builder: (context, auth, _) {
              if (!auth.isSignedIn) return const SizedBox.shrink();
              final needsResync = liveDoc.needsResync;
              final synced = liveDoc.isSynced;
              return IconButton(
                tooltip: needsResync
                    ? 'Re-sync to Drive'
                    : synced
                        ? 'Synced'
                        : 'Backup to Drive',
                onPressed: synced || _isSyncing
                    ? null
                    : () => _syncToDrive(context, auth, liveDoc),
                icon: _isSyncing
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: appAccent,
                        ),
                      )
                    : Stack(
                        clipBehavior: Clip.none,
                        children: [
                          Icon(
                            synced
                                ? Icons.cloud_done_rounded
                                : Icons.cloud_upload_outlined,
                            color: needsResync || synced
                                ? appAccent
                                : Colors.white70,
                          ),
                          if (needsResync)
                            Positioned(
                              right: -1,
                              top: -1,
                              child: Container(
                                width: 8,
                                height: 8,
                                decoration: const BoxDecoration(
                                  color: appAccent,
                                  shape: BoxShape.circle,
                                ),
                              ),
                            ),
                        ],
                      ),
              );
            },
          ),
          const SizedBox(width: 4),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            if (widget.scanNotice != null && widget.scanNotice!.isNotEmpty)
              Container(
                width: double.infinity,
                margin: EdgeInsets.fromLTRB(
                  layout.horizontalPadding,
                  4,
                  layout.horizontalPadding,
                  6,
                ),
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 8,
                ),
                decoration: BoxDecoration(
                  color: appAccent.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: appAccent.withValues(alpha: 0.45),
                  ),
                ),
                child: Row(
                  children: [
                    const Icon(
                      Icons.info_outline_rounded,
                      color: appAccent,
                      size: 16,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        widget.scanNotice!,
                        style: GoogleFonts.inter(
                          color: Colors.white,
                          fontSize: 12,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            // Hero preview owns the canvas
            Expanded(
              child: Padding(
                padding: EdgeInsets.fromLTRB(
                  layout.horizontalPadding,
                  4,
                  layout.horizontalPadding,
                  10,
                ),
                child: Builder(
                  builder: (context) {
                    final container = Container(
                      decoration: BoxDecoration(
                        color: appPaper,
                        borderRadius: BorderRadius.circular(12),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withValues(alpha: 0.45),
                            blurRadius: 18,
                            offset: const Offset(0, 8),
                          ),
                        ],
                      ),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(12),
                        child: isPdf
                            ? Container(
                                color: Colors.white,
                                padding: const EdgeInsets.all(6.0),
                                child: AppPdfViewer(
                                  key: ValueKey(
                                    '${liveDoc.filePath}_$_viewerRevision',
                                  ),
                                  filePath: liveDoc.filePath,
                                  isThumbnail: false,
                                  initialPage: safePageNum - 1,
                                  onPageChanged: (pageIndex) {
                                    if (mounted &&
                                        pageIndex != _currentPageIndex) {
                                      setState(
                                        () => _currentPageIndex = pageIndex,
                                      );
                                    }
                                  },
                                ),
                              )
                            : Image.file(
                                File(liveDoc.filePath),
                                fit: BoxFit.contain,
                                gaplessPlayback: true,
                                errorBuilder: (_, __, ___) => const Center(
                                  child: Icon(
                                    Icons.broken_image_outlined,
                                    color: appTextMuted,
                                    size: 48,
                                  ),
                                ),
                              ),
                      ),
                    );

                    if (!isPdf) {
                      return Hero(
                        tag: 'card_${liveDoc.id}',
                        child: container,
                      );
                    }
                    return container;
                  },
                ),
              ),
            ),
            // Calm bottom dock: 1 icon rail + 2 primary buttons
            TweenAnimationBuilder<double>(
              duration: MediaQuery.disableAnimationsOf(context)
                  ? Duration.zero
                  : AppMotion.normal,
              curve: AppMotion.enter,
              tween: Tween<double>(begin: 0.0, end: 1.0),
              builder: (context, value, child) => Opacity(
                opacity: value,
                child: Transform.translate(
                  offset: Offset(0, (1.0 - value) * 14.0),
                  child: child,
                ),
              ),
              child: Container(
                padding: EdgeInsets.fromLTRB(
                  layout.horizontalPadding,
                  12,
                  layout.horizontalPadding,
                  14,
                ),
                decoration: const BoxDecoration(
                  color: appSurface,
                  borderRadius:
                      BorderRadius.vertical(top: Radius.circular(22)),
                  border: Border(top: BorderSide(color: appLine)),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    // Quiet icon-first tool rail (single-word labels)
                    Row(
                      children: [
                        _ToolIcon(
                          icon: Icons.document_scanner_rounded,
                          label: 'Rescan',
                          badge: liveDoc.pageCount > 1 ? '$safePageNum' : null,
                          busy: _isReplacingPage,
                          highlight: true,
                          onTap: () => _rescanCurrentPage(context, liveDoc),
                        ),
                        _ToolIcon(
                          icon: Icons.grid_view_rounded,
                          label: 'Pages',
                          onTap: () => _openPageEditor(context, liveDoc),
                        ),
                        _ToolIcon(
                          icon: Icons.draw_rounded,
                          label: 'Sign',
                          onTap: () => _openSignScreen(context, liveDoc),
                        ),
                        _ToolIcon(
                          icon: Icons.text_snippet_rounded,
                          label: 'Text',
                          activeDot: hasText,
                          onTap: () => _openOcrText(context, liveDoc),
                        ),
                        _ToolIcon(
                          icon: Icons.send_rounded,
                          label: 'Send',
                          enabled: isPdf,
                          onTap: () => _sendToUser(context, liveDoc),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    // Primary CTA pair — only 2 unmistakable actions
                    Builder(
                      builder: (context) {
                        final textScale =
                            MediaQuery.textScalerOf(context).scale(1.0);
                        final stackButtons =
                            textScale > 1.25 && layout.width < 380;

                        final shareButton = PressableScale(
                          pressedScale: 0.96,
                          haptic: true,
                          child: OutlinedButton.icon(
                            onPressed: _isSharing
                                ? null
                                : () => _shareDocument(context, liveDoc),
                            icon: const Icon(
                              Icons.share_rounded,
                              color: Colors.white,
                              size: 19,
                            ),
                            label: Text(
                              'Share',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: GoogleFonts.spaceGrotesk(
                                color: Colors.white,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            style: OutlinedButton.styleFrom(
                              padding: const EdgeInsets.symmetric(
                                vertical: 13,
                                horizontal: 12,
                              ),
                              side: const BorderSide(color: appLineStrong),
                              backgroundColor: appSurfaceElevated,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(13),
                              ),
                            ),
                          ),
                        );

                        final exportButton = PressableScale(
                          pressedScale: 0.96,
                          haptic: true,
                          child: ElevatedButton.icon(
                            onPressed: () =>
                                _openExportOptions(context, liveDoc),
                            icon: const Icon(
                              Icons.download_rounded,
                              color: Colors.black,
                              size: 20,
                            ),
                            label: Text(
                              'Export',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: GoogleFonts.spaceGrotesk(
                                color: Colors.black,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            style: ElevatedButton.styleFrom(
                              backgroundColor: appAccent,
                              padding: const EdgeInsets.symmetric(
                                vertical: 13,
                                horizontal: 12,
                              ),
                              elevation: 0,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(13),
                              ),
                            ),
                          ),
                        );

                        if (stackButtons) {
                          return Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              shareButton,
                              const SizedBox(height: 8),
                              exportButton,
                            ],
                          );
                        }

                        return Row(
                          children: [
                            Expanded(child: shareButton),
                            const SizedBox(width: 12),
                            Expanded(flex: 2, child: exportButton),
                          ],
                        );
                      },
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ToolIcon extends StatelessWidget {
  const _ToolIcon({
    required this.icon,
    required this.label,
    required this.onTap,
    this.badge,
    this.busy = false,
    this.enabled = true,
    this.highlight = false,
    this.activeDot = false,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final String? badge;
  final bool busy;
  final bool enabled;
  final bool highlight;
  final bool activeDot;

  @override
  Widget build(BuildContext context) {
    final active = enabled && !busy;
    return Expanded(
      child: Opacity(
        opacity: enabled ? 1.0 : 0.38,
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: active ? onTap : null,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Stack(
                clipBehavior: Clip.none,
                children: [
                  Container(
                    width: 44,
                    height: 44,
                    decoration: BoxDecoration(
                      color: highlight
                          ? appAccent.withValues(alpha: 0.14)
                          : appBackground,
                      borderRadius: BorderRadius.circular(13),
                      border: Border.all(
                        color: highlight
                            ? appAccent.withValues(alpha: 0.45)
                            : appLine,
                      ),
                    ),
                    child: busy
                        ? const Center(
                            child: SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: appAccent,
                              ),
                            ),
                          )
                        : Icon(
                            icon,
                            size: 20,
                            color: highlight ? appAccent : Colors.white,
                          ),
                  ),
                  if (badge != null && !busy)
                    Positioned(
                      right: -4,
                      top: -4,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 5,
                          vertical: 1,
                        ),
                        decoration: BoxDecoration(
                          color: appAccent,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          badge!,
                          style: monoMetaStyle(
                            fontSize: 9.5,
                            color: Colors.black,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                    ),
                  if (activeDot && badge == null && !busy)
                    Positioned(
                      right: 2,
                      top: 2,
                      child: Container(
                        width: 7,
                        height: 7,
                        decoration: const BoxDecoration(
                          color: appAccent,
                          shape: BoxShape.circle,
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 5),
              Text(
                label,
                maxLines: 1,
                softWrap: false,
                overflow: TextOverflow.ellipsis,
                style: GoogleFonts.inter(
                  color: highlight ? Colors.white : appTextMuted,
                  fontSize: 11,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ],
          ),
        ),
      ),
    ),
    );
  }
}

class _EmailRecipientDialog extends StatefulWidget {
  const _EmailRecipientDialog();

  @override
  State<_EmailRecipientDialog> createState() => _EmailRecipientDialogState();
}

class _EmailRecipientDialogState extends State<_EmailRecipientDialog> {
  final TextEditingController _emailController = TextEditingController();

  @override
  void dispose() {
    _emailController.dispose();
    super.dispose();
  }

  void _submit() {
    Navigator.pop(context, _emailController.text.trim());
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      backgroundColor: appSurface,
      title: Text(
        'Send to',
        style: GoogleFonts.spaceGrotesk(color: Colors.white),
      ),
      content: TextField(
        controller: _emailController,
        style: GoogleFonts.inter(color: Colors.white),
        textInputAction: TextInputAction.send,
        onSubmitted: (_) => _submit(),
        decoration: InputDecoration(
          hintText: 'Email address',
          hintStyle: GoogleFonts.inter(color: appTextMuted),
          enabledBorder: const UnderlineInputBorder(
            borderSide: BorderSide(color: appLine),
          ),
          focusedBorder: const UnderlineInputBorder(
            borderSide: BorderSide(color: appAccent),
          ),
        ),
        keyboardType: TextInputType.emailAddress,
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(
            'Cancel',
            style: GoogleFonts.inter(color: appTextMuted),
          ),
        ),
        TextButton(
          onPressed: _submit,
          child: Text(
            'Send',
            style: GoogleFonts.inter(
              color: appAccent,
              fontWeight: FontWeight.bold,
            ),
          ),
        ),
      ],
    );
  }
}
