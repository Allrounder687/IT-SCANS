import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_core/firebase_core.dart';
import 'cloud_sync_service.dart';

class FirebaseShareService {
  final CloudSyncService _syncService;

  FirebaseShareService({CloudSyncService? syncService})
      : _syncService = syncService ?? CloudSyncService();

  FirebaseFirestore get _firestore => FirebaseFirestore.instance;
  FirebaseAuth get _auth => FirebaseAuth.instance;

  bool get _isFirebaseInitialized => Firebase.apps.isNotEmpty;

  /// Shares a fresh Drive copy with one recipient and adds an inbox entry.
  Future<void> shareDocument(
    String pdfPath,
    String originalName,
    String recipientEmail,
  ) async {
    if (!_isFirebaseInitialized) {
      throw Exception('Firebase is not initialized.');
    }

    final user = _auth.currentUser;
    final senderEmail = user?.email;
    if (senderEmail == null || user?.emailVerified != true) {
      throw StateError('Sign in with a verified Google account to share.');
    }

    final recipient = recipientEmail.trim().toLowerCase();
    if (!RegExp(r'^[^@\s/]+@[^@\s/]+\.[^@\s/]+$').hasMatch(recipient) ||
        recipient.length > 254) {
      throw const FormatException('Enter a valid recipient email address.');
    }

    final file = File(pdfPath);
    if (!await file.exists()) {
      throw StateError('File does not exist.');
    }

    final fileSize = await file.length();
    final entry = _firestore
        .collection('users')
        .doc(recipient)
        .collection('inbox')
        .doc();
    final baseName = originalName.replaceFirst(
      RegExp(r'\.pdf$', caseSensitive: false),
      '',
    );
    await _syncService.sharePrivateDriveCopy(
      file: file,
      fileName: '${baseName}_${entry.id}.pdf',
      recipientEmail: recipient,
      publishInboxEntry: (fileId) => entry.set({
        'senderEmail': senderEmail,
        'fileName': originalName,
        'driveFileId': fileId,
        'timestamp': FieldValue.serverTimestamp(),
        'fileSize': fileSize,
        'isRead': false,
      }),
    );
  }

  /// Returns a real-time stream of documents shared with the current user.
  Stream<List<Map<String, dynamic>>> getInboxStream() {
    if (!_isFirebaseInitialized) return const Stream.empty();

    final user = _auth.currentUser;
    if (user == null || user.email == null) {
      return const Stream.empty();
    }

    final myEmail = user.email!.toLowerCase().trim();
    return _firestore
        .collection('users')
        .doc(myEmail)
        .collection('inbox')
        .orderBy('timestamp', descending: true)
        .snapshots()
        .map((snapshot) {
      return snapshot.docs.map((doc) {
        final data = doc.data();
        data['id'] = doc.id;
        return data;
      }).toList();
    });
  }

  /// Marks an inbox message as read.
  Future<void> markAsRead(String messageId) async {
    if (!_isFirebaseInitialized) return;

    final user = _auth.currentUser;
    if (user == null || user.email == null) return;

    try {
      final myEmail = user.email!.toLowerCase().trim();
      await _firestore
          .collection('users')
          .doc(myEmail)
          .collection('inbox')
          .doc(messageId)
          .update({'isRead': true});
    } catch (e) {
      debugPrint('Error marking as read: $e');
    }
  }

  /// Removes the inbox entry. Only the sender controls the Drive copy.
  Future<void> deleteMessage(String messageId) async {
    if (!_isFirebaseInitialized) return;

    final user = _auth.currentUser;
    if (user == null || user.email == null) return;

    try {
      final myEmail = user.email!.toLowerCase().trim();
      await _firestore
          .collection('users')
          .doc(myEmail)
          .collection('inbox')
          .doc(messageId)
          .delete();
    } catch (e) {
      debugPrint('Error deleting message: $e');
    }
  }
}
