import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:share_plus/share_plus.dart';
import '../../core/file_size_cache.dart';
import '../../core/theme.dart';
import '../../models/scan_document.dart';
import '../../services/export_service.dart';
import '../../widgets/biometric_wrapper.dart';
import '../../widgets/pressable_scale.dart';

enum _ExportFormat { pdf, jpgAll, jpgCurrent }

/// Calm, icon-first export sheet: format pills, compact 4-tier size bar with
/// live output size, optional PDF lock toggle, and Share / Save actions.
class ExportOptionsSheet extends StatefulWidget {
  const ExportOptionsSheet({
    super.key,
    required this.document,
    required this.currentPageIndex,
    this.exportService,
  });

  final ScanDocument document;
  final int currentPageIndex;
  final ExportService? exportService;

  static Future<void> show(
    BuildContext context, {
    required ScanDocument document,
    required int currentPageIndex,
    ExportService? exportService,
  }) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => ExportOptionsSheet(
        document: document,
        currentPageIndex: currentPageIndex,
        exportService: exportService,
      ),
    );
  }

  @override
  State<ExportOptionsSheet> createState() => _ExportOptionsSheetState();
}

class _ExportOptionsSheetState extends State<ExportOptionsSheet> {
  late final ExportService _exportService;
  _ExportFormat _format = _ExportFormat.pdf;
  ExportQualityPreset _preset = ExportQualityPreset.original;

  int _originalBytes = 0;
  final Map<ExportQualityPreset, ExportArtifact> _pdfCache = {};
  final Set<String> _tempPaths = {};
  final TextEditingController _passwordController = TextEditingController();
  bool _protectWithPassword = false;
  bool _obscurePassword = true;
  bool _isEstimating = false;
  bool _isExporting = false;

  @override
  void initState() {
    super.initState();
    _exportService = widget.exportService ?? ExportService();
    unawaited(_initOriginalSize());
  }

  @override
  void dispose() {
    _passwordController.dispose();
    for (final path in _tempPaths) {
      try {
        final f = File(path);
        if (f.existsSync()) f.deleteSync();
      } catch (_) {}
    }
    _tempPaths.clear();
    super.dispose();
  }

  Future<void> _initOriginalSize() async {
    try {
      final size = await File(widget.document.filePath).length();
      if (!mounted) return;
      setState(() => _originalBytes = size);
      if (widget.document.filePath.toLowerCase().endsWith('.pdf')) {
        _pdfCache[ExportQualityPreset.original] = ExportArtifact(
          path: widget.document.filePath,
          byteSize: size,
          isTemp: false,
        );
      }
    } catch (_) {}
  }

  Future<void> _selectPreset(ExportQualityPreset preset) async {
    if (_isExporting || _preset == preset) return;
    unawaited(HapticFeedback.selectionClick());
    setState(() => _preset = preset);

    if (_format == _ExportFormat.pdf && !_pdfCache.containsKey(preset)) {
      await _ensurePdfArtifact(preset);
    }
  }

  Future<ExportArtifact?> _ensurePdfArtifact(ExportQualityPreset preset) async {
    final cached = _pdfCache[preset];
    if (cached != null) return cached;

    setState(() => _isEstimating = true);
    try {
      final artifact = await _exportService.exportPdfWithPreset(
        sourcePath: widget.document.filePath,
        preset: preset,
      );
      if (artifact.isTemp) _tempPaths.add(artifact.path);
      if (!mounted) return artifact;
      setState(() {
        _pdfCache[preset] = artifact;
        _isEstimating = false;
      });
      return artifact;
    } catch (_) {
      if (mounted) {
        setState(() => _isEstimating = false);
        ScaffoldMessenger.of(context)
          ..clearSnackBars()
          ..showSnackBar(
            SnackBar(
              persist: false,
              content: Text(
                'Couldn’t prepare ${_shortLabel(preset)} PDF',
                style: GoogleFonts.inter(),
              ),
            ),
          );
      }
      return null;
    }
  }

  String _shortLabel(ExportQualityPreset preset) {
    switch (preset) {
      case ExportQualityPreset.original:
        return 'Max';
      case ExportQualityPreset.balanced:
        return 'Crisp';
      case ExportQualityPreset.compact:
        return 'Lite';
      case ExportQualityPreset.tiny:
        return 'Tiny';
    }
  }

  IconData _iconFor(ExportQualityPreset preset) {
    switch (preset) {
      case ExportQualityPreset.original:
        return Icons.hd_outlined;
      case ExportQualityPreset.balanced:
        return Icons.auto_awesome_outlined;
      case ExportQualityPreset.compact:
        return Icons.compress_rounded;
      case ExportQualityPreset.tiny:
        return Icons.bolt_rounded;
    }
  }

  Future<void> _executeExport({required bool share}) async {
    if (_isExporting) return;
    setState(() => _isExporting = true);
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    final baseName = 'IT_SCANS_${widget.document.name}_${widget.document.id}';

    try {
      final activePassword =
          _protectWithPassword ? _passwordController.text.trim() : '';
      if (_format == _ExportFormat.pdf &&
          _protectWithPassword &&
          activePassword.isEmpty) {
        setState(() => _isExporting = false);
        messenger
          ..clearSnackBars()
          ..showSnackBar(
            SnackBar(
              persist: false,
              content: Text(
                'Enter a password first',
                style: GoogleFonts.inter(),
              ),
            ),
          );
        return;
      }

      if (_format == _ExportFormat.pdf) {
        final artifact = activePassword.isNotEmpty
            ? await _exportService.exportPdfWithPreset(
                sourcePath: widget.document.filePath,
                preset: _preset,
                password: activePassword,
              )
            : await _ensurePdfArtifact(_preset);
        if (artifact != null && artifact.isTemp) _tempPaths.add(artifact.path);
        if (artifact == null) {
          if (mounted) setState(() => _isExporting = false);
          return;
        }
        if (share) {
          await BiometricWrapper.runWithAuthBypass(
            () => SharePlus.instance.share(
              ShareParams(
                files: [XFile(artifact.path)],
                text: widget.document.name,
              ),
            ),
          );
        } else {
          final saved = await _exportService.saveToDownloads(
            artifact.path,
            activePassword.isNotEmpty ? '${baseName}_locked' : baseName,
          );
          if (saved != null && mounted) {
            navigator.pop();
            messenger
              ..clearSnackBars()
              ..showSnackBar(
                SnackBar(
                  persist: false,
                  backgroundColor: appAccent,
                  content: Text(
                    activePassword.isNotEmpty
                        ? 'Saved locked PDF (${FileSizeCache.formatBytes(artifact.byteSize)})'
                        : 'Saved (${FileSizeCache.formatBytes(artifact.byteSize)})',
                    style: GoogleFonts.inter(
                      color: Colors.black,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              );
          }
        }
      } else {
        final pageIdx = _format == _ExportFormat.jpgCurrent
            ? widget.currentPageIndex.clamp(
                0,
                (widget.document.pageCount - 1).clamp(0, 9999),
              )
            : null;
        final artifacts = await _exportService.exportPagesAsJpg(
          sourcePath: widget.document.filePath,
          preset: _preset,
          singlePageIndex: pageIdx,
        );
        for (final a in artifacts) {
          if (a.isTemp) _tempPaths.add(a.path);
        }
        final paths = artifacts.map((a) => a.path).toList();
        if (share) {
          await BiometricWrapper.runWithAuthBypass(
            () => SharePlus.instance.share(
              ShareParams(
                files: paths.map(XFile.new).toList(),
                text: widget.document.name,
              ),
            ),
          );
        } else {
          final savedPaths = await _exportService.saveMultipleToDownloads(
            paths,
            pageIdx != null ? '${baseName}_p${pageIdx + 1}' : baseName,
          );
          if (savedPaths.isNotEmpty && mounted) {
            navigator.pop();
            messenger
              ..clearSnackBars()
              ..showSnackBar(
                SnackBar(
                  persist: false,
                  backgroundColor: appAccent,
                  content: Text(
                    'Saved ${savedPaths.length} JPG${savedPaths.length == 1 ? '' : 's'}',
                    style: GoogleFonts.inter(
                      color: Colors.black,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              );
          }
        }
      }
    } catch (e) {
      if (mounted) {
        messenger
          ..clearSnackBars()
          ..showSnackBar(
            SnackBar(
              persist: false,
              content: Text('Export failed', style: GoogleFonts.inter()),
            ),
          );
      }
    } finally {
      if (mounted) setState(() => _isExporting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final safePageNum = widget.currentPageIndex.clamp(
          0,
          (widget.document.pageCount - 1).clamp(0, 9999),
        ) +
        1;
    final activePdf = _pdfCache[_preset];
    final savings = (_format == _ExportFormat.pdf &&
            activePdf != null &&
            _originalBytes > 0)
        ? ExportService.savingsPercent(_originalBytes, activePdf.byteSize)
        : 0;

    return Container(
      decoration: const BoxDecoration(
        color: appSurface,
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
        border: Border(top: BorderSide(color: appLine)),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: EdgeInsets.fromLTRB(
            20,
            10,
            20,
            16 + MediaQuery.viewInsetsOf(context).bottom,
          ),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Center(
                  child: Container(
                    width: 38,
                    height: 4,
                    decoration: BoxDecoration(
                      color: appLineStrong,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                // Header + live size pill
                Row(
                  children: [
                    Text(
                      'Export',
                      style: GoogleFonts.spaceGrotesk(
                        color: Colors.white,
                        fontSize: 20,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const Spacer(),
                    if (_isEstimating)
                      const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: appAccent,
                        ),
                      )
                    else if (_format == _ExportFormat.pdf && activePdf != null)
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: savings > 0
                              ? Colors.green.withValues(alpha: 0.14)
                              : appBackground,
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color: savings > 0
                                ? Colors.green.withValues(alpha: 0.4)
                                : appLine,
                          ),
                        ),
                        child: Text(
                          savings > 0
                              ? '${FileSizeCache.formatBytes(activePdf.byteSize)}  -$savings%'
                              : FileSizeCache.formatBytes(activePdf.byteSize),
                          style: monoMetaStyle(
                            fontSize: 11.5,
                            color: savings > 0
                                ? Colors.greenAccent
                                : Colors.white,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      )
                    else if (_originalBytes > 0)
                      Text(
                        FileSizeCache.formatBytes(_originalBytes),
                        style: monoMetaStyle(fontSize: 11.5),
                      ),
                  ],
                ),
                const SizedBox(height: 14),
                // Icon format selector
                Row(
                  children: [
                    _FormatPill(
                      icon: Icons.picture_as_pdf_rounded,
                      label: 'PDF',
                      selected: _format == _ExportFormat.pdf,
                      onTap: () => setState(() => _format = _ExportFormat.pdf),
                    ),
                    const SizedBox(width: 8),
                    _FormatPill(
                      icon: Icons.collections_outlined,
                      label: widget.document.pageCount > 1 ? 'JPGs' : 'JPG',
                      selected: _format == _ExportFormat.jpgAll,
                      onTap: () =>
                          setState(() => _format = _ExportFormat.jpgAll),
                    ),
                    if (widget.document.pageCount > 1) ...[
                      const SizedBox(width: 8),
                      _FormatPill(
                        icon: Icons.image_outlined,
                        label: 'p.$safePageNum',
                        selected: _format == _ExportFormat.jpgCurrent,
                        onTap: () =>
                            setState(() => _format = _ExportFormat.jpgCurrent),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 12),
                // Compact 4-tile visual quality bar
                Row(
                  children: [
                    for (var i = 0;
                        i < ExportQualityPreset.values.length;
                        i++) ...[
                      if (i > 0) const SizedBox(width: 8),
                      Expanded(
                        child: _QualityTile(
                          icon: _iconFor(ExportQualityPreset.values[i]),
                          label: _shortLabel(ExportQualityPreset.values[i]),
                          selected: _preset == ExportQualityPreset.values[i],
                          onTap: () =>
                              _selectPreset(ExportQualityPreset.values[i]),
                        ),
                      ),
                    ],
                  ],
                ),
                // Compact Lock toggle for PDF
                if (_format == _ExportFormat.pdf) ...[
                  const SizedBox(height: 12),
                  AnimatedContainer(
                    duration: AppMotion.fast,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: _protectWithPassword
                          ? appAccent.withValues(alpha: 0.08)
                          : appBackground,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: _protectWithPassword
                            ? appAccent.withValues(alpha: 0.45)
                            : appLine,
                      ),
                    ),
                    child: Column(
                      children: [
                        Row(
                          children: [
                            Icon(
                              _protectWithPassword
                                  ? Icons.lock_rounded
                                  : Icons.lock_open_rounded,
                              color: _protectWithPassword
                                  ? appAccent
                                  : appTextMuted,
                              size: 18,
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                'Lock PDF',
                                style: GoogleFonts.spaceGrotesk(
                                  color: Colors.white,
                                  fontWeight: FontWeight.w600,
                                  fontSize: 13.5,
                                ),
                              ),
                            ),
                            Switch(
                              value: _protectWithPassword,
                              activeThumbColor: appAccent,
                              onChanged: _isExporting
                                  ? null
                                  : (v) => setState(
                                        () => _protectWithPassword = v,
                                      ),
                            ),
                          ],
                        ),
                        if (_protectWithPassword) ...[
                          TextField(
                            controller: _passwordController,
                            obscureText: _obscurePassword,
                            style: GoogleFonts.inter(
                              color: Colors.white,
                              fontSize: 14,
                            ),
                            decoration: InputDecoration(
                              hintText: 'Password',
                              hintStyle: GoogleFonts.inter(
                                color: appTextMuted,
                                fontSize: 13,
                              ),
                              isDense: true,
                              contentPadding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 10,
                              ),
                              filled: true,
                              fillColor: appSurface,
                              border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(9),
                                borderSide:
                                    const BorderSide(color: appLineStrong),
                              ),
                              focusedBorder: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(9),
                                borderSide: const BorderSide(color: appAccent),
                              ),
                              suffixIcon: IconButton(
                                icon: Icon(
                                  _obscurePassword
                                      ? Icons.visibility_outlined
                                      : Icons.visibility_off_outlined,
                                  size: 18,
                                  color: appTextMuted,
                                ),
                                onPressed: () => setState(
                                  () => _obscurePassword = !_obscurePassword,
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(height: 8),
                        ],
                      ],
                    ),
                  ),
                ],
                const SizedBox(height: 14),
                Row(
                  children: [
                    SizedBox(
                      height: 48,
                      child: PressableScale(
                        pressedScale: 0.96,
                        haptic: true,
                        child: OutlinedButton(
                          onPressed: _isExporting
                              ? null
                              : () => _executeExport(share: true),
                          style: OutlinedButton.styleFrom(
                            side: const BorderSide(color: appLineStrong),
                            backgroundColor: appSurfaceElevated,
                            padding: const EdgeInsets.symmetric(horizontal: 18),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(13),
                            ),
                          ),
                          child: const Icon(
                            Icons.share_rounded,
                            color: Colors.white,
                            size: 20,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: SizedBox(
                        height: 48,
                        child: PressableScale(
                          pressedScale: 0.96,
                          haptic: true,
                          child: ElevatedButton.icon(
                            onPressed: _isExporting
                                ? null
                                : () => _executeExport(share: false),
                            icon: _isExporting
                                ? const SizedBox(
                                    width: 17,
                                    height: 17,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                      color: Colors.black,
                                    ),
                                  )
                                : const Icon(
                                    Icons.download_rounded,
                                    color: Colors.black,
                                    size: 20,
                                  ),
                            label: Text(
                              _isExporting ? 'Saving...' : 'Save',
                              style: GoogleFonts.spaceGrotesk(
                                color: Colors.black,
                                fontWeight: FontWeight.bold,
                                fontSize: 15,
                              ),
                            ),
                            style: ElevatedButton.styleFrom(
                              backgroundColor: appAccent,
                              elevation: 0,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(13),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _FormatPill extends StatelessWidget {
  const _FormatPill({
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: onTap,
        child: AnimatedContainer(
          duration: AppMotion.fast,
          padding: const EdgeInsets.symmetric(vertical: 10),
          decoration: BoxDecoration(
            color: selected
                ? appAccent.withValues(alpha: 0.16)
                : appSurfaceElevated,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: selected ? appAccent : appLine,
            ),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                icon,
                size: 16,
                color: selected ? appAccent : Colors.white70,
              ),
              const SizedBox(width: 6),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: GoogleFonts.spaceGrotesk(
                  color: selected ? appAccent : Colors.white70,
                  fontWeight: FontWeight.bold,
                  fontSize: 12.5,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _QualityTile extends StatelessWidget {
  const _QualityTile({
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(11),
      onTap: onTap,
      child: AnimatedContainer(
        duration: AppMotion.fast,
        padding: const EdgeInsets.symmetric(vertical: 10),
        decoration: BoxDecoration(
          color: selected ? appAccent.withValues(alpha: 0.14) : appBackground,
          borderRadius: BorderRadius.circular(11),
          border: Border.all(
            color: selected ? appAccent : appLine,
            width: selected ? 1.5 : 1.0,
          ),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              icon,
              size: 19,
              color: selected ? appAccent : appTextMuted,
            ),
            const SizedBox(height: 4),
            Text(
              label,
              maxLines: 1,
              softWrap: false,
              style: GoogleFonts.spaceGrotesk(
                color: selected ? Colors.white : appTextMuted,
                fontWeight: FontWeight.bold,
                fontSize: 12,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
