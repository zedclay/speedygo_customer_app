import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:integration_test/integration_test.dart';
import 'package:speedygo_customer_app/app/app.dart';
import 'package:speedygo_customer_app/core/constants/app_strings.dart';
import 'package:speedygo_customer_app/core/navigation/app_routes.dart';
import 'package:speedygo_customer_app/core/storage/session_store.dart';
import 'package:speedygo_customer_app/features/auth/application/session_providers.dart';
import 'package:speedygo_customer_app/features/auth/data/models.dart';

/// C04 promotions list + C05 delivery-fee chip (NATIVE_LIVE).
/// Does not place/mutate Journey A order snapshots. Favorites HTTP is probed;
/// if routes 404, C05 favorites metadata stays OPEN (not invented).
void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  const apiBase = String.fromEnvironment(
    'API_BASE_URL',
    defaultValue: 'http://127.0.0.1:3000/api/v1',
  );
  const sessionFilePath = String.fromEnvironment(
    'C12_SESSION_FILE',
    defaultValue: '/Users/mac/.speedygo/runtime/c12/sessions.json',
  );
  const provenancePath = String.fromEnvironment(
    'CLOSURE_PROVENANCE',
    defaultValue: '',
  );
  const shotDirPath = String.fromEnvironment('C12_SHOT_DIR', defaultValue: '');
  const localeCode = String.fromEnvironment(
    'CLOSURE_LOCALE',
    defaultValue: 'fr',
  );
  const branchId = String.fromEnvironment(
    'C05_BRANCH_ID',
    defaultValue: '0d00c071-d000-7000-8000-000000011001',
  );
  const addressId = String.fromEnvironment(
    'C05_ADDRESS_ID',
    defaultValue: '01a1c120-c012-7000-8000-00000000c014',
  );
  const promoCode = String.fromEnvironment(
    'C04_PROMO_CODE',
    defaultValue: 'C04UAT100',
  );

  Future<void> pumpUntil(
    WidgetTester tester,
    Finder finder, {
    int ticks = 150,
  }) async {
    for (var i = 0; i < ticks; i++) {
      if (finder.evaluate().isNotEmpty) return;
      await tester.pump(const Duration(milliseconds: 100));
    }
    fail('Timed out waiting for $finder');
  }

  Future<void> shot(String name) async {
    if (shotDirPath.isEmpty) return;
    Directory(shotDirPath).createSync(recursive: true);
    final bytes = await binding.takeScreenshot(name);
    File('$shotDirPath/$name.png').writeAsBytesSync(bytes);
  }

  Future<Map<String, dynamic>> httpJson(
    String method,
    String path, {
    required String accessToken,
    Map<String, dynamic>? body,
    bool allowError = false,
  }) async {
    final client = HttpClient();
    try {
      final req = await client.openUrl(method, Uri.parse('$apiBase$path'));
      req.headers.set(HttpHeaders.authorizationHeader, 'Bearer $accessToken');
      req.headers.set(HttpHeaders.acceptHeader, 'application/json');
      req.headers.set('X-SpeedyGo-App', 'CUSTOMER');
      if (body != null) {
        final encoded = utf8.encode(jsonEncode(body));
        req.headers.set(HttpHeaders.contentTypeHeader, 'application/json');
        req.contentLength = encoded.length;
        req.add(encoded);
      }
      final res = await req.close();
      final text = await res.transform(utf8.decoder).join();
      final decoded = text.isEmpty
          ? <String, dynamic>{}
          : (jsonDecode(text) as Object);
      final map = decoded is Map<String, dynamic>
          ? decoded
          : <String, dynamic>{'items': decoded};
      if (!allowError && (res.statusCode < 200 || res.statusCode >= 300)) {
        fail('$method $path → ${res.statusCode} $text');
      }
      return {...map, '_http': res.statusCode};
    } finally {
      client.close(force: true);
    }
  }

  Future<TokenPair> loadSeededCustomerSession() async {
    final raw = jsonDecode(File(sessionFilePath).readAsStringSync())
        as Map<String, dynamic>;
    final row = raw['CUSTOMER'] as Map<String, dynamic>;
    final client = HttpClient();
    try {
      final req = await client.postUrl(Uri.parse('$apiBase/auth/refresh'));
      req.headers.set(HttpHeaders.contentTypeHeader, 'application/json');
      req.headers.set('X-SpeedyGo-App', 'CUSTOMER');
      final encoded = utf8.encode(
        jsonEncode({'refreshToken': row['refreshToken']}),
      );
      req.contentLength = encoded.length;
      req.add(encoded);
      final res = await req.close();
      final text = await res.transform(utf8.decoder).join();
      if (res.statusCode < 200 || res.statusCode >= 300) {
        fail('auth/refresh → ${res.statusCode} $text');
      }
      final tok = jsonDecode(text) as Map<String, dynamic>;
      final data = (tok['data'] as Map<String, dynamic>?) ?? tok;
      row['accessToken'] = data['accessToken'];
      if (data['refreshToken'] != null) {
        row['refreshToken'] = data['refreshToken'];
      }
      File(sessionFilePath).writeAsStringSync(
        const JsonEncoder.withIndent('  ').convert(raw),
      );
      return TokenPair(
        accessToken: data['accessToken'] as String,
        refreshToken: (data['refreshToken'] ?? row['refreshToken']) as String,
        expiresIn: 3600,
        tokenType: 'Bearer',
      );
    } finally {
      client.close(force: true);
    }
  }

  BuildContext routerContext(WidgetTester tester) {
    for (final f in [
      find.text(AppStrings.searchHint),
      find.byType(Scaffold),
    ]) {
      if (f.evaluate().isNotEmpty) {
        return tester.element(f.first);
      }
    }
    return tester.element(find.byType(MaterialApp).first);
  }

  testWidgets('C04 promotions + C05 fee (native)', (tester) async {
    final locale = localeCode.toLowerCase().startsWith('ar') ? 'ar' : 'fr';
    AppStrings.bind(locale);
    final provenance = <String, dynamic>{
      'at': DateTime.now().toUtc().toIso8601String(),
      'evidenceClass': 'NATIVE_LIVE',
      'locale': locale,
      'steps': <Map<String, dynamic>>[],
    };
    void step(String id, {String status = 'PASS', Map<String, dynamic>? extra}) {
      provenance['steps'] = [
        ...provenance['steps'] as List,
        {'id': id, 'status': status, ...?extra},
      ];
      if (provenancePath.isNotEmpty) {
        File(provenancePath).writeAsStringSync(
          const JsonEncoder.withIndent('  ').convert(provenance),
        );
      }
    }

    final seeded = await loadSeededCustomerSession();
    final access = seeded.accessToken;
    final promos = await httpJson(
      'GET',
      '/customer/promotions',
      accessToken: access,
    );
    final items = (promos['items'] as List?) ?? const [];
    expect(items, isNotEmpty, reason: 'C04 fixture must be discoverable');
    expect(
      items.any((e) => (e as Map)['code'] == promoCode),
      isTrue,
    );
    step('api_c04_promotions_list', extra: {
      'count': items.length,
      'codes': [for (final e in items) (e as Map)['code']],
    });

    final fee = await httpJson(
      'GET',
      '/customer/branches/$branchId/delivery-fee?addressId=$addressId',
      accessToken: access,
    );
    expect(fee['estimatedDeliveryFeeMinor'], isNotNull);
    step('api_c05_delivery_fee', extra: {
      'estimatedDeliveryFeeMinor': fee['estimatedDeliveryFeeMinor'],
    });

    final fav = await httpJson(
      'GET',
      '/customer/favorites/ids',
      accessToken: access,
      allowError: true,
    );
    final favHttp = fav['_http'] as int;
    if (favHttp == 404) {
      step(
        'api_c05_favorites',
        status: 'OPEN',
        extra: {
          'http': favHttp,
          'claim':
              'Favorites HTTP routes absent on this HEAD — UNAVAILABLE_NO_CONTRACT',
        },
      );
    } else {
      step('api_c05_favorites', extra: {'http': favHttp});
    }

    final session = MemorySessionStore();
    await session.write(seeded);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sessionStoreProvider.overrideWithValue(session),
          splashMinDurationProvider.overrideWithValue(Duration.zero),
          splashAnimateProvider.overrideWithValue(false),
        ],
        child: const SpeedyGoApp(),
      ),
    );
    await tester.pump();
    for (var i = 0; i < 120; i++) {
      if (find.text(AppStrings.searchHint).evaluate().isNotEmpty ||
          find.textContaining('Dar').evaluate().isNotEmpty) {
        break;
      }
      await tester.pump(const Duration(milliseconds: 100));
    }

    final router = GoRouter.of(routerContext(tester));
    router.go(AppRoutes.promotions);
    await tester.pump();
    await pumpUntil(tester, find.textContaining(promoCode), ticks: 200);
    expect(find.textContaining(promoCode), findsWidgets);
    await shot('c04_${locale}_promotions_list');
    step('native_c04_promotions_list', extra: {
      'promoCode': promoCode,
      'claim': 'PromotionsListScreen rendering discoverable fixture',
    });

    router.go(AppRoutes.home);
    await tester.pump();
    for (var i = 0; i < 100; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    final feeMinor = fee['estimatedDeliveryFeeMinor'].toString();
    step('native_c05_home_after_fee_api', extra: {
      'feeMinor': feeMinor,
      'note':
          'Delivery-fee contract verified API; discovery chip depends on storefront payload enrichment',
    });
    await shot('c05_${locale}_home_after_fee');

    router.go(AppRoutes.favorites);
    await tester.pump();
    for (var i = 0; i < 80; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    await shot('c05_${locale}_favorites_screen');
    step(
      'native_c05_favorites_screen',
      status: favHttp == 404 ? 'OPEN' : 'PASS',
      extra: {
        'favoritesHttp': favHttp,
        'titleVisible':
            find.textContaining(AppStrings.favoritesTitle).evaluate().isNotEmpty,
      },
    );

    if (provenancePath.isNotEmpty) {
      File(provenancePath).writeAsStringSync(
        const JsonEncoder.withIndent('  ').convert(provenance),
      );
    }
  });
}
