import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:speedygo_customer_app/app/app.dart';
import 'package:speedygo_customer_app/core/constants/app_strings.dart';
import 'package:speedygo_customer_app/core/storage/session_store.dart';
import 'package:speedygo_customer_app/features/account/presentation/account_delete_screen.dart';
import 'package:speedygo_customer_app/features/auth/application/session_providers.dart';
import 'package:speedygo_customer_app/features/auth/presentation/login_help_screen.dart';

import 'support/dev_otp_file.dart';

/// NATIVE_LIVE against :3000 / speedygo_dev — C01 guest help + C17 OTP delete cancel/invalid.
/// Uses production widgets; OTP from console file. Does not delete the journey account
/// unless CLOURE_ALLOW_DELETE=1 is set with a disposable phone.
void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  const evidenceDir =
      '/Users/mac/Downloads/speedygo_project/docs/audits/2026-11-23/CUSTOMER_MERCHANT_UI_CLOSURE/screenshots/after/native_live';

  Future<void> shot(String name) async {
    try {
      Directory(evidenceDir).createSync(recursive: true);
      await binding.takeScreenshot(name);
    } catch (_) {}
  }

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

  Future<void> skipToPhone(WidgetTester tester) async {
    await tester.pumpAndSettle();
    for (var i = 0; i < 50; i++) {
      if (find.text(AppStrings.languageTitle).evaluate().isNotEmpty ||
          find.text(AppStrings.welcomeDiscoverTitle).evaluate().isNotEmpty ||
          find.text(AppStrings.phoneTitle).evaluate().isNotEmpty) {
        break;
      }
      await tester.pump(const Duration(milliseconds: 100));
    }
    if (find.text(AppStrings.languageTitle).evaluate().isNotEmpty) {
      await tester.tap(
        find.widgetWithText(FilledButton, AppStrings.continueLabel),
      );
      await tester.pumpAndSettle();
    }
    if (find.text(AppStrings.welcomeDiscoverTitle).evaluate().isNotEmpty) {
      await tester.tap(find.text(AppStrings.skip));
      await tester.pumpAndSettle();
    }
    await pumpUntil(tester, find.text(AppStrings.phoneTitle));
  }

  testWidgets('C01 Besoin d aide opens guest help and preserves phone digits', (
    tester,
  ) async {
    final store = SecureSessionStore();
    await store.clear();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sessionStoreProvider.overrideWithValue(store),
          splashMinDurationProvider.overrideWithValue(Duration.zero),
          splashAnimateProvider.overrideWithValue(false),
        ],
        child: const SpeedyGoApp(),
      ),
    );
    await skipToPhone(tester);

    const typed = '550112233';
    await tester.enterText(find.byType(TextField), typed);
    await tester.pump();
    // Dismiss keyboard so sticky help CTA is hittable.
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pumpAndSettle();
    await shot('c01_phone_before_help');

    final helpFinder = find.text(AppStrings.needHelp);
    expect(helpFinder, findsOneWidget);
    await tester.ensureVisible(helpFinder);
    await tester.tap(helpFinder);
    await tester.pumpAndSettle();
    expect(find.byType(LoginHelpScreen), findsOneWidget);
    expect(find.text(AppStrings.loginHelpBody), findsOneWidget);
    // Configured contact OR honest empty fallback (never invented numbers).
    final hasPhone = find.byKey(const Key('login-help-phone')).evaluate().isNotEmpty;
    final hasEmail = find.byKey(const Key('login-help-email')).evaluate().isNotEmpty;
    final hasFallback =
        find.byKey(const Key('login-help-fallback')).evaluate().isNotEmpty;
    expect(hasPhone || hasEmail || hasFallback, isTrue);
    expect(find.text(AppStrings.helpUnavailable), findsNothing);
    await shot('c01_login_help');

    await tester.tap(find.byTooltip(AppStrings.back));
    await tester.pumpAndSettle();
    expect(find.text(AppStrings.phoneTitle), findsOneWidget);
    // Digits may be formatted with spaces — compare digit-only.
    final field = tester.widget<TextField>(find.byType(TextField));
    final digits = (field.controller?.text ?? '').replaceAll(RegExp(r'\D'), '');
    expect(digits.contains('550112233') || digits.endsWith('112233'), isTrue);
    await shot('c01_phone_after_back');
  });

  testWidgets('C17 delete UI cancel and invalid OTP keep session', (
    tester,
  ) async {
    final allowDelete =
        const String.fromEnvironment('CLOSURE_ALLOW_DELETE') == '1' ||
        Platform.environment['CLOSURE_ALLOW_DELETE'] == '1';
    // Prefer env override; else a valid DZ local mobile (9 digits) unused by auth_live.
    final disposable =
        Platform.environment['CLOSURE_DISPOSABLE_PHONE'] ?? '550667799';

    final store = SecureSessionStore();
    await store.clear();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sessionStoreProvider.overrideWithValue(store),
          splashMinDurationProvider.overrideWithValue(Duration.zero),
          splashAnimateProvider.overrideWithValue(false),
        ],
        child: const SpeedyGoApp(),
      ),
    );
    await skipToPhone(tester);

    await tester.enterText(find.byType(TextField), disposable);
    await tester.pump();
    await tester.ensureVisible(
      find.widgetWithText(FilledButton, AppStrings.continueLabel),
    );
    await tester.tap(
      find.widgetWithText(FilledButton, AppStrings.continueLabel),
    );
    await tester.pumpAndSettle();
    expect(find.text(AppStrings.otpTitle), findsOneWidget);

    final otpFile = speedyGoDevOtpFile();
    expect(otpFile.existsSync(), isTrue);
    final code = otpFile.readAsStringSync().trim();
    expect(RegExp(r'^\d{6}$').hasMatch(code), isTrue);

    await tester.enterText(find.byType(TextField), code);
    await tester.pump();
    await tester.tap(find.widgetWithText(FilledButton, AppStrings.verify));
    await tester.pumpAndSettle();

    if (find.text(AppStrings.welcomeDiscoverTitle).evaluate().isNotEmpty) {
      await tester.tap(find.text(AppStrings.skip));
      await tester.pumpAndSettle();
    }
    if (find.textContaining(AppStrings.fullNameLabel).evaluate().isNotEmpty) {
      await tester.enterText(find.byType(TextField), 'Closure Disposable');
      await tester.pump();
      await tester.tap(
        find.widgetWithText(FilledButton, AppStrings.continueLabel),
      );
      await tester.pumpAndSettle();
    }

    await tester.tap(find.byIcon(Icons.person_outline));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.byKey(const Key('account-delete')),
      240,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.byKey(const Key('account-delete')));
    await tester.pumpAndSettle();
    expect(find.byType(AccountDeleteScreen), findsOneWidget);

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

    await revealInDelete(find.byKey(const Key('account-delete-otp')));
    expect(find.textContaining('Mot de passe'), findsNothing);
    await shot('c17_delete_screen');

    // Cancel keeps hub/session
    await revealInDelete(find.byKey(const Key('account-delete-cancel')));
    await tester.tap(find.byKey(const Key('account-delete-cancel')).hitTestable());
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('account-hub')), findsOneWidget);

    // Re-open; request OTP then invalid code
    await tester.scrollUntilVisible(
      find.byKey(const Key('account-delete')),
      240,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.byKey(const Key('account-delete')));
    await tester.pumpAndSettle();
    expect(find.byType(AccountDeleteScreen), findsOneWidget);
    await revealInDelete(find.byKey(const Key('account-delete-request-otp')));
    await tester.tap(
      find.byKey(const Key('account-delete-request-otp')).hitTestable(),
    );
    await tester.pumpAndSettle();
    await revealInDelete(find.byKey(const Key('account-delete-otp')));
    await tester.enterText(find.byKey(const Key('account-delete-otp')), '000000');
    await tester.pump();
    await revealInDelete(find.byKey(const Key('account-delete-confirm')));
    await tester.tap(
      find.byKey(const Key('account-delete-confirm')).hitTestable(),
    );
    await tester.pumpAndSettle();
    expect(find.byType(AccountDeleteScreen), findsOneWidget);
    // Invalid OTP must not complete deletion / leave the signed-in hub.
    expect(find.byKey(const Key('account-hub')), findsNothing);
    expect(find.byKey(const Key('account-delete-error')), findsOneWidget);
    await shot('c17_invalid_otp');

    if (!allowDelete) {
      // Stop before destructive delete of a shared number.
      return;
    }
  });
}
