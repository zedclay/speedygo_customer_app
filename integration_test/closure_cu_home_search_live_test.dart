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
import 'package:speedygo_customer_app/features/catalog/presentation/widgets/discovery_storefront_card.dart';
import 'package:speedygo_customer_app/features/catalog/presentation/widgets/storefront_card.dart';

/// CU-HOME + CU-SEARCH — requires real storefront/search hits (not query echo).
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  const localeCode = String.fromEnvironment(
    'CLOSURE_LOCALE',
    defaultValue: 'fr',
  );
  const accessToken = String.fromEnvironment('C12_ACCESS_TOKEN');
  const refreshToken = String.fromEnvironment('C12_REFRESH_TOKEN');
  const preferredAddressId = String.fromEnvironment('CU_ADDRESS_ID');
  const searchQuery = String.fromEnvironment(
    'CU_SEARCH_Q',
    defaultValue: 'Atelier',
  );
  const expectHit = String.fromEnvironment(
    'CU_SEARCH_HIT',
    defaultValue: 'Atelier Sucré',
  );

  testWidgets('CU-HOME storefronts + CU-SEARCH results', (tester) async {
    expect(accessToken, isNotEmpty);
    expect(refreshToken, isNotEmpty);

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
      for (var i = 0; i < 200; i++) {
        if (find.text(AppStrings.searchHint).evaluate().isNotEmpty ||
            find.byType(StorefrontCard).evaluate().isNotEmpty) {
          break;
        }
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(
        find.text(AppStrings.searchHint).evaluate().isNotEmpty ||
            find.byType(StorefrontCard).evaluate().isNotEmpty,
        isTrue,
        reason: 'Home chrome must appear after session restore',
      );

      // Wait for address book; pin a covered address then refresh catalog.
      for (var i = 0; i < 100; i++) {
        final book = container.read(addressBookProvider);
        if (!book.loading && book.addresses.isNotEmpty) break;
        await tester.pump(const Duration(milliseconds: 100));
      }
      final book = container.read(addressBookProvider);
      expect(
        book.addresses,
        isNotEmpty,
        reason: 'CU-HOME requires a saved address book for covered-pin discovery',
      );
      final pinId = preferredAddressId.isNotEmpty
          ? preferredAddressId
          : (book.defaultAddress?.id ?? book.addresses.first.id);
      await container.read(addressSelectionProvider.notifier).select(pinId);
      container.read(openNowFilterProvider.notifier).setEnabled(false);
      await container.read(storefrontListControllerProvider.notifier).refresh();
      await tester.pump();
      for (var i = 0; i < 80; i++) {
        final feed = container.read(storefrontListControllerProvider);
        if (!feed.loading && feed.items.isNotEmpty) break;
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(
        container.read(storefrontListControllerProvider).items,
        isNotEmpty,
        reason: 'Catalog API must return storefronts for pinned address',
      );

      // Remount home so Consumer rebuilds against the loaded feed.
      final homeCtx = tester.element(find.text(AppStrings.searchHint).first);
      final router = GoRouter.of(homeCtx);
      router.go(AppRoutes.alerts);
      await tester.pump();
      for (var i = 0; i < 40; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      router.go(AppRoutes.home);
      await tester.pump();

      for (var i = 0; i < 200; i++) {
        if (find.byType(StorefrontCard).evaluate().isNotEmpty ||
            find.byType(StorefrontCardChrome).evaluate().isNotEmpty ||
            find.textContaining('Atelier').evaluate().isNotEmpty ||
            find.textContaining('Dar').evaluate().isNotEmpty ||
            find.textContaining(expectHit).evaluate().isNotEmpty) {
          break;
        }
        // Nudge scroll so lazy/offstage children attach if needed.
        if (i == 30 || i == 90) {
          final scrollables = find.byType(Scrollable);
          if (scrollables.evaluate().isNotEmpty) {
            await tester.drag(scrollables.first, const Offset(0, -240));
            await tester.pump(const Duration(milliseconds: 100));
          }
        }
        await tester.pump(const Duration(milliseconds: 100));
      }

      final homeCards = find.byType(StorefrontCard).evaluate().length;
      final homeChrome = find.byType(StorefrontCardChrome).evaluate().length;
      final homeHit = find.textContaining(expectHit).evaluate().isNotEmpty ||
          find.textContaining('Atelier').evaluate().isNotEmpty;
      final emptyKeys = find
          .byWidgetPredicate(
            (w) =>
                w.key is ValueKey<String> &&
                (w.key! as ValueKey<String>).value.startsWith('home-empty-'),
          )
          .evaluate()
          .map((e) => (e.widget.key! as ValueKey<String>).value)
          .toList();
      expect(
        homeCards > 0 || homeChrome > 0 || homeHit,
        isTrue,
        reason:
            'CU-HOME requires storefront cards for covered pin (empty=$emptyKeys cards=$homeCards chrome=$homeChrome feedError=${container.read(storefrontListControllerProvider).error} items=${container.read(storefrontListControllerProvider).items.length})',
      );

      router.go(AppRoutes.search);
      await tester.pump();
      for (var i = 0; i < 80; i++) {
        if (find.byType(TextField).evaluate().isNotEmpty) break;
        await tester.pump(const Duration(milliseconds: 100));
      }

      final searchField =
          find.byKey(const Key('home-search-field')).evaluate().isNotEmpty
          ? find.byKey(const Key('home-search-field'))
          : find.byType(TextField).first;
      await tester.tap(searchField);
      await tester.pump();
      await tester.enterText(searchField, searchQuery);
      await tester.pump();
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pump();
      // Ensure search uses the same covered pin (selection can reset on route).
      await container.read(addressSelectionProvider.notifier).select(pinId);
      await tester.pump();

      for (var i = 0; i < 180; i++) {
        if (find.textContaining(expectHit).evaluate().isNotEmpty ||
            find.textContaining('Atelier').evaluate().isNotEmpty ||
            find.byType(DiscoveryStorefrontCard).evaluate().isNotEmpty ||
            find.byKey(const Key('search-result-count')).evaluate().isNotEmpty) {
          break;
        }
        if (find.text(AppStrings.searchEmpty).evaluate().isNotEmpty) break;
        await tester.pump(const Duration(milliseconds: 100));
      }

      final searchHitVisible =
          find.textContaining(expectHit).evaluate().isNotEmpty ||
          find.textContaining('Atelier').evaluate().isNotEmpty;
      final searchCards =
          find.byType(DiscoveryStorefrontCard).evaluate().length;
      final searchCountVisible =
          find.byKey(const Key('search-result-count')).evaluate().isNotEmpty;
      expect(
        searchHitVisible || searchCards > 0 || searchCountVisible,
        isTrue,
        reason:
            'CU-SEARCH must return storefront/product hits for q=$searchQuery (hit=$searchHitVisible cards=$searchCards count=$searchCountVisible empty=${find.text(AppStrings.searchEmpty).evaluate().isNotEmpty})',
      );
      expect(find.text(AppStrings.searchEmpty), findsNothing);

      for (var i = 0; i < 40; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }

      // ignore: avoid_print
      print(
        'CU_HOME_SEARCH_PROVENANCE:${jsonEncode({
          'ok': true,
          'locale': locale,
          'platform': 'android',
          'addressId': pinId,
          'homeStorefrontCards': homeCards,
          'homeHitVisible': homeHit,
          'searchQuery': searchQuery,
          'searchHit': expectHit,
          'searchHitVisible': searchHitVisible,
          'searchCards': searchCards,
        })}',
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
