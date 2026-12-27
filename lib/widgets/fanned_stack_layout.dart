import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import '../core/responsive.dart';
import '../core/theme.dart';
import '../models/scan_document.dart';
import 'document_card.dart';

class FannedStackLayout extends StatefulWidget {
  final List<ScanDocument> documents;
  final bool isSelectionMode;
  final Set<String> selectedDocs;
  final Function(String) onSelect;
  final Function(ScanDocument) onTap;
  final Function(ScanDocument) onRename;
  final Function(String) onDelete;
  final Function(ScanDocument) onAutoName;
  final double bottomPadding;

  const FannedStackLayout({
    super.key,
    required this.documents,
    required this.isSelectionMode,
    required this.selectedDocs,
    required this.onSelect,
    required this.onTap,
    required this.onRename,
    required this.onDelete,
    required this.onAutoName,
    this.bottomPadding = 0,
  });

  @override
  State<FannedStackLayout> createState() => _FannedStackLayoutState();
}

class _FannedStackLayoutState extends State<FannedStackLayout> {
  bool _isFanned = true;

  @override
  void didUpdateWidget(FannedStackLayout oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.isSelectionMode && !oldWidget.isSelectionMode) {
      _isFanned = false;
    }
  }

  void _toggleFanned() {
    if (widget.isSelectionMode) return;
    unawaited(HapticFeedback.selectionClick());
    setState(() => _isFanned = !_isFanned);
  }

  Widget _buildCard(ScanDocument doc) {
    final isSelected = widget.selectedDocs.contains(doc.id);
    return DocumentCard(
      document: doc,
      isSelectionMode: widget.isSelectionMode,
      isSelected: isSelected,
      onTap: () {
        if (widget.isSelectionMode) {
          widget.onSelect(doc.id);
        } else {
          widget.onTap(doc);
        }
      },
      onRename: () {
        if (widget.isSelectionMode) {
          widget.onSelect(doc.id);
        } else {
          widget.onRename(doc);
        }
      },
      onDelete: () => widget.onDelete(doc.id),
      onAutoName: () {
        if (!widget.isSelectionMode) {
          widget.onAutoName(doc);
        }
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    if (widget.documents.isEmpty) return const SizedBox.shrink();

    final layout = AppLayout.of(context);
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    final duration = disableAnimations ? Duration.zero : AppMotion.normal;

    if (!_isFanned) {
      return ListView.separated(
        physics: const AlwaysScrollableScrollPhysics(
          parent: BouncingScrollPhysics(),
        ),
        scrollCacheExtent: const ScrollCacheExtent.pixels(480),
        padding: EdgeInsets.only(bottom: widget.bottomPadding),
        itemCount: widget.documents.length,
        separatorBuilder: (context, index) =>
            SizedBox(height: layout.cardSpacing),
        itemBuilder: (context, index) {
          return _buildCard(widget.documents[index]);
        },
      );
    }

    final displayCount = math.min(widget.documents.length, 4);
    final displayDocs =
        widget.documents.sublist(0, displayCount).reversed.toList();
    final stepDy = layout.isCompactHeight ? 11.0 : 14.0;
    final count = widget.documents.length;

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: _toggleFanned,
      child: Padding(
        padding: EdgeInsets.only(bottom: widget.bottomPadding),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: Stack(
                clipBehavior: Clip.none,
                children: List.generate(displayCount, (index) {
                  final reverseIndex = displayCount - 1 - index;
                  final doc = displayDocs[index];

                  final turns = reverseIndex == 0
                      ? 0.0
                      : (reverseIndex.isEven ? -0.0055 : 0.0055) * reverseIndex;
                  final dy = reverseIndex * stepDy;
                  final scale = (1.0 - (reverseIndex * 0.025)).clamp(0.88, 1.0);

                  return AnimatedPositioned(
                    key: ValueKey<String>(doc.id),
                    duration: duration,
                    curve: AppMotion.enter,
                    top: dy,
                    left: reverseIndex * 3.0,
                    right: reverseIndex * 3.0,
                    child: RepaintBoundary(
                      child: AnimatedRotation(
                        duration: duration,
                        curve: AppMotion.enter,
                        turns: turns,
                        child: AnimatedScale(
                          duration: duration,
                          curve: AppMotion.enter,
                          scale: scale,
                          child: IgnorePointer(
                            ignoring: true,
                            child: DocumentCard(
                              document: doc,
                              isSelectionMode: false,
                              isSelected: false,
                              onTap: () {},
                              onRename: () {},
                              onDelete: () {},
                              onAutoName: () {},
                            ),
                          ),
                        ),
                      ),
                    ),
                  );
                }),
              ),
            ),
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Center(
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: appSurface,
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(color: appLine),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(
                        Icons.layers_outlined,
                        color: appAccent,
                        size: 14,
                      ),
                      const SizedBox(width: 6),
                      Flexible(
                        child: Text(
                          'Tap stack to view $count scan${count == 1 ? '' : 's'}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: monoMetaStyle(fontSize: 11.5),
                        ),
                      ),
                      const SizedBox(width: 4),
                      const Icon(
                        Icons.keyboard_arrow_down_rounded,
                        color: appTextMuted,
                        size: 16,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
