import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:speedygo_customer_app/app/app.dart';
import 'package:speedygo_customer_app/core/constants/app_strings.dart';
import 'package:speedygo_customer_app/core/storage/session_store.dart';
import 'package:speedygo_customer_app/core/utils/phone_input.dart';
import 'package:speedygo_customer_app/features/account/presentation/account_delete_screen.dart';
import 'package:speedygo_customer_app/features/auth/application/session_controller.dart';
import 'package:speedygo_customer_app/features/auth/application/session_providers.dart';
import 'package:speedygo_customer_app/features/auth/data/models.dart';
import 'package:speedygo_customer_app/features/catalog/presentation/widgets/storefront_card.dart';

/// CU-ACCOUNT — hub (profil_speedygo_1), edit fullName, phone RO, C17 cancel/invalid.
/// Does not perform disposable full delete.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  const localeCode = String.fromEnvironment(
    'CLOSURE_LOCALE',
    defaultValue: 'fr',
  );
  const accessToken = String.fromEnvironment('C12_ACCESS_TOKEN');
  const refreshToken = String.fromEnvironment('C12_REFRESH_TOKEN');
  const nameSuffix = String.fromEnvironment(
    'CU_ACCOUNT_NAME_SUFFIX',
    defaultValue: 'A',
  );

  testWidgets('CU-ACCOUNT hub edit phoneRO C17 cancel invalid', (tester) async {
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

    Future<void> pumpUntil(Finder finder, {int ticks = 200}) async {
      for (var i = 0; i < ticks; i++) {
        if (finder.evaluate().isNotEmpty) return;
        await tester.pump(const Duration(milliseconds: 100));
      }
      fail('Timed out waiting for $finder');
    }

    Future<void> revealInHub(Finder target) async {
      final list = find.descendant(
        of: find.byKey(const Key('account-hub')),
        matching: find.byType(Scrollable),
      );
      expect(list, findsWidgets);
      for (var i = 0; i < 20; i++) {
        if (target.hitTestable().evaluate().isNotEmpty) return;
        await tester.drag(list.first, const Offset(0, -240));
        await tester.pumpAndSettle();
      }
      expect(target.hitTestable(), findsOneWidget);
    }

    Future<void> revealInDelete(Finder target) async {
      final list = find.descendant(
        of: find.byType(AccountDeleteScreen),
        matching: find.byType(ListView),
      );
      expect(list, findsOneWidget);
      for (var i = 0; i < 16; i++) {
        if (target.hitTestable().evaluate().isNotEmpty) return;
        await tester.drag(list, const Offset(0, -220));
        await tester.pumpAndSettle();
      }
      expect(target.hitTestable(), findsOneWidget);
    }

    try {
      for (var i = 0; i < 200; i++) {
        if (find.text(AppStrings.searchHint).evaluate().isNotEmpty ||
            find.byType(StorefrontCard).evaluate().isNotEmpty ||
            find.byKey(const Key('home-logo')).evaluate().isNotEmpty) {
          break;
        }
        if (find.text(AppStrings.phoneTitle).evaluate().isNotEmpty) break;
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(
        find.text(AppStrings.searchHint).evaluate().isNotEmpty ||
            find.byType(StorefrontCard).evaluate().isNotEmpty ||
            find.byKey(const Key('home-logo')).evaluate().isNotEmpty,
        isTrue,
        reason: 'Seeded session must reach home',
      );

      await tester.tap(find.byIcon(Icons.person_outline));
      await tester.pumpAndSettle();
      await pumpUntil(find.byKey(const Key('account-hub')));

      expect(find.byKey(const Key('account-profile-header')), findsOneWidget);
      expect(find.byKey(const Key('account-display-name')), findsOneWidget);
      expect(find.byKey(const Key('account-phone-readonly')), findsOneWidget);

      // Phone is display-only on the hub (no TextField for identity phone).
      expect(
        find.descendant(
          of: find.byKey(const Key('account-profile-header')),
          matching: find.byType(TextField),
        ),
        findsNothing,
      );
      final phoneText = tester
          .widget<Text>(find.byKey(const Key('account-phone-readonly')))
          .data;
      expect(phoneText, isNotNull);
      expect(phoneText!.contains('*'), isTrue);
      // Masked form must match PhoneInput helper (not raw E.164).
      final sessionPhone =
          container.read(sessionControllerProvider).signedInPhone;
      expect(sessionPhone, isNotNull);
      expect(phoneText, PhoneInput.maskInternational(sessionPhone!));

      final editedName = 'Closure Account $nameSuffix $locale';
      await tester.tap(find.byKey(const Key('account-edit-name')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('account-edit-name-dialog')), findsOneWidget);
      await tester.enterText(
        find.byKey(const Key('account-fullname-field')),
        editedName,
      );
      await tester.pump();
      await tester.tap(find.byKey(const Key('account-save-name')));
      await tester.pumpAndSettle();

      for (var i = 0; i < 80; i++) {
        final shown = container.read(sessionControllerProvider).customer
            ?.displayName;
        if (shown == editedName) break;
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(
        container.read(sessionControllerProvider).customer?.displayName,
        editedName,
      );
      expect(find.text(editedName), findsOneWidget);
      // Phone still RO after name edit.
      expect(find.byKey(const Key('account-phone-readonly')), findsOneWidget);
      expect(
        find.descendant(
          of: find.byKey(const Key('account-profile-header')),
          matching: find.byType(TextField),
        ),
        findsNothing,
      );

      // C17 — cancel keeps hub; invalid OTP keeps session (no full delete).
      await revealInHub(find.byKey(const Key('account-delete')));
      await tester.tap(find.byKey(const Key('account-delete')).hitTestable());
      await tester.pumpAndSettle();
      expect(find.byType(AccountDeleteScreen), findsOneWidget);

      await revealInDelete(find.byKey(const Key('account-delete-cancel')));
      await tester.tap(
        find.byKey(const Key('account-delete-cancel')).hitTestable(),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('account-hub')), findsOneWidget);

      await revealInHub(find.byKey(const Key('account-delete')));
      await tester.tap(find.byKey(const Key('account-delete')).hitTestable());
      await tester.pumpAndSettle();
      expect(find.byType(AccountDeleteScreen), findsOneWidget);
      final reason = find.byKey(const Key('account-delete-reason-other'));
      if (reason.evaluate().isNotEmpty) {
        await revealInDelete(reason);
        await tester.tap(reason.hitTestable());
        await tester.pump(const Duration(milliseconds: 200));
      }

      await revealInDelete(find.byKey(const Key('account-delete-request-otp')));
      await tester.tap(
        find.byKey(const Key('account-delete-request-otp')).hitTestable(),
      );
      // Bound pumps only — cooldown ticker makes pumpAndSettle hang.
      for (var i = 0; i < 50; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      // Rate-limit surfaces as account-delete-error without enabling confirm.
      if (find.byKey(const Key('account-delete-error')).evaluate().isNotEmpty) {
        fail(
          'C17 OTP request failed before invalid-code proof: '
          '${tester.widget<Text>(find.byKey(const Key('account-delete-error'))).data}',
        );
      }

      await revealInDelete(find.byKey(const Key('account-delete-otp')));
      await tester.enterText(
        find.byKey(const Key('account-delete-otp')),
        '000000',
      );
      await tester.pump();
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pump(const Duration(milliseconds: 300));
      await revealInDelete(find.byKey(const Key('account-delete-confirm')));
      final confirm = find.byKey(const Key('account-delete-confirm'));
      final confirmBtn = tester.widget<FilledButton>(confirm);
      expect(
        confirmBtn.onPressed,
        isNotNull,
        reason: 'Confirm must enable after OTP request + 6 digits',
      );
      // Invoke directly — avoid flaky hit-testing over keyboard/scroll chrome.
      confirmBtn.onPressed!();
      // Real HTTP + interceptor; allow up to receiveTimeout.
      for (var i = 0; i < 250; i++) {
        await tester.pump(const Duration(milliseconds: 100));
        if (find
            .byKey(const Key('account-delete-error'))
            .evaluate()
            .isNotEmpty) {
          break;
        }
        if (i == 30 || i == 80 || i == 150) {
          final list = find.descendant(
            of: find.byType(AccountDeleteScreen),
            matching: find.byType(ListView),
          );
          if (list.evaluate().isNotEmpty) {
            await tester.drag(list, const Offset(0, -240));
          }
        }
      }
      expect(find.byType(AccountDeleteScreen), findsOneWidget);
      expect(find.byKey(const Key('account-hub')), findsNothing);
      expect(find.byKey(const Key('account-delete-error')), findsOneWidget);
      expect(find.text(AppStrings.phoneTitle), findsNothing);

      // ignore: avoid_print
      print(
        'CU_ACCOUNT_PROVENANCE:${jsonEncode({
          'ok': true,
          'locale': locale,
          'platform': 'android',
          'hub': true,
          'editFullName': true,
          'phoneReadonly': true,
          'c17Cancel': true,
          'c17InvalidOtp': true,
          'fullDelete': false,
          'editedName': editedName,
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
