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
  var calls = 0;
  Completer<String?> result = Completer<String?>();

  @override
  Future<String?> saveToDownloads(String path, String name) {
    calls++;
    return result.future;
  }
}

final _image = ScanDocument(
  id: 'synthetic',
  name: 'Example document',
  pageCount: 2,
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
  testWidgets('Image export labels and count match the actual file',
      (tester) async {
    await _pump(tester, exports: _Exports());
    expect(find.text('Save image'), findsOneWidget);
    expect(find.text('Save PDF'), findsNothing);
    expect(find.text('1 page'), findsOneWidget);
    expect(find.text('2 pages'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Save locks actions synchronously, cancels and permits a retry',
      (tester) async {
    final exports = _Exports();
    await _pump(tester, exports: exports);
    final saveFinder = find.text('Save image');
    final saveButton =
        find.ancestor(of: saveFinder, matching: find.byType(ElevatedButton));
    final shareButton = find.ancestor(
      of: find.text('Share'),
      matching: find.byType(OutlinedButton),
    );
    await tester.tap(saveFinder);
    // Repeat before the disabled state is painted.
    await tester.tap(saveFinder);
    expect(exports.calls, 1);
    await tester.pump();
    expect(find.text('Saving image…'), findsOneWidget);
    expect(tester.widget<ElevatedButton>(saveButton).onPressed, isNull);
    expect(tester.widget<OutlinedButton>(shareButton).onPressed, isNull);

    exports.result.complete(null);
    await tester.pumpAndSettle();
    expect(find.text('Save cancelled.'), findsOneWidget);
    expect(tester.widget<ElevatedButton>(saveButton).onPressed, isNotNull);

    exports.result = Completer<String?>();
    await tester.tap(saveFinder);
    expect(exports.calls, 2);
    exports.result.complete('/synthetic/chosen/example.jpg');
    await tester.pumpAndSettle();
    expect(find.text('Image saved to your selected location.'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Save failure hides internal exception and unlocks controls',
      (tester) async {
    final exports = _Exports();
    await _pump(tester, exports: exports);
    await tester.tap(find.text('Save image'));
    exports.result.completeError(Exception('private/internal/path'));
    await tester.pumpAndSettle();
    expect(
      find.text('Could not save the file. Check storage and try again.'),
      findsOneWidget,
    );
    expect(find.textContaining('private/internal/path'), findsNothing);
    expect(
      tester
          .widget<ElevatedButton>(
            find.ancestor(
              of: find.text('Save image'),
              matching: find.byType(ElevatedButton),
            ),
          )
          .onPressed,
      isNotNull,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('Share closes with an honest outcome and does not duplicate',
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
    await tester.pump();
    expect(find.text('Opening share options…'), findsOneWidget);
    result.complete(const ShareResult('', ShareResultStatus.dismissed));
    await tester.pumpAndSettle();
    expect(find.text('Share cancelled.'), findsOneWidget);

    result = Completer<ShareResult>();
    await tester.tap(find.text('Share'));
    result.complete(ShareResult.unavailable);
    await tester.pumpAndSettle();
    expect(
      find.text('Share options closed. Completion could not be confirmed.'),
      findsOneWidget,
    );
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
    expect(find.text('Save image'), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
    expect(find.text(notice), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
