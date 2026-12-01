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
import 'package:speedygo_customer_app/features/orders/application/delivery_code_controller.dart';

import 'support/dev_otp_file.dart';

/// C12 FR — Customer opens delivery-code screen via Tracking entry (normal nav).
///
/// Expects API_SETUP order at ARRIVED_CUSTOMER in
/// `~/.speedygo/runtime/c12/native_order.json`.
/// Prefers seeded session from `C12_SESSION_FILE` (reuse; no OTP rotation).
/// Writes redacted provenance + gitignored plaintext code for Driver test.
void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  const apiBase = String.fromEnvironment(
    'API_BASE_URL',
    defaultValue: 'http://127.0.0.1:3000/api/v1',
  );
  const phoneDigits = String.fromEnvironment(
    'CLOSURE_CUSTOMER_PHONE',
    defaultValue: '549445162',
  );
  const runtimePath = String.fromEnvironment(
    'C12_NATIVE_ORDER_FILE',
    defaultValue: '',
  );
  const provenancePath = String.fromEnvironment(
    'C12_CUSTOMER_PROVENANCE',
    defaultValue: '',
  );
  const proofOutPath = String.fromEnvironment(
    'C12_NATIVE_PROOF_FILE',
    defaultValue: '',
  );
  const shotDirPath = String.fromEnvironment(
    'C12_SHOT_DIR',
    defaultValue: '',
  );
  const sessionFilePath = String.fromEnvironment(
    'C12_SESSION_FILE',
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

  Future<void> dumpVisibleTexts(WidgetTester tester, String label) async {
    final texts = find
        .byType(Text)
        .evaluate()
        .map((e) => (e.widget as Text).data)
        .whereType<String>()
        .where((t) => t.trim().isNotEmpty)
        .take(40)
        .toList();
    // ignore: avoid_print
    print('C12_UI_DUMP[$label]=$texts');
  }

  testWidgets('C12 Customer delivery-code via tracking', (tester) async {
    final locale = localeCode == 'ar' ? 'ar' : 'fr';
    AppStrings.bind(locale);
    final order = loadOrder();
    final orderId = order['orderId'] as String;
    final publicRef = order['publicReference'] as String?;
    final provenance = <String, dynamic>{
      'at': DateTime.now().toUtc().toIso8601String(),
      'evidenceClass': 'NATIVE_LIVE',
      'locale': locale,
      'navClass': 'normal_tracking_entry',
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
    final store = MemorySessionStore();
    final launch = MemoryLaunchStore(
      onboardingSeen: true,
      languageSeen: true,
      locale: locale,
    );
    if (seeded != null) {
      await store.write(seeded);
    }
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
    for (var i = 0; i < 80; i++) {
      await tester.pump(const Duration(milliseconds: 100));
      if (find.text(AppStrings.searchHint).evaluate().isNotEmpty) break;
      if (find.text(AppStrings.phoneTitle).evaluate().isNotEmpty) break;
      if (find.text(AppStrings.languageTitle).evaluate().isNotEmpty) {
        await tester.tap(
          find.widgetWithText(FilledButton, AppStrings.continueLabel),
        );
        await tester.pump(const Duration(milliseconds: 300));
      }
      if (find.text(AppStrings.welcomeDiscoverTitle).evaluate().isNotEmpty) {
        await tester.tap(find.text(AppStrings.skip));
        await tester.pump(const Duration(milliseconds: 300));
      }
    }

    if (find.text(AppStrings.searchHint).evaluate().isEmpty) {
      // Fallback OTP path only when session reuse did not land on home.
      if (find.text(AppStrings.phoneTitle).evaluate().isEmpty) {
        await dumpVisibleTexts(tester, 'pre_phone');
        fail('Neither home nor phone screen after restore');
      }
      await tester.enterText(find.byType(TextField).first, phoneDigits);
      await tester.pump();
      final otpFile = speedyGoDevOtpFile();
      final before =
          otpFile.existsSync() ? otpFile.readAsStringSync().trim() : '';
      await tester.ensureVisible(
        find.widgetWithText(FilledButton, AppStrings.continueLabel),
      );
      await tester.tap(
        find.widgetWithText(FilledButton, AppStrings.continueLabel),
      );
      var sawOtp = false;
      for (var i = 0; i < 80; i++) {
        await tester.pump(const Duration(milliseconds: 150));
        if (find.text(AppStrings.otpTitle).evaluate().isNotEmpty) {
          sawOtp = true;
          break;
        }
      }
      if (!sawOtp) {
        await dumpVisibleTexts(tester, 'post_continuer');
        fail('OTP screen did not appear after Continuer (Nest/OTP?)');
      }
      String? otp;
      for (var i = 0; i < 80; i++) {
        if (otpFile.existsSync()) {
          final cur = otpFile.readAsStringSync().trim();
          if (cur.isNotEmpty &&
              cur != before &&
              RegExp(r'^\d{6}$').hasMatch(cur)) {
            otp = cur;
            break;
          }
        }
        await tester.pump(const Duration(milliseconds: 150));
      }
      expect(otp, isNotNull, reason: 'console OTP for Customer');
      await tester.enterText(find.byType(TextField), otp!);
      await tester.pump();
      await tester.tap(find.widgetWithText(FilledButton, AppStrings.verify));
      await tester.pump(const Duration(seconds: 2));
      if (find.text(AppStrings.welcomeDiscoverTitle).evaluate().isNotEmpty) {
        await tester.tap(find.text(AppStrings.skip));
        await tester.pump(const Duration(milliseconds: 300));
      }
      step('login_otp', extra: {'device': 'native_customer', 'mode': 'otp'});
    } else {
      step(
        'login_session_reuse',
        extra: {'device': 'native_customer', 'mode': 'seeded_session'},
      );
    }

    final container = ProviderScope.containerOf(
      tester.element(find.byType(SpeedyGoApp)),
    );

    // Reach home, then open tracking for the API_SETUP order (normal product route).
    await pumpUntil(tester, find.text(AppStrings.searchHint), ticks: 120);
    final homeContext = tester.element(find.text(AppStrings.searchHint).first);
    GoRouter.of(homeContext).push(AppRoutes.orderTracking(orderId));
    await tester.pump();
    step('tracking_opened', extra: {'orderId': orderId});

    await pumpUntil(
      tester,
      find.byKey(const Key('tracking-open-delivery-code')),
      ticks: 100,
    );
    await shot('c12_${locale}_customer_tracking_cta');
    await tester.tap(find.byKey(const Key('tracking-open-delivery-code')));
    await tester.pump(const Duration(seconds: 2));

    await pumpUntil(
      tester,
      find.text(AppStrings.deliveryCodeScreenTitle),
      ticks: 80,
    );
    step('delivery_code_screen');

    // Wait for controller to load proof.
    String? code;
    for (var i = 0; i < 80; i++) {
      final state = container.read(deliveryCodeControllerProvider(orderId));
      final proof = state.proof;
      if (proof != null &&
          proof.deliveryCode is String &&
          (proof.deliveryCode as String).length == 4) {
        code = proof.deliveryCode as String;
        break;
      }
      await tester.pump(const Duration(milliseconds: 200));
    }
    expect(code, isNotNull, reason: 'Customer receipt code visible');
    expect(find.text(code!), findsWidgets);
    await shot('c12_${locale}_customer_delivery_code');
    step('code_visible', extra: {'codeLen': code.length});

    // Persist plaintext only to gitignored runtime for Driver test.
    final home = Platform.environment['HOME'] ?? '';
    final proofPath = proofOutPath.isNotEmpty
        ? proofOutPath
        : '$home/.speedygo/runtime/c12/native_proof.json';
    File(proofPath).writeAsStringSync(
      jsonEncode({
        'orderId': orderId,
        'publicReference': publicRef,
        'deliveryCode': code,
        'assignmentId': order['assignmentId'],
        'payableMinor': order['payableMinor'],
        'at': DateTime.now().toUtc().toIso8601String(),
      }),
    );
    File(proofPath).setLastModifiedSync(DateTime.now());

    if (provenancePath.isNotEmpty) {
      File(provenancePath).writeAsStringSync(
        const JsonEncoder.withIndent('  ').convert(provenance),
      );
    }
    // Phase marker for host screenshots
    File('/tmp/c12_customer_phase.txt').writeAsStringSync('done\n');
  }, timeout: const Timeout(Duration(minutes: 12)));
}
