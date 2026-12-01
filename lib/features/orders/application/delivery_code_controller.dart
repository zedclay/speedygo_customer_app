/// CU036 — Controller for the Customer delivery proof (code) screen.

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:speedygo_customer_app/core/errors/app_exception.dart';
import 'package:speedygo_customer_app/features/auth/application/auth_infrastructure.dart';
import 'package:speedygo_customer_app/features/orders/data/delivery_proof_api.dart';
import 'package:speedygo_customer_app/features/orders/data/delivery_proof_models.dart';

enum DeliveryCodeLoadStatus { idle, loading, ready, error }

class DeliveryCodeState {
  const DeliveryCodeState({
    this.loadStatus = DeliveryCodeLoadStatus.idle,
    this.proof,
    this.errorMessage,
    this.errorCode,
    this.regenerating = false,
  });

  final DeliveryCodeLoadStatus loadStatus;
  final CustomerDeliveryProof? proof;
  final String? errorMessage;
  final String? errorCode;
  final bool regenerating;

  bool get isLoading => loadStatus == DeliveryCodeLoadStatus.loading;
  bool get hasError => loadStatus == DeliveryCodeLoadStatus.error;

  DeliveryCodeState copyWith({
    DeliveryCodeLoadStatus? loadStatus,
    CustomerDeliveryProof? proof,
    bool clearProof = false,
    String? errorMessage,
    String? errorCode,
    bool clearError = false,
    bool? regenerating,
  }) {
    return DeliveryCodeState(
      loadStatus: loadStatus ?? this.loadStatus,
      proof: clearProof ? null : (proof ?? this.proof),
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
      errorCode: clearError ? null : (errorCode ?? this.errorCode),
      regenerating: regenerating ?? this.regenerating,
    );
  }
}

final _deliveryProofClientProvider = Provider<DeliveryProofClient>((ref) {
  return DeliveryProofApi(dio: ref.watch(authInfrastructureProvider).dio);
});

/// Family by orderId so each order has its own independent controller.
final deliveryCodeControllerProvider = NotifierProvider.family<
    DeliveryCodeController, DeliveryCodeState, String>(
  DeliveryCodeController.new,
);

class DeliveryCodeController extends Notifier<DeliveryCodeState> {
  DeliveryCodeController(this._orderId);

  final String _orderId;

  @override
  DeliveryCodeState build() => const DeliveryCodeState();

  DeliveryProofClient get _api => ref.read(_deliveryProofClientProvider);

  Future<void> load() async {
    state = state.copyWith(
      loadStatus: DeliveryCodeLoadStatus.loading,
      clearError: true,
    );
    try {
      final proof = await _api.getOrIssue(_orderId);
      state = state.copyWith(
        loadStatus: DeliveryCodeLoadStatus.ready,
        proof: proof,
        clearError: true,
      );
    } on AppException catch (error) {
      state = state.copyWith(
        loadStatus: DeliveryCodeLoadStatus.error,
        errorMessage: error.message,
        errorCode: error.code,
      );
    }
  }

  Future<void> regenerate() async {
    if (state.regenerating) return;
    state = state.copyWith(regenerating: true, clearError: true);
    try {
      final proof = await _api.regenerate(_orderId);
      state = state.copyWith(
        loadStatus: DeliveryCodeLoadStatus.ready,
        proof: proof,
        regenerating: false,
        clearError: true,
      );
    } on AppException catch (error) {
      state = state.copyWith(
        regenerating: false,
        loadStatus: DeliveryCodeLoadStatus.error,
        errorMessage: error.message,
        errorCode: error.code,
      );
    }
  }
}
