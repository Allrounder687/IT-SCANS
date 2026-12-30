import 'dart:convert';
import 'dart:typed_data';
import 'package:crypto/crypto.dart' as crypto;
import 'package:pdf/pdf.dart';
// Needed to implement `PdfEncryption` (its abstract signature uses PdfObjectBase)
// and to emit raw unencrypted `/O`, `/U`, `/V`, `/R`, `/P` dictionary entries.
// ignore: implementation_imports
import 'package:pdf/src/pdf/format/num.dart';
// ignore: implementation_imports
import 'package:pdf/src/pdf/format/object_base.dart';
// ignore: implementation_imports
import 'package:pdf/src/pdf/format/string.dart';

/// Standard ISO 32000-1 §7.6.3 PDF Security Handler (V=2, R=3, 128-bit RC4).
///
/// Compatible with Adobe Acrobat, Chrome, Safari/Preview, Windows Edge, and
/// Android Pdfium/PdfRenderer. Attach to a `pw.Document` via:
/// ```dart
/// final handler = StandardPdfEncryption(
///   doc.document,
///   userPassword: password,
///   ownerPassword: password,
/// );
/// doc.document.encryption = handler;
/// ```
class StandardPdfEncryption extends PdfEncryption {
  StandardPdfEncryption(
    super.pdfDocument, {
    required String userPassword,
    String? ownerPassword,
    this.permissions = -4, // Allow print/copy once unlocked; require password to open.
  })  : _userPassword = userPassword,
        _ownerPassword = (ownerPassword == null || ownerPassword.isEmpty)
            ? userPassword
            : ownerPassword {
    final docId = pdfDocument.documentID;
    final ownerKey = _computeOwnerEntry(_ownerPassword, _userPassword);
    final fileKey = _computeEncryptionKey(
      _userPassword,
      ownerKey,
      permissions,
      docId,
    );
    final userKey = _computeUserEntry(fileKey, docId);

    _encryptionKey = fileKey;
    _ownerEntry = ownerKey;
    _userEntry = userKey;

    params['/Filter'] = const PdfName('/Standard');
    params['/V'] = const PdfNum(2);
    params['/R'] = const PdfNum(3);
    params['/Length'] = const PdfNum(128);
    params['/P'] = PdfNum(permissions);
    params['/O'] = PdfString(
      ownerKey,
      format: PdfStringFormat.binary,
      encrypted: false,
    );
    params['/U'] = PdfString(
      userKey,
      format: PdfStringFormat.binary,
      encrypted: false,
    );
  }

  /// Standard 32-byte padding string from ISO 32000-1 §7.6.3.3 Algorithm 2.
  static const List<int> _padding = [
    0x28, 0xBF, 0x4E, 0x5E, 0x4E, 0x75, 0x8A, 0x41,
    0x64, 0x00, 0x4E, 0x56, 0xFF, 0xFA, 0x01, 0x08,
    0x2E, 0x2E, 0x00, 0xB6, 0xD0, 0x68, 0x3E, 0x80,
    0x2F, 0x0C, 0xA9, 0xFE, 0x64, 0x53, 0x69, 0x7A,
  ];

  final String _userPassword;
  final String _ownerPassword;
  final int permissions;
  late final Uint8List _encryptionKey;
  late final Uint8List _ownerEntry;
  late final Uint8List _userEntry;

  /// Exposes the derived 16-byte file encryption key for verification tests.
  Uint8List get fileEncryptionKey => Uint8List.fromList(_encryptionKey);

  /// Exposes the 32-byte `/O` entry written to the `/Encrypt` dictionary.
  Uint8List get ownerEntry => Uint8List.fromList(_ownerEntry);

  /// Exposes the 32-byte `/U` entry written to the `/Encrypt` dictionary.
  Uint8List get userEntry => Uint8List.fromList(_userEntry);

  @override
  Uint8List encrypt(Uint8List input, PdfObjectBase object) {
    if (object.objser == objser || input.isEmpty) {
      return input;
    }
    return encryptObjectBytes(
      input: input,
      fileKey: _encryptionKey,
      objNumber: object.objser,
      genNumber: object.objgen,
    );
  }

  /// Algorithm 1 (ISO 32000-1 §7.6.2): Encrypts/decrypts object bytes with RC4.
  static Uint8List encryptObjectBytes({
    required Uint8List input,
    required Uint8List fileKey,
    required int objNumber,
    required int genNumber,
  }) {
    final keyMaterial = Uint8List(fileKey.length + 5);
    keyMaterial.setRange(0, fileKey.length, fileKey);
    keyMaterial[fileKey.length] = objNumber & 0xFF;
    keyMaterial[fileKey.length + 1] = (objNumber >> 8) & 0xFF;
    keyMaterial[fileKey.length + 2] = (objNumber >> 16) & 0xFF;
    keyMaterial[fileKey.length + 3] = genNumber & 0xFF;
    keyMaterial[fileKey.length + 4] = (genNumber >> 8) & 0xFF;

    final digest = _md5(keyMaterial);
    final keyLen = (fileKey.length + 5).clamp(1, 16);
    final objKey = Uint8List.fromList(digest.sublist(0, keyLen));
    return rc4(objKey, input);
  }

  /// Pads or truncates a password string to 32 bytes (Latin-1 encoding).
  static Uint8List padPassword(String password) {
    final raw = latin1.encode(password.replaceAll(RegExp(r'[^\x00-\xFF]'), '?'));
    final out = Uint8List(32);
    final copyLen = raw.length < 32 ? raw.length : 32;
    out.setRange(0, copyLen, raw);
    if (copyLen < 32) {
      out.setRange(copyLen, 32, _padding.sublist(0, 32 - copyLen));
    }
    return out;
  }

  /// Algorithm 3 (ISO 32000-1 §7.6.3.4): Computes the 32-byte `/O` entry.
  static Uint8List _computeOwnerEntry(
    String ownerPassword,
    String userPassword,
  ) {
    var key = _md5(padPassword(ownerPassword));
    for (var i = 0; i < 50; i++) {
      key = _md5(key);
    }
    final baseKey = key.sublist(0, 16);
    var value = rc4(baseKey, padPassword(userPassword));
    final iterKey = Uint8List(16);
    for (var i = 1; i <= 19; i++) {
      for (var j = 0; j < 16; j++) {
        iterKey[j] = baseKey[j] ^ i;
      }
      value = rc4(iterKey, value);
    }
    return value;
  }

  /// Algorithm 2 (ISO 32000-1 §7.6.3.3): Public wrapper to derive the 16-byte
  /// file encryption key for password verification and round-trip tests.
  static Uint8List deriveFileKey({
    required String userPassword,
    required Uint8List ownerEntry,
    required int permissions,
    required Uint8List docId,
  }) =>
      _computeEncryptionKey(userPassword, ownerEntry, permissions, docId);

  /// Algorithm 2 (ISO 32000-1 §7.6.3.3): Computes the 16-byte file key.
  static Uint8List _computeEncryptionKey(
    String userPassword,
    Uint8List ownerEntry,
    int permissions,
    Uint8List docId,
  ) {
    final builder = BytesBuilder(copy: false)
      ..add(padPassword(userPassword))
      ..add(ownerEntry)
      ..add([
        permissions & 0xFF,
        (permissions >> 8) & 0xFF,
        (permissions >> 16) & 0xFF,
        (permissions >> 24) & 0xFF,
      ])
      ..add(docId);

    var digest = _md5(builder.toBytes());
    for (var i = 0; i < 50; i++) {
      digest = _md5(digest.sublist(0, 16));
    }
    return Uint8List.fromList(digest.sublist(0, 16));
  }

  /// Algorithm 5 (ISO 32000-1 §7.6.3.4): Computes the 32-byte `/U` entry.
  static Uint8List _computeUserEntry(Uint8List fileKey, Uint8List docId) {
    final builder = BytesBuilder(copy: false)
      ..add(_padding)
      ..add(docId);
    final hash = _md5(builder.toBytes());

    var value = rc4(fileKey, hash);
    final iterKey = Uint8List(fileKey.length);
    for (var i = 1; i <= 19; i++) {
      for (var j = 0; j < fileKey.length; j++) {
        iterKey[j] = fileKey[j] ^ i;
      }
      value = rc4(iterKey, value);
    }

    final out = Uint8List(32);
    out.setRange(0, 16, value);
    return out;
  }

  /// Verifies whether [candidatePassword] unlocks the given `/O`, `/U`, `/P`, and `/ID`.
  static bool verifyUserPassword({
    required String candidatePassword,
    required Uint8List ownerEntry,
    required Uint8List userEntry,
    required int permissions,
    required Uint8List docId,
  }) {
    final key = _computeEncryptionKey(
      candidatePassword,
      ownerEntry,
      permissions,
      docId,
    );
    final computedU = _computeUserEntry(key, docId);
    // Per ISO 32000-1 §7.6.3.4 Algorithm 6 (R=3), compare first 16 bytes.
    for (var i = 0; i < 16; i++) {
      if (computedU[i] != userEntry[i]) return false;
    }
    return true;
  }

  static Uint8List _md5(List<int> data) {
    return Uint8List.fromList(crypto.md5.convert(data).bytes);
  }

  /// Standard RC4 stream cipher (symmetric: encrypt == decrypt).
  static Uint8List rc4(Uint8List key, Uint8List data) {
    final s = List<int>.generate(256, (i) => i);
    var j = 0;
    for (var i = 0; i < 256; i++) {
      j = (j + s[i] + key[i % key.length]) & 0xFF;
      final tmp = s[i];
      s[i] = s[j];
      s[j] = tmp;
    }

    final out = Uint8List(data.length);
    var i = 0;
    j = 0;
    for (var k = 0; k < data.length; k++) {
      i = (i + 1) & 0xFF;
      j = (j + s[i]) & 0xFF;
      final tmp = s[i];
      s[i] = s[j];
      s[j] = tmp;
      final t = (s[i] + s[j]) & 0xFF;
      out[k] = data[k] ^ s[t];
    }
    return out;
  }
}
