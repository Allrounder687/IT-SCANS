import 'package:flutter_test/flutter_test.dart';
import 'package:itscans/services/drive_share_flow.dart';

void main() {
  late List<String> calls;

  setUp(() => calls = []);

  Future<void> send({
    String? failAt,
    bool failRevoke = false,
    bool failDelete = false,
  }) {
    return publishPrivateShare(
      createCopy: () async {
        calls.add('create');
        if (failAt == 'create') throw StateError('create failed');
        return 'copy';
      },
      grantReader: (fileId) async {
        calls.add('grant:$fileId');
        if (failAt == 'grant') throw StateError('grant failed');
        return 'reader';
      },
      publishInboxEntry: (fileId) async {
        calls.add('publish:$fileId');
        if (failAt == 'publish') throw StateError('publish failed');
      },
      revokeReader: (fileId, grantId) async {
        calls.add('revoke:$fileId:$grantId');
        if (failRevoke) throw StateError('revoke failed');
      },
      deleteCopy: (fileId) async {
        calls.add('delete:$fileId');
        if (failDelete) throw StateError('delete failed');
      },
    );
  }

  test('publishes only after adding the recipient grant', () async {
    await send();
    expect(calls, ['create', 'grant:copy', 'publish:copy']);
  });

  test('failed upload never grants access or posts an inbox entry', () async {
    await expectLater(send(failAt: 'create'), throwsStateError);
    expect(calls, ['create']);
  });

  test('failed Drive grant removes the copy and skips the inbox', () async {
    await expectLater(send(failAt: 'grant'), throwsStateError);
    expect(calls, ['create', 'grant:copy', 'delete:copy']);
  });

  test(
    'failed inbox write revokes the grant and deletes only the copy',
    () async {
      await expectLater(send(failAt: 'publish'), throwsStateError);
      expect(calls, [
        'create',
        'grant:copy',
        'publish:copy',
        'revoke:copy:reader',
        'delete:copy',
      ]);
    },
  );

  test('still deletes the copy when revoking fails', () async {
    await expectLater(
      send(failAt: 'publish', failRevoke: true),
      throwsStateError,
    );
    expect(calls.last, 'delete:copy');
  });

  test('warns the sender if the copy could not be removed', () async {
    await expectLater(
      send(failAt: 'publish', failDelete: true),
      throwsA(isA<ShareCleanupException>()),
    );
    expect(calls, contains('revoke:copy:reader'));
  });

  test('constructs a Google Drive URL only from a valid Drive file ID', () {
    expect(
      privateDriveViewUri('abc_-123').toString(),
      'https://drive.google.com/file/d/abc_-123/view',
    );
    for (final value in ['', 'https://example.org/file', '../../other', null]) {
      expect(privateDriveViewUri(value), isNull);
    }
  });
}
