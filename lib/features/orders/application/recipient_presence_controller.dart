import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';
import 'package:speedygo_customer_app/core/constants/app_strings.dart';
import 'package:speedygo_customer_app/core/errors/app_exception.dart';
import 'package:speedygo_customer_app/features/addresses/application/address_controller.dart';
import 'package:speedygo_customer_app/features/addresses/data/location_client.dart';
import 'package:speedygo_customer_app/features/auth/application/auth_infrastructure.dart';
import 'package:speedygo_customer_app/features/orders/data/recipient_presence_api.dart';
import 'package:speedygo_customer_app/features/orders/data/recipient_presence_models.dart';

class RecipientPresenceUiState {
  const RecipientPresenceUiState({
    this.loading = false,
    this.sharing = false,
    this.snapshot,
    this.error,
    this.remainingLabel,
  });

  final bool loading;
  final bool sharing;
  final RecipientPresenceSnapshot? snapshot;
  final String? error;
  final String? remainingLabel;

  RecipientPresenceUiState copyWith({
    bool? loading,
    bool? sharing,
    RecipientPresenceSnapshot? snapshot,
    String? error,
    String? remainingLabel,
    bool clearError = false,
    bool clearSnapshot = false,
  }) {
    return RecipientPresenceUiState(
      loading: loading ?? this.loading,
      sharing: sharing ?? this.sharing,
      snapshot: clearSnapshot ? null : (snapshot ?? this.snapshot),
      error: clearError ? null : (error ?? this.error),
      remainingLabel: remainingLabel ?? this.remainingLabel,
    );
  }
}

final recipientPresenceApiProvider = Provider<RecipientPresenceClient>((ref) {
  return RecipientPresenceApi(ref.watch(authInfrastructureProvider).dio);
});

final recipientPresenceControllerProvider = NotifierProvider.autoDispose
    .family<RecipientPresenceController, RecipientPresenceUiState, String>(
  RecipientPresenceController.new,
);

class RecipientPresenceController extends Notifier<RecipientPresenceUiState> {
  RecipientPresenceController(this.orderId);

  final String orderId;

  StreamSubscription<Position>? _gpsSub;
  Timer? _ticker;
  var _publishBusy = false;

  @override
  RecipientPresenceUiState build() {
    ref.onDispose(() {
      unawaited(_stopGps());
      _ticker?.cancel();
    });
    Future<void>.microtask(() {
      if (!ref.mounted) {
        return;
      }
      unawaited(refresh());
    });
    return const RecipientPresenceUiState(loading: true);
  }

  Future<void> refresh() async {
    state = state.copyWith(loading: true, clearError: true);
    try {
      final snap = await ref.read(recipientPresenceApiProvider).get(orderId);
      if (!ref.mounted) {
        return;
      }
      _applySnapshot(snap);
    } catch (error) {
      if (!ref.mounted) {
        return;
      }
      state = state.copyWith(
        loading: false,
        error: _message(error),
      );
    }
  }

  Future<void> startSharing() async {
    if (state.loading || state.sharing) {
      return;
    }
    state = state.copyWith(loading: true, clearError: true);
    final client = ref.read(locationClientProvider);
    try {
      final access = await client.requestAccess();
      if (access != LocationAccess.granted) {
        state = state.copyWith(
          loading: false,
          error: AppStrings.locationGpsDenied,
        );
        return;
      }
      final snap = await ref.read(recipientPresenceApiProvider).start(orderId);
      if (!ref.mounted) {
        return;
      }
      _applySnapshot(snap);
      await _startGps();
    } catch (error) {
      if (!ref.mounted) {
        return;
      }
      state = state.copyWith(loading: false, error: _message(error));
    }
  }

  Future<void> stopSharing() async {
    state = state.copyWith(loading: true, clearError: true);
    await _stopGps();
    try {
      final snap = await ref.read(recipientPresenceApiProvider).stop(orderId);
      if (!ref.mounted) {
        return;
      }
      _applySnapshot(snap);
    } catch (error) {
      if (!ref.mounted) {
        return;
      }
      state = state.copyWith(loading: false, error: _message(error));
    }
  }

  void _applySnapshot(RecipientPresenceSnapshot snap) {
    final sharing = snap.isSharing;
    state = state.copyWith(
      loading: false,
      sharing: sharing,
      snapshot: snap,
      remainingLabel: _formatRemaining(snap.remainingMs),
      clearError: true,
    );
    _ticker?.cancel();
    if (sharing && snap.expiresAt != null) {
      _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
        if (!ref.mounted) {
          return;
        }
        final expires = DateTime.tryParse(snap.expiresAt!);
        if (expires == null) {
          return;
        }
        final remaining = expires.difference(DateTime.now()).inMilliseconds;
        if (remaining <= 0) {
          unawaited(_stopGps());
          state = state.copyWith(
            sharing: false,
            remainingLabel: _formatRemaining(0),
            snapshot: RecipientPresenceSnapshot(
              orderId: snap.orderId,
              status: 'ENDED',
              endReason: 'EXPIRED',
            ),
          );
          _ticker?.cancel();
          return;
        }
        state = state.copyWith(remainingLabel: _formatRemaining(remaining));
      });
    }
    if (!sharing) {
      unawaited(_stopGps());
    }
  }

  Future<void> _startGps() async {
    await _stopGps();
    _gpsSub = Geolocator.getPositionStream(
      locationSettings: const LocationSettings(
        accuracy: LocationAccuracy.high,
        distanceFilter: 8,
      ),
    ).listen((position) {
      unawaited(_publish(position));
    });
  }

  Future<void> _publish(Position position) async {
    if (_publishBusy || !state.sharing) {
      return;
    }
    if (position.accuracy > 100) {
      return;
    }
    _publishBusy = true;
    try {
      await ref.read(recipientPresenceApiProvider).publishLocation(
            orderId: orderId,
            latitude: position.latitude,
            longitude: position.longitude,
            accuracyMeters: position.accuracy,
          );
    } catch (_) {
      // Keep sharing; next sample may succeed. Avoid logging coordinates.
    } finally {
      _publishBusy = false;
    }
  }

  Future<void> _stopGps() async {
    await _gpsSub?.cancel();
    _gpsSub = null;
  }

  String _formatRemaining(int? remainingMs) {
    if (remainingMs == null) {
      return '';
    }
    final totalSec = (remainingMs / 1000).floor().clamp(0, 24 * 3600);
    final minutes = totalSec ~/ 60;
    final seconds = totalSec % 60;
    return '${minutes.toString().padLeft(2, '0')}:'
        '${seconds.toString().padLeft(2, '0')}';
  }

  String _message(Object error) {
    if (error is AppException) {
      return error.message;
    }
    return AppStrings.unexpected;
  }
}
