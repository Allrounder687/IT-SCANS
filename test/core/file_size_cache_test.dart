import 'dart:async';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:itscans/core/file_size_cache.dart';
import 'package:path/path.dart' as p;

void main() {
  setUp(FileSizeCache.clear);

  test('formatBytes formats zero and positive sizes cleanly', () {
    expect(FileSizeCache.formatBytes(0), '0 B');
    expect(FileSizeCache.formatBytes(-10), '0 B');
    expect(FileSizeCache.formatBytes(512), '512.0 B');
    expect(FileSizeCache.formatBytes(2048), '2.0 KB');
    expect(FileSizeCache.formatBytes(2 * 1024 * 1024), '2.0 MB');
  });

  test('getCached resolves asynchronously and serves subsequent reads instantly',
      () async {
    final dir = await Directory.systemTemp.createTemp('file_size_cache_test_');
    addTearDown(() async {
      if (await dir.exists()) await dir.delete(recursive: true);
    });
    final file = File(p.join(dir.path, 'doc.pdf'))
      ..writeAsBytesSync(List<int>.filled(1536, 1));

    final completer = Completer<String>();
    final first = FileSizeCache.getCached(
      file.path,
      onResolved: completer.complete,
    );
    expect(first, isNull);

    final resolved = await completer.future;
    expect(resolved, '1.5 KB');
    expect(FileSizeCache.getCached(file.path), '1.5 KB');

    FileSizeCache.invalidate(file.path);
    final refreshed = Completer<String>();
    expect(
      FileSizeCache.getCached(file.path, onResolved: refreshed.complete),
      isNull,
    );
    expect(await refreshed.future, '1.5 KB');
  });
}
