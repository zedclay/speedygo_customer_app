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
import 'package:speedygo_customer_app/features/addresses/application/address_controller.dart';
import 'package:speedygo_customer_app/features/addresses/data/address_selection_store.dart';
import 'package:speedygo_customer_app/features/auth/application/session_providers.dart';
import 'package:speedygo_customer_app/features/auth/data/models.dart';
import 'package:speedygo_customer_app/features/catalog/application/catalog_providers.dart';
import 'package:speedygo_customer_app/features/catalog/presentation/widgets/storefront_card.dart';

/// CU-COVER — INSIDE vs OUTSIDE pin coverage on Home (wilaya 22 zone model).
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  const localeCode = String.fromEnvironment(
    'CLOSURE_LOCALE',
    defaultValue: 'fr',
  );
  const accessToken = String.fromEnvironment('C12_ACCESS_TOKEN');
  const refreshToken = String.fromEnvironment('C12_REFRESH_TOKEN');
  const insideAddressId = String.fromEnvironment('CU_COVER_INSIDE_ADDRESS_ID');
  const outsideAddressId = String.fromEnvironment(
    'CU_COVER_OUTSIDE_ADDRESS_ID',
  );

  testWidgets('CU-COVER INSIDE then OUTSIDE pin', (tester) async {
    expect(accessToken, isNotEmpty);
    expect(refreshToken, isNotEmpty);
    expect(insideAddressId, isNotEmpty);
    expect(outsideAddressId, isNotEmpty);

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
    final addressSelection = MemoryAddressSelectionStore();
    final container = ProviderContainer(
      overrides: [
        sessionStoreProvider.overrideWithValue(session),
        launchStoreProvider.overrideWithValue(
          MemoryLaunchStore(
            onboardingSeen: true,
            languageSeen: true,
            locale: locale,
          ),
        ),
        addressSelectionStoreProvider.overrideWithValue(addressSelection),
        splashMinDurationProvider.overrideWithValue(Duration.zero),
        splashAnimateProvider.overrideWithValue(false),
      ],
    );

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const SpeedyGoApp(),
      ),
    );
    await tester.pump();

    try {
      for (var i = 0; i < 160; i++) {
        if (find.text(AppStrings.searchHint).evaluate().isNotEmpty) break;
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(find.text(AppStrings.searchHint), findsOneWidget);

      for (var i = 0; i < 100; i++) {
        final book = container.read(addressBookProvider);
        if (!book.loading && book.addresses.isNotEmpty) break;
        await tester.pump(const Duration(milliseconds: 100));
      }
      container.read(openNowFilterProvider.notifier).setEnabled(false);

      Finder homeAnchor() {
        if (find.text(AppStrings.searchHint).evaluate().isNotEmpty) {
          return find.text(AppStrings.searchHint).first;
        }
        if (find.byKey(const Key('home-logo')).evaluate().isNotEmpty) {
          return find.byKey(const Key('home-logo'));
        }
        if (find.byKey(const Key('home-coverage-inside')).evaluate().isNotEmpty) {
          return find.byKey(const Key('home-coverage-inside'));
        }
        if (find
            .byKey(const ValueKey('home-empty-OUTSIDE'))
            .evaluate()
            .isNotEmpty) {
          return find.byKey(const ValueKey('home-empty-OUTSIDE'));
        }
        return find.byType(Scaffold).first;
      }

      Future<void> bounceHomeAndRefresh() async {
        final router = GoRouter.of(tester.element(homeAnchor()));
        router.go(AppRoutes.alerts);
        await tester.pump();
        for (var i = 0; i < 20; i++) {
          await tester.pump(const Duration(milliseconds: 50));
        }
        router.go(AppRoutes.home);
        await tester.pump();
        for (var i = 0; i < 80; i++) {
          if (find.text(AppStrings.searchHint).evaluate().isNotEmpty ||
              find.byKey(const Key('home-logo')).evaluate().isNotEmpty ||
              find
                  .byKey(const ValueKey('home-empty-OUTSIDE'))
                  .evaluate()
                  .isNotEmpty) {
            break;
          }
          await tester.pump(const Duration(milliseconds: 100));
        }
        await container
            .read(storefrontListControllerProvider.notifier)
            .refresh();
        await tester.pump();
      }

      bool outsideEmptyVisible() {
        return find
                .byKey(const ValueKey('home-empty-OUTSIDE'))
                .evaluate()
                .isNotEmpty ||
            find
                .text(AppStrings.locationCoverageOutside)
                .evaluate()
                .isNotEmpty;
      }

      Future<void> waitFeed(String reason) async {
        for (var i = 0; i < 150; i++) {
          final feed = container.read(storefrontListControllerProvider);
          if (!feed.loading && feed.coverage?.reason == reason) return;
          await tester.pump(const Duration(milliseconds: 100));
        }
      }

      // INSIDE
      await container
          .read(addressSelectionProvider.notifier)
          .select(insideAddressId);
      await container.read(storefrontListControllerProvider.notifier).refresh();
      await tester.pump();
      await waitFeed('INSIDE');
      final insideFeed = container.read(storefrontListControllerProvider);
      expect(
        insideFeed.coverage?.reason,
        'INSIDE',
        reason: 'Pinned covered address must resolve INSIDE',
      );
      expect(
        insideFeed.items,
        isNotEmpty,
        reason: 'INSIDE feed must include storefronts',
      );

      await bounceHomeAndRefresh();
      await waitFeed('INSIDE');
      for (var i = 0; i < 120; i++) {
        if (find.byKey(const Key('home-coverage-inside')).evaluate().isNotEmpty ||
            find.byType(StorefrontCard).evaluate().isNotEmpty ||
            find.textContaining('Atelier').evaluate().isNotEmpty ||
            find.textContaining('Dar').evaluate().isNotEmpty) {
          break;
        }
        if (i == 40 || i == 80) {
          final scrollables = find.byType(Scrollable);
          if (scrollables.evaluate().isNotEmpty) {
            await tester.drag(scrollables.first, const Offset(0, -280));
            await tester.pump(const Duration(milliseconds: 100));
          }
        }
        await tester.pump(const Duration(milliseconds: 100));
      }
      final insideChrome =
          find.byKey(const Key('home-coverage-inside')).evaluate().isNotEmpty;
      final insideCards = find.byType(StorefrontCard).evaluate().isNotEmpty ||
          find.textContaining('Atelier').evaluate().isNotEmpty ||
          find.textContaining('Dar').evaluate().isNotEmpty;
      expect(
        insideChrome || insideCards,
        isTrue,
        reason:
            'INSIDE pin must show coverage chrome or storefronts (feedItems=${container.read(storefrontListControllerProvider).items.length} reason=${container.read(storefrontListControllerProvider).coverage?.reason})',
      );

      // OUTSIDE
      await container
          .read(addressSelectionProvider.notifier)
          .select(outsideAddressId);
      await container.read(storefrontListControllerProvider.notifier).refresh();
      await tester.pump();
      await waitFeed('OUTSIDE');
      final outsideFeed = container.read(storefrontListControllerProvider);
      expect(
        outsideFeed.coverage?.reason,
        'OUTSIDE',
        reason: 'Pinned out-of-zone address must resolve OUTSIDE',
      );

      // Prefer painting OUTSIDE empty without navigation if Home is still up.
      for (var i = 0; i < 60; i++) {
        if (outsideEmptyVisible()) break;
        await tester.pump(const Duration(milliseconds: 100));
      }
      if (!outsideEmptyVisible()) {
        await bounceHomeAndRefresh();
        await waitFeed('OUTSIDE');
        for (var i = 0; i < 120; i++) {
          if (outsideEmptyVisible()) break;
          await tester.pump(const Duration(milliseconds: 100));
        }
      }
      final outsideEmpty = outsideEmptyVisible();

      // ignore: avoid_print
      print(
        'CU_COVER_PROVENANCE:${jsonEncode({
          'ok': true,
          'locale': locale,
          'platform': 'android',
          'insideAddressId': insideAddressId,
          'outsideAddressId': outsideAddressId,
          'insideReason': insideFeed.coverage?.reason,
          'outsideReason': outsideFeed.coverage?.reason,
          'insideChromeVisible': insideChrome,
          'insideCardsVisible': insideCards,
          'outsideEmptyVisible': outsideEmpty,
        })}',
      );

      expect(
        outsideEmpty,
        isTrue,
        reason:
            'OUTSIDE pin must show outside empty Home state (reason=${container.read(storefrontListControllerProvider).coverage?.reason} isOutside=${container.read(storefrontListControllerProvider).coverage?.isOutside})',
      );
    } finally {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      try {
        container.dispose();
      } catch (_) {}
    }
  });
}
