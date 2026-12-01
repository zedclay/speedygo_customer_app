import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:speedygo_customer_app/app/app.dart';
import 'package:speedygo_customer_app/core/constants/app_strings.dart';
import 'package:speedygo_customer_app/core/storage/session_store.dart';
import 'package:speedygo_customer_app/features/auth/application/session_providers.dart';
import 'package:speedygo_customer_app/features/auth/data/models.dart';
import 'package:speedygo_customer_app/features/catalog/presentation/widgets/storefront_card.dart';

/// CU-AUTH-RESTORE — secure-storage session survives UI teardown + remount
/// (no SharedPreferences wipe; no OTP re-entry).
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  const localeCode = String.fromEnvironment(
    'CLOSURE_LOCALE',
    defaultValue: 'fr',
  );
  const accessToken = String.fromEnvironment('C12_ACCESS_TOKEN');
  const refreshToken = String.fromEnvironment('C12_REFRESH_TOKEN');

  testWidgets('CU-AUTH-RESTORE secure session remount', (tester) async {
    expect(accessToken, isNotEmpty);
    expect(refreshToken, isNotEmpty);
    final locale = localeCode == 'ar' ? 'ar' : 'fr';
    AppStrings.bind(locale);

    final session = SecureSessionStore();
    final launch = SecureLaunchStore();
    await session.write(
      TokenPair(
        accessToken: accessToken,
        refreshToken: refreshToken,
        expiresIn: 3600,
        tokenType: 'Bearer',
      ),
    );
    await launch.markOnboardingSeen();
    await launch.markLanguageSeen();
    await launch.writeLocale(locale);

    Future<ProviderContainer> mount() async {
      final container = ProviderContainer(
        overrides: [
          sessionStoreProvider.overrideWithValue(session),
          launchStoreProvider.overrideWithValue(launch),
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
      return container;
    }

    Future<void> unmount(ProviderContainer container) async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      try {
        container.dispose();
      } catch (_) {}
    }

    Future<bool> homeVisible() async {
      return find.text(AppStrings.searchHint).evaluate().isNotEmpty ||
          find.byType(StorefrontCard).evaluate().isNotEmpty ||
          find.byKey(const Key('home-logo')).evaluate().isNotEmpty;
    }

    final first = await mount();
    try {
      for (var i = 0; i < 200; i++) {
        if (await homeVisible()) break;
        if (find.text(AppStrings.phoneTitle).evaluate().isNotEmpty) break;
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(
        await homeVisible(),
        isTrue,
        reason: 'Seeded secure session must reach home before remount',
      );
      expect(find.text(AppStrings.phoneTitle), findsNothing);
    } finally {
      await unmount(first);
    }

    // Fresh container; same secure stores — simulates process restart without wipe.
    final secondStore = SecureSessionStore();
    final secondLaunch = SecureLaunchStore();
    final persisted = await secondStore.read();
    expect(
      persisted?.accessToken,
      isNotEmpty,
      reason: 'SecureSessionStore must retain tokens across remount',
    );
    expect(await secondLaunch.readOnboardingSeen(), isTrue);
    expect(await secondLaunch.readLanguageSeen(), isTrue);

    final second = ProviderContainer(
      overrides: [
        sessionStoreProvider.overrideWithValue(secondStore),
        launchStoreProvider.overrideWithValue(secondLaunch),
        splashMinDurationProvider.overrideWithValue(Duration.zero),
        splashAnimateProvider.overrideWithValue(false),
      ],
    );
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: second,
        child: const SpeedyGoApp(),
      ),
    );
    await tester.pump();
    try {
      for (var i = 0; i < 200; i++) {
        if (await homeVisible()) break;
        if (find.text(AppStrings.phoneTitle).evaluate().isNotEmpty) break;
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(
        await homeVisible(),
        isTrue,
        reason: 'Remount must restore session to home without OTP',
      );
      expect(find.text(AppStrings.phoneTitle), findsNothing);
      expect(find.text(AppStrings.otpTitle), findsNothing);

      // ignore: avoid_print
      print(
        'CU_AUTH_RESTORE_PROVENANCE:${jsonEncode({
          'ok': true,
          'locale': locale,
          'platform': 'android',
          'secureStoragePersisted': true,
          'remountReachedHome': true,
          'otpRequired': false,
          'wipe': false,
        })}',
      );
    } finally {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      try {
        second.dispose();
      } catch (_) {}
    }
  });
}
