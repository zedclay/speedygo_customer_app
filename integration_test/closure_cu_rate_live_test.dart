import 'dart:convert';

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

/// CU-RATE native: open COMPLETED order rate screen → score → submit.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  const localeCode = String.fromEnvironment(
    'CLOSURE_LOCALE',
    defaultValue: 'fr',
  );
  const orderId = String.fromEnvironment('CU_RATE_ORDER_ID');
  const accessToken = String.fromEnvironment('C12_ACCESS_TOKEN');
  const refreshToken = String.fromEnvironment('C12_REFRESH_TOKEN');

  testWidgets('CU-RATE native rate COMPLETED order', (tester) async {
    expect(orderId, isNotEmpty, reason: 'CU_RATE_ORDER_ID required');
    expect(accessToken, isNotEmpty, reason: 'C12_ACCESS_TOKEN required');
    expect(refreshToken, isNotEmpty, reason: 'C12_REFRESH_TOKEN required');

    final locale = localeCode == 'ar' ? 'ar' : 'fr';
    AppStrings.bind(locale);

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
    final container = ProviderContainer(
      overrides: [
        sessionStoreProvider.overrideWithValue(session),
        launchStoreProvider.overrideWithValue(launch),
        splashMinDurationProvider.overrideWithValue(Duration.zero),
        splashAnimateProvider.overrideWithValue(false),
      ],
    );

    Future<void> disposeAppTree() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      try {
        container.dispose();
      } catch (_) {}
    }

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const SpeedyGoApp(),
      ),
    );
    await tester.pump();

    try {
      for (var i = 0; i < 120; i++) {
        if (find.text(AppStrings.searchHint).evaluate().isNotEmpty) break;
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(find.text(AppStrings.searchHint), findsWidgets);

      final ctx = tester.element(find.text(AppStrings.searchHint).first);
      final router = GoRouter.of(ctx);
      router.go(AppRoutes.orderRate(orderId));
      await tester.pump();

      for (var i = 0; i < 160; i++) {
        if (find.byKey(const Key('rating-merchant-stars')).evaluate().isNotEmpty ||
            find.byKey(const Key('rating-already-done')).evaluate().isNotEmpty) {
          break;
        }
        await tester.pump(const Duration(milliseconds: 100));
      }

      if (find.byKey(const Key('rating-already-done')).evaluate().isNotEmpty) {
        // ignore: avoid_print
        print(
          'CU_RATE_PROVENANCE:${jsonEncode({
            'ok': true,
            'locale': locale,
            'orderId': orderId,
            'alreadyRated': true,
          })}',
        );
        return;
      }

      expect(find.byKey(const Key('rating-merchant-stars')), findsOneWidget);
      await tester.tap(find.byKey(const Key('rating-star-5')).first);
      await tester.pump();

      if (find.byKey(const Key('rating-driver-stars')).evaluate().isNotEmpty) {
        final driverStars = find.descendant(
          of: find.byKey(const Key('rating-driver-stars')),
          matching: find.byKey(const Key('rating-star-5')),
        );
        if (driverStars.evaluate().isNotEmpty) {
          await tester.ensureVisible(driverStars);
          await tester.tap(driverStars);
          await tester.pump();
        }
      }

      await tester.ensureVisible(find.byKey(const Key('rating-submit-scores')));
      await tester.tap(find.byKey(const Key('rating-submit-scores')));
      await tester.pump();

      for (var i = 0; i < 160; i++) {
        if (find.byKey(const Key('rating-already-done')).evaluate().isNotEmpty) {
          break;
        }
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(find.byKey(const Key('rating-already-done')), findsOneWidget);

      // ignore: avoid_print
      print(
        'CU_RATE_PROVENANCE:${jsonEncode({
          'ok': true,
          'locale': locale,
          'orderId': orderId,
          'alreadyRated': false,
          'submitted': true,
        })}',
      );

      // Drain pending OrderRatingController.refresh before dispose (avoids
      // UnmountedRefException failing an otherwise green submit).
      for (var i = 0; i < 40; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      try {
        await container.read(sessionControllerProvider.notifier).switchAccount();
      } catch (_) {}
      await tester.pump(const Duration(milliseconds: 200));
    } finally {
      await disposeAppTree();
    }
  });
}
