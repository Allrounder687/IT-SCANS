/// Identifies private Drive inbox attachments without accepting a stored URL.
Uri? privateDriveViewUri(Object? fileId) {
  if (fileId is! String || !RegExp(r'^[A-Za-z0-9_-]+$').hasMatch(fileId)) {
    return null;
  }
  return Uri.https('drive.google.com', '/file/d/$fileId/view');
}

class ShareCleanupException implements Exception {
  const ShareCleanupException();

  @override
  String toString() =>
      'The send failed and IT-SCANS could not remove the new Drive copy. '
      'Check its access in My Drive before retrying.';
}

/// Coordinates a newly created private copy and its inbox entry. Never call
/// this with an existing user document: rollback deletes the copy it created.
Future<void> publishPrivateShare({
  required Future<String> Function() createCopy,
  required Future<String> Function(String fileId) grantReader,
  required Future<void> Function(String fileId) publishInboxEntry,
  required Future<void> Function(String fileId, String grantId) revokeReader,
  required Future<void> Function(String fileId) deleteCopy,
}) async {
  final fileId = await createCopy();
  String? grantId;
  try {
    grantId = await grantReader(fileId);
    await publishInboxEntry(fileId);
  } catch (_) {
    if (grantId != null) {
      try {
        await revokeReader(fileId, grantId);
      } catch (_) {
        // Still try deleting the new copy, which also removes access.
      }
    }
    try {
      await deleteCopy(fileId);
    } catch (_) {
      throw const ShareCleanupException();
    }
    rethrow;
  }
}
