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

/// CU-ORDERS native: list → filters → detail → reopen (FR/AR).
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  const localeCode = String.fromEnvironment(
    'CLOSURE_LOCALE',
    defaultValue: 'fr',
  );
  const accessToken = String.fromEnvironment('C12_ACCESS_TOKEN');
  const refreshToken = String.fromEnvironment('C12_REFRESH_TOKEN');
  const orderId = String.fromEnvironment('CU_ORDERS_ORDER_ID');
  const publicReference = String.fromEnvironment('CU_ORDERS_PUBLIC_REF');
  const provenancePath = String.fromEnvironment(
    'CLOSURE_PROVENANCE',
    defaultValue: '',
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

  testWidgets('CU-ORDERS list filters detail reopen', (tester) async {
    expect(accessToken, isNotEmpty);
    expect(refreshToken, isNotEmpty);
    expect(orderId, isNotEmpty);
    expect(publicReference, isNotEmpty);

    final locale = localeCode == 'ar' ? 'ar' : 'fr';
    AppStrings.bind(locale);
    final provenance = <String, dynamic>{
      'at': DateTime.now().toUtc().toIso8601String(),
      'evidenceClass': 'NATIVE_LIVE',
      'locale': locale,
      'suite': 'CU-ORDERS',
      'platform': 'android',
      'orderId': orderId,
      'publicReference': publicReference,
      'steps': <Map<String, dynamic>>[],
    };
    void step(String id, {Map<String, dynamic>? extra}) {
      provenance['steps'] = [
        ...(provenance['steps'] as List),
        {'id': id, 'status': 'PASS', ...?extra},
      ];
      // ignore: avoid_print
      print('CU_ORDERS_PROVENANCE:${jsonEncode(provenance)}');
    }

    final session = MemorySessionStore();
    await session.write(
      TokenPair(
        accessToken: accessToken,
        refreshToken: refreshToken,
        expiresIn: 3600,
        tokenType: 'Bearer',
      ),
    );
    final launch = MemoryLaunchStore(
      onboardingSeen: true,
      languageSeen: true,
      locale: locale,
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sessionStoreProvider.overrideWithValue(session),
          launchStoreProvider.overrideWithValue(launch),
          splashMinDurationProvider.overrideWithValue(Duration.zero),
          splashAnimateProvider.overrideWithValue(false),
        ],
        child: const SpeedyGoApp(),
      ),
    );
    await tester.pump();
    await pumpUntil(tester, find.text(AppStrings.searchHint), ticks: 180);
    step('home');

    BuildContext ctx = tester.element(find.text(AppStrings.searchHint).first);
    GoRouter.of(ctx).go(AppRoutes.orders);
    await tester.pump();
    await pumpUntil(
      tester,
      find.text(AppStrings.ordersTabInProgress),
      ticks: 180,
    );
    step('orders_list_in_progress_tab');

    final tile = find.byKey(Key('order-list-tile-$orderId'));
    // List may be long — scroll until the target tile is built.
    for (var i = 0; i < 40; i++) {
      if (tile.evaluate().isNotEmpty) break;
      await tester.drag(find.byType(RefreshIndicator), const Offset(0, -400));
      await tester.pump(const Duration(milliseconds: 200));
    }
    if (tile.evaluate().isEmpty) {
      // Fallback: open by public reference text if key not mounted yet.
      final byRef = find.textContaining(publicReference);
      await pumpUntil(tester, byRef, ticks: 80);
      await tester.ensureVisible(byRef.first);
      await tester.tap(byRef.first);
    } else {
      await tester.ensureVisible(tile.first);
      await tester.tap(tile);
    }
    step('orders_list_shows_target');
    await tester.pump();
    await pumpUntil(
      tester,
      find.byKey(const Key('order-detail-reference')),
      ticks: 180,
    );
    expect(find.textContaining(publicReference), findsWidgets);
    expect(find.byKey(const Key('order-detail-status')), findsOneWidget);
    step('order_detail_status_reference');

    ctx = tester.element(find.byKey(const Key('order-detail-reference')).first);
    GoRouter.of(ctx).go(AppRoutes.orders);
    await tester.pump();
    await pumpUntil(tester, find.byType(TabBar), ticks: 120);
    // Clear transient overlays that absorb tab hits.
    for (var i = 0; i < 30; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }

    Future<void> selectOrdersTab(int index) async {
      final bar = tester.widget<TabBar>(find.byType(TabBar));
      expect(bar.controller, isNotNull);
      bar.controller!.animateTo(index);
      await tester.pumpAndSettle(const Duration(milliseconds: 500));
    }

    await selectOrdersTab(1); // Completed
    expect(find.byKey(Key('order-list-tile-$orderId')), findsNothing);
    step('filter_completed_excludes_open');

    await selectOrdersTab(2); // Cancelled
    expect(find.byKey(Key('order-list-tile-$orderId')), findsNothing);
    step('filter_cancelled_excludes_open');

    await selectOrdersTab(0); // In progress
    await pumpUntil(tester, find.byKey(Key('order-list-tile-$orderId')), ticks: 150);
    step('filter_in_progress_restores');

    // Reopen via direct route (resume).
    ctx = tester.element(find.byType(TabBar).first);
    GoRouter.of(ctx).go(AppRoutes.order(orderId));
    await tester.pump();
    await pumpUntil(
      tester,
      find.byKey(const Key('order-detail-reference')),
      ticks: 180,
    );
    expect(find.textContaining(publicReference), findsWidgets);
    step('reopen_order_detail_route');

    provenance['ok'] = true;
    provenance['exit'] = 0;
    if (provenancePath.isNotEmpty) {
      try {
        File(provenancePath).writeAsStringSync(
          const JsonEncoder.withIndent('  ').convert(provenance),
        );
      } on FileSystemException {
        // Host path unavailable on-device.
      }
    }
  });
}
