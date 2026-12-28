import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:itscans/app.dart';
import 'package:itscans/models/app_user.dart';
import 'package:itscans/models/category_model.dart';
import 'package:itscans/models/scan_document.dart';
import 'package:itscans/providers/accessibility_provider.dart';
import 'package:itscans/providers/auth_provider.dart';
import 'package:itscans/providers/inbox_provider.dart';
import 'package:itscans/providers/library_provider.dart';
import 'package:itscans/providers/monetization_provider.dart';
import 'package:itscans/screens/export/export_screen.dart';
import 'package:itscans/screens/home/home_screen.dart';
import 'package:itscans/services/scanner_service.dart';
import 'package:itscans/widgets/scan_button.dart';
import 'package:itscans/screens/paywall/paywall_screen.dart';
import 'package:itscans/screens/settings/settings_screen.dart';
import 'package:itscans/services/cloud_sync_service.dart';
import 'package:itscans/services/monetization_service.dart';
import 'package:itscans/services/storage_service.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _TestScannerService extends ScannerService {
  final completion = Completer<ScanOutcome?>();
  void Function(ScannerProgress)? progress;
  int calls = 0;

  @override
  Future<ScanOutcome?> scanWithDetails({
    int maxPages = ScannerService.defaultMaxPages,
    ScannerMode? preferredMode,
    void Function(ScannerProgress)? onProgress,
  }) {
    calls++;
    progress = onProgress;
    onProgress?.call(ScannerProgress.openingScanner);
    return completion.future;
  }
}

class _TestStorageService extends StorageService {
  final List<ScanDocument> docs;

  _TestStorageService({this.docs = const []});

  @override
  Future<List<ScanDocument>> getScanDocuments() async =>
      List<ScanDocument>.from(docs);

  @override
  Future<List<AppSection>> getSections() async => [];

  @override
  Future<List<AppSubfolder>> getAllSubfolders() async => [];

  @override
  Future<void> deleteDocument(String id) async {}
}

class _TestCloudSyncService extends CloudSyncService {
  @override
  Future<AppUser?> signInSilently() async => null;
}

class _TestMonetizationService extends MonetizationService {
  @override
  Future<int> getScanCount() async => 0;

  @override
  Future<bool> hasUnlockedPremium() async => false;

  @override
  Future<bool> isAdSupported() async => false;

  @override
  Future<int> getPurchasedScans() async => 0;
}

Future<void> _pumpTestApp(
  WidgetTester tester,
  Size screenSize, {
  List<ScanDocument> docs = const [],
  bool largeText = false,
  double textScale = 1.0,
  Widget? homeOverride,
}) async {
  SharedPreferences.setMockInitialValues({
    if (largeText) 'is_large_text_enabled': true,
    if (largeText) 'text_scale_factor': textScale,
  });
  final prefs = await SharedPreferences.getInstance();

  tester.view.physicalSize = screenSize;
  tester.view.devicePixelRatio = 1.0;

  await tester.pumpWidget(
    MultiProvider(
      providers: [
        ChangeNotifierProvider(
          create: (_) => LibraryProvider(_TestStorageService(docs: docs)),
        ),
        ChangeNotifierProvider(
          create: (_) => MonetizationProvider(_TestMonetizationService()),
        ),
        ChangeNotifierProvider(
          create: (_) => AuthProvider(_TestCloudSyncService(), prefs),
        ),
        ChangeNotifierProvider(
          create: (_) => AccessibilityProvider(prefs),
        ),
        ChangeNotifierProxyProvider<LibraryProvider, InboxProvider>(
          create: (context) => InboxProvider(context.read<LibraryProvider>()),
          update: (context, library, previous) =>
              previous ?? InboxProvider(library),
        ),
      ],
      child: homeOverride == null
          ? const ItScansApp()
          : MaterialApp(
              builder: (context, child) {
                final accessibility = context.watch<AccessibilityProvider>();
                return MediaQuery(
                  data: MediaQuery.of(context).copyWith(
                    textScaler: TextScaler.linear(accessibility.currentScale),
                  ),
                  child: child!,
                );
              },
              home: homeOverride,
            ),
    ),
  );

  await tester.pump(const Duration(milliseconds: 700));
  await tester.pump();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final sampleDoc = ScanDocument(
    id: 'doc-1',
    name: 'Quarterly Expense Receipt 2026',
    pageCount: 2,
    filePath: '/nonexistent/sample.jpg',
    createdAt: DateTime(2026, 12, 20, 10, 30),
    category: 'Receipts',
  );

  testWidgets('App boots cleanly on compact phone (320x568)', (tester) async {
    addTearDown(() => tester.view.resetPhysicalSize());
    await _pumpTestApp(tester, const Size(320, 568));

    expect(find.byType(Scaffold), findsWidgets);
    expect(find.text('Scan document'), findsOneWidget);
    expect(find.text('No documents yet'), findsOneWidget);
    expect(find.text('Recent Scans'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('App boots cleanly on tablet (800x1280)', (tester) async {
    addTearDown(() => tester.view.resetPhysicalSize());
    await _pumpTestApp(tester, const Size(800, 1280));

    expect(find.text('Scan document'), findsOneWidget);
    expect(find.text('Recent Scans'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'Large text (1.75x) renders Home, grid, and list cleanly on narrow phone',
      (tester) async {
    addTearDown(() => tester.view.resetPhysicalSize());
    await _pumpTestApp(
      tester,
      const Size(320, 568),
      docs: [sampleDoc],
      largeText: true,
      textScale: 1.75,
    );

    expect(find.text('Quarterly Expense Receipt 2026'), findsOneWidget);
    expect(tester.takeException(), isNull);

    // Switch to Grid view
    await tester.tap(find.byIcon(Icons.view_agenda_rounded));
    await tester.pumpAndSettle();
    expect(find.text('Quarterly Expense Receipt 2026'), findsOneWidget);
    expect(tester.takeException(), isNull);

    // Switch to List view
    await tester.tap(find.byIcon(Icons.grid_view_rounded));
    await tester.pumpAndSettle();
    expect(find.text('Quarterly Expense Receipt 2026'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Undo delete SnackBar auto-dismisses after undoWindow',
      (tester) async {
    addTearDown(() => tester.view.resetPhysicalSize());
    await _pumpTestApp(
      tester,
      const Size(412, 915),
      docs: [sampleDoc],
    );

    // Enter selection mode, select document, delete it.
    await tester.tap(find.text('Select'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Quarterly Expense Receipt 2026'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete (1)'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('UNDO'), findsOneWidget);

    // Wait past the undo window plus SnackBar close animation.
    await tester.pump(LibraryProvider.undoWindow);
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('UNDO'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('PaywallScreen handles 1.75x text scale without overflow',
      (tester) async {
    addTearDown(() => tester.view.resetPhysicalSize());
    await _pumpTestApp(
      tester,
      const Size(320, 568),
      docs: [sampleDoc],
      largeText: true,
      textScale: 1.75,
      homeOverride: const PaywallScreen(),
    );
    expect(find.text('1-Year VIP'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('ExportScreen handles 1.75x text scale without overflow',
      (tester) async {
    addTearDown(() => tester.view.resetPhysicalSize());
    await _pumpTestApp(
      tester,
      const Size(320, 568),
      docs: [sampleDoc],
      largeText: true,
      textScale: 1.75,
      homeOverride: ExportScreen(document: sampleDoc),
    );
    expect(find.text('Save image'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Scan button shows actual progress and ignores rapid repeat taps',
      (tester) async {
    addTearDown(() => tester.view.resetPhysicalSize());
    final scanner = _TestScannerService();
    await _pumpTestApp(
      tester,
      const Size(320, 568),
      largeText: true,
      textScale: 1.75,
      homeOverride: HomeScreen(scannerService: scanner),
    );
    await tester.tap(find.byType(ScanButton));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.text('Opening scanner…'), findsOneWidget);
    expect(scanner.calls, 1);
    await tester.tap(find.byType(ScanButton));
    await tester.pump();
    expect(scanner.calls, 1);

    scanner.progress!(ScannerProgress.savingPages);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.text('Saving captured pages…'), findsOneWidget);
    expect(tester.takeException(), isNull);

    scanner.completion.complete(null);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.text('Scan document'), findsOneWidget);
    expect(find.byType(AlertDialog), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Incomplete scan offers no filter retry and hides diagnostics',
      (tester) async {
    addTearDown(() => tester.view.resetPhysicalSize());
    final scanner = _TestScannerService();
    await _pumpTestApp(
      tester,
      const Size(320, 568),
      largeText: true,
      textScale: 1.75,
      homeOverride: HomeScreen(scannerService: scanner),
    );
    await tester.tap(find.byType(ScanButton));
    await tester.pump();
    scanner.completion.completeError(
      const ScannerFailureException(
        code: 'SCAN_IMAGE_RESULT_INCOMPLETE',
        message: 'Internal fake provider diagnostic',
        diagnostics: {},
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Scan incomplete'), findsOneWidget);
    expect(find.text('Retry without filters'), findsNothing);
    expect(find.text('Import a photo'), findsOneWidget);
    expect(
      find.textContaining('Internal fake provider diagnostic'),
      findsNothing,
    );
    await tester.ensureVisible(find.byKey(const Key('scan-diagnostic-toggle')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('scan-diagnostic-toggle')));
    await tester.pump();
    expect(
      find.textContaining('Internal fake provider diagnostic'),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
    await tester.tap(find.text('Close'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(scanner.calls, 1);
    expect(find.text('Scan document'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Recovery photo picker failure restores scan controls safely',
      (tester) async {
    addTearDown(() => tester.view.resetPhysicalSize());
    final scanner = _TestScannerService();
    var pickCalls = 0;
    await _pumpTestApp(
      tester,
      const Size(412, 915),
      homeOverride: HomeScreen(
        scannerService: scanner,
        pickOriginalPhoto: () async {
          pickCalls++;
          throw StateError('Private diagnostic placeholder');
        },
      ),
    );
    await tester.tap(find.byType(ScanButton));
    await tester.pump();
    scanner.completion.completeError(
      const ScannerFailureException(
        code: 'SCAN_IMAGE_RESULT_INCOMPLETE',
        message: 'Incomplete',
        diagnostics: {},
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.text('Import a photo'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(pickCalls, 1);
    expect(find.textContaining('Could not import the photo'), findsOneWidget);
    expect(find.textContaining('Private diagnostic placeholder'), findsNothing);
    expect(find.text('Scan document'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('SettingsScreen handles 1.75x text scale without overflow',
      (tester) async {
    addTearDown(() => tester.view.resetPhysicalSize());
    await _pumpTestApp(
      tester,
      const Size(320, 568),
      docs: [sampleDoc],
      largeText: true,
      textScale: 1.75,
      homeOverride: const SettingsScreen(),
    );
    await tester.scrollUntilVisible(find.text('Large Text'), 100);
    expect(find.text('Large Text'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
