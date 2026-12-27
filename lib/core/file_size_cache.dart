import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

/// Non-blocking cache for formatted document file sizes so scrolling card
/// lists never call synchronous `existsSync()` / `lengthSync()` on the UI thread.
class FileSizeCache {
  FileSizeCache._();

  static const int _maxEntries = 256;
  static final Map<String, String> _cache = {};
  static final Set<String> _inFlight = {};

  /// Returns a cached label immediately if available, or `null` while an
  /// async stat is triggered (calling [onResolved] once complete).
  static String? getCached(
    String path, {
    void Function(String formatted)? onResolved,
  }) {
    if (path.isEmpty) return '0 B';
    final hit = _cache[path];
    if (hit != null) return hit;

    if (!_inFlight.contains(path)) {
      _inFlight.add(path);
      unawaited(
        _resolve(path).then((formatted) {
          _inFlight.remove(path);
          if (_cache.length >= _maxEntries) {
            _cache.remove(_cache.keys.first);
          }
          _cache[path] = formatted;
          onResolved?.call(formatted);
        }),
      );
    }
    return null;
  }

  /// Directly formats a byte count into a concise human label.
  static String formatBytes(int bytes) {
    if (bytes <= 0) return '0 B';
    const suffixes = ['B', 'KB', 'MB', 'GB', 'TB'];
    final i = (math.log(bytes) / math.log(1024))
        .floor()
        .clamp(0, suffixes.length - 1);
    return '${(bytes / math.pow(1024, i)).toStringAsFixed(1)} ${suffixes[i]}';
  }

  /// Removes a cached entry (e.g. after deletion or overwrite).
  static void invalidate(String path) {
    _cache.remove(path);
  }

  static void clear() {
    _cache.clear();
    _inFlight.clear();
  }

  static Future<String> _resolve(String path) async {
    try {
      final file = File(path);
      if (!await file.exists()) return '0 B';
      final bytes = await file.length();
      return formatBytes(bytes);
    } catch (_) {
      return '0 B';
    }
  }
}
