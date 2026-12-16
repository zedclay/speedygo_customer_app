import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:speedygo_customer_app/core/media/authenticated_media_byte_cache.dart';
import 'package:speedygo_customer_app/features/auth/application/auth_infrastructure.dart';
import 'package:speedygo_customer_app/features/catalog/presentation/widgets/catalog_placeholders.dart';

/// Relative Customer catalog image path only. Never forwards Bearer tokens
/// to an arbitrary external origin.
String? resolveCustomerCatalogImagePath(String? raw) {
  final url = raw?.trim();
  if (url == null || url.isEmpty) {
    return null;
  }
  if (url.contains('://') || url.startsWith('//') || url.contains('..')) {
    return null;
  }
  var path = url;
  if (path.startsWith('/api/v1/customer/')) {
    path = path.substring('/api/v1'.length);
  }
  if (!path.startsWith('/customer/')) {
    return null;
  }
  return path;
}

/// Appends `variant=card` for list/thumb surfaces. Gallery/detail keep the
/// original path so zoom quality is preserved.
String customerCatalogImageRequestPath(String resolvedPath, {required bool card}) {
  if (!card) {
    return resolvedPath;
  }
  if (resolvedPath.contains('variant=')) {
    return resolvedPath;
  }
  final sep = resolvedPath.contains('?') ? '&' : '?';
  return '$resolvedPath${sep}variant=card';
}

bool isCustomerCatalogImageContentType(String? raw) {
  final value = raw?.split(';').first.trim().toLowerCase() ?? '';
  return value == 'image/jpeg' ||
      value == 'image/jpg' ||
      value == 'image/png';
}

/// Fetches authenticated catalog bytes. Uses a shared LRU so `autoDispose`
/// does not re-download on list rebuild / back-navigation.
final coverImageBytesProvider = FutureProvider.autoDispose
    .family<Uint8List?, String>((ref, requestPath) async {
      final resolved = resolveCustomerCatalogImagePath(
        requestPath.contains('?')
            ? requestPath.split('?').first
            : requestPath,
      );
      if (resolved == null) {
        return null;
      }
      final cache = ref.watch(authenticatedMediaByteCacheProvider);
      final cached = cache[requestPath];
      if (cached != null) {
        return cached;
      }
      final dio = ref.watch(authInfrastructureProvider).dio;
      final response = await dio.get<List<int>>(
        requestPath,
        options: Options(responseType: ResponseType.bytes),
      );
      final status = response.statusCode ?? 0;
      if (status < 200 || status >= 300) {
        return null;
      }
      if (!isCustomerCatalogImageContentType(
        response.headers.value('content-type'),
      )) {
        return null;
      }
      final bytes = response.data;
      if (bytes == null || bytes.isEmpty) {
        return null;
      }
      final out = Uint8List.fromList(bytes);
      cache[requestPath] = out;
      return out;
    });

class AuthenticatedCatalogImage extends ConsumerWidget {
  const AuthenticatedCatalogImage({
    super.key,
    required this.imageUrl,
    required this.fallbackLabel,
    required this.height,
    this.width,
    this.radius = 0,
    this.icon = Icons.storefront_outlined,
    this.imageKey = const Key('authenticated-catalog-image'),
    this.preferCardVariant = true,
  });

  final String? imageUrl;
  final String fallbackLabel;
  final double height;
  final double? width;
  final double radius;
  final IconData icon;
  final Key imageKey;

  /// When true (list/thumb), request the server card variant and decode at
  /// display resolution. Set false for gallery / zoom surfaces.
  final bool preferCardVariant;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final path = resolveCustomerCatalogImagePath(imageUrl);
    if (path == null) {
      return CatalogImagePlaceholder(
        key: const Key('catalog-image-unbound'),
        label: fallbackLabel,
        height: height,
        width: width,
        radius: radius,
        icon: icon,
      );
    }
    final requestPath = customerCatalogImageRequestPath(
      path,
      card: preferCardVariant,
    );
    final asyncBytes = ref.watch(coverImageBytesProvider(requestPath));
    final dpr = MediaQuery.devicePixelRatioOf(context);
    final decodeW = mediaDecodePx(width, dpr);
    final decodeH = mediaDecodePx(height, dpr);
    Widget failed() => CatalogImagePlaceholder(
      key: const Key('catalog-image-failed'),
      label: fallbackLabel,
      height: height,
      width: width,
      radius: radius,
      icon: icon,
    );
    // Riverpod 3 can report hasError + isLoading together; prefer error so
    // failed loads are recoverable instead of spinning forever.
    if (asyncBytes.hasError && !asyncBytes.hasValue) {
      return failed();
    }
    if (asyncBytes.isLoading && !asyncBytes.hasValue) {
      return CatalogImagePlaceholder(
        key: const Key('catalog-image-loading'),
        label: fallbackLabel,
        height: height,
        width: width,
        radius: radius,
        icon: icon,
      );
    }
    final bytes = asyncBytes.asData?.value;
    if (bytes == null) {
      return failed();
    }
    final image = Image.memory(
      bytes,
      key: imageKey,
      height: height,
      width: width ?? double.infinity,
      fit: BoxFit.cover,
      gaplessPlayback: true,
      // One decode dimension avoids aspect distortion.
      cacheWidth: decodeW,
      cacheHeight: decodeW == null ? decodeH : null,
      errorBuilder: (_, _, _) => failed(),
    );
    if (radius <= 0) {
      return image;
    }
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: image,
    );
  }
}

class AuthenticatedCoverImage extends ConsumerWidget {
  const AuthenticatedCoverImage({
    super.key,
    required this.coverImageUrl,
    required this.fallbackLabel,
    required this.height,
    this.preferCardVariant = true,
  });

  final String? coverImageUrl;
  final String fallbackLabel;
  final double height;
  final bool preferCardVariant;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return AuthenticatedCatalogImage(
      imageUrl: coverImageUrl,
      fallbackLabel: fallbackLabel,
      height: height,
      imageKey: const Key('authenticated-cover-image'),
      preferCardVariant: preferCardVariant,
    );
  }
}
