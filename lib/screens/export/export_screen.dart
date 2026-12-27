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
import '../../widgets/app_pdf_viewer.dart';
import '../../widgets/biometric_wrapper.dart';
import '../../widgets/pressable_scale.dart';

class ExportScreen extends StatelessWidget {
  final ScanDocument document;
  final ExportService _exportService = ExportService();

  ExportScreen({super.key, required this.document});

  Future<void> _shareDocument(ScanDocument doc) async {
    await BiometricWrapper.runWithAuthBypass(
      () => SharePlus.instance.share(
        ShareParams(
          files: [XFile(doc.filePath)],
          text: 'Here is the scanned document: ${doc.name}',
        ),
      ),
    );
  }

  Future<void> _savePdf(BuildContext context, ScanDocument doc) async {
    try {
      await _exportService.saveToDownloads(
        doc.filePath,
        'IT_SCANS_${doc.name}_${doc.id}',
      );
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Saved successfully to Downloads!')),
        );
      }
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Failed to save: $e')),
        );
      }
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
                  'Recent Contacts',
                  style: GoogleFonts.spaceGrotesk(
                    color: Colors.white,
                    fontSize: 20,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 16),
                if (recentContacts.isEmpty)
                  Text(
                    'No recent contacts yet.',
                    style: GoogleFonts.inter(color: appTextMuted),
                  ),
                if (recentContacts.isNotEmpty)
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
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    onPressed: () => Navigator.pop(context, 'NEW_CONTACT'),
                    icon: const Icon(Icons.person_add, color: appAccent),
                    label: Text(
                      'Send to New Contact',
                      style: GoogleFonts.spaceGrotesk(color: Colors.white),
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
      messenger.clearSnackBars();
      messenger.showSnackBar(
        SnackBar(
          content: Text('Sending document...', style: GoogleFonts.inter()),
        ),
      );

      try {
        await shareService.shareDocument(
          doc.filePath,
          '${doc.name}.pdf',
          finalEmail,
        );

        if (context.mounted) {
          messenger.clearSnackBars();
          messenger.showSnackBar(
            SnackBar(
              content: Text(
                'Document sent to $finalEmail successfully!',
                style: GoogleFonts.inter(color: Colors.black),
              ),
              backgroundColor: appAccent,
            ),
          );
        }
      } catch (e) {
        if (context.mounted) {
          final errorMsg = e.toString().replaceAll('Exception: ', '');
          messenger.clearSnackBars();
          messenger.showSnackBar(
            SnackBar(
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
      (library) => library.findById(document.id) ?? document,
    );
    final isPdf = liveDoc.filePath.toLowerCase().endsWith('.pdf');

    return Scaffold(
      appBar: AppBar(
        title: const Text('Export'),
      ),
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: Padding(
                padding: EdgeInsets.symmetric(
                  horizontal: layout.horizontalPadding,
                  vertical: layout.tightGap,
                ),
                child: Builder(
                  builder: (context) {
                    final container = Container(
                      decoration: BoxDecoration(
                        color: appPaper,
                        borderRadius: BorderRadius.circular(10),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withValues(alpha: 0.45),
                            blurRadius: 16,
                            offset: const Offset(0, 8),
                          ),
                        ],
                      ),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(10),
                        child: isPdf
                            ? Container(
                                color: Colors.white,
                                padding: const EdgeInsets.all(6.0),
                                child: AppPdfViewer(
                                  filePath: liveDoc.filePath,
                                  isThumbnail: false,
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
            ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight: layout.height * 0.44,
              ),
              child: TweenAnimationBuilder<double>(
                duration: MediaQuery.disableAnimationsOf(context)
                    ? Duration.zero
                    : AppMotion.normal,
                curve: AppMotion.enter,
                tween: Tween<double>(begin: 0.0, end: 1.0),
                builder: (context, value, child) => Opacity(
                  opacity: value,
                  child: Transform.translate(
                    offset: Offset(0, (1.0 - value) * 18.0),
                    child: child,
                  ),
                ),
                child: Container(
                  padding: EdgeInsets.fromLTRB(
                    layout.horizontalPadding,
                    layout.isCompactHeight ? 14 : 18,
                    layout.horizontalPadding,
                    layout.isCompactHeight ? 12 : 16,
                  ),
                  decoration: const BoxDecoration(
                    color: appSurface,
                    borderRadius:
                        BorderRadius.vertical(top: Radius.circular(22)),
                    border: Border(
                      top: BorderSide(color: appLine),
                    ),
                  ),
                  child: SingleChildScrollView(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          liveDoc.name,
                          style: GoogleFonts.spaceGrotesk(
                            fontSize: layout.exportTitleFontSize,
                            fontWeight: FontWeight.bold,
                            color: Colors.white,
                            letterSpacing: -0.25,
                          ),
                          softWrap: true,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          textAlign: TextAlign.center,
                        ),
                        const SizedBox(height: 6),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: appBackground,
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(color: appLine),
                          ),
                          child: Text(
                            '${liveDoc.pageCount} page(s)${isPdf && liveDoc.pageCount > 1 ? ' • swipe left/right' : ''}',
                            textAlign: TextAlign.center,
                            style: monoMetaStyle(fontSize: 11.5),
                          ),
                        ),
                        SizedBox(height: layout.isCompactHeight ? 14 : 18),
                        Builder(
                          builder: (context) {
                            final textScale =
                                MediaQuery.textScalerOf(context).scale(1.0);
                            final stackButtons =
                                textScale > 1.2 && layout.width < 420;

                            final shareButton = PressableScale(
                              pressedScale: 0.96,
                              haptic: true,
                              child: OutlinedButton.icon(
                                onPressed: () => _shareDocument(liveDoc),
                                icon: const Icon(
                                  Icons.share_rounded,
                                  color: Colors.blueAccent,
                                  size: 19,
                                ),
                                label: Text(
                                  'Share',
                                  softWrap: true,
                                  maxLines: 2,
                                  textAlign: TextAlign.center,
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
                                  backgroundColor:
                                      Colors.blueAccent.withValues(alpha: 0.12),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(13),
                                  ),
                                ),
                              ),
                            );

                            final saveButton = PressableScale(
                              pressedScale: 0.96,
                              haptic: true,
                              child: ElevatedButton.icon(
                                onPressed: () => _savePdf(context, liveDoc),
                                icon: const Icon(
                                  Icons.picture_as_pdf_rounded,
                                  color: Colors.black,
                                  size: 19,
                                ),
                                label: Text(
                                  'Save PDF',
                                  softWrap: true,
                                  maxLines: 2,
                                  textAlign: TextAlign.center,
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
                                  const SizedBox(height: 10),
                                  saveButton,
                                ],
                              );
                            }

                            return Row(
                              children: [
                                Expanded(child: shareButton),
                                const SizedBox(width: 12),
                                Expanded(child: saveButton),
                              ],
                            );
                          },
                        ),
                      Consumer<AuthProvider>(
                        builder: (context, auth, child) {
                          if (!auth.isSignedIn) return const SizedBox.shrink();

                          return Padding(
                            padding: const EdgeInsets.only(top: 10),
                            child: SizedBox(
                              width: double.infinity,
                              child: OutlinedButton.icon(
                                onPressed: () async {
                                  final driveId = await auth.syncService
                                      .uploadDocument(liveDoc);
                                  if (context.mounted) {
                                    if (driveId != null) {
                                      unawaited(
                                        context
                                            .read<LibraryProvider>()
                                            .updateSyncStatus(
                                              liveDoc.id,
                                              true,
                                              driveId: driveId,
                                            ),
                                      );
                                    }
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      SnackBar(
                                        content: Text(
                                          driveId != null
                                              ? 'Backed up to Google Drive!'
                                              : 'Failed to backup to Drive',
                                          style: GoogleFonts.inter(),
                                        ),
                                        backgroundColor: driveId != null
                                            ? Colors.green
                                            : Colors.red,
                                        duration: const Duration(seconds: 2),
                                      ),
                                    );
                                  }
                                },
                                icon: const Icon(
                                  Icons.cloud_upload,
                                  color: appAccent,
                                  size: 19,
                                ),
                                label: Text(
                                  'Backup to Drive',
                                  style: GoogleFonts.spaceGrotesk(
                                    fontWeight: FontWeight.bold,
                                    color: Colors.white,
                                  ),
                                ),
                                style: OutlinedButton.styleFrom(
                                  foregroundColor: Colors.white,
                                  side: const BorderSide(color: appLine),
                                  padding:
                                      const EdgeInsets.symmetric(vertical: 12),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                ),
                              ),
                            ),
                          );
                        },
                      ),
                      const SizedBox(height: 10),
                      SizedBox(
                        width: double.infinity,
                        child: OutlinedButton.icon(
                          onPressed: () => _sendToUser(context, liveDoc),
                          icon: const Icon(
                            Icons.send_rounded,
                            color: Colors.blueAccent,
                            size: 19,
                          ),
                          label: Text(
                            'Direct Send to User',
                            style: GoogleFonts.spaceGrotesk(
                              fontWeight: FontWeight.bold,
                              color: Colors.white,
                            ),
                          ),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: Colors.white,
                            side: const BorderSide(color: appLine),
                            padding: const EdgeInsets.symmetric(vertical: 12),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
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
        'Send to User',
        style: GoogleFonts.spaceGrotesk(color: Colors.white),
      ),
      content: TextField(
        controller: _emailController,
        style: GoogleFonts.inter(color: Colors.white),
        textInputAction: TextInputAction.send,
        onSubmitted: (_) => _submit(),
        decoration: InputDecoration(
          hintText: 'Enter recipient email',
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
