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

/// C12 FR — BACKGROUND_TO_RESUME: Customer reopens completed order after
/// sequential Driver completion on the same simulator.
///
/// Does **not** claim foreground live-update; labels BACKGROUND_TO_RESUME.
void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  const apiBase = String.fromEnvironment(
    'API_BASE_URL',
    defaultValue: 'http://127.0.0.1:3000/api/v1',
  );
  const runtimePath = String.fromEnvironment(
    'C12_NATIVE_ORDER_FILE',
    defaultValue: '',
  );
  const provenancePath = String.fromEnvironment(
    'C12_CUSTOMER_RESUME_PROVENANCE',
    defaultValue: '',
  );
  const sessionFilePath = String.fromEnvironment(
    'C12_SESSION_FILE',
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

  Map<String, dynamic> loadOrder() {
    final home = Platform.environment['HOME'] ?? '';
    final path = runtimePath.isNotEmpty
        ? runtimePath
        : '$home/.speedygo/runtime/c12/native_order.json';
    return jsonDecode(File(path).readAsStringSync()) as Map<String, dynamic>;
  }

  TokenPair? loadSeededCustomerSession() {
    final home = Platform.environment['HOME'] ?? '';
    final path = sessionFilePath.isNotEmpty
        ? sessionFilePath
        : '$home/.speedygo/runtime/c12/sessions.json';
    final file = File(path);
    if (!file.existsSync()) return null;
    final raw = jsonDecode(file.readAsStringSync());
    if (raw is! Map) return null;
    final customer = raw['CUSTOMER'];
    if (customer is! Map) return null;
    final access = customer['accessToken']?.toString();
    final refresh = customer['refreshToken']?.toString();
    if (access == null ||
        access.isEmpty ||
        refresh == null ||
        refresh.isEmpty) {
      return null;
    }
    return TokenPair(
      accessToken: access,
      refreshToken: refresh,
      expiresIn: customer['expiresIn'] is int
          ? customer['expiresIn'] as int
          : int.tryParse('${customer['expiresIn']}') ?? 3600,
      tokenType: customer['tokenType']?.toString() ?? 'Bearer',
    );
  }

  testWidgets('C12 Customer BACKGROUND_TO_RESUME completed', (tester) async {
    final locale = localeCode == 'ar' ? 'ar' : 'fr';
    AppStrings.bind(locale);
    final order = loadOrder();
    final orderId = order['orderId'] as String;
    final publicRef = order['publicReference'] as String?;
    final provenance = <String, dynamic>{
      'at': DateTime.now().toUtc().toIso8601String(),
      'evidenceClass': 'BACKGROUND_TO_RESUME',
      'locale': locale,
      'updateClass': 'BACKGROUND_TO_RESUME',
      'apiBaseUrl': apiBase,
      'orderId': orderId,
      'publicReference': publicRef,
      'steps': <Map<String, dynamic>>[],
    };
    void step(String id, {String status = 'PASS', Map<String, dynamic>? extra}) {
      provenance['steps'] = [
        ...provenance['steps'] as List,
        {'id': id, 'status': status, ...?extra},
      ];
    }

    final seeded = loadSeededCustomerSession();
    expect(seeded, isNotNull, reason: 'seeded Customer session required');
    final store = MemorySessionStore();
    final launch = MemoryLaunchStore(
      onboardingSeen: true,
      languageSeen: true,
      locale: locale,
    );
    await store.write(seeded!);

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
    await tester.pump();
    // App may re-bind locale from launch store; keep AppStrings aligned and
    // accept either FR/AR home copy (searchHint changes with bind).
    AppStrings.bind(locale);
    Finder homeFinder() {
      AppStrings.bind(locale);
      return find.text(AppStrings.searchHint);
    }
    for (var i = 0; i < 120; i++) {
      if (homeFinder().evaluate().isNotEmpty) break;
      // Session restore may land on phone; fail loudly with dump.
      if (find.text(AppStrings.phoneTitle).evaluate().isNotEmpty) {
        final texts = find
            .byType(Text)
            .evaluate()
            .map((e) => (e.widget as Text).data)
            .whereType<String>()
            .take(20)
            .toList();
        fail('Landed on phone instead of home after resume: $texts');
      }
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(homeFinder(), findsWidgets, reason: 'home search hint after resume');
    step('home_after_resume');

    final homeContext = tester.element(homeFinder().first);
    GoRouter.of(homeContext).push(AppRoutes.orderTracking(orderId));
    await tester.pump();
    step('tracking_reopened', extra: {'withoutActualiser': true});

    // Completed copy: timeline "Terminée" and/or completed title/body.
    final done = find.text(AppStrings.trackingTimelineDone);
    final completedTitle = find.text(AppStrings.trackingCompletedTitle);
    final completedBody = find.text(AppStrings.trackingCompletedBody);
    var saw = false;
    for (var i = 0; i < 100; i++) {
      await tester.pump(const Duration(milliseconds: 100));
      if (done.evaluate().isNotEmpty ||
          completedTitle.evaluate().isNotEmpty ||
          completedBody.evaluate().isNotEmpty) {
        saw = true;
        break;
      }
    }
    expect(saw, isTrue, reason: 'Customer shows completed / Terminée on resume');
    step('terminee_visible');

    // Delivery-code CTA must not remain for active tracking after completion.
    expect(
      find.byKey(const Key('tracking-open-delivery-code')),
      findsNothing,
    );
    step('tracking_cta_cleared');
    await shot('c12_${locale}_customer_resume_terminee');

    if (provenancePath.isNotEmpty) {
      File(provenancePath).writeAsStringSync(
        const JsonEncoder.withIndent('  ').convert(provenance),
      );
    }
    // Drain pending ActiveOrder refresh so dispose does not race the runner.
    await tester.pump(const Duration(seconds: 2));
  }, timeout: const Timeout(Duration(minutes: 8)));
}
