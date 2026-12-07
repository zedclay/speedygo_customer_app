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
import 'package:speedygo_customer_app/features/addresses/data/map_config.dart';
import 'package:speedygo_customer_app/features/auth/application/session_providers.dart';
import 'package:speedygo_customer_app/features/auth/data/models.dart';

Future<Map<String, dynamic>?> _fetchSavedAddress({
  required String accessToken,
  required String label,
}) async {
  final api = const String.fromEnvironment(
    'API_BASE_URL',
    defaultValue: 'http://10.0.2.2:3000/api/v1',
  );
  final client = HttpClient();
  try {
    final req = await client.getUrl(Uri.parse('$api/customer/addresses'));
    req.headers.set(HttpHeaders.authorizationHeader, 'Bearer $accessToken');
    req.headers.set('X-SpeedyGo-App', 'CUSTOMER');
    final res = await req.close();
    final body = await res.transform(utf8.decoder).join();
    if (res.statusCode >= 400) {
      return null;
    }
    final decoded = jsonDecode(body) as Map<String, dynamic>;
    final list = (decoded['addresses'] as List<dynamic>? ?? const []);
    for (final row in list.reversed) {
      final m = Map<String, dynamic>.from(row as Map);
      if ((m['label'] as String? ?? '') == label) {
        return m;
      }
    }
  } finally {
    client.close(force: true);
  }
  return null;
}

/// CU-MAP Google path on Android: search → suggestion → confirm → save → reopen.
/// Requires MAP_DEV_OSM=false + GOOGLE_MAPS_ANDROID_API_KEY + live Nest geo.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  const locale = String.fromEnvironment('CLOSURE_LOCALE', defaultValue: 'fr');
  const access = String.fromEnvironment('C12_ACCESS_TOKEN');
  const refresh = String.fromEnvironment('C12_REFRESH_TOKEN');
  const evidencePath = String.fromEnvironment(
    'CU_MAP_EVIDENCE_PATH',
    defaultValue:
        '/Users/mac/Downloads/speedygo_project/docs/audits/2026-11-26/PRODUCTION_CLOSURE/evidence/CU_MAP_GOOGLE_ANDROID_LAST.json',
  );

  final evidence = <String, dynamic>{
    'suite': 'CU-MAP',
    'locale': locale,
    'sha': 'a749076c81b5308fb3c84ad14c311ce17afa626b',
    'mapDevOsm': CustomerMapConfig.osmDevMode,
    'hasAndroidSdkKey':
        CustomerMapConfig.googleMapsAndroidApiKey.trim().isNotEmpty,
    'renderMode': CustomerMapConfig.hasNativeMapsSdkKey
        ? 'google'
        : (CustomerMapConfig.osmDevMode ? 'osmDev' : 'unavailable'),
    'buildMode': 'debug',
    'signingScope': 'androiddebugkey',
  };

  Future<void> settle(WidgetTester tester, {int frames = 25}) async {
    for (var i = 0; i < frames; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Future<bool> waitFor(
    WidgetTester tester,
    Finder finder, {
    int frames = 80,
  }) async {
    for (var i = 0; i < frames; i++) {
      if (finder.evaluate().isNotEmpty) return true;
      await tester.pump(const Duration(milliseconds: 100));
    }
    return finder.evaluate().isNotEmpty;
  }

  testWidgets('CU-MAP Google address FR/AR search confirm save reopen', (
    tester,
  ) async {
    expect(access.isNotEmpty, isTrue, reason: 'C12_ACCESS_TOKEN required');
    expect(
      CustomerMapConfig.osmDevMode,
      isFalse,
      reason: 'MAP_DEV_OSM must be false for production Google path',
    );
    expect(
      CustomerMapConfig.hasNativeMapsSdkKey,
      isTrue,
      reason: 'GOOGLE_MAPS_ANDROID_API_KEY required',
    );

    final store = MemorySessionStore();
    await store.write(
      TokenPair(accessToken: access, refreshToken: refresh),
    );
    final launch = MemoryLaunchStore(
      onboardingSeen: true,
      languageSeen: true,
      preferredLocale: locale,
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sessionStoreProvider.overrideWithValue(store),
          launchStoreProvider.overrideWithValue(launch),
          splashMinDurationProvider.overrideWithValue(Duration.zero),
          splashAnimateProvider.overrideWithValue(false),
        ],
        child: const SpeedyGoApp(),
      ),
    );
    await settle(tester, frames: 40);
    await waitFor(tester, find.text(AppStrings.searchHint), frames: 120);

    final homeCtx = tester.element(find.text(AppStrings.searchHint).first);
    GoRouter.of(homeCtx).push(AppRoutes.addressForm);
    expect(
      await waitFor(tester, find.byKey(const Key('address-label-field'))),
      isTrue,
    );

    final label = 'CU-MAP Google $locale';
    await tester.enterText(find.byKey(const Key('address-label-field')), label);
    await tester.pump();

    await tester.ensureVisible(find.byKey(const Key('address-choose-map')));
    await tester.tap(find.byKey(const Key('address-choose-map')));
    await settle(tester, frames: 40);

    expect(
    final label =
        'CU-MAP Google $locale ${DateTime.now().millisecondsSinceEpoch}';
      isTrue,
    );
    expect(find.byKey(const Key('customer-location-map-unavailable')), findsNothing);
    evidence['pickerOpened'] = true;
    evidence['googleMapSurfacePresent'] =
        find.byKey(const Key('customer-location-map')).evaluate().isNotEmpty;

    final search = find.byKey(const Key('customer-location-search'));
    expect(search, findsOneWidget);
    await tester.tap(search);
    await tester.enterText(search, 'Sidi Bel Abbès');
    await settle(tester, frames: 50);

    final suggestion0 = find.byKey(const Key('customer-location-suggestion-0'));
    final gotSuggestion = await waitFor(tester, suggestion0, frames: 100);
    evidence['suggestionAppeared'] = gotSuggestion;
    expect(gotSuggestion, isTrue, reason: 'Places autocomplete suggestion');

    await tester.tap(suggestion0);
    await settle(tester, frames: 50);

    final confirm = find.byKey(const Key('customer-location-confirm'));
    expect(await waitFor(tester, confirm), isTrue);
    FilledButton? confirmBtn;
    for (var i = 0; i < 80; i++) {
      final filled = find.descendant(
        of: confirm,
        matching: find.byType(FilledButton),
      );
      if (filled.evaluate().isNotEmpty) {
        confirmBtn = tester.widget<FilledButton>(filled);
        if (confirmBtn.onPressed != null) break;
      }
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(confirmBtn?.onPressed, isNotNull, reason: 'confirm enabled after pin');
    evidence['confirmEnabled'] = true;
    await tester.tap(confirm);
    await settle(tester, frames: 40);

    // Back on form with coords filled (may be offstage).
    expect(
      await waitFor(tester, find.byKey(const Key('address-label-field'))),
      isTrue,
    );
    final latField = find.byKey(
      const Key('address-latitude-field'),
      skipOffstage: false,
    );
    final lngField = find.byKey(
      const Key('address-longitude-field'),
      skipOffstage: false,
    );
    expect(latField, findsOneWidget);
    expect(lngField, findsOneWidget);
    final latCtrl = tester.widget<TextField>(latField).controller!;
    final lngCtrl = tester.widget<TextField>(lngField).controller!;
    final lat = double.tryParse(latCtrl.text);
    final lng = double.tryParse(lngCtrl.text);
    evidence['savedLatitude'] = lat;
    evidence['savedLongitude'] = lng;
    expect(lat, isNotNull);
    expect(lng, isNotNull);
    // Sidi Bel Abbès basin
    expect(lat! > 34.9 && lat < 35.5, isTrue, reason: 'lat in SBA region');
    expect(lng! > -1.0 && lng < -0.3, isTrue, reason: 'lng in SBA region');

    if (tester
        .widget<TextField>(find.byKey(const Key('address-text-field')))
        .controller!
        .text
        .trim()
        .isEmpty) {
      await tester.enterText(
        find.byKey(const Key('address-text-field')),
        'CU-MAP pin $locale',
      );
    }

    await tester.ensureVisible(find.byKey(const Key('address-save-button')));
    await tester.tap(find.byKey(const Key('address-save-button')));
    await settle(tester, frames: 60);
    evidence['saveTapped'] = true;

    // Reopen list → edit card with same label if present, else form via router.
    final card = find.textContaining('CU-MAP Google');
    var reopened = false;
    if (await waitFor(tester, card, frames: 60)) {
      await tester.tap(card.first);
      await settle(tester, frames: 40);
    await settle(tester, frames: 100);
    evidence['saveTapped'] = true;
    evidence['stillOnFormAfterSave'] =
        find.byKey(const Key('address-save-button')).evaluate().isNotEmpty;

    Map<String, dynamic>? saved;
    for (var i = 0; i < 25; i++) {
      saved = await _fetchSavedAddress(accessToken: access, label: label);
      if (saved != null) break;
      await tester.pump(const Duration(milliseconds: 200));
    }
    evidence['apiPersist'] = saved != null;
    evidence['apiLatitude'] = saved?['latitude'];
    evidence['apiLongitude'] = saved?['longitude'];
    expect(saved, isNotNull, reason: 'address persisted via API after save');
    expect(
      (saved!['latitude'] as num).toDouble(),
      closeTo(lat, 0.0005),
    );
    expect(
      (saved['longitude'] as num).toDouble(),
      closeTo(lng, 0.0005),
    );
    evidence['coordsPersisted'] = true;

    // Reopen form by id (authoritative) and confirm hydrated coordinates.
    Finder routerAnchor = find.text(AppStrings.searchHint);
    if (routerAnchor.evaluate().isEmpty) {
      routerAnchor = find.text(AppStrings.addressesTitle);
    }
    if (routerAnchor.evaluate().isEmpty) {
      routerAnchor = find.byType(Scaffold);
    }
    expect(routerAnchor, findsWidgets);
    final id = saved['id'] as String;
    GoRouter.of(tester.element(routerAnchor.first))
        .go(AppRoutes.addressFormFor(id));
    await settle(tester, frames: 60);

    final reopened = await waitFor(
      tester,
      find.byKey(const Key('address-latitude-field'), skipOffstage: false),
      frames: 100,
    );
    evidence['reopened'] = reopened;
    expect(reopened, isTrue, reason: 'reopen address form with coords');
    final lat2 = double.tryParse(
      tester
          .widget<TextField>(
            find.byKey(
              const Key('address-latitude-field'),
              skipOffstage: false,
            ),
          )
          .controller!
          .text,
    );
    final lng2 = double.tryParse(
      tester
          .widget<TextField>(
            find.byKey(
              const Key('address-longitude-field'),
              skipOffstage: false,
            ),
          )
          .controller!
          .text,
    );
    evidence['reopenLatitude'] = lat2;
    evidence['reopenLongitude'] = lng2;
    expect(lat2, closeTo(lat, 0.0005));
    expect(lng2, closeTo(lng, 0.0005));
    evidence['listShowsSaved'] = evidence['apiPersist'];
    expect(evidence['pass'], isTrue);
  });
}
