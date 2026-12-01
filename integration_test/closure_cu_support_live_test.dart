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

/// CU-SUPPORT native: create ticket → detail → list tile (FR/AR).
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  const localeCode = String.fromEnvironment(
    'CLOSURE_LOCALE',
    defaultValue: 'fr',
  );
  const accessToken = String.fromEnvironment('C12_ACCESS_TOKEN');
  const refreshToken = String.fromEnvironment('C12_REFRESH_TOKEN');

  testWidgets('CU-SUPPORT native create+list', (tester) async {
    expect(accessToken, isNotEmpty, reason: 'C12_ACCESS_TOKEN required');
    expect(refreshToken, isNotEmpty, reason: 'C12_REFRESH_TOKEN required');

    final locale = localeCode == 'ar' ? 'ar' : 'fr';
    AppStrings.bind(locale);

    final marker =
        'CU-SUPPORT $locale ${DateTime.now().toUtc().toIso8601String()}';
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

      router.go(AppRoutes.supportNew);
      await tester.pump();
      for (var i = 0; i < 120; i++) {
        if (find.byKey(const Key('support-create-body')).evaluate().isNotEmpty) {
          break;
        }
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(find.byKey(const Key('support-create-body')), findsOneWidget);

      await tester.enterText(find.byKey(const Key('support-create-body')), marker);
      await tester.pump();
      await tester.ensureVisible(find.byKey(const Key('support-create-submit')));
      await tester.tap(find.byKey(const Key('support-create-submit')));
      await tester.pump();

      for (var i = 0; i < 160; i++) {
        if (find
            .byKey(const Key('support-detail-reference'))
            .evaluate()
            .isNotEmpty) {
          break;
        }
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(find.byKey(const Key('support-detail-reference')), findsOneWidget);
      expect(find.textContaining(marker), findsWidgets);

      final refText = tester
          .widget<Text>(find.byKey(const Key('support-detail-reference')))
          .data;
      expect(refText, isNotNull);
      expect(refText!, isNotEmpty);

      router.go(AppRoutes.supportList);
      await tester.pump();
      for (var i = 0; i < 120; i++) {
        if (find.text(AppStrings.supportListTitle).evaluate().isNotEmpty &&
            find.textContaining(refText).evaluate().isNotEmpty) {
          break;
        }
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(find.text(AppStrings.supportListTitle), findsWidgets);
      expect(find.textContaining(refText), findsWidgets);

      await container.read(sessionControllerProvider.notifier).switchAccount();
      await tester.pump(const Duration(milliseconds: 200));

      // ignore: avoid_print
      print(
        'CU_SUPPORT_PROVENANCE:${jsonEncode({
          'ok': true,
          'locale': locale,
          'publicReference': refText,
          'bodyMarker': marker,
          'created': true,
          'listed': true,
        })}',
      );
    } finally {
      await disposeAppTree();
    }
  });
}
