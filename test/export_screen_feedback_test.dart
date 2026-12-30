import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:itscans/models/app_user.dart';
import 'package:itscans/models/category_model.dart';
import 'package:itscans/models/scan_document.dart';
import 'package:itscans/providers/auth_provider.dart';
import 'package:itscans/providers/library_provider.dart';
import 'package:itscans/screens/export/export_screen.dart';
import 'package:itscans/services/cloud_sync_service.dart';
import 'package:itscans/services/export_service.dart';
import 'package:itscans/services/storage_service.dart';
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Storage extends StorageService {
  @override
  Future<List<ScanDocument>> getScanDocuments() async => [];
  @override
  Future<List<AppSection>> getSections() async => [];
  @override
  Future<List<AppSubfolder>> getAllSubfolders() async => [];
}

class _Cloud extends CloudSyncService {
  @override
  Future<AppUser?> signInSilently() async => null;
}

class _Exports extends ExportService {
  @override
  Future<String?> saveToDownloads(String path, String name) async => path;
}

final _image = ScanDocument(
  id: 'synthetic',
  name: 'Example document',
  pageCount: 1,
  filePath: '/nonexistent/example.jpg',
  createdAt: DateTime(2026),
);

Future<void> _pump(
  WidgetTester tester, {
  required _Exports exports,
  Future<ShareResult> Function(ScanDocument)? share,
  String? scanNotice,
  double scale = 1,
  Size size = const Size(412, 915),
}) async {
  SharedPreferences.setMockInitialValues({});
  final prefs = await SharedPreferences.getInstance();
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    MultiProvider(
      providers: [
        ChangeNotifierProvider(create: (_) => LibraryProvider(_Storage())),
        ChangeNotifierProvider(create: (_) => AuthProvider(_Cloud(), prefs)),
      ],
      child: MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(scale)),
          child: child!,
        ),
        home: ExportScreen(
          document: _image,
          exportService: exports,
          shareDocument: share,
          scanNotice: scanNotice,
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('Redesigned ExportScreen shows icon rail and 2 primary CTAs',
      (tester) async {
    await _pump(tester, exports: _Exports());
    expect(find.text('Export'), findsOneWidget);
    expect(find.text('Share'), findsOneWidget);
    expect(find.text('Rescan'), findsOneWidget);
    expect(find.text('Pages'), findsOneWidget);
    expect(find.text('Sign'), findsOneWidget);
    expect(find.text('Text'), findsOneWidget);
    expect(find.text('Send'), findsOneWidget);
    // Direct PDF send is disabled for single-image JPEG documents.
    final sendInk = tester.widget<InkWell>(
      find.ancestor(of: find.text('Send'), matching: find.byType(InkWell)),
    );
    expect(sendInk.onTap, isNull);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Share reports honest outcomes and prevents duplicate taps',
      (tester) async {
    var calls = 0;
    var result = Completer<ShareResult>();
    await _pump(
      tester,
      exports: _Exports(),
      share: (_) {
        calls++;
        return result.future;
      },
    );
    await tester.tap(find.text('Share'));
    await tester.tap(find.text('Share'));
    expect(calls, 1);
    result.complete(const ShareResult('', ShareResultStatus.dismissed));
    await tester.pumpAndSettle();
    expect(find.text('Share cancelled'), findsOneWidget);

    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();

    result = Completer<ShareResult>();
    await tester.tap(find.text('Share'));
    result.complete(ShareResult.unavailable);
    await tester.pumpAndSettle();
    expect(find.text('Share closed. Delivery unconfirmed.'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'Scan fallback notice stays readable on compact large-text layout',
      (tester) async {
    const notice = 'Recovered 1 page as an image.';
    await _pump(
      tester,
      exports: _Exports(),
      scanNotice: notice,
      scale: 1.75,
      size: const Size(320, 568),
    );
    expect(find.text(notice), findsOneWidget);
    expect(find.text('Export'), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
    expect(find.text(notice), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
