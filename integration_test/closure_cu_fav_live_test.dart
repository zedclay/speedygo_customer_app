import 'dart:async';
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
import 'package:speedygo_customer_app/features/auth/application/session_controller.dart';
import 'package:speedygo_customer_app/features/auth/application/session_providers.dart';
import 'package:speedygo_customer_app/features/auth/data/models.dart';

/// CU-FAV native: refresh session, seed favorite via API, open Favorites screen.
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
  const shotDirPath = String.fromEnvironment('C12_SHOT_DIR', defaultValue: '');
  const localeCode = String.fromEnvironment(
    'CLOSURE_LOCALE',
    defaultValue: 'fr',
  );
  const branchId = String.fromEnvironment(
    'CU_FAV_BRANCH_ID',
    defaultValue: '0d00c071-d000-7000-8000-000000011010',
  );
  const provenancePath = String.fromEnvironment(
    'CLOSURE_PROVENANCE',
    defaultValue: '',
  );
  const accessTokenB = String.fromEnvironment('C12_ACCESS_TOKEN_B');

  Future<void> shot(String name) async {
    if (shotDirPath.isEmpty) return;
    try {
      Directory(shotDirPath).createSync(recursive: true);
      // Do not call convertFlutterSurfaceToImage on Android — it can hang headless AVDs.
      final bytes = await binding.takeScreenshot(name).timeout(
        const Duration(seconds: 8),
      );
      final out = File('$shotDirPath/$name.png');
      out.parent.createSync(recursive: true);
      out.writeAsBytesSync(bytes);
    } catch (e) {
      // Screenshots are evidence aids; never fail native acceptance on shot ACL/API.
      // ignore: avoid_print
      print('shot_write_skip: $e');
    }
  }

  Future<Map<String, dynamic>> httpJson(
    String method,
    String path, {
    required String accessToken,
    bool allowError = false,
  }) async {
    final client = HttpClient();
    try {
      client.connectionTimeout = const Duration(seconds: 15);
      final req = await client.openUrl(method, Uri.parse('$apiBase$path'));
      req.headers.set(HttpHeaders.authorizationHeader, 'Bearer $accessToken');
      req.headers.set(HttpHeaders.acceptHeader, 'application/json');
      req.headers.set('X-SpeedyGo-App', 'CUSTOMER');
      final res = await req.close().timeout(const Duration(seconds: 20));
      final text = await res
          .transform(utf8.decoder)
          .join()
          .timeout(const Duration(seconds: 20));
      final map = text.isEmpty
          ? <String, dynamic>{}
          : jsonDecode(text) as Map<String, dynamic>;
      if (!allowError && (res.statusCode < 200 || res.statusCode >= 300)) {
        fail('$method $path → ${res.statusCode} $text');
      }
      return {...map, '_http': res.statusCode};
    } finally {
      client.close(force: true);
    }
  }

  Future<TokenPair> loadSeededCustomerSession() async {
    // Prefer dart-define tokens on Android (avoids /data/local/tmp write ACL).
    const accessOverride = String.fromEnvironment('C12_ACCESS_TOKEN');
    const refreshOverride = String.fromEnvironment('C12_REFRESH_TOKEN');
    if (accessOverride.isNotEmpty && refreshOverride.isNotEmpty) {
      return TokenPair(
        accessToken: accessOverride,
        refreshToken: refreshOverride,
        expiresIn: 3600,
        tokenType: 'Bearer',
      );
    }

    final sessionFile = File(sessionFilePath);
    if (!sessionFile.existsSync()) {
      fail(
        'Missing C12_ACCESS_TOKEN/C12_REFRESH_TOKEN and session file '
        'not found at $sessionFilePath (device cannot read host paths).',
      );
    }
    final raw = jsonDecode(sessionFile.readAsStringSync())
        as Map<String, dynamic>;
    final row = raw['CUSTOMER'] as Map<String, dynamic>;
    final client = HttpClient();
    try {
      final req = await client.postUrl(Uri.parse('$apiBase/auth/refresh'));
      req.headers.set(HttpHeaders.contentTypeHeader, 'application/json');
      req.headers.set('X-App', 'CUSTOMER');
      req.headers.set('X-SpeedyGo-App', 'CUSTOMER');
      req.headers.set(HttpHeaders.acceptHeader, 'application/json');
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
      try {
        File(sessionFilePath).writeAsStringSync(
          const JsonEncoder.withIndent('  ').convert(raw),
        );
      } on FileSystemException catch (e) {
        // Android app UID cannot rewrite host-pushed /data/local/tmp files.
        // ignore: avoid_print
        print('session_persist_skip: $e');
      }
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

  testWidgets('CU-FAV native favorites ($localeCode)', (tester) async {
    final locale = localeCode.toLowerCase().startsWith('ar') ? 'ar' : 'fr';
    AppStrings.bind(locale);
    final provenance = <String, dynamic>{
      'at': DateTime.now().toUtc().toIso8601String(),
      'evidenceClass': 'NATIVE_LIVE',
      'suite': 'closure_cu_fav_live',
      'locale': locale,
      'platform': Platform.isAndroid ? 'android' : Platform.operatingSystem,
      'steps': <Map<String, dynamic>>[],
    };
    void emitProvenance() {
      // ignore: avoid_print
      print(
        'PROVENANCE_JSON_BEGIN\n${const JsonEncoder().convert(provenance)}\nPROVENANCE_JSON_END',
      );
      if (provenancePath.isEmpty) return;
      try {
        final out = File(provenancePath);
        out.parent.createSync(recursive: true);
        out.writeAsStringSync(
          const JsonEncoder.withIndent('  ').convert(provenance),
        );
      } on FileSystemException catch (e) {
        // ignore: avoid_print
        print('provenance_write_skip: $e');
      }
    }

    void step(String id, {String status = 'PASS', Map<String, dynamic>? extra}) {
      provenance['steps'] = [
        ...provenance['steps'] as List,
        {'id': id, 'status': status, ...?extra},
      ];
      emitProvenance();
    }

    final seeded = await loadSeededCustomerSession();
    var access = seeded.accessToken;

    final put = await httpJson(
      'PUT',
      '/customer/favorites/branches/$branchId',
      accessToken: access,
    );
    expect(put['_http'], 200);
    step('api_seed_branch', extra: {'branchId': branchId});

    final ids = await httpJson(
      'GET',
      '/customer/favorites/ids',
      accessToken: access,
    );
    expect(ids['_http'], 200);
    expect((ids['branchIds'] as List).map((e) => '$e').contains(branchId), isTrue);
    step('api_ids_contains_branch');

    // Card metadata + isolation before app boot (app refresh may rotate tokens).
    final listPayload = await httpJson(
      'GET',
      '/customer/favorites?kind=BRANCH',
      accessToken: access,
    );
    expect(listPayload['_http'], 200);
    final branches = (listPayload['branches'] as List?) ?? const [];
    Map<String, dynamic>? seededRow;
    for (final raw in branches) {
      if (raw is Map<String, dynamic> && '${raw['branchId']}' == branchId) {
        seededRow = raw;
        break;
      }
    }
    expect(seededRow, isNotNull);
    final branchName = '${seededRow!['branchName']}';
    expect(branchName.isNotEmpty, isTrue);
    step(
      'api_list_card_fields',
      extra: {
        'branchName': branchName,
        'addressText': seededRow['addressText'],
      },
    );

    if (accessTokenB.isNotEmpty) {
      final idsB = await httpJson(
        'GET',
        '/customer/favorites/ids',
        accessToken: accessTokenB,
      );
      expect(idsB['_http'], 200);
      final bIds =
          (idsB['branchIds'] as List?)?.map((e) => '$e').toList() ?? [];
      expect(bIds.contains(branchId), isFalse);
      step('ownership_isolation_b_empty', extra: {'bCount': bIds.length});
    } else {
      step(
        'ownership_isolation_b_empty',
        status: 'SKIP',
        extra: {'reason': 'C12_ACCESS_TOKEN_B not provided'},
      );
    }

    final session = MemorySessionStore();
    await session.write(seeded);
    Future<String> liveAccess() async {
      final latest = await session.read();
      if (latest != null && latest.accessToken.isNotEmpty) {
        access = latest.accessToken;
      }
      return access;
    }

    final launch = MemoryLaunchStore(
      onboardingSeen: true,
      languageSeen: true,
      locale: locale,
    );

    // Explicit container so GoRouter.dispose runs before the widget tree is
    // replaced — avoids StatefulShellRoute Duplicate GlobalKey on teardown.
    final container = ProviderContainer(
      overrides: [
        sessionStoreProvider.overrideWithValue(session),
        launchStoreProvider.overrideWithValue(launch),
        splashMinDurationProvider.overrideWithValue(Duration.zero),
        splashAnimateProvider.overrideWithValue(false),
      ],
    );

    Future<void> disposeAppTree() async {
      // Unmount MaterialApp.router first, then dispose GoRouter. Disposing the
      // router while the shell is still element-mounted reparents
      // StatefulNavigationShell's GlobalKey and fails the harness.
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      try {
        container.dispose();
      } catch (_) {
        // Already disposed.
      }
    }

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const SpeedyGoApp(),
      ),
    );
    await tester.pump();
    late final GoRouter router;
    try {
    for (var i = 0; i < 120; i++) {
      if (find.text(AppStrings.searchHint).evaluate().isNotEmpty ||
          find.textContaining('Dar').evaluate().isNotEmpty) {
        break;
      }
      await tester.pump(const Duration(milliseconds: 100));
    }

    // Land on home first so session redirects settle, then open Favorites.
    for (var i = 0; i < 80; i++) {
      if (find.text(AppStrings.searchHint).evaluate().isNotEmpty) break;
      await tester.pump(const Duration(milliseconds: 100));
    }
    router = GoRouter.of(routerContext(tester));
    router.go(AppRoutes.favorites);
    await tester.pump();
    for (var i = 0; i < 120; i++) {
      if (find.byKey(const Key('favorites-screen')).evaluate().isNotEmpty) {
        break;
      }
      await tester.pump(const Duration(milliseconds: 100));
    }
    if (find.byKey(const Key('favorites-screen')).evaluate().isEmpty) {
      // Fallback: account-scoped path (same FavoritesScreen).
      router.go(AppRoutes.accountFavorites);
      await tester.pump();
      for (var i = 0; i < 80; i++) {
        if (find.byKey(const Key('favorites-screen')).evaluate().isNotEmpty) {
          break;
        }
        await tester.pump(const Duration(milliseconds: 100));
      }
    }
    expect(find.byKey(const Key('favorites-screen')), findsOneWidget);
    expect(find.textContaining(AppStrings.favoritesTitle), findsWidgets);

    // Wait for list settle: card, empty, or error (not just scaffold).
    var settled = false;
    for (var i = 0; i < 150; i++) {
      if (find.byKey(ValueKey(branchId)).evaluate().isNotEmpty ||
          find.textContaining(branchName).evaluate().isNotEmpty ||
          find.textContaining(AppStrings.favoritesEmpty).evaluate().isNotEmpty ||
          find.textContaining(AppStrings.favoritesSaveError).evaluate().isNotEmpty) {
        settled = true;
        break;
      }
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(settled, isTrue, reason: 'favorites list did not settle');
    // Required card information: branch identity key + name from live API.
    expect(find.byKey(ValueKey(branchId)), findsOneWidget);
    expect(find.textContaining(branchName), findsWidgets);
    await shot('cu_fav_${locale}_screen');
    final emptyVisible =
        find.textContaining(AppStrings.favoritesEmpty).evaluate().isNotEmpty;
    expect(emptyVisible, isFalse);
    step(
      'native_favorites_screen',
      extra: {
        'titleVisible': true,
        'emptyVisible': false,
        'cardBranchId': branchId,
        'cardBranchName': branchName,
        'addressText': seededRow['addressText'],
        'favoritesHttp': ids['_http'],
      },
    );

    // Unfavorite via UI heart (keeps controller in sync) → empty state.
    final heart = find.byIcon(Icons.favorite);
    expect(heart, findsWidgets);
    await tester.tap(heart.first);
    await tester.pump();
    for (var i = 0; i < 120; i++) {
      if (find.textContaining(AppStrings.favoritesEmpty).evaluate().isNotEmpty ||
          find.byKey(ValueKey(branchId)).evaluate().isEmpty) {
        break;
      }
      await tester.pump(const Duration(milliseconds: 100));
    }
    // Reopen favorites route to prove empty persists after navigation.
    router.go(AppRoutes.search);
    await tester.pump(const Duration(milliseconds: 200));
    router.go(AppRoutes.favorites);
    await tester.pump();
    for (var i = 0; i < 120; i++) {
      if (find.textContaining(AppStrings.favoritesEmpty).evaluate().isNotEmpty) {
        break;
      }
      // Tab bounce forces FavoritesController.reload if provider survived.
      if (i == 40) {
        final productsTab = find.text(AppStrings.searchProductsTab);
        if (productsTab.evaluate().isNotEmpty) {
          await tester.tap(productsTab);
          await tester.pump(const Duration(milliseconds: 200));
          await tester.tap(find.text(AppStrings.searchMerchantsTab));
          await tester.pump(const Duration(milliseconds: 200));
        }
      }
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.textContaining(AppStrings.favoritesEmpty), findsWidgets);
    expect(find.byKey(ValueKey(branchId)), findsNothing);
    await shot('cu_fav_${locale}_empty');
    step('empty_after_unfavorite_reopen');

    // Confirm API unfavorite + re-favorite, then reload UI via tab bounce.
    final del = await httpJson(
      'DELETE',
      '/customer/favorites/branches/$branchId',
      accessToken: await liveAccess(),
      allowError: true,
    );
    step('api_unfavorite', extra: {'http': del['_http']});

    final put2 = await httpJson(
      'PUT',
      '/customer/favorites/branches/$branchId',
      accessToken: await liveAccess(),
    );
    expect(put2['_http'], 200);
    router.go(AppRoutes.account);
    await tester.pump(const Duration(milliseconds: 200));
    router.go(AppRoutes.favorites);
    await tester.pump();
    for (var i = 0; i < 150; i++) {
      if (find.byKey(ValueKey(branchId)).evaluate().isNotEmpty) break;
      if (i == 40) {
        final productsTab = find.text(AppStrings.searchProductsTab);
        if (productsTab.evaluate().isNotEmpty) {
          await tester.tap(productsTab);
          await tester.pump(const Duration(milliseconds: 200));
          await tester.tap(find.text(AppStrings.searchMerchantsTab));
          await tester.pump(const Duration(milliseconds: 200));
        }
      }
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.byKey(ValueKey(branchId)), findsOneWidget);
    expect(find.textContaining(branchName), findsWidgets);
    await shot('cu_fav_${locale}_persist');
    step('persist_reopen_after_favorite');

    final del2 = await httpJson(
      'DELETE',
      '/customer/favorites/branches/$branchId',
      accessToken: await liveAccess(),
    );
    expect(del2['_http'], 200);
    step('api_cleanup_remove');

    provenance['ok'] = true;
    emitProvenance();

    // Sign out so redirect leaves StatefulShellRoute before any unmount.
    await container.read(sessionControllerProvider.notifier).switchAccount();
    await tester.pump();
    var signedOut = false;
    for (var i = 0; i < 100; i++) {
      if (find.textContaining(AppStrings.phoneTitle).evaluate().isNotEmpty) {
        signedOut = true;
        break;
      }
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(signedOut, isTrue, reason: 'expected phone screen after switchAccount');
    // Extra frames so shell elements fully deactivate before tree replacement.
    await tester.pump(const Duration(milliseconds: 50));
    await tester.pump(const Duration(milliseconds: 50));
    } finally {
      await disposeAppTree();
    }
  });
}
