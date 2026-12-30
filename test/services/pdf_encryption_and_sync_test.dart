import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:itscans/models/scan_document.dart';
import 'package:itscans/services/export_service.dart';
import 'package:itscans/services/pdf_encryption.dart';
import 'package:path/path.dart' as p;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

void main() {
  test('RC4 cipher is symmetric (encrypt == decrypt)', () {
    final key = Uint8List.fromList(utf8.encode('secret-key-12345'));
    final plain = Uint8List.fromList(utf8.encode('Confidential Tax Return 2026'));

    final cipher = StandardPdfEncryption.rc4(key, plain);
    expect(cipher, isNot(equals(plain)));

    final recovered = StandardPdfEncryption.rc4(key, cipher);
    expect(recovered, equals(plain));
  });

  test('StandardPdfEncryption verifies right password and rejects wrong password',
      () {
    final doc = pw.Document(version: PdfVersion.pdf_1_4);
    final handler = StandardPdfEncryption(
      doc.document,
      userPassword: 'my-strong-password',
      ownerPassword: 'my-strong-password',
    );
    doc.document.encryption = handler;

    final ownerEntry = handler.ownerEntry;
    final userEntry = handler.userEntry;
    final perms = handler.permissions;
    final docId = doc.document.documentID;

    expect(
      StandardPdfEncryption.verifyUserPassword(
        candidatePassword: 'my-strong-password',
        ownerEntry: ownerEntry,
        userEntry: userEntry,
        permissions: perms,
        docId: docId,
      ),
      isTrue,
    );
    expect(
      StandardPdfEncryption.verifyUserPassword(
        candidatePassword: 'wrong-password',
        ownerEntry: ownerEntry,
        userEntry: userEntry,
        permissions: perms,
        docId: docId,
      ),
      isFalse,
    );
  });

  test('ExportService writes encrypted PDF containing /Encrypt dictionary',
      () async {
    final tempDir =
        await Directory.systemTemp.createTemp('pdf_encrypt_export_test_');
    addTearDown(() async {
      if (await tempDir.exists()) await tempDir.delete(recursive: true);
    });

    final src = File(p.join(tempDir.path, 'orig.pdf'))
      ..writeAsBytesSync([1, 2, 3]);
    final pageJpeg = Uint8List.fromList(
      img.encodeJpg(img.Image(width: 120, height: 160)),
    );

    final service = ExportService(
      pageLoader: (_, {required int maxWidth, int? singlePageIndex}) async => [
        ExportPageSource(bytes: pageJpeg, width: 595, height: 842),
      ],
    );

    final artifact = await service.exportPdfWithPreset(
      sourcePath: src.path,
      preset: ExportQualityPreset.original,
      password: 'vault-pass-42',
      outputDirectory: tempDir.path,
    );

    expect(artifact.isTemp, isTrue);
    expect(artifact.path, contains('_locked_'));
    final rawBytes = await File(artifact.path).readAsBytes();
    final raw = latin1.decode(rawBytes);
    expect(raw, contains('/Encrypt'));
    expect(raw, contains('/Filter/Standard'));
    expect(raw, contains('/V 2'));
    expect(raw, contains('/R 3'));
    expect(raw, contains('/Length 128'));
    // Verify image stream bytes in the PDF are encrypted (no raw JFIF marker).
    expect(raw, isNot(contains('JFIF')));

    // Extract /O, /U, /ID, and encrypted stream of object 6 to prove full
    // ISO 32000-1 RC4-128 round-trip decryption back to JPEG magic bytes.
    final oHex = RegExp(r'/O<([0-9a-fA-F]{64})>').firstMatch(raw)!.group(1)!;
    final uHex = RegExp(r'/U<([0-9a-fA-F]{64})>').firstMatch(raw)!.group(1)!;
    final idHex = RegExp(r'/ID\[<([0-9a-fA-F]+)>').firstMatch(raw)!.group(1)!;
    Uint8List fromHex(String h) => Uint8List.fromList([
          for (var i = 0; i < h.length; i += 2)
            int.parse(h.substring(i, i + 2), radix: 16),
        ]);

    expect(
      StandardPdfEncryption.verifyUserPassword(
        candidatePassword: 'vault-pass-42',
        ownerEntry: fromHex(oHex),
        userEntry: fromHex(uHex),
        permissions: -4,
        docId: fromHex(idHex),
      ),
      isTrue,
    );
    expect(
      StandardPdfEncryption.verifyUserPassword(
        candidatePassword: 'incorrect',
        ownerEntry: fromHex(oHex),
        userEntry: fromHex(uHex),
        permissions: -4,
        docId: fromHex(idHex),
      ),
      isFalse,
    );

    // Verify object 6 stream is encrypted (not plaintext JPEG FF D8 FF).
    final streamStart = raw.indexOf('6 0 obj');
    expect(streamStart, greaterThan(0));
    const marker = 'stream\n';
    final dataStart = raw.indexOf(marker, streamStart) + marker.length;
    final dataEnd = raw.indexOf('\nendstream', dataStart);
    final encryptedStream = rawBytes.sublist(dataStart, dataEnd);
    expect(encryptedStream.sublist(0, 3), isNot(equals([0xFF, 0xD8, 0xFF])));
    final fileKey = StandardPdfEncryption.deriveFileKey(
      userPassword: 'vault-pass-42',
      ownerEntry: fromHex(oHex),
      permissions: -4,
      docId: fromHex(idHex),
    );
    final decrypted = StandardPdfEncryption.encryptObjectBytes(
      input: encryptedStream,
      fileKey: fileKey,
      objNumber: 6,
      genNumber: 0,
    );
    // Decrypted object 6 stream MUST start with JPEG SOI marker (FF D8 FF).
    expect(decrypted.sublist(0, 3), equals([0xFF, 0xD8, 0xFF]));
  });

  test('ScanDocument.needsResync distinguishes edited vs fresh vs synced docs',
      () {
    final now = DateTime(2026, 12, 30);
    final freshLocal = ScanDocument(
      id: '1',
      name: 'Fresh',
      pageCount: 1,
      filePath: '/tmp/1.pdf',
      createdAt: now,
      isSynced: false,
      driveId: null,
    );
    final synced = freshLocal.copyWith(isSynced: true, driveId: 'drv-1');
    final editedAfterSync =
        freshLocal.copyWith(isSynced: false, driveId: 'drv-1');

    expect(freshLocal.needsResync, isFalse);
    expect(synced.needsResync, isFalse);
    expect(editedAfterSync.needsResync, isTrue);
  });
}
