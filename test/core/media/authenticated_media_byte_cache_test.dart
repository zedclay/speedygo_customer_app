import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:speedygo_customer_app/core/media/authenticated_media_byte_cache.dart';

void main() {
  test('LRU keeps recent keys and evicts oldest', () {
    final cache = AuthenticatedMediaByteCache(maxEntries: 2);
    cache['a'] = Uint8List.fromList([1]);
    cache['b'] = Uint8List.fromList([2]);
    expect(cache['a'], isNotNull); // touches a → b becomes oldest
    cache['c'] = Uint8List.fromList([3]);
    expect(cache['b'], isNull);
    expect(cache['a'], isNotNull);
    expect(cache['c'], isNotNull);
  });

  test('clear drops all entries', () {
    final cache = AuthenticatedMediaByteCache();
    cache['a'] = Uint8List.fromList([1]);
    cache.clear();
    expect(cache.length, 0);
    expect(cache['a'], isNull);
  });

  test('mediaDecodePx scales by device pixel ratio', () {
    expect(mediaDecodePx(52, 3), 156);
    expect(mediaDecodePx(null, 3), isNull);
    expect(mediaDecodePx(0, 3), isNull);
  });
}
