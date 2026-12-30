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

class DocumentGridCard extends StatefulWidget {
  final ScanDocument document;
  final VoidCallback onTap;
  final VoidCallback onRename;
  final VoidCallback onDelete;
  final VoidCallback onAutoName;
  final bool isSelectionMode;
  final bool isSelected;

  const DocumentGridCard({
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
  State<DocumentGridCard> createState() => _DocumentGridCardState();
}

class _DocumentGridCardState extends State<DocumentGridCard> {
  String? _fileSizeLabel;

  @override
  void initState() {
    super.initState();
    _resolveSize();
  }

  @override
  void didUpdateWidget(covariant DocumentGridCard oldWidget) {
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
    final subtitleItems = <String>[
      '${document.pageCount} pg',
      _formatDate(document.createdAt),
      if (_fileSizeLabel != null) _fileSizeLabel!,
    ];

    return RepaintBoundary(
      child: PressableScale(
        pressedScale: 0.975,
        onTap: () {
          unawaited(HapticFeedback.lightImpact());
          widget.onTap();
        },
        onLongPress: _showQuickActions,
        child: AnimatedContainer(
          duration: AppMotion.fast,
          curve: AppMotion.enter,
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
          clipBehavior: Clip.antiAlias,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    Container(
                      color: appPaper,
                      child: AbsorbPointer(
                        child: document.filePath.toLowerCase().endsWith('.pdf')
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
                                    size: 28,
                                  ),
                                ),
                              ),
                      ),
                    ),
                    // Subtle top/bottom edge fades so the card blends smoothly into dark chrome.
                    Positioned(
                      left: 0,
                      right: 0,
                      bottom: 0,
                      height: 36,
                      child: IgnorePointer(
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter,
                              colors: [
                                appSurface.withValues(alpha: 0.0),
                                appSurface.withValues(alpha: 0.55),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                    if (widget.isSelectionMode)
                      Positioned(
                        top: 8,
                        right: 8,
                        child: AnimatedContainer(
                          duration: AppMotion.fast,
                          padding: const EdgeInsets.all(4),
                          decoration: BoxDecoration(
                            color:
                                widget.isSelected ? appAccent : Colors.black54,
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: widget.isSelected
                                  ? appAccent
                                  : Colors.white38,
                            ),
                          ),
                          child: Icon(
                            widget.isSelected
                                ? Icons.check_rounded
                                : Icons.circle_outlined,
                            size: 16,
                            color:
                                widget.isSelected ? Colors.black : Colors.white,
                          ),
                        ),
                      ),
                    if (!widget.isSelectionMode)
                      Positioned(
                        top: 6,
                        right: 6,
                        child: Container(
                          decoration: BoxDecoration(
                            color: appBackground.withValues(alpha: 0.72),
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: Colors.white.withValues(alpha: 0.14),
                            ),
                          ),
                          child: PopupMenuButton<String>(
                            icon: const Icon(
                              Icons.more_horiz,
                              color: Colors.white,
                              size: 18,
                            ),
                            padding: EdgeInsets.zero,
                            constraints: const BoxConstraints(
                              minWidth: 30,
                              minHeight: 30,
                            ),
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
                                        style: GoogleFonts.inter(
                                          color: Colors.white,
                                        ),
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
                                        style: GoogleFonts.inter(
                                          color: Colors.white,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                            onSelected: (value) {
                              if (value == 'move') {
                                unawaited(
                                  showMoveDocumentDialog(context, document),
                                );
                              } else if (value == 'autoname') {
                                widget.onAutoName();
                              }
                            },
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              Padding(
                padding: EdgeInsets.all(layout.isNarrow ? 8 : 10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      document.name,
                      style: GoogleFonts.spaceGrotesk(
                        fontSize: layout.isNarrow ? 13 : 14,
                        fontWeight: FontWeight.w600,
                        color: Colors.white,
                        letterSpacing: -0.15,
                      ),
                      softWrap: true,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 3),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Expanded(
                          child: RotatingSubtitle(
                            texts: subtitleItems,
                            style: monoMetaStyle(fontSize: 10.5),
                          ),
                        ),
                        if (document.isSynced)
                          const Tooltip(
                            message: 'Backed up to Drive',
                            child: Icon(
                              Icons.cloud_done_rounded,
                              color: appAccent,
                              size: 14,
                            ),
                          )
                        else if (document.needsResync)
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 5,
                              vertical: 1.5,
                            ),
                            decoration: BoxDecoration(
                              color: appAccent.withValues(alpha: 0.14),
                              borderRadius: BorderRadius.circular(5),
                              border: Border.all(
                                color: appAccent.withValues(alpha: 0.45),
                              ),
                            ),
                            child: Text(
                              'Edited',
                              style: monoMetaStyle(
                                fontSize: 9,
                                color: appAccent,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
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
