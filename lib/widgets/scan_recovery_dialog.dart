import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';

import '../core/theme.dart';
import '../services/scanner_service.dart';

enum ScanRecoveryAction { retryWithoutFilters, importOriginalPhoto }

/// Clear recovery choices without exposing technical details by default.
class ScanRecoveryDialog extends StatefulWidget {
  const ScanRecoveryDialog({
    super.key,
    required this.feedback,
    required this.diagnostic,
    required this.canRetryWithoutFilters,
  });

  final ScannerFailureFeedback feedback;
  final String diagnostic;
  final bool canRetryWithoutFilters;

  @override
  State<ScanRecoveryDialog> createState() => _ScanRecoveryDialogState();
}

class _ScanRecoveryDialogState extends State<ScanRecoveryDialog> {
  bool _showDetails = false;
  bool _copied = false;
  bool _copyFailed = false;

  Future<void> _copyDiagnostic() async {
    try {
      await Clipboard.setData(ClipboardData(text: widget.diagnostic));
      if (mounted) {
        setState(() {
          _copied = true;
          _copyFailed = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _copyFailed = true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final feedback = widget.feedback;
    final canRetry =
        widget.canRetryWithoutFilters && feedback.allowRetryWithoutFilters;
    final canImport = feedback.allowImportOriginalPhoto;

    return AlertDialog(
      backgroundColor: appSurface,
      scrollable: true,
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
      title: Text(
        feedback.title,
        style: GoogleFonts.spaceGrotesk(
          color: Colors.white,
          fontWeight: FontWeight.bold,
        ),
      ),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            feedback.message,
            style: GoogleFonts.inter(color: Colors.white, fontSize: 14),
          ),
          const SizedBox(height: 12),
          TextButton.icon(
            key: const Key('scan-diagnostic-toggle'),
            onPressed: () => setState(() => _showDetails = !_showDetails),
            icon: Icon(
              _showDetails ? Icons.expand_less : Icons.expand_more,
              color: appTextMuted,
            ),
            label: Text(
              _showDetails
                  ? 'Hide technical details'
                  : 'Show technical details',
              style: GoogleFonts.inter(color: appTextMuted),
            ),
          ),
          if (_showDetails) ...[
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: appBackground,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: appLine),
              ),
              child: SelectableText(
                widget.diagnostic,
                style: GoogleFonts.jetBrainsMono(
                  color: appTextMuted,
                  fontSize: 11,
                ),
              ),
            ),
            TextButton.icon(
              style: TextButton.styleFrom(foregroundColor: appAccent),
              onPressed: _copyDiagnostic,
              icon: Icon(_copied ? Icons.check : Icons.copy, size: 18),
              label: Text(_copied ? 'Copied' : 'Copy diagnostics'),
            ),
            if (_copyFailed)
              const Text(
                'Could not copy. You can select the details above.',
                style: TextStyle(color: appTextMuted),
              ),
          ],
        ],
      ),
      actions: [
        if (canRetry || canImport)
          TextButton(
            style: TextButton.styleFrom(foregroundColor: appTextMuted),
            onPressed: () => Navigator.pop(context),
            child: const Text('Close'),
          ),
        if (canRetry && canImport)
          TextButton(
            style: TextButton.styleFrom(foregroundColor: Colors.white),
            onPressed: () =>
                Navigator.pop(context, ScanRecoveryAction.importOriginalPhoto),
            child: const Text('Import a photo'),
          ),
        ElevatedButton(
          style: ElevatedButton.styleFrom(
            backgroundColor: appAccent,
            foregroundColor: Colors.black,
          ),
          onPressed: () => Navigator.pop(
            context,
            canRetry
                ? ScanRecoveryAction.retryWithoutFilters
                : (canImport ? ScanRecoveryAction.importOriginalPhoto : null),
          ),
          child: Text(
            canRetry
                ? 'Retry without filters'
                : (canImport ? 'Import a photo' : 'Close'),
            style: GoogleFonts.inter(fontWeight: FontWeight.bold),
          ),
        ),
      ],
    );
  }
}
