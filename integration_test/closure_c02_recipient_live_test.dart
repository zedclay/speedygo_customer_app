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

/// C02 — edit recipient on existing address, save, reopen, relaunch (NATIVE_LIVE).
///
/// Uses production [AddressFormScreen] keys only. Recipient fields live below the
/// fold in a lazy [ListView], so they are absent from the element tree until the
/// form scrollable brings them into cache — scrolling the correct container is
/// required (not a fake form).
void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  const apiBase = String.fromEnvironment(
    'API_BASE_URL',
    defaultValue: 'http://127.0.0.1:3000/api/v1',
  );
  const sessionFilePath = String.fromEnvironment(
    'C12_SESSION_FILE',
    defaultValue: '',
  );
  const addressId = String.fromEnvironment(
    'C02_ADDRESS_ID',
    defaultValue: '01a1c120-c012-7000-8000-00000000c014',
  );
  const provenancePath = String.fromEnvironment(
    'C02_PROVENANCE',
    defaultValue: '',
  );
  const shotDirPath = String.fromEnvironment(
    'C12_SHOT_DIR',
    defaultValue: '',
  );
  const localeCode = String.fromEnvironment(
    'CLOSURE_LOCALE',
    defaultValue: 'fr',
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
    final dir = Directory(shotDirPath)..createSync(recursive: true);
    final bytes = await binding.takeScreenshot(name);
    File('${dir.path}/$name.png').writeAsBytesSync(bytes);
  }

  Finder formScrollable() {
    final keyed = find.descendant(
      of: find.byKey(const Key('address-form-scroll')),
      matching: find.byType(Scrollable),
    );
    if (keyed.evaluate().isNotEmpty) return keyed.first;
    fail(
      'address-form-scroll Scrollable missing — wrong route or form not loaded',
    );
  }

  Future<void> dismissKeyboard(WidgetTester tester) async {
    // IntegrationTest binding may not register TestTextInput — unfocus only.
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pumpAndSettle(const Duration(milliseconds: 300));
  }

  /// Bring lazy ListView recipient fields into the element tree + viewport.
  Future<void> scrollRecipientIntoView(WidgetTester tester) async {
    final nameKey = find.byKey(const Key('address-recipient-name-field'));
    final phoneKey = find.byKey(const Key('address-recipient-phone-field'));
    final scrollable = formScrollable();

    // Bounded scrollUntilVisible — builds lazy children as offset advances.
    try {
      await tester.scrollUntilVisible(
        nameKey,
        240,
        scrollable: scrollable,
        maxScrolls: 40,
      );
    } catch (e) {
      await shot('c02_recipient_scroll_fail');
      final diagnostics = <String, dynamic>{
        'formScroll': find.byKey(const Key('address-form-scroll'))
            .evaluate()
            .length,
        'labelField': find.byKey(const Key('address-label-field'))
            .evaluate()
            .length,
        'recipientNameInTree': nameKey.evaluate().length,
        'recipientPhoneInTree': phoneKey.evaluate().length,
        'saveButton': find.byKey(const Key('address-save-button'))
            .evaluate()
            .length,
        'addressFormScreen': find.byType(Scrollable).evaluate().length,
        'error': e.toString(),
      };
      fail(
        'Recipient name unreachable after bounded form scroll. '
        'Classify: ${jsonEncode(diagnostics)}',
      );
    }
    await tester.pump(const Duration(milliseconds: 150));
    // Lazy ListView may drop children on rebuild — re-check and nudge once.
    if (nameKey.evaluate().isEmpty) {
      await tester.scrollUntilVisible(
        nameKey,
        240,
        scrollable: formScrollable(),
        maxScrolls: 40,
      );
      await tester.pump(const Duration(milliseconds: 150));
    }
    expect(
      nameKey,
      findsWidgets,
      reason: 'recipient name still absent after scroll (lazy ListView?)',
    );
    expect(phoneKey, findsWidgets);
    await tester.pump(const Duration(milliseconds: 100));
  }

  BuildContext routerContext(WidgetTester tester) {
    final candidates = [
      find.byKey(Key('edit-address-$addressId')),
      find.byKey(const Key('address-form-scroll')),
      find.byKey(const Key('address-label-field')),
      find.byKey(const Key('address-save-button')),
      find.text(AppStrings.searchHint),
    ];
    for (final f in candidates) {
      if (f.evaluate().isNotEmpty) {
        return tester.element(f.first);
      }
    }
    fail('No GoRouter context candidate found');
  }

  Finder formField(Key key) {
    final scroll = find.byKey(const Key('address-form-scroll'));
    // Prefer the topmost form when prior routes left another form in the tree.
    if (scroll.evaluate().isNotEmpty) {
      final scoped = find.descendant(
        of: scroll.last,
        matching: find.byKey(key),
      );
      if (scoped.evaluate().isNotEmpty) return scoped;
    }
    return find.byKey(key);
  }

  Future<void> setField(WidgetTester tester, Key key, String value) async {
    if (formField(key).evaluate().isEmpty) {
      await scrollRecipientIntoView(tester);
    }
    final finder = formField(key);
    expect(finder, findsWidgets);
    final target = finder.last;
    // Write the live TextEditingController bound to the on-screen field, then
    // pump so _save() reads the updated text. Avoid enterText when the sticky
    // footer / keyboard may steal hits.
    final field = tester.widget<TextField>(target);
    expect(field.controller, isNotNull);
    field.controller!
      ..text = value
      ..selection = TextSelection.collapsed(offset: value.length);
    await tester.pump();
    expect(field.controller?.text, value);
  }

  String sessionPath() {
    final home = Platform.environment['HOME'] ?? '';
    return sessionFilePath.isNotEmpty
        ? sessionFilePath
        : '$home/.speedygo/runtime/c12/sessions.json';
  }

  Future<TokenPair?> loadSeededCustomerSession() async {
    final file = File(sessionPath());
    if (!file.existsSync()) return null;
    final raw = jsonDecode(file.readAsStringSync());
    if (raw is! Map) return null;
    final customer = raw['CUSTOMER'];
    if (customer is! Map) return null;
    var access = customer['accessToken']?.toString();
    var refresh = customer['refreshToken']?.toString();
    if (refresh == null || refresh.isEmpty) return null;

    // Always refresh so API asserts and the in-app session share a live token.
    final client = HttpClient();
    try {
      final req = await client.postUrl(Uri.parse('$apiBase/auth/refresh'));
      req.headers.set(HttpHeaders.contentTypeHeader, 'application/json');
      final bytes = utf8.encode(jsonEncode({'refreshToken': refresh}));
      req.contentLength = bytes.length;
      req.add(bytes);
      final res = await req.close();
      final text = await res.transform(utf8.decoder).join();
      if (res.statusCode < 200 || res.statusCode >= 300) {
        fail('auth/refresh → ${res.statusCode} $text');
      }
      final body = jsonDecode(text);
      final tok = body is Map && body['data'] is Map
          ? body['data'] as Map
          : body as Map;
      access = tok['accessToken']?.toString();
      refresh = tok['refreshToken']?.toString() ?? refresh;
      customer['accessToken'] = access;
      customer['refreshToken'] = refresh;
      file.writeAsStringSync(const JsonEncoder.withIndent('  ').convert(raw));
    } finally {
      client.close(force: true);
    }

    if (access == null || access.isEmpty) return null;
    return TokenPair(
      accessToken: access,
      refreshToken: refresh!,
      expiresIn: 3600,
      tokenType: 'Bearer',
    );
  }

  Future<Map<String, dynamic>> httpJson(
    String method,
    String path, {
    required String accessToken,
    Map<String, dynamic>? body,
  }) async {
    final client = HttpClient();
    try {
      final req = await client.openUrl(
        method,
        Uri.parse('$apiBase$path'),
      );
      req.headers.set(HttpHeaders.authorizationHeader, 'Bearer $accessToken');
      req.headers.set(HttpHeaders.acceptHeader, 'application/json');
      if (body != null) {
        final encoded = utf8.encode(jsonEncode(body));
        req.headers.set(HttpHeaders.contentTypeHeader, 'application/json');
        req.contentLength = encoded.length;
        req.add(encoded);
      }
      final res = await req.close();
      final text = await res.transform(utf8.decoder).join();
      if (res.statusCode < 200 || res.statusCode >= 300) {
        fail('$method $path → ${res.statusCode} $text');
      }
      if (text.isEmpty) return <String, dynamic>{};
      final decoded = jsonDecode(text);
      if (decoded is List) return {'items': decoded};
      if (decoded is Map<String, dynamic>) {
        final data = decoded['data'];
        if (data is Map<String, dynamic>) return data;
        if (data is List) return {'items': data};
        return decoded;
      }
      fail('Unexpected $method $path body');
    } finally {
      client.close(force: true);
    }
  }

  Future<Map<String, dynamic>> apiGet(
    String path,
    String accessToken,
  ) =>
      httpJson('GET', path, accessToken: accessToken);

  Future<Map<String, dynamic>?> fetchAddress(
    String accessToken,
  ) async {
    final body = await httpJson(
      'GET',
      '/customer/addresses',
      accessToken: accessToken,
    );
    dynamic items = body['items'] ?? body['addresses'] ?? body['data'];
    if (items is Map) {
      items = items['items'] ?? items['addresses'];
    }
    // Some envelopes return a bare list under a top-level decode path.
    if (items == null && body.length == 1 && body.values.first is List) {
      items = body.values.first;
    }
    if (items is! List) {
      // Fall back: GET may unwrap to {items:[...]} already handled; else fail.
      fail('addresses list missing: ${body.keys}');
    }
    for (final row in items) {
      if (row is Map && row['id']?.toString() == addressId) {
        return Map<String, dynamic>.from(row);
      }
    }
    return null;
  }

  Future<void> openAddressList(WidgetTester tester) async {
    final edit = find.byKey(Key('edit-address-$addressId'));
    if (edit.evaluate().isEmpty) {
      GoRouter.of(routerContext(tester)).go(AppRoutes.accountAddresses);
      await tester.pump();
      for (var i = 0; i < 40; i++) {
        await tester.pump(const Duration(milliseconds: 100));
        if (edit.evaluate().isNotEmpty) break;
      }
    }
    await pumpUntil(tester, edit, ticks: 120);
  }

  Future<void> pumpApp(
    WidgetTester tester,
    MemorySessionStore store,
    String locale,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sessionStoreProvider.overrideWithValue(store),
          launchStoreProvider.overrideWithValue(
            MemoryLaunchStore(
              onboardingSeen: true,
              languageSeen: true,
              locale: locale,
            ),
          ),
          splashMinDurationProvider.overrideWithValue(Duration.zero),
          splashAnimateProvider.overrideWithValue(false),
        ],
        child: const SpeedyGoApp(),
      ),
    );
    await tester.pump();
    AppStrings.bind(locale);
    for (var i = 0; i < 120; i++) {
      AppStrings.bind(locale);
      if (find.text(AppStrings.searchHint).evaluate().isNotEmpty) break;
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.text(AppStrings.searchHint), findsWidgets);
  }

  testWidgets('C02 recipient edit save reopen relaunch', (tester) async {
    final locale = localeCode == 'ar' ? 'ar' : 'fr';
    AppStrings.bind(locale);
    final stamp = DateTime.now().millisecondsSinceEpoch % 100000;
    final name = 'C02 Native $stamp';
    final phone = '+2135558${stamp.toString().padLeft(5, '0')}';
    final priorName = 'C02 Prior Keep $stamp';
    final provenance = <String, dynamic>{
      'at': DateTime.now().toUtc().toIso8601String(),
      'evidenceClass': 'NATIVE_LIVE',
      'locale': locale,
      'apiBaseUrl': apiBase,
      'addressId': addressId,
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
    expect(seeded, isNotNull);
    final accessToken = seeded!.accessToken;

    // Baseline: auth identity + prior recipient (for cancel check).
    final meBefore = await apiGet('/auth/me', accessToken);
    final accountBefore = meBefore['account'];
    final authPhoneBefore = accountBefore is Map
        ? accountBefore['phone']?.toString()
        : meBefore['phone']?.toString();
    final authAccountIdBefore = accountBefore is Map
        ? accountBefore['id']?.toString()
        : null;
    expect(authPhoneBefore, isNotNull);
    step('auth_baseline', extra: {
      'phone': authPhoneBefore,
      'accountId': authAccountIdBefore,
    });

    // Seed a known prior recipient via API so cancel can prove preservation.
    await httpJson(
      'PATCH',
      '/customer/addresses/$addressId',
      accessToken: accessToken,
      body: {
        'recipientName': priorName,
        'recipientPhone': '+213555700001',
      },
    );
    step('api_seed_prior_recipient', extra: {'recipientName': priorName});

    final store = MemorySessionStore();
    await store.write(seeded);
    await pumpApp(tester, store, locale);
    step('home');

    // Open production address list → edit (stable keys).
    GoRouter.of(routerContext(tester)).push(AppRoutes.accountAddresses);
    await tester.pump();
    await pumpUntil(
      tester,
      find.byKey(Key('edit-address-$addressId')),
      ticks: 120,
    );
    step('address_list');
    await tester.tap(find.byKey(Key('edit-address-$addressId')));
    await tester.pump(const Duration(milliseconds: 400));
    await pumpUntil(
      tester,
      find.byKey(const Key('address-form-scroll')),
      ticks: 120,
    );
    await pumpUntil(
      tester,
      find.byKey(const Key('address-label-field')),
      ticks: 80,
    );
    expect(find.byKey(const Key('address-save-button')), findsOneWidget);
    step('form_opened', extra: {
      'routeHint': 'address-form-scroll + address-label-field present',
    });
    await shot('c02_${locale}_form_opened');

    // Cancel path: change fields, pop without save → prior API values remain.
    await scrollRecipientIntoView(tester);
    await setField(
      tester,
      const Key('address-recipient-name-field'),
      'C02 CANCEL SHOULD NOT SAVE',
    );
    await setField(
      tester,
      const Key('address-recipient-phone-field'),
      '+213555709999',
    );
    await dismissKeyboard(tester);
    await shot('c02_${locale}_before_cancel');
    final back = find.byTooltip(AppStrings.back);
    expect(back, findsWidgets);
    await tester.tap(back.first);
    await tester.pump(const Duration(milliseconds: 500));
    for (var i = 0; i < 30; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    final afterCancel = await fetchAddress(accessToken);
    expect(afterCancel?['recipientName'], priorName);
    expect(afterCancel?['recipientPhone'], '+213555700001');
    step('cancel_preserves_prior');

    // Fresh form route (clears any prior form still in the navigator stack).
    GoRouter.of(routerContext(tester)).go(AppRoutes.addressFormFor(addressId));
    await tester.pump();
    await pumpUntil(
      tester,
      find.byKey(const Key('address-form-scroll')),
      ticks: 150,
    );
    for (var i = 0; i < 40; i++) {
      await tester.pump(const Duration(milliseconds: 100));
      if (formField(const Key('address-label-field')).evaluate().isNotEmpty) {
        break;
      }
    }
    await scrollRecipientIntoView(tester);
    // Confirm hydration landed on the seeded prior before editing.
    expect(
      tester
          .widget<TextField>(
            formField(const Key('address-recipient-name-field')),
          )
          .controller
          ?.text,
      priorName,
    );
    await setField(tester, const Key('address-recipient-name-field'), name);
    await setField(tester, const Key('address-recipient-phone-field'), phone);
    await dismissKeyboard(tester);
    // Confirm live form controllers hold disposable values before save.
    expect(
      tester
          .widget<TextField>(
            formField(const Key('address-recipient-name-field')),
          )
          .controller
          ?.text,
      name,
    );
    await shot('c02_${locale}_recipient_edit');
    final save = find.byKey(const Key('address-save-button'));
    await tester.ensureVisible(save);
    await tester.tap(save);
    await tester.pump(const Duration(milliseconds: 500));
    // Wait for mutating → success pop (list) or fail with diagnostics.
    var leftForm = false;
    for (var i = 0; i < 100; i++) {
      await tester.pump(const Duration(milliseconds: 100));
      if (find.byKey(const Key('address-form-scroll')).evaluate().isEmpty ||
          find.byKey(Key('edit-address-$addressId')).evaluate().isNotEmpty) {
        leftForm = true;
        break;
      }
      if (find.byKey(const Key('address-form-error')).evaluate().isNotEmpty) {
        fail(
          'Save showed address-form-error; validation/API rejected the update',
        );
      }
    }
    if (!leftForm) {
      await shot('c02_${locale}_save_stuck');
      final pointErr = find.text(AppStrings.addressPointRequired);
      fail(
        'Save did not leave address form (validation or tap missed). '
        'pointRequiredVisible=${pointErr.evaluate().isNotEmpty} '
        'saveStillPresent=${save.evaluate().isNotEmpty}',
      );
    }
    step('saved_ui', extra: {'recipientName': name, 'recipientPhone': phone});

    final persisted = await fetchAddress(accessToken);
    expect(
      persisted?['recipientName'],
      name,
      reason: 'Save UI did not persist recipientName',
    );
    expect(persisted?['recipientPhone'], phone);
    step('saved_api_persisted', extra: {
      'recipientName': persisted?['recipientName'],
      'recipientPhone': persisted?['recipientPhone'],
    });

    // Reopen same session — hydrate from production form.
    GoRouter.of(routerContext(tester)).go(AppRoutes.addressFormFor(addressId));
    await tester.pump();
    await pumpUntil(
      tester,
      find.byKey(const Key('address-form-scroll')),
      ticks: 150,
    );
    await scrollRecipientIntoView(tester);
    // Wait for book hydrate into the live form.
    for (var i = 0; i < 60; i++) {
      await tester.pump(const Duration(milliseconds: 100));
      final f = formField(const Key('address-recipient-name-field'));
      if (f.evaluate().isEmpty) {
        await scrollRecipientIntoView(tester);
        continue;
      }
      if (tester.widget<TextField>(f.first).controller?.text == name) break;
    }
    final nameField = tester.widget<TextField>(
      formField(const Key('address-recipient-name-field')).first,
    );
    final phoneField = tester.widget<TextField>(
      formField(const Key('address-recipient-phone-field')).first,
    );
    expect(nameField.controller?.text, name);
    expect(phoneField.controller?.text, phone);
    await shot('c02_${locale}_recipient_reopen');
    step('reopened_hydrated');

    // Relaunch: new SpeedyGoApp tree, same session store.
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 200));
    await pumpApp(tester, store, locale);
    GoRouter.of(routerContext(tester)).go(AppRoutes.addressFormFor(addressId));
    await tester.pump();
    await pumpUntil(
      tester,
      find.byKey(const Key('address-form-scroll')),
      ticks: 150,
    );
    // Allow address book fetch after relaunch.
    for (var i = 0; i < 60; i++) {
      if (find.byKey(const Key('address-label-field')).evaluate().isNotEmpty) {
        break;
      }
      await tester.pump(const Duration(milliseconds: 100));
    }
    await scrollRecipientIntoView(tester);
    for (var i = 0; i < 60; i++) {
      await tester.pump(const Duration(milliseconds: 100));
      final f = formField(const Key('address-recipient-name-field'));
      if (f.evaluate().isEmpty) {
        await scrollRecipientIntoView(tester);
        continue;
      }
      if (tester.widget<TextField>(f.first).controller?.text == name) break;
    }
    final nameAfter = tester.widget<TextField>(
      formField(const Key('address-recipient-name-field')).first,
    );
    final phoneAfter = tester.widget<TextField>(
      formField(const Key('address-recipient-phone-field')).first,
    );
    expect(nameAfter.controller?.text, name);
    expect(phoneAfter.controller?.text, phone);
    await shot('c02_${locale}_recipient_relaunch');
    step('relaunched_hydrated');

    final meAfter = await apiGet('/auth/me', accessToken);
    final accountAfter = meAfter['account'];
    final authPhoneAfter = accountAfter is Map
        ? accountAfter['phone']?.toString()
        : meAfter['phone']?.toString();
    final authAccountIdAfter =
        accountAfter is Map ? accountAfter['id']?.toString() : null;
    expect(authPhoneAfter, authPhoneBefore);
    expect(authAccountIdAfter, authAccountIdBefore);
    step('auth_identity_unchanged', extra: {
      'phone': authPhoneAfter,
      'accountId': authAccountIdAfter,
    });

    provenance['verdict'] = 'PASS';
    if (provenancePath.isNotEmpty) {
      File(provenancePath).writeAsStringSync(
        const JsonEncoder.withIndent('  ').convert(provenance),
      );
    }
  }, timeout: const Timeout(Duration(minutes: 12)));
}
