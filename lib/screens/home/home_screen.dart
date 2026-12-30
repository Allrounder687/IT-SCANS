import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:provider/provider.dart';
import '../../core/responsive.dart';
import '../../core/theme.dart';
import '../../models/scan_document.dart';
import '../../providers/accessibility_provider.dart';
import '../../providers/auth_provider.dart';
import '../../providers/inbox_provider.dart';
import '../../providers/library_provider.dart';
import '../../providers/monetization_provider.dart';
import '../../services/ocr_service.dart';
import '../../services/pdf_page_service.dart';
import '../../services/scanner_service.dart';
import '../../services/update_service.dart';
import '../../widgets/beam_wipe_overlay.dart';
import '../../widgets/biometric_wrapper.dart';
import '../../widgets/document_card.dart';
import '../../widgets/document_grid_card.dart';
import '../../widgets/fanned_stack_layout.dart';
import '../../widgets/pressable_scale.dart';
import '../../widgets/scan_button.dart';
import '../export/export_screen.dart';
import '../inbox/inbox_screen.dart';
import '../paywall/paywall_screen.dart';
import '../settings/settings_screen.dart';

enum ViewMode { stack, list, grid }

enum _ScanRecoveryAction { retryWithoutFilters, importOriginalPhoto }

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  bool _isSelectionMode = false;
  bool _isResyncing = false;
  final Set<String> _selectedDocs = {};
  final _scannerService = ScannerService();
  final _ocrService = OcrService();
  final TextEditingController _searchController = TextEditingController();
  final FocusNode _searchFocusNode = FocusNode();
  bool _isSearchFocused = false;
  bool _isScanning = false;
  ViewMode _viewMode = ViewMode.stack;
  bool _isUiVisible = true;
  BannerAd? _bannerAd;
  bool _isBannerAdLoaded = false;
  InterstitialAd? _interstitialAd;
  MonetizationProvider? _monetizationProvider;

  @override
  void initState() {
    super.initState();
    _searchFocusNode.addListener(_onSearchFocusChanged);
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      _monetizationProvider = context.read<MonetizationProvider>();
      _monetizationProvider?.addListener(_onMonetizationChanged);
      _syncAdsWithMonetization();

      if (context.read<AuthProvider>().isSignedIn) {
        context.read<InboxProvider>().startListening();
      }
      await _recoverOrphanedScans();
      if (!mounted) return;
      unawaited(_runOcrSweep());
      if (Platform.isAndroid) {
        unawaited(ScannerService.prewarm());
        unawaited(_checkUpdatesInBackground());
      }
    });
  }

  void _onSearchFocusChanged() {
    if (mounted && _isSearchFocused != _searchFocusNode.hasFocus) {
      setState(() => _isSearchFocused = _searchFocusNode.hasFocus);
    }
  }

  void _onMonetizationChanged() {
    if (mounted) {
      _syncAdsWithMonetization();
    }
  }

  void _syncAdsWithMonetization() {
    final monetization = _monetizationProvider;
    if (monetization == null) return;
    final shouldShowAds = monetization.isAdSupported && !monetization.isPremium;
    if (shouldShowAds) {
      if (_bannerAd == null && !_isBannerAdLoaded) {
        _loadBannerAd();
      }
      if (_interstitialAd == null) {
        _loadInterstitialAd();
      }
    } else {
      if (_bannerAd != null || _isBannerAdLoaded) {
        _bannerAd?.dispose();
        _bannerAd = null;
        if (mounted && _isBannerAdLoaded) {
          setState(() => _isBannerAdLoaded = false);
        } else {
          _isBannerAdLoaded = false;
        }
      }
      if (_interstitialAd != null) {
        _interstitialAd?.dispose();
        _interstitialAd = null;
      }
    }
  }

  Future<void> _recoverOrphanedScans() async {
    final library = context.read<LibraryProvider>();
    final monetization = context.read<MonetizationProvider>();
    final recovered = await _scannerService.consumeRecoveredScans();
    if (recovered.isEmpty) return;

    for (final doc in recovered) {
      await library.addDocument(doc);
      await monetization.incrementScanCount();
      unawaited(_analyzeAndUpdateDocument(doc, library));
    }

    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Recovered ${recovered.length} scanned document(s)!',
            style: GoogleFonts.inter(color: Colors.black),
          ),
          backgroundColor: appAccent,
        ),
      );
    }
  }

  Future<void> _checkUpdatesInBackground() async {
    final updateService = UpdateService();
    final info = await updateService.checkForUpdate();

    if (!mounted) return;
    if (info != null && info.isUpdateAvailable) {
      final path = await updateService.downloadUpdate(info.downloadUrl);
      if (!mounted) return;

      if (path != null) {
        unawaited(
          showDialog<void>(
            context: context,
            builder: (context) => AlertDialog(
              backgroundColor: appSurface,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
                side: const BorderSide(color: appAccent),
              ),
              title: Text(
                'Yay! A New Update! 🚀',
                style: GoogleFonts.spaceGrotesk(
                  color: Colors.white,
                  fontWeight: FontWeight.bold,
                ),
              ),
              content: Text(
                'I found a new version of IT SCANS (${info.latestVersion}) and downloaded it for you! Install it now to get the latest magic! ✨',
                style: GoogleFonts.inter(color: appTextMuted),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(context),
                  child: Text(
                    'Maybe Later',
                    style: GoogleFonts.inter(color: Colors.grey),
                  ),
                ),
                ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: appAccent,
                    foregroundColor: Colors.black,
                  ),
                  onPressed: () {
                    Navigator.pop(context);
                    unawaited(updateService.installUpdate(path));
                  },
                  child: Text(
                    'Install Magic ✨',
                    style: GoogleFonts.inter(fontWeight: FontWeight.bold),
                  ),
                ),
              ],
            ),
          ),
        );
      }
    }
  }

  Future<void> _runOcrSweep() async {
    if (!mounted) return;
    final library = context.read<LibraryProvider>();
    await library.ready;
    if (!mounted) return;

    final autoScanPattern = RegExp(r'^Scan \d{4}-\d{2}-\d{2}');
    final pendingDocs = library.allDocuments
        .where((doc) => autoScanPattern.hasMatch(doc.name))
        .toList();

    for (final doc in pendingDocs) {
      if (!mounted) return;
      await _analyzeAndUpdateDocument(doc, library);
    }
  }

  Future<void> _analyzeAndUpdateDocument(
    ScanDocument doc,
    LibraryProvider library,
  ) async {
    try {
      final ocrResult = await _ocrService.analyzeDocument(doc.filePath);
      if (ocrResult == null) return;
      final newName = ocrResult.name;
      if (newName != null && newName.isNotEmpty && newName != doc.name) {
        await library.renameDocument(
          doc.id,
          newName,
          extractedText: ocrResult.fullText,
        );
      }
    } catch (e) {
      debugPrint('Background OCR failed for ${doc.id}: $e');
    }
  }

  void _loadBannerAd() {
    if (!Platform.isAndroid && !Platform.isIOS) return;
    _bannerAd = BannerAd(
      adUnitId: 'ca-app-pub-3940256099942544/6300978111',
      size: AdSize.banner,
      request: const AdRequest(),
      listener: BannerAdListener(
        onAdLoaded: (_) {
          if (mounted) {
            setState(() {
              _isBannerAdLoaded = true;
            });
          }
        },
        onAdFailedToLoad: (ad, error) {
          ad.dispose();
          _bannerAd = null;
        },
      ),
    )..load();
  }

  void _loadInterstitialAd() {
    if (!Platform.isAndroid && !Platform.isIOS) return;
    unawaited(
      InterstitialAd.load(
        adUnitId: 'ca-app-pub-3940256099942544/1033173712',
        request: const AdRequest(),
        adLoadCallback: InterstitialAdLoadCallback(
          onAdLoaded: (ad) {
            ad.fullScreenContentCallback = FullScreenContentCallback(
              onAdDismissedFullScreenContent: (ad) {
                ad.dispose();
                _interstitialAd = null;
                _loadInterstitialAd();
              },
              onAdFailedToShowFullScreenContent: (ad, err) {
                ad.dispose();
                _interstitialAd = null;
                _loadInterstitialAd();
              },
            );
            _interstitialAd = ad;
          },
          onAdFailedToLoad: (err) {
            _interstitialAd = null;
          },
        ),
      ),
    );
  }

  @override
  void dispose() {
    _searchFocusNode.removeListener(_onSearchFocusChanged);
    _searchFocusNode.dispose();
    _searchController.dispose();
    _monetizationProvider?.removeListener(_onMonetizationChanged);
    _bannerAd?.dispose();
    _interstitialAd?.dispose();
    super.dispose();
  }

  String _getGreeting() {
    final hour = DateTime.now().hour;
    if (hour < 12) {
      return 'Good morning';
    } else if (hour < 17) {
      return 'Good afternoon';
    } else {
      return 'Good evening';
    }
  }

  Future<void> _startScan({ScannerMode? modeOverride}) async {
    if (_isScanning) return;

    if (_isSelectionMode) {
      setState(() {
        _isSelectionMode = false;
        _selectedDocs.clear();
      });
    }

    setState(() => _isScanning = true);
    var shouldRetryWithoutFilters = false;
    var shouldImportOriginalPhoto = false;

    try {
      final monetization = context.read<MonetizationProvider>();

      if (!monetization.canScan) {
        if (mounted) {
          await Navigator.push(
            context,
            AppPageRoute(builder: (context) => const PaywallScreen()),
          );
        }
        return;
      }

      final library = context.read<LibraryProvider>();
      final auth = context.read<AuthProvider>();

      final outcome = await BiometricWrapper.runWithAuthBypass(
        () => _scannerService.scanWithDetails(preferredMode: modeOverride),
      );
      if (outcome != null) {
        final doc = outcome.document;
        final selectedCategory = library.selectedCategory == 'All'
            ? 'Documents'
            : library.selectedCategory;
        final selectedSubfolder = library.selectedSubfolder;

        final updatedDoc = doc.copyWith(
          category: selectedCategory,
          subfolder: selectedSubfolder,
        );

        await library.addDocument(updatedDoc);
        await monetization.incrementScanCount();

        if (auth.isSignedIn && auth.autoSync) {
          unawaited(
            auth.syncService.uploadDocument(updatedDoc).then((driveId) {
              if (driveId != null) {
                unawaited(
                  library.updateSyncStatus(
                    updatedDoc.id,
                    true,
                    driveId: driveId,
                  ),
                );
                if (mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text(
                        '${updatedDoc.name} synced to Drive!',
                        style: GoogleFonts.inter(),
                      ),
                      backgroundColor: Colors.green,
                      duration: const Duration(seconds: 2),
                    ),
                  );
                }
              }
            }),
          );
        }

        if (mounted) {
          if (outcome.fallbackNotice != null) {
            final messenger = ScaffoldMessenger.of(context);
            messenger.clearSnackBars();
            messenger.showSnackBar(
              SnackBar(
                content: Text(
                  outcome.fallbackNotice!,
                  style: GoogleFonts.inter(color: Colors.black),
                ),
                backgroundColor: appAccent,
                duration: const Duration(seconds: 4),
              ),
            );
          }

          if (monetization.isAdSupported &&
              !monetization.isPremium &&
              (monetization.scanCount % 2 == 0) &&
              _interstitialAd != null) {
            unawaited(_interstitialAd!.show());
            _interstitialAd = null;
          }

          await Navigator.push(
            context,
            AppPageRoute(
              builder: (context) => ExportScreen(document: updatedDoc),
            ),
          );
        }

        unawaited(_analyzeAndUpdateDocument(updatedDoc, library));
      }
    } catch (e, st) {
      final summary = e is ScannerFailureException
          ? e.formattedSummary
          : e.toString();
      await ScannerService.recordDiagnosticLog(
        'home_scan_failed',
        mode: modeOverride,
        error: summary,
        stackTrace: st,
        details: e is ScannerFailureException ? e.diagnostics : null,
      );
      if (mounted) {
        final action = await _showScanRecoveryDialog(
          summary,
          allowRetryWithoutFilters: modeOverride != ScannerMode.base,
        );
        if (action == _ScanRecoveryAction.retryWithoutFilters) {
          shouldRetryWithoutFilters = true;
        } else if (action == _ScanRecoveryAction.importOriginalPhoto) {
          shouldImportOriginalPhoto = true;
        }
      }
    } finally {
      if (mounted) {
        await Future<void>.delayed(const Duration(milliseconds: 150));
        if (mounted) setState(() => _isScanning = false);
      }
    }

    if (!mounted) return;
    if (shouldRetryWithoutFilters) {
      await _startScan(modeOverride: ScannerMode.base);
    } else if (shouldImportOriginalPhoto) {
      await _importOriginalPhotoToExport();
    }
  }

  Future<_ScanRecoveryAction?> _showScanRecoveryDialog(
    String errorSummary, {
    required bool allowRetryWithoutFilters,
  }) {
    return showDialog<_ScanRecoveryAction>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: appSurface,
        title: Text(
          'Scanner Error',
          style: GoogleFonts.spaceGrotesk(
            color: Colors.white,
            fontWeight: FontWeight.bold,
          ),
        ),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'The built-in scanner hit an error. You can skip filters or import the original photo directly to continue to export.',
                style: GoogleFonts.inter(color: Colors.white, fontSize: 14),
              ),
              const SizedBox(height: 12),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: appBackground,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: appLine),
                ),
                child: SelectableText(
                  errorSummary,
                  style: GoogleFonts.jetBrainsMono(
                    color: appTextMuted,
                    fontSize: 11,
                  ),
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () async {
              await Clipboard.setData(ClipboardData(text: errorSummary));
              if (context.mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text(
                      'Diagnostic copied to clipboard',
                      style: GoogleFonts.inter(),
                    ),
                  ),
                );
              }
            },
            child: Text(
              'Copy Error',
              style: GoogleFonts.inter(color: appTextMuted),
            ),
          ),
          TextButton(
            onPressed: () =>
                Navigator.pop(context, _ScanRecoveryAction.importOriginalPhoto),
            child: Text(
              'Import Original',
              style: GoogleFonts.inter(color: Colors.white),
            ),
          ),
          if (allowRetryWithoutFilters)
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: appAccent,
                foregroundColor: Colors.black,
              ),
              onPressed: () => Navigator.pop(
                context,
                _ScanRecoveryAction.retryWithoutFilters,
              ),
              child: Text(
                'Retry No Filters',
                style: GoogleFonts.inter(fontWeight: FontWeight.bold),
              ),
            )
          else
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: Text(
                'Close',
                style: GoogleFonts.inter(color: appAccent),
              ),
            ),
        ],
      ),
    );
  }

  Future<void> _importOriginalPhotoToExport() async {
    final libraryProvider = context.read<LibraryProvider>();
    final pickedFile = await BiometricWrapper.runWithAuthBypass(
      () => ImagePicker().pickImage(source: ImageSource.gallery),
    );
    if (pickedFile == null) return;

    try {
      final savedDoc = await _persistPickedImage(pickedFile, libraryProvider, 0);
      if (mounted) {
        await Navigator.push(
          context,
          AppPageRoute(
            builder: (context) => ExportScreen(document: savedDoc),
          ),
        );
      }
    } catch (e, st) {
      await ScannerService.recordDiagnosticLog(
        'import_original_photo_failed',
        error: e,
        stackTrace: st,
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Error importing photo: $e', style: GoogleFonts.inter()),
          ),
        );
      }
    }
  }

  Future<ScanDocument> _persistPickedImage(
    XFile pickedFile,
    LibraryProvider libraryProvider,
    int index, {
    int totalCount = 1,
  }) async {
    final customPath = libraryProvider.customSaveLocation;
    final targetCategory = libraryProvider.selectedCategory == 'All'
        ? 'Documents'
        : libraryProvider.selectedCategory;
    final targetSubfolder = libraryProvider.selectedSubfolder;

    final Directory saveDir;
    if (customPath != null && customPath.isNotEmpty) {
      saveDir = Directory(customPath);
    } else {
      final appDocs = await getApplicationDocumentsDirectory();
      saveDir = Directory(p.join(appDocs.path, 'scans'));
    }

    if (!await saveDir.exists()) {
      await saveDir.create(recursive: true);
    }

    final timestamp = DateTime.now().millisecondsSinceEpoch;
    final fileName = '${timestamp}_${pickedFile.name}';
    final savedImage =
        await File(pickedFile.path).copy(p.join(saveDir.path, fileName));

    final now = DateTime.now();
    final newDoc = ScanDocument(
      id: '${now.microsecondsSinceEpoch}_$index',
      name:
          'Upload ${now.toIso8601String().substring(0, 16).replaceAll('T', ' ')}${totalCount > 1 ? ' ${index + 1}' : ''}',
      pageCount: 1,
      filePath: savedImage.path,
      createdAt: now,
      category: targetCategory,
      subfolder: targetSubfolder,
    );

    await libraryProvider.addDocument(newDoc);
    return newDoc;
  }

  Future<void> _uploadFromGallery() async {
    final libraryProvider = context.read<LibraryProvider>();
    final pickedFiles = await BiometricWrapper.runWithAuthBypass(
      () => ImagePicker().pickMultiImage(),
    );
    if (pickedFiles.isEmpty) return;

    try {
      final targetCategory = libraryProvider.selectedCategory == 'All'
          ? 'Documents'
          : libraryProvider.selectedCategory;

      for (var i = 0; i < pickedFiles.length; i++) {
        await _persistPickedImage(
          pickedFiles[i],
          libraryProvider,
          i,
          totalCount: pickedFiles.length,
        );
      }

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Uploaded ${pickedFiles.length} file(s) to $targetCategory',
              style: GoogleFonts.inter(),
            ),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Error uploading: $e', style: GoogleFonts.inter()),
          ),
        );
      }
    }
  }

  Future<void> _showRenameDialog(ScanDocument doc) async {
    final library = context.read<LibraryProvider>();
    final name =
        await _showInputDialog('Rename Document', initialValue: doc.name);
    if (name != null && name.isNotEmpty) {
      await library.renameDocument(doc.id, name);
    }
  }

  Future<String?> _showInputDialog(String title, {String? initialValue}) {
    return showDialog<String>(
      context: context,
      builder: (context) => _TextInputDialog(
        title: title,
        initialValue: initialValue,
      ),
    );
  }

  void _toggleSelectionMode() {
    setState(() {
      _isSelectionMode = !_isSelectionMode;
      _selectedDocs.clear();
    });
  }

  void _toggleDocumentSelection(String id) {
    unawaited(HapticFeedback.selectionClick());
    setState(() {
      if (_selectedDocs.contains(id)) {
        _selectedDocs.remove(id);
      } else {
        _selectedDocs.add(id);
      }
    });
  }

  Future<void> _deleteSelectedDocuments() async {
    final count = _selectedDocs.length;
    if (count == 0) return;

    unawaited(HapticFeedback.heavyImpact());
    final idsToDelete = Set<String>.from(_selectedDocs);
    final library = context.read<LibraryProvider>();
    library.deleteMultipleDocuments(idsToDelete);

    setState(() {
      _isSelectionMode = false;
      _selectedDocs.clear();
    });

    final messenger = ScaffoldMessenger.of(context);
    messenger.clearSnackBars();
    messenger.showSnackBar(
      SnackBar(
        content: Text(
          '$count scan${count == 1 ? '' : 's'} deleted.',
          style: GoogleFonts.inter(),
        ),
        backgroundColor: appSurface,
        persist: false,
        action: SnackBarAction(
          label: 'UNDO',
          textColor: appAccent,
          onPressed: () {
            unawaited(HapticFeedback.lightImpact());
            for (final id in idsToDelete) {
              library.undoDelete(id);
            }
          },
        ),
        duration: LibraryProvider.undoWindow,
      ),
    );
  }

  Future<void> _mergeSelectedDocuments() async {
    if (_selectedDocs.length < 2) return;
    final library = context.read<LibraryProvider>();
    final docsToMerge = library.allDocuments
        .where((d) => _selectedDocs.contains(d.id))
        .toList();
    if (docsToMerge.length < 2) return;

    final config = await showDialog<({String name, List<ScanDocument> ordered, bool deleteOriginals})>(
      context: context,
      builder: (_) => _MergeDocumentsDialog(documents: docsToMerge),
    );
    if (config == null || !mounted) return;

    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    messenger
      ..clearSnackBars()
      ..showSnackBar(
        SnackBar(
          persist: false,
          content: Text(
            'Merging ${config.ordered.length} scans...',
            style: GoogleFonts.inter(color: Colors.white),
          ),
        ),
      );

    try {
      final outDir = p.dirname(config.ordered.first.filePath);
      final merged = await PdfPageService().mergeDocuments(
        sourcePaths: config.ordered.map((d) => d.filePath).toList(),
        outputDirectory: outDir,
      );

      final combinedText = config.ordered
          .map((d) => (d.extractedText ?? '').trim())
          .where((t) => t.isNotEmpty)
          .join('\n\n');

      final now = DateTime.now();
      final newDoc = ScanDocument(
        id: now.microsecondsSinceEpoch.toString(),
        name: config.name,
        pageCount: merged.pageCount,
        filePath: merged.filePath,
        createdAt: now,
        category: config.ordered.first.category ?? 'Documents',
        subfolder: config.ordered.first.subfolder,
        extractedText: combinedText.isEmpty ? null : combinedText,
      );

      await library.addDocument(newDoc);
      if (config.deleteOriginals) {
        library.deleteMultipleDocuments(
          config.ordered.map((d) => d.id).toSet(),
        );
      }

      if (!mounted) return;
      unawaited(HapticFeedback.mediumImpact());
      setState(() {
        _isSelectionMode = false;
        _selectedDocs.clear();
      });
      messenger
        ..clearSnackBars()
        ..showSnackBar(
          SnackBar(
            persist: false,
            backgroundColor: appAccent,
            content: Text(
              'Merged ${config.ordered.length} scans (${merged.pageCount} pages).',
              style: GoogleFonts.inter(
                color: Colors.black,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        );
      await navigator.push(
        AppPageRoute(builder: (_) => ExportScreen(document: newDoc)),
      );
    } catch (e) {
      if (mounted) {
        messenger
          ..clearSnackBars()
          ..showSnackBar(
            SnackBar(
              persist: false,
              content: Text(
                'Merge failed: $e',
                style: GoogleFonts.inter(),
              ),
            ),
          );
      }
    }
  }

  void _handleSingleDelete(ScanDocument doc) {
    if (_isSelectionMode) {
      _toggleDocumentSelection(doc.id);
      return;
    }

    unawaited(HapticFeedback.heavyImpact());
    final library = context.read<LibraryProvider>();
    library.deleteDocument(doc.id);

    final messenger = ScaffoldMessenger.of(context);
    messenger.clearSnackBars();
    messenger.showSnackBar(
      SnackBar(
        content: Text('Document deleted.', style: GoogleFonts.inter()),
        backgroundColor: appSurface,
        persist: false,
        action: SnackBarAction(
          label: 'UNDO',
          textColor: appAccent,
          onPressed: () {
            unawaited(HapticFeedback.lightImpact());
            library.undoDelete(doc.id);
          },
        ),
        duration: LibraryProvider.undoWindow,
      ),
    );
  }

  Future<void> _handleAutoName(ScanDocument doc) async {
    unawaited(HapticFeedback.selectionClick());
    final library = context.read<LibraryProvider>();
    final messenger = ScaffoldMessenger.of(context);

    messenger.clearSnackBars();
    messenger.showSnackBar(
      SnackBar(
        content: Text(
          'Analyzing document with AI...',
          style: GoogleFonts.inter(),
        ),
        backgroundColor: appSurface,
        duration: const Duration(seconds: 2),
      ),
    );
    try {
      final ocrResult = await _ocrService.analyzeDocument(doc.filePath);
      final String newName = ocrResult?.name ?? doc.name;
      if (newName != doc.name) {
        await library.renameDocument(
          doc.id,
          newName,
          extractedText: ocrResult?.fullText,
        );
        unawaited(HapticFeedback.lightImpact());
        if (mounted) {
          messenger.clearSnackBars();
          messenger.showSnackBar(
            SnackBar(
              content: Text(
                'Renamed to "$newName"',
                style: GoogleFonts.inter(color: Colors.black),
              ),
              backgroundColor: appAccent,
              behavior: SnackBarBehavior.floating,
            ),
          );
        }
      } else if (mounted) {
        messenger.clearSnackBars();
        messenger.showSnackBar(
          SnackBar(
            content: Text(
              'No better name detected.',
              style: GoogleFonts.inter(),
            ),
            backgroundColor: appSurface,
            duration: const Duration(seconds: 2),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        messenger.clearSnackBars();
        messenger.showSnackBar(
          SnackBar(
            content: Text(
              'Could not auto-name document.',
              style: GoogleFonts.inter(),
            ),
          ),
        );
      }
    }
  }

  bool _handleScrollNotification(ScrollNotification notification) {
    if (notification is ScrollUpdateNotification &&
        notification.scrollDelta != null) {
      if (notification.metrics.pixels > 20 && notification.scrollDelta! > 3) {
        if (_isUiVisible) setState(() => _isUiVisible = false);
      } else if (notification.scrollDelta! < -5 ||
          notification.metrics.pixels <= 20) {
        if (!_isUiVisible) setState(() => _isUiVisible = true);
      }
    }
    return false;
  }

  Widget _buildHeaderActions(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Consumer<MonetizationProvider>(
          builder: (context, monetization, child) {
            if (monetization.isAdSupported && !monetization.isPremium) {
              return Padding(
                padding: const EdgeInsets.only(right: 4.0),
                child: TextButton.icon(
                  onPressed: () {
                    unawaited(
                      Navigator.push(
                        context,
                        AppPageRoute(
                          builder: (_) => const PaywallScreen(),
                        ),
                      ),
                    );
                  },
                  icon: const Icon(
                    Icons.workspace_premium,
                    color: appAccent,
                    size: 16,
                  ),
                  label: Text(
                    'Pro',
                    maxLines: 1,
                    softWrap: false,
                    style: GoogleFonts.inter(
                      color: appAccent,
                      fontWeight: FontWeight.bold,
                      fontSize: 12,
                    ),
                  ),
                  style: TextButton.styleFrom(
                    backgroundColor: appAccent.withValues(alpha: 0.12),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 4,
                    ),
                    minimumSize: Size.zero,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16),
                    ),
                  ),
                ),
              );
            }
            return const SizedBox.shrink();
          },
        ),
        Consumer<AccessibilityProvider>(
          builder: (context, accessibility, child) {
            if (accessibility.isLargeTextEnabled) {
              return IconButton(
                visualDensity: VisualDensity.compact,
                constraints: const BoxConstraints(minWidth: 36, minHeight: 36),
                padding: EdgeInsets.zero,
                tooltip: 'Disable large text',
                icon: const Icon(
                  Icons.text_increase,
                  color: appAccent,
                  size: 20,
                ),
                onPressed: () {
                  unawaited(HapticFeedback.selectionClick());
                  unawaited(accessibility.toggleLargeText());
                },
              );
            }
            return const SizedBox.shrink();
          },
        ),
        Consumer<InboxProvider>(
          builder: (context, inbox, child) {
            const icon = Icon(
              Icons.inbox_outlined,
              color: Colors.white,
              size: 22,
            );
            return IconButton(
              visualDensity: VisualDensity.compact,
              constraints: const BoxConstraints(minWidth: 36, minHeight: 36),
              padding: EdgeInsets.zero,
              tooltip: 'Inbox',
              icon: inbox.unreadCount > 0
                  ? Badge(
                      label: Text('${inbox.unreadCount}'),
                      child: icon,
                    )
                  : icon,
              onPressed: () {
                unawaited(
                  Navigator.push(
                    context,
                    AppPageRoute(
                      builder: (context) => const InboxScreen(),
                    ),
                  ),
                );
              },
            );
          },
        ),
        IconButton(
          visualDensity: VisualDensity.compact,
          constraints: const BoxConstraints(minWidth: 36, minHeight: 36),
          padding: EdgeInsets.zero,
          tooltip: 'Settings',
          icon: const Icon(
            Icons.settings,
            color: appTextMuted,
            size: 22,
          ),
          onPressed: () {
            unawaited(
              Navigator.push(
                context,
                AppPageRoute(
                  builder: (context) => const SettingsScreen(),
                ),
              ),
            );
          },
        ),
      ],
    );
  }

  Widget _buildHeader(BuildContext context, AppLayout layout) {
    final textScale = MediaQuery.textScalerOf(context).scale(1.0);
    final stackHeader = textScale > 1.15 && layout.width < 460;

    final greeting = Consumer<AuthProvider>(
      builder: (context, auth, child) {
        final name = auth.currentUser?.displayName;
        final firstName =
            (name != null && name.isNotEmpty) ? name.split(' ').first : null;
        final greetingText = firstName != null
            ? '${_getGreeting()}, $firstName'
            : _getGreeting();

        return Text(
          greetingText,
          style: GoogleFonts.spaceGrotesk(
            fontSize: layout.greetingFontSize,
            fontWeight: FontWeight.bold,
            color: Colors.white,
            letterSpacing: -0.5,
          ),
          softWrap: true,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
        );
      },
    );

    final actions = _buildHeaderActions(context);

    if (stackHeader) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Align(
            alignment: Alignment.centerRight,
            child: actions,
          ),
          const SizedBox(height: 2),
          greeting,
        ],
      );
    }

    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Expanded(child: greeting),
        const SizedBox(width: 8),
        actions,
      ],
    );
  }

  Widget _buildSearchBar(AppLayout layout) {
    return AnimatedContainer(
      duration: AppMotion.fast,
      curve: AppMotion.enter,
      constraints: BoxConstraints(minHeight: layout.searchBarHeight),
      decoration: BoxDecoration(
        color: _isSearchFocused ? appSurfaceElevated : appSurface,
        borderRadius: BorderRadius.circular(13),
        border: Border.all(
          color: _isSearchFocused
              ? appAccent.withValues(alpha: 0.65)
              : appLine.withValues(alpha: 0.7),
        ),
      ),
      child: Consumer<LibraryProvider>(
        builder: (context, library, child) {
          return TextField(
            controller: _searchController,
            focusNode: _searchFocusNode,
            style: GoogleFonts.inter(color: Colors.white, fontSize: 14),
            textAlignVertical: TextAlignVertical.center,
            cursorColor: appAccent,
            decoration: InputDecoration(
              isDense: true,
              hintText: 'Search documents...',
              hintStyle: GoogleFonts.inter(color: appTextMuted, fontSize: 14),
              prefixIcon: Icon(
                Icons.search_rounded,
                color: _isSearchFocused ? appAccent : appTextMuted,
                size: 19,
              ),
              prefixIconConstraints: const BoxConstraints(
                minWidth: 38,
                minHeight: 36,
              ),
              suffixIcon: library.searchQuery.isNotEmpty
                  ? IconButton(
                      icon: const Icon(
                        Icons.close_rounded,
                        color: appTextMuted,
                        size: 18,
                      ),
                      padding: EdgeInsets.zero,
                      constraints: const BoxConstraints(
                        minWidth: 36,
                        minHeight: 36,
                      ),
                      onPressed: () {
                        _searchController.clear();
                        library.setSearchQuery('');
                      },
                    )
                  : null,
              filled: false,
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 12,
                vertical: 10,
              ),
              border: InputBorder.none,
              enabledBorder: InputBorder.none,
              focusedBorder: InputBorder.none,
            ),
            onChanged: (val) => library.setSearchQuery(val),
          );
        },
      ),
    );
  }

  Widget _buildCategoryPills(AppLayout layout) {
    return Consumer<LibraryProvider>(
      builder: (context, library, child) {
        const defaultCategories = [
          'All',
          'Receipts',
          'Invoices',
          'IDs',
          'Taxes',
          'Notes',
          'Documents',
        ];
        final allCategories = [
          ...defaultCategories,
          ...library.sections.map((s) => s.name),
        ];
        return SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              for (var index = 0; index < allCategories.length; index++)
                Builder(
                  builder: (context) {
                    final cat = allCategories[index];
                    final isSelected = library.selectedCategory == cat;
                    return Padding(
                      padding: EdgeInsets.only(left: index == 0 ? 0 : 6),
                      child: PressableScale(
                        pressedScale: 0.94,
                        haptic: true,
                        onTap: () => library.setCategory(cat),
                        child: AnimatedContainer(
                          duration: AppMotion.fast,
                          curve: AppMotion.enter,
                          constraints:
                              BoxConstraints(minHeight: layout.chipHeight),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 13,
                            vertical: 6,
                          ),
                          decoration: BoxDecoration(
                            color: isSelected ? appAccent : appSurface,
                            borderRadius: BorderRadius.circular(18),
                            border: Border.all(
                              color: isSelected
                                  ? appAccent
                                  : appLine.withValues(alpha: 0.9),
                            ),
                          ),
                          alignment: Alignment.center,
                          child: Text(
                            cat,
                            maxLines: 1,
                            softWrap: false,
                            style: GoogleFonts.inter(
                              color: isSelected ? Colors.black : Colors.white,
                              fontWeight: isSelected
                                  ? FontWeight.w700
                                  : FontWeight.w500,
                              fontSize: 12,
                            ),
                          ),
                        ),
                      ),
                    );
                  },
                ),
              GestureDetector(
                onTap: () async {
                  unawaited(HapticFeedback.selectionClick());
                  final auth = context.read<AuthProvider>();
                  final name = await _showInputDialog('New Section Name');
                  if (name != null && name.isNotEmpty) {
                    await library.addSection(name);
                    if (auth.isSignedIn) {
                      final json = await library.exportStructureToJson();
                      unawaited(
                        auth.syncService.uploadStructureJson(json),
                      );
                    }
                  }
                },
                child: Container(
                  margin: const EdgeInsets.only(left: 6),
                  constraints: BoxConstraints(minHeight: layout.chipHeight),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: appSurface,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: appLine),
                  ),
                  alignment: Alignment.center,
                  child: const Icon(
                    Icons.add,
                    color: appTextMuted,
                    size: 16,
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildSubfoldersAndSectionHeader(AppLayout layout) {
    final textScale = MediaQuery.textScalerOf(context).scale(1.0);
    return Consumer<LibraryProvider>(
      builder: (context, library, child) {
        final isCategorySelected = library.selectedCategory != 'All';
        final headerTitle = Text(
          isCategorySelected
              ? (library.selectedSubfolder != null
                  ? '${library.selectedCategory} / ${library.selectedSubfolder}'
                  : library.selectedCategory)
              : 'Recent Scans',
          style: GoogleFonts.spaceGrotesk(
            fontSize: layout.sectionTitleFontSize,
            fontWeight: FontWeight.w600,
            color: Colors.white,
          ),
          softWrap: true,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
        );

        final headerActions = Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (isCategorySelected) ...[
              IconButton(
                visualDensity: VisualDensity.compact,
                constraints: const BoxConstraints(
                  minWidth: 34,
                  minHeight: 34,
                ),
                padding: EdgeInsets.zero,
                icon: const Icon(
                  Icons.document_scanner,
                  color: appAccent,
                  size: 19,
                ),
                onPressed: () => unawaited(_startScan()),
                tooltip:
                    'Scan to ${library.selectedSubfolder ?? library.selectedCategory}',
              ),
              IconButton(
                visualDensity: VisualDensity.compact,
                constraints: const BoxConstraints(
                  minWidth: 34,
                  minHeight: 34,
                ),
                padding: EdgeInsets.zero,
                icon: const Icon(
                  Icons.photo_library,
                  color: appAccent,
                  size: 19,
                ),
                onPressed: _uploadFromGallery,
                tooltip:
                    'Upload to ${library.selectedSubfolder ?? library.selectedCategory}',
              ),
            ],
            Consumer<AuthProvider>(
              builder: (context, auth, _) {
                if (!auth.isSignedIn) return const SizedBox.shrink();
                final editedDocs =
                    library.allDocuments.where((d) => d.needsResync).toList();
                if (editedDocs.isEmpty) return const SizedBox.shrink();
                return Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(8),
                    onTap: _isResyncing
                        ? null
                        : () async {
                            setState(() => _isResyncing = true);
                            final messenger = ScaffoldMessenger.of(context);
                            var updatedCount = 0;
                            try {
                              for (final d in editedDocs) {
                                final driveId =
                                    await auth.syncService.uploadDocument(d);
                                if (driveId != null) {
                                  await library.updateSyncStatus(
                                    d.id,
                                    true,
                                    driveId: driveId,
                                  );
                                  updatedCount++;
                                }
                              }
                            } finally {
                              if (mounted) {
                                setState(() => _isResyncing = false);
                              }
                            }
                            if (!context.mounted) return;
                            messenger
                              ..clearSnackBars()
                              ..showSnackBar(
                                SnackBar(
                                  persist: false,
                                  backgroundColor: updatedCount > 0
                                      ? appAccent
                                      : Colors.redAccent,
                                  content: Text(
                                    updatedCount > 0
                                        ? 'Re-synced $updatedCount edited scan${updatedCount == 1 ? '' : 's'} to Drive.'
                                        : 'Couldn’t reach Google Drive to re-sync.',
                                    style: GoogleFonts.inter(
                                      color: updatedCount > 0
                                          ? Colors.black
                                          : Colors.white,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                              );
                          },
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: appAccent.withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(
                          color: appAccent.withValues(alpha: 0.5),
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (_isResyncing)
                            const SizedBox(
                              width: 12,
                              height: 12,
                              child: CircularProgressIndicator(
                                strokeWidth: 1.8,
                                color: appAccent,
                              ),
                            )
                          else
                            const Icon(
                              Icons.cloud_upload_rounded,
                              color: appAccent,
                              size: 14,
                            ),
                          const SizedBox(width: 4),
                          Text(
                            '${editedDocs.length}',
                            style: monoMetaStyle(
                              fontSize: 10.5,
                              color: appAccent,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),
            IconButton(
              visualDensity: VisualDensity.compact,
              constraints: const BoxConstraints(
                minWidth: 34,
                minHeight: 34,
              ),
              padding: EdgeInsets.zero,
              tooltip: _viewMode == ViewMode.stack
                  ? 'Switch to grid view'
                  : _viewMode == ViewMode.grid
                      ? 'Switch to list view'
                      : 'Switch to stack view',
              icon: AnimatedSwitcher(
                duration: AppMotion.fast,
                transitionBuilder: (child, animation) => ScaleTransition(
                  scale: animation,
                  child: FadeTransition(opacity: animation, child: child),
                ),
                child: Icon(
                  _viewMode == ViewMode.stack
                      ? Icons.view_agenda_rounded
                      : _viewMode == ViewMode.grid
                          ? Icons.grid_view_rounded
                          : Icons.view_list_rounded,
                  key: ValueKey<ViewMode>(_viewMode),
                  color: appTextMuted,
                  size: 20,
                ),
              ),
              onPressed: () {
                unawaited(HapticFeedback.lightImpact());
                setState(() {
                  if (_viewMode == ViewMode.stack) {
                    _viewMode = ViewMode.grid;
                  } else if (_viewMode == ViewMode.grid) {
                    _viewMode = ViewMode.list;
                  } else {
                    _viewMode = ViewMode.stack;
                  }
                });
              },
            ),
            if (library.documents.isNotEmpty)
              TextButton(
                onPressed: _toggleSelectionMode,
                style: TextButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  minimumSize: Size.zero,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                child: Text(
                  _isSelectionMode ? 'Cancel' : 'Select',
                  maxLines: 1,
                  softWrap: false,
                  style: GoogleFonts.inter(
                    fontSize: 14,
                    fontWeight: FontWeight.w500,
                    color: appAccent,
                  ),
                ),
              ),
          ],
        );

        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (isCategorySelected) ...[
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    for (var index = 0;
                        index < library.currentSubfolders.length;
                        index++)
                      Builder(
                        builder: (context) {
                          final sub = library.currentSubfolders[index];
                          final isSelected =
                              library.selectedSubfolder == sub.name;
                          return GestureDetector(
                            onTap: () {
                              unawaited(HapticFeedback.selectionClick());
                              library
                                  .setSubfolder(isSelected ? null : sub.name);
                            },
                            child: Container(
                              margin: EdgeInsets.only(left: index == 0 ? 0 : 6),
                              constraints: BoxConstraints(
                                minHeight: layout.chipHeight,
                              ),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 6,
                              ),
                              decoration: BoxDecoration(
                                color: isSelected
                                    ? appAccent.withValues(alpha: 0.12)
                                    : appPaper,
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(
                                  color: isSelected
                                      ? appAccent
                                      : Colors.transparent,
                                ),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    isSelected
                                        ? Icons.folder
                                        : Icons.folder_outlined,
                                    color:
                                        isSelected ? appAccent : appTextMuted,
                                    size: 15,
                                  ),
                                  const SizedBox(width: 5),
                                  Text(
                                    sub.name,
                                    maxLines: 1,
                                    softWrap: false,
                                    style: GoogleFonts.inter(
                                      color: isSelected
                                          ? appAccent
                                          : appBackground,
                                      fontWeight: isSelected
                                          ? FontWeight.bold
                                          : FontWeight.normal,
                                      fontSize: 12,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          );
                        },
                      ),
                    GestureDetector(
                      onTap: () async {
                        unawaited(HapticFeedback.selectionClick());
                        final auth = context.read<AuthProvider>();
                        final name = await _showInputDialog('New Folder Name');
                        if (name != null && name.isNotEmpty) {
                          await library.addSubfolder(name);
                          if (auth.isSignedIn) {
                            final json = await library.exportStructureToJson();
                            unawaited(
                              auth.syncService.uploadStructureJson(json),
                            );
                          }
                        }
                      },
                      child: Container(
                        margin: const EdgeInsets.only(left: 6),
                        constraints:
                            BoxConstraints(minHeight: layout.chipHeight),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 6,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.transparent,
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: appLine),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(
                              Icons.create_new_folder_outlined,
                              color: appTextMuted,
                              size: 15,
                            ),
                            const SizedBox(width: 5),
                            Text(
                              'Add Folder',
                              maxLines: 1,
                              softWrap: false,
                              style: GoogleFonts.inter(
                                color: appTextMuted,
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
              SizedBox(height: layout.tightGap),
            ],
            if (textScale > 1.15 && layout.width < 460)
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 8,
                runSpacing: 4,
                children: [
                  headerTitle,
                  headerActions,
                ],
              )
            else
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Flexible(child: headerTitle),
                  const SizedBox(width: 8),
                  headerActions,
                ],
              ),
          ],
        );
      },
    );
  }

  Widget _buildDocumentFeed(AppLayout layout, double listBottomPadding) {
    return NotificationListener<ScrollNotification>(
      onNotification: _handleScrollNotification,
      child: Consumer<LibraryProvider>(
        builder: (context, library, child) {
          if (library.isLoading) {
            return const Center(
              child: CircularProgressIndicator(color: appAccent),
            );
          }
          if (library.documents.isEmpty) {
            return Center(
              child: Padding(
                padding: EdgeInsets.only(bottom: listBottomPadding),
                child: _buildEmptyState(layout),
              ),
            );
          }

          final feedKey = ValueKey<String>(
            '${_viewMode.name}_${library.selectedCategory}_${library.selectedSubfolder ?? ''}_${library.searchQuery.isNotEmpty}',
          );

          final Widget feedChild;
          if (_viewMode == ViewMode.grid) {
            final textScale = MediaQuery.textScalerOf(context).scale(1.0);
            feedChild = GridView.builder(
              physics: const AlwaysScrollableScrollPhysics(
                parent: BouncingScrollPhysics(),
              ),
              scrollCacheExtent: const ScrollCacheExtent.pixels(480),
              padding: EdgeInsets.only(bottom: listBottomPadding),
              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: layout.gridColumns,
                crossAxisSpacing: 10,
                mainAxisSpacing: 10,
                childAspectRatio: layout.gridAspectRatioForTextScale(textScale),
              ),
              itemCount: library.documents.length,
              itemBuilder: (context, index) {
                final doc = library.documents[index];
                return DocumentGridCard(
                  document: doc,
                  isSelectionMode: _isSelectionMode,
                  isSelected: _selectedDocs.contains(doc.id),
                  onTap: () {
                    if (_isSelectionMode) {
                      _toggleDocumentSelection(doc.id);
                    } else {
                      unawaited(
                        Navigator.push(
                          context,
                          AppPageRoute(
                            builder: (context) => ExportScreen(document: doc),
                          ),
                        ),
                      );
                    }
                  },
                  onRename: () {
                    if (_isSelectionMode) {
                      _toggleDocumentSelection(doc.id);
                    } else {
                      unawaited(_showRenameDialog(doc));
                    }
                  },
                  onDelete: () => _handleSingleDelete(doc),
                  onAutoName: () => _handleAutoName(doc),
                );
              },
            );
          } else if (_viewMode == ViewMode.list) {
            feedChild = ListView.separated(
              physics: const AlwaysScrollableScrollPhysics(
                parent: BouncingScrollPhysics(),
              ),
              scrollCacheExtent: const ScrollCacheExtent.pixels(480),
              padding: EdgeInsets.only(bottom: listBottomPadding),
              itemCount: library.documents.length,
              separatorBuilder: (context, index) =>
                  SizedBox(height: layout.cardSpacing),
              itemBuilder: (context, index) {
                final doc = library.documents[index];
                return DocumentCard(
                  document: doc,
                  isSelectionMode: _isSelectionMode,
                  isSelected: _selectedDocs.contains(doc.id),
                  onTap: () {
                    if (_isSelectionMode) {
                      _toggleDocumentSelection(doc.id);
                    } else {
                      unawaited(
                        Navigator.push(
                          context,
                          AppPageRoute(
                            builder: (context) => ExportScreen(document: doc),
                          ),
                        ),
                      );
                    }
                  },
                  onRename: () {
                    if (_isSelectionMode) {
                      _toggleDocumentSelection(doc.id);
                    } else {
                      unawaited(_showRenameDialog(doc));
                    }
                  },
                  onDelete: () => _handleSingleDelete(doc),
                  onAutoName: () => _handleAutoName(doc),
                );
              },
            );
          } else {
            feedChild = FannedStackLayout(
              documents: library.documents,
              isSelectionMode: _isSelectionMode,
              selectedDocs: _selectedDocs,
              bottomPadding: listBottomPadding,
              onSelect: _toggleDocumentSelection,
              onTap: (doc) => Navigator.push(
                context,
                AppPageRoute(
                  builder: (context) => ExportScreen(document: doc),
                ),
              ),
              onRename: _showRenameDialog,
              onDelete: (id) {
                final doc = library.findById(id);
                if (doc != null) {
                  _handleSingleDelete(doc);
                }
              },
              onAutoName: _handleAutoName,
            );
          }

          return AnimatedSwitcher(
            duration: MediaQuery.disableAnimationsOf(context)
                ? Duration.zero
                : AppMotion.fast,
            switchInCurve: AppMotion.enter,
            switchOutCurve: AppMotion.exit,
            child: KeyedSubtree(
              key: feedKey,
              child: feedChild,
            ),
          );
        },
      ),
    );
  }

  Widget _buildEmptyState(AppLayout layout) {
    final compact = layout.isCompactHeight;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox(
          width: compact ? 84 : 102,
          height: compact ? 104 : 124,
          child: CustomPaint(
            painter: _ViewfinderEmptyPainter(),
          ),
        ),
        SizedBox(height: compact ? 14 : 20),
        Text(
          'No documents yet',
          textAlign: TextAlign.center,
          style: GoogleFonts.spaceGrotesk(
            fontSize: compact ? 17 : 19,
            fontWeight: FontWeight.w600,
            color: Colors.white,
            letterSpacing: -0.2,
          ),
        ),
        const SizedBox(height: 6),
        Padding(
          padding: EdgeInsets.symmetric(horizontal: layout.horizontalPadding),
          child: Text(
            'Tap the scanner below to digitize your first page.',
            textAlign: TextAlign.center,
            style: GoogleFonts.inter(
              fontSize: 13.5,
              color: appTextMuted,
              height: 1.45,
            ),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final layout = AppLayout.of(context);
    final monetization = context.watch<MonetizationProvider>();
    final showAds = monetization.isAdSupported && !monetization.isPremium;
    final adHeight = showAds
        ? (_isBannerAdLoaded && _bannerAd != null
            ? _bannerAd!.size.height.toDouble()
            : 50.0)
        : 0.0;
    final bottomClearance =
        _isSelectionMode ? 80.0 : layout.floatingDockClearance + adHeight;

    return BeamWipeOverlay(
      child: Scaffold(
        backgroundColor: appBackground,
        body: SafeArea(
          bottom: false,
          child: Stack(
            children: [
              Padding(
                padding: EdgeInsets.symmetric(
                  horizontal: layout.horizontalPadding,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(height: layout.topGap),
                    _buildHeader(context, layout),
                    SizedBox(height: layout.tightGap),
                    _buildSearchBar(layout),
                    SizedBox(height: layout.tightGap),
                    _buildCategoryPills(layout),
                    SizedBox(height: layout.sectionGap),
                    _buildSubfoldersAndSectionHeader(layout),
                    SizedBox(height: layout.tightGap),
                    Expanded(
                      child: _buildDocumentFeed(
                        layout,
                        bottomClearance + layout.viewPadding.bottom,
                      ),
                    ),
                  ],
                ),
              ),
              if (!_isSelectionMode)
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      AnimatedSlide(
                        duration: AppMotion.normal,
                        offset:
                            _isUiVisible ? Offset.zero : const Offset(0, 1.5),
                        curve: AppMotion.enter,
                        child: Container(
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter,
                              stops: const [0.0, 0.42, 1.0],
                              colors: [
                                appBackground.withValues(alpha: 0.0),
                                appBackground.withValues(alpha: 0.72),
                                appBackground.withValues(alpha: 0.96),
                              ],
                            ),
                          ),
                          padding: EdgeInsets.fromLTRB(
                            layout.horizontalPadding,
                            18,
                            layout.horizontalPadding,
                            showAds ? 8 : layout.viewPadding.bottom + 12,
                          ),
                          child: ScanButton(
                            isBusy: _isScanning,
                            onPressed: _isScanning ? null : () => _startScan(),
                          ),
                        ),
                      ),
                      if (showAds)
                        SafeArea(
                          top: false,
                          child: _isBannerAdLoaded && _bannerAd != null
                              ? Container(
                                  color: appBackground,
                                  width: _bannerAd!.size.width.toDouble(),
                                  height: _bannerAd!.size.height.toDouble(),
                                  child: AdWidget(ad: _bannerAd!),
                                )
                              : Container(
                                  color: appBackground,
                                  height: 50,
                                  child: const Center(
                                    child: SizedBox(
                                      width: 24,
                                      height: 24,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                        color: appTextMuted,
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
        floatingActionButton: _isSelectionMode && _selectedDocs.isNotEmpty
            ? Container(
                margin: const EdgeInsets.symmetric(horizontal: 20),
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                decoration: BoxDecoration(
                  color: appSurfaceElevated,
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: appLineStrong),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.45),
                      blurRadius: 16,
                      offset: const Offset(0, 6),
                    ),
                  ],
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (_selectedDocs.length >= 2) ...[
                      ElevatedButton.icon(
                        onPressed: _mergeSelectedDocuments,
                        icon: const Icon(
                          Icons.merge_rounded,
                          color: Colors.black,
                          size: 19,
                        ),
                        label: Text(
                          'Merge (${_selectedDocs.length})',
                          maxLines: 1,
                          softWrap: false,
                          style: GoogleFonts.spaceGrotesk(
                            color: Colors.black,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: appAccent,
                          elevation: 0,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 12,
                          ),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                    ],
                    ElevatedButton.icon(
                      onPressed: _deleteSelectedDocuments,
                      icon: const Icon(
                        Icons.delete_outline_rounded,
                        color: Colors.white,
                        size: 19,
                      ),
                      label: Text(
                        'Delete (${_selectedDocs.length})',
                        maxLines: 1,
                        softWrap: false,
                        style: GoogleFonts.spaceGrotesk(
                          color: Colors.white,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: Colors.red.shade700,
                        elevation: 0,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 12,
                        ),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                    ),
                  ],
                ),
              )
            : null,
        floatingActionButtonLocation: FloatingActionButtonLocation.centerFloat,
      ),
    );
  }
}

class _MergeDocumentsDialog extends StatefulWidget {
  const _MergeDocumentsDialog({required this.documents});

  final List<ScanDocument> documents;

  @override
  State<_MergeDocumentsDialog> createState() => _MergeDocumentsDialogState();
}

class _MergeDocumentsDialogState extends State<_MergeDocumentsDialog> {
  late final List<ScanDocument> _ordered;
  late final TextEditingController _nameController;
  bool _deleteOriginals = false;

  @override
  void initState() {
    super.initState();
    _ordered = List<ScanDocument>.from(widget.documents);
    _nameController = TextEditingController(
      text: 'Merged ${_ordered.first.name}',
    );
  }

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  void _swap(int i, int j) {
    setState(() {
      final tmp = _ordered[i];
      _ordered[i] = _ordered[j];
      _ordered[j] = tmp;
    });
  }

  @override
  Widget build(BuildContext context) {
    final totalPages = _ordered.fold<int>(0, (sum, d) => sum + d.pageCount);
    return AlertDialog(
      backgroundColor: appSurface,
      title: Text(
        'Merge ${_ordered.length} Scans',
        style: GoogleFonts.spaceGrotesk(
          color: Colors.white,
          fontWeight: FontWeight.bold,
        ),
      ),
      content: SizedBox(
        width: double.maxFinite,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TextField(
                controller: _nameController,
                style: GoogleFonts.inter(color: Colors.white),
                decoration: InputDecoration(
                  labelText: 'Merged document name',
                  labelStyle: GoogleFonts.inter(color: appTextMuted),
                  enabledBorder: const UnderlineInputBorder(
                    borderSide: BorderSide(color: appLineStrong),
                  ),
                  focusedBorder: const UnderlineInputBorder(
                    borderSide: BorderSide(color: appAccent),
                  ),
                ),
              ),
              const SizedBox(height: 14),
              Text(
                'PAGE ORDER ($totalPages pages total)',
                style: monoMetaStyle(fontSize: 10.5, fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 6),
              for (var i = 0; i < _ordered.length; i++)
                Container(
                  margin: const EdgeInsets.only(bottom: 6),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: appBackground,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: appLine),
                  ),
                  child: Row(
                    children: [
                      Text(
                        '${i + 1}.',
                        style: monoMetaStyle(
                          fontSize: 12,
                          color: appAccent,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              _ordered[i].name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: GoogleFonts.inter(
                                color: Colors.white,
                                fontSize: 13,
                              ),
                            ),
                            Text(
                              '${_ordered[i].pageCount} pg',
                              style: monoMetaStyle(fontSize: 10.5),
                            ),
                          ],
                        ),
                      ),
                      IconButton(
                        icon: const Icon(Icons.arrow_upward_rounded, size: 17),
                        visualDensity: VisualDensity.compact,
                        onPressed: i > 0 ? () => _swap(i, i - 1) : null,
                      ),
                      IconButton(
                        icon: const Icon(Icons.arrow_downward_rounded, size: 17),
                        visualDensity: VisualDensity.compact,
                        onPressed: i < _ordered.length - 1
                            ? () => _swap(i, i + 1)
                            : null,
                      ),
                    ],
                  ),
                ),
              const SizedBox(height: 6),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                activeThumbColor: appAccent,
                title: Text(
                  'Delete originals after merge',
                  style: GoogleFonts.inter(color: Colors.white, fontSize: 13),
                ),
                value: _deleteOriginals,
                onChanged: (v) => setState(() => _deleteOriginals = v),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text('Cancel', style: GoogleFonts.inter(color: appTextMuted)),
        ),
        FilledButton(
          style: FilledButton.styleFrom(
            backgroundColor: appAccent,
            foregroundColor: Colors.black,
          ),
          onPressed: () {
            final cleanName = _nameController.text.trim();
            Navigator.pop(
              context,
              (
                name: cleanName.isEmpty
                    ? 'Merged ${_ordered.first.name}'
                    : cleanName,
                ordered: _ordered,
                deleteOriginals: _deleteOriginals,
              ),
            );
          },
          child: Text(
            'Merge',
            style: GoogleFonts.spaceGrotesk(fontWeight: FontWeight.bold),
          ),
        ),
      ],
    );
  }
}

/// Minimal architectural document-frame motif with amber corner ticks.
class _ViewfinderEmptyPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;

    // Back tilted paper ghost for tactile depth.
    canvas.save();
    canvas.translate(w * 0.5, h * 0.5);
    canvas.rotate(-0.085);
    final backRect = RRect.fromRectAndRadius(
      Rect.fromCenter(center: const Offset(-4, 2), width: w * 0.72, height: h * 0.84),
      const Radius.circular(8),
    );
    canvas.drawRRect(backRect, Paint()..color = appSurface);
    canvas.drawRRect(
      backRect,
      Paint()
        ..color = appLine
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.0,
    );
    canvas.restore();

    // Front paper card.
    final cardRect = RRect.fromRectAndRadius(
      Rect.fromCenter(center: Offset(w * 0.5, h * 0.5), width: w * 0.72, height: h * 0.84),
      const Radius.circular(8),
    );
    canvas.drawRRect(cardRect, Paint()..color = appSurfaceElevated);
    canvas.drawRRect(
      cardRect,
      Paint()
        ..color = appLineStrong
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.0,
    );

    // Subtle skeleton document lines.
    final linePaint = Paint()
      ..color = appLineStrong
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 3.0;
    final lx = w * 0.27;
    canvas.drawLine(Offset(lx, h * 0.31), Offset(w * 0.62, h * 0.31), linePaint);
    canvas.drawLine(Offset(lx, h * 0.43), Offset(w * 0.73, h * 0.43), linePaint);
    canvas.drawLine(Offset(lx, h * 0.54), Offset(w * 0.68, h * 0.54), linePaint);
    canvas.drawLine(Offset(lx, h * 0.65), Offset(w * 0.55, h * 0.65), linePaint);

    // Signature thin amber scanner corner brackets.
    final cornerPaint = Paint()
      ..color = appAccent
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 2.4;
    const len = 14.0;
    final path = Path()
      ..moveTo(0, len)
      ..lineTo(0, 0)
      ..lineTo(len, 0)
      ..moveTo(w - len, 0)
      ..lineTo(w, 0)
      ..lineTo(w, len)
      ..moveTo(0, h - len)
      ..lineTo(0, h)
      ..lineTo(len, h)
      ..moveTo(w - len, h)
      ..lineTo(w, h)
      ..lineTo(w, h - len);
    canvas.drawPath(path, cornerPaint);

    // Crisp horizontal scan hairline.
    canvas.drawLine(
      Offset(w * 0.08, h * 0.5),
      Offset(w * 0.92, h * 0.5),
      Paint()
        ..color = appAccent.withValues(alpha: 0.72)
        ..strokeWidth = 1.6,
    );
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class _TextInputDialog extends StatefulWidget {
  final String title;
  final String? initialValue;

  const _TextInputDialog({required this.title, this.initialValue});

  @override
  State<_TextInputDialog> createState() => _TextInputDialogState();
}

class _TextInputDialogState extends State<_TextInputDialog> {
  late final TextEditingController _controller;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.initialValue);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    Navigator.pop(context, _controller.text.trim());
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      backgroundColor: appSurface,
      title: Text(
        widget.title,
        style: GoogleFonts.spaceGrotesk(color: Colors.white),
      ),
      content: TextField(
        controller: _controller,
        style: GoogleFonts.inter(color: Colors.white),
        decoration: const InputDecoration(
          focusedBorder: UnderlineInputBorder(
            borderSide: BorderSide(color: appAccent),
          ),
        ),
        autofocus: true,
        textCapitalization: TextCapitalization.words,
        textInputAction: TextInputAction.done,
        onSubmitted: (_) => _submit(),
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
            'Save',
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
