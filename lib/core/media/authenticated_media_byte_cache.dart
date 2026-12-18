import 'dart:collection';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Process-wide LRU of authenticated catalog image bytes.
///
/// Keys are resolved Customer relative paths (including optional
/// `?variant=card`). Values are raw response bodies — never tokens or
/// private verification documents (those use different routes).
///
/// Cleared on logout / account switch so bytes are not shared across accounts.
class AuthenticatedMediaByteCache {
  AuthenticatedMediaByteCache({this.maxEntries = 96});

  final int maxEntries;
  final LinkedHashMap<String, Uint8List> _entries =
      LinkedHashMap<String, Uint8List>();

  int get length => _entries.length;

  Uint8List? operator [](String key) {
    final hit = _entries.remove(key);
    if (hit == null) {
      return null;
    }
    _entries[key] = hit;
    return hit;
  }

  void operator []=(String key, Uint8List bytes) {
    _entries.remove(key);
    _entries[key] = bytes;
    while (_entries.length > maxEntries) {
      _entries.remove(_entries.keys.first);
    }
  }

  void remove(String key) => _entries.remove(key);

  void clear() => _entries.clear();
}

final authenticatedMediaByteCacheProvider =
    Provider<AuthenticatedMediaByteCache>((ref) {
      return AuthenticatedMediaByteCache();
    });

/// Pixel-density-aware decode target for [Image.memory] `cacheWidth` /
/// `cacheHeight`. Prefer a single dimension so Flutter does not distort.
int? mediaDecodePx(double? logical, double devicePixelRatio) {
  if (logical == null || logical <= 0 || !logical.isFinite) {
    return null;
  }
  final px = (logical * devicePixelRatio).round();
  if (px <= 0) {
    return null;
  }
  return px.clamp(1, 4096);
}
