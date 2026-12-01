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

/// CU-CANCEL native: open CREATED COD order → cancel → assert cancel≠refund.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  const localeCode = String.fromEnvironment(
    'CLOSURE_LOCALE',
    defaultValue: 'fr',
  );
  const orderId = String.fromEnvironment('CU_CANCEL_ORDER_ID');
  const publicReference = String.fromEnvironment('CU_CANCEL_PUBLIC_REF');
  const accessToken = String.fromEnvironment('C12_ACCESS_TOKEN');
  const refreshToken = String.fromEnvironment('C12_REFRESH_TOKEN');

  testWidgets('CU-CANCEL native cancel COD (no refund)', (tester) async {
    expect(orderId, isNotEmpty, reason: 'CU_CANCEL_ORDER_ID required');
    expect(publicReference, isNotEmpty, reason: 'CU_CANCEL_PUBLIC_REF required');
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

      BuildContext ctx;
      if (find.text(AppStrings.searchHint).evaluate().isNotEmpty) {
        ctx = tester.element(find.text(AppStrings.searchHint).first);
      } else {
        ctx = tester.element(find.byType(Scaffold).first);
      }
      final router = GoRouter.of(ctx);
      // Prefer order detail route directly.
      router.go('/orders/$orderId');
      await tester.pump();
      for (var i = 0; i < 120; i++) {
        if (find
                .byKey(const Key('order-detail-cancel-entry'))
                .evaluate()
                .isNotEmpty ||
            find.textContaining(publicReference).evaluate().isNotEmpty) {
          break;
        }
        await tester.pump(const Duration(milliseconds: 100));
      }

      if (find.byKey(const Key('order-detail-cancel-entry')).evaluate().isEmpty) {
        router.go(AppRoutes.orders);
        await tester.pump();
        for (var i = 0; i < 120; i++) {
          if (find.textContaining(publicReference).evaluate().isNotEmpty) break;
          await tester.pump(const Duration(milliseconds: 100));
        }
        expect(find.textContaining(publicReference), findsWidgets);
        final tile = find.byKey(Key('order-list-tile-$orderId'));
        if (tile.evaluate().isNotEmpty) {
          await tester.tap(tile);
        } else {
          await tester.tap(find.textContaining(publicReference).first);
        }
        await tester.pump();
        for (var i = 0; i < 120; i++) {
          if (find
              .byKey(const Key('order-detail-cancel-entry'))
              .evaluate()
              .isNotEmpty) {
            break;
          }
          await tester.pump(const Duration(milliseconds: 100));
        }
      }

      expect(find.byKey(const Key('order-detail-cancel-entry')), findsOneWidget);
      await tester.tap(find.byKey(const Key('order-detail-cancel-entry')));
      await tester.pump();
      for (var i = 0; i < 80; i++) {
        if (find
            .byKey(const Key('order-cancel-confirm'))
            .evaluate()
            .isNotEmpty) {
          break;
        }
        await tester.pump(const Duration(milliseconds: 100));
      }
      // COD no-refund copy is in the ListView (lazy); confirm lives in the bottom bar.
      final codNoRefund = find.byKey(const Key('order-cancel-cod-no-refund'));
      await tester.scrollUntilVisible(
        codNoRefund,
        400,
        scrollable: find.byType(Scrollable).first,
      );
      expect(codNoRefund, findsOneWidget);
      expect(
        find.textContaining(AppStrings.orderCancelCodNoRefund),
        findsWidgets,
      );
      await tester.ensureVisible(find.byKey(const Key('order-cancel-confirm')));
      await tester.tap(find.byKey(const Key('order-cancel-confirm')));
      await tester.pump();
      for (var i = 0; i < 120; i++) {
        if (find
            .byKey(const Key('order-cancel-accepted'))
            .evaluate()
            .isNotEmpty) {
          break;
        }
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(find.byKey(const Key('order-cancel-accepted')), findsOneWidget);
      expect(find.textContaining(AppStrings.orderCancelCodNoRefund), findsWidgets);

      // Sign out cleanly (NoTransitionPage shell).
      await container.read(sessionControllerProvider.notifier).switchAccount();
      await tester.pump(const Duration(milliseconds: 200));

      // ignore: avoid_print
      print(
        'CU_CANCEL_PROVENANCE:${jsonEncode({
          'ok': true,
          'locale': locale,
          'orderId': orderId,
          'publicReference': publicReference,
          'cancelNeqRefund': true,
        })}',
      );
    } finally {
      await disposeAppTree();
    }
  });
}
