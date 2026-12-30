import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import '../core/file_size_cache.dart';
import '../core/responsive.dart';
import '../core/theme.dart';
import '../models/scan_document.dart';
import 'app_pdf_viewer.dart';
import 'move_document_dialog.dart';
import 'pressable_scale.dart';
import 'rotating_subtitle.dart';

class DocumentCard extends StatefulWidget {
  final ScanDocument document;
  final VoidCallback onTap;
  final VoidCallback onRename;
  final VoidCallback onDelete;
  final VoidCallback onAutoName;
  final bool isSelectionMode;
  final bool isSelected;

  const DocumentCard({
    super.key,
    required this.document,
    required this.onTap,
    required this.onRename,
    required this.onDelete,
    required this.onAutoName,
    this.isSelectionMode = false,
    this.isSelected = false,
  });

  @override
  State<DocumentCard> createState() => _DocumentCardState();
}

class _DocumentCardState extends State<DocumentCard> {
  String? _fileSizeLabel;

  @override
  void initState() {
    super.initState();
    _resolveSize();
  }

  @override
  void didUpdateWidget(covariant DocumentCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.document.filePath != widget.document.filePath) {
      _resolveSize();
    }
  }

  void _resolveSize() {
    final path = widget.document.filePath;
    _fileSizeLabel = FileSizeCache.getCached(
      path,
      onResolved: (formatted) {
        if (mounted && widget.document.filePath == path) {
          setState(() => _fileSizeLabel = formatted);
        }
      },
    );
  }

  void _showQuickActions() {
    if (widget.isSelectionMode) return;
    unawaited(HapticFeedback.selectionClick());
    unawaited(
      showModalBottomSheet<void>(
        context: context,
        backgroundColor: appSurface,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
          side: BorderSide(color: appLine),
        ),
        builder: (context) => SafeArea(
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 12.0),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 36,
                  height: 4,
                  margin: const EdgeInsets.only(bottom: 10),
                  decoration: BoxDecoration(
                    color: appLineStrong,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
                ListTile(
                  leading: const Icon(Icons.share, color: Colors.blueAccent),
                  title: Text(
                    'Open / Share',
                    style: GoogleFonts.inter(color: Colors.white, fontSize: 16),
                  ),
                  onTap: () {
                    Navigator.pop(context);
                    widget.onTap();
                  },
                ),
                ListTile(
                  leading: const Icon(Icons.edit, color: Colors.white),
                  title: Text(
                    'Rename',
                    style: GoogleFonts.inter(color: Colors.white, fontSize: 16),
                  ),
                  onTap: () {
                    Navigator.pop(context);
                    widget.onRename();
                  },
                ),
                ListTile(
                  leading: const Icon(Icons.auto_awesome, color: appAccent),
                  title: Text(
                    'Auto-Name (AI)',
                    style: GoogleFonts.inter(color: Colors.white, fontSize: 16),
                  ),
                  onTap: () {
                    Navigator.pop(context);
                    widget.onAutoName();
                  },
                ),
                ListTile(
                  leading: const Icon(Icons.delete, color: Colors.redAccent),
                  title: Text(
                    'Delete',
                    style: GoogleFonts.inter(
                      color: Colors.redAccent,
                      fontSize: 16,
                    ),
                  ),
                  onTap: () {
                    Navigator.pop(context);
                    widget.onDelete();
                  },
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final document = widget.document;
    final layout = AppLayout.of(context);
    final isPdf = document.filePath.toLowerCase().endsWith('.pdf');
    final thumbnail = RepaintBoundary(
      child: AnimatedContainer(
        duration: AppMotion.fast,
        curve: AppMotion.enter,
        width: layout.thumbWidth,
        height: layout.thumbHeight,
        decoration: BoxDecoration(
          color: widget.isSelected ? appAccent : appPaper,
          borderRadius: BorderRadius.circular(5),
          border: Border.all(
            color: widget.isSelected
                ? appAccent
                : Colors.white.withValues(alpha: 0.1),
            width: 0.8,
          ),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.35),
              blurRadius: 6,
              offset: const Offset(0, 2),
            ),
          ],
        ),
        clipBehavior: Clip.antiAlias,
        child: widget.isSelectionMode
            ? Center(
                child: AnimatedSwitcher(
                  duration: AppMotion.fast,
                  child: Icon(
                    widget.isSelected
                        ? Icons.check_rounded
                        : Icons.circle_outlined,
                    key: ValueKey<bool>(widget.isSelected),
                    color: widget.isSelected ? Colors.black : appTextMuted,
                    size: 20,
                  ),
                ),
              )
            : AbsorbPointer(
                child: isPdf
                    ? AppPdfViewer(
                        filePath: document.filePath,
                        isThumbnail: true,
                      )
                    : Image.file(
                        File(document.filePath),
                        fit: BoxFit.cover,
                        gaplessPlayback: true,
                        errorBuilder: (_, __, ___) => const Center(
                          child: Icon(
                            Icons.broken_image_outlined,
                            color: appTextMuted,
                            size: 20,
                          ),
                        ),
                      ),
              ),
      ),
    );

    final subtitleItems = <String>[
      '${document.pageCount} page${document.pageCount > 1 ? 's' : ''}',
      _formatDate(document.createdAt),
      if (_fileSizeLabel != null) _fileSizeLabel!,
    ];

    return Dismissible(
      key: Key(document.id),
      direction: widget.isSelectionMode
          ? DismissDirection.none
          : DismissDirection.endToStart,
      background: Container(
        alignment: Alignment.centerRight,
        padding: const EdgeInsets.only(right: 20),
        decoration: BoxDecoration(
          color: Colors.redAccent.withValues(alpha: 0.9),
          borderRadius: BorderRadius.circular(14),
        ),
        child: const Icon(Icons.delete_sweep, color: Colors.white, size: 26),
      ),
      onDismissed: (_) => widget.onDelete(),
      child: PressableScale(
        pressedScale: 0.982,
        onTap: () {
          unawaited(HapticFeedback.lightImpact());
          widget.onTap();
        },
        onLongPress: _showQuickActions,
        child: AnimatedContainer(
          duration: AppMotion.fast,
          curve: AppMotion.enter,
          padding: EdgeInsets.all(layout.cardPadding),
          decoration: BoxDecoration(
            color: widget.isSelected
                ? appAccent.withValues(alpha: 0.1)
                : appSurface,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: widget.isSelected ? appAccent : appLine,
            ),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.28),
                blurRadius: 10,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          child: Row(
            children: [
              isPdf
                  ? thumbnail
                  : Hero(tag: 'card_${document.id}', child: thumbnail),
              SizedBox(width: layout.isNarrow ? 10 : 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      document.name,
                      style: GoogleFonts.spaceGrotesk(
                        fontSize: layout.isNarrow ? 14 : 15,
                        fontWeight: FontWeight.w600,
                        color: Colors.white,
                        letterSpacing: -0.15,
                      ),
                      softWrap: true,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 4),
                    Row(
                      children: [
                        Expanded(
                          child: RotatingSubtitle(
                            texts: subtitleItems,
                            style: monoMetaStyle(
                              fontSize: layout.isNarrow ? 11 : 11.5,
                            ),
                          ),
                        ),
                        if (document.isSynced) ...[
                          const SizedBox(width: 6),
                          const Tooltip(
                            message: 'Backed up to Drive',
                            child: Icon(
                              Icons.cloud_done_rounded,
                              color: appAccent,
                              size: 15,
                            ),
                          ),
                        ] else if (document.needsResync) ...[
                          const SizedBox(width: 6),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: appAccent.withValues(alpha: 0.14),
                              borderRadius: BorderRadius.circular(6),
                              border: Border.all(
                                color: appAccent.withValues(alpha: 0.45),
                              ),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(
                                  Icons.cloud_upload_rounded,
                                  color: appAccent,
                                  size: 11,
                                ),
                                const SizedBox(width: 3),
                                Text(
                                  'Edited',
                                  style: monoMetaStyle(
                                    fontSize: 9.5,
                                    color: appAccent,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ],
                    ),
                  ],
                ),
              ),
              if (!widget.isSelectionMode)
                PopupMenuButton<String>(
                  icon: const Icon(Icons.more_horiz, color: appTextMuted),
                  padding: EdgeInsets.zero,
                  constraints:
                      const BoxConstraints(minWidth: 32, minHeight: 32),
                  color: appSurfaceElevated,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                    side: const BorderSide(color: appLine),
                  ),
                  itemBuilder: (context) => [
                    PopupMenuItem(
                      value: 'move',
                      child: Row(
                        children: [
                          const Icon(
                            Icons.drive_file_move_outline,
                            size: 18,
                            color: Colors.white,
                          ),
                          const SizedBox(width: 12),
                          Flexible(
                            child: Text(
                              'Move',
                              style: GoogleFonts.inter(color: Colors.white),
                            ),
                          ),
                        ],
                      ),
                    ),
                    PopupMenuItem(
                      value: 'autoname',
                      child: Row(
                        children: [
                          const Icon(
                            Icons.auto_awesome,
                            size: 18,
                            color: appAccent,
                          ),
                          const SizedBox(width: 12),
                          Flexible(
                            child: Text(
                              'Auto-Name',
                              style: GoogleFonts.inter(color: Colors.white),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                  onSelected: (value) {
                    if (value == 'move') {
                      unawaited(showMoveDocumentDialog(context, document));
                    } else if (value == 'autoname') {
                      widget.onAutoName();
                    }
                  },
                )
              else
                const Icon(Icons.chevron_right, color: appTextMuted),
            ],
          ),
        ),
      ),
    );
  }

  String _formatDate(DateTime date) {
    final now = DateTime.now();
    final difference = now.difference(date);

    final hour = date.hour;
    final minute = date.minute.toString().padLeft(2, '0');
    final amPm = hour >= 12 ? 'PM' : 'AM';
    final hour12 = hour == 0 ? 12 : (hour > 12 ? hour - 12 : hour);
    final timeStr = '$hour12:$minute $amPm';

    if (difference.inDays == 0 && now.day == date.day) {
      return 'Today, $timeStr';
    } else if (difference.inDays <= 1 && now.day != date.day) {
      return 'Yesterday, $timeStr';
    } else {
      return '${date.day}/${date.month}/${date.year}, $timeStr';
    }
  }
}
