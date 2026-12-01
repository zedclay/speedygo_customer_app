import 'dart:async';
import 'dart:convert';
import 'dart:io';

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
import 'package:speedygo_customer_app/features/notifications/application/customer_push_controller.dart';
import 'package:speedygo_customer_app/features/notifications/data/push_messaging_gateway.dart';

/// Android FCM live: register token with injected UAT session; observe FG hint.
/// Tokens come from --dart-define-from-file (never logged). Evidence via marker file.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  const accessToken = String.fromEnvironment('C12_ACCESS_TOKEN');
  const refreshToken = String.fromEnvironment('C12_REFRESH_TOKEN');
  const evidencePath = String.fromEnvironment(
    'CU_PUSH_EVIDENCE_PATH',
    defaultValue: '/tmp/cu_android_fcm_evidence.json',
  );
  const waitFgSeconds = int.fromEnvironment(
    'CU_PUSH_WAIT_FG_SECONDS',
    defaultValue: 90,
  );

  testWidgets('Android FCM register + foreground hint', (tester) async {
    expect(accessToken, isNotEmpty, reason: 'C12_ACCESS_TOKEN required');
    expect(refreshToken, isNotEmpty, reason: 'C12_REFRESH_TOKEN required');
    AppStrings.bind('fr');

    final push = await FirebasePushMessagingGateway.bootstrap();
    final evidence = <String, Object?>{
      'app': 'customer',
      'firebaseAvailable': push.isAvailable,
      'platform': push.platform,
    };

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
        pushMessagingGatewayProvider.overrideWithValue(push),
        sessionStoreProvider.overrideWithValue(session),
        launchStoreProvider.overrideWithValue(
          MemoryLaunchStore(
            onboardingSeen: true,
            languageSeen: true,
            locale: 'fr',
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

    for (var i = 0; i < 200; i++) {
      if (find.text(AppStrings.searchHint).evaluate().isNotEmpty ||
          find.byType(StorefrontCard).evaluate().isNotEmpty ||
          find.byKey(const Key('home-logo')).evaluate().isNotEmpty) {
        break;
      }
      await tester.pump(const Duration(milliseconds: 100));
    }

    PushRegistrationStatus? reg;
    for (var i = 0; i < 120; i++) {
      final state = container.read(customerPushControllerProvider);
      reg = state.registration;
      evidence['authorization'] = state.authorization.name;
      evidence['registration'] = state.registration.name;
      evidence['available'] = state.available;
      if (state.registration == PushRegistrationStatus.registered ||
          state.registration == PushRegistrationStatus.permissionDenied ||
          state.registration == PushRegistrationStatus.tokenUnavailable ||
          state.registration == PushRegistrationStatus.failed) {
        break;
      }
      await tester.pump(const Duration(milliseconds: 500));
    }

    void emitEvidence() {
      // Device sandbox cannot write host /tmp — use logcat marker only.
      // ignore: avoid_print
      print('CU_PUSH_EVIDENCE_JSON=${jsonEncode(evidence)}');
      try {
        File(evidencePath).writeAsStringSync(
          '${jsonEncode(evidence)}\n',
          flush: true,
        );
      } catch (_) {
        // Host path may be unwritable from the Android process.
      }
    }

    emitEvidence();
    expect(push.isAvailable, isTrue);
    expect(reg, PushRegistrationStatus.registered);

    // Wait for optional foreground push (host sends after registration).
    final fg = Completer<PushOrderHint>();
    final sub = push.onForegroundHint.listen((h) {
      if (!fg.isCompleted) fg.complete(h);
    });
    try {
      final hint = await fg.future.timeout(Duration(seconds: waitFgSeconds));
      evidence['foregroundHint'] = {
        'type': hint.type,
        'orderIdPrefix': hint.orderId.substring(0, 8),
        'hasNotificationId': hint.notificationId != null,
      };
    } on TimeoutException {
      evidence['foregroundHint'] = null;
      evidence['foregroundTimeoutSec'] = waitFgSeconds;
    } finally {
      await sub.cancel();
    }

    emitEvidence();
  });
}
