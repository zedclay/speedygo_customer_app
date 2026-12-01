import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:speedygo_customer_app/core/constants/app_strings.dart';
import 'package:speedygo_customer_app/features/orders/application/delivery_code_controller.dart';

/// CU036 — Customer delivery proof screen.
///
/// Shows a 4-digit code the Customer uses to verify delivery completion
/// to the Driver. Code is bound to the current Driver assignment.
/// Security note: shown only to the owning Customer; share only face-to-face.
class OrderDeliveryCodeScreen extends ConsumerStatefulWidget {
  const OrderDeliveryCodeScreen({required this.orderId, super.key});

  final String orderId;

  @override
  ConsumerState<OrderDeliveryCodeScreen> createState() =>
      _OrderDeliveryCodeScreenState();
}

class _OrderDeliveryCodeScreenState
    extends ConsumerState<OrderDeliveryCodeScreen> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      ref
          .read(deliveryCodeControllerProvider(widget.orderId).notifier)
          .load();
    });
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(deliveryCodeControllerProvider(widget.orderId));

    return Scaffold(
      appBar: AppBar(
        title: Text(AppStrings.deliveryCodeScreenTitle),
        centerTitle: true,
      ),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(24.0),
          child: _buildBody(context, state),
        ),
      ),
    );
  }

  Widget _buildBody(BuildContext context, DeliveryCodeState state) {
    if (state.isLoading) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const CircularProgressIndicator.adaptive(),
            const SizedBox(height: 16),
            Text(AppStrings.deliveryCodeLoadingLabel),
          ],
        ),
      );
    }

    if (state.hasError) {
      final code = state.errorCode ?? '';
      final isEligibilityError = code == 'DELIVERY_PROOF_INVALID_STATE';
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              isEligibilityError ? Icons.lock_clock_outlined : Icons.error_outline,
              size: 48,
              color: isEligibilityError
                  ? Theme.of(context).colorScheme.secondary
                  : Theme.of(context).colorScheme.error,
            ),
            const SizedBox(height: 16),
            Text(
              isEligibilityError
                  ? AppStrings.deliveryCodeNotEligible
                  : (state.errorMessage ?? AppStrings.deliveryCodeLoadError),
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodyMedium,
            ),
            const SizedBox(height: 24),
            if (!isEligibilityError)
              FilledButton(
                onPressed: () => ref
                    .read(deliveryCodeControllerProvider(widget.orderId).notifier)
                    .load(),
                child: const Text('Réessayer'),
              ),
          ],
        ),
      );
    }

    final proof = state.proof;
    if (proof == null) {
      return const SizedBox.shrink();
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        const SizedBox(height: 16),
        Text(
          AppStrings.deliveryCodeScreenSubtitle,
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.bodyLarge,
        ),
        const SizedBox(height: 32),
        _DeliveryCodeCard(proof: proof, orderId: widget.orderId),
        const SizedBox(height: 24),
        _ExpiryRow(proof: proof),
        const SizedBox(height: 8),
        if (proof.attemptsRemaining < 5)
          _AttemptsRow(attemptsRemaining: proof.attemptsRemaining),
        const SizedBox(height: 32),
        _ShareWarningBanner(),
        const SizedBox(height: 24),
        _RegenerateButton(
          orderId: widget.orderId,
          regenerating: state.regenerating,
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Sub-widgets
// ---------------------------------------------------------------------------

class _DeliveryCodeCard extends StatelessWidget {
  const _DeliveryCodeCard({required this.proof, required this.orderId});

  final dynamic proof;
  final String orderId;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      elevation: 4,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 32, horizontal: 48),
        child: Column(
          children: [
            Text(
              proof.deliveryCode as String,
              style: theme.textTheme.displayLarge?.copyWith(
                fontWeight: FontWeight.bold,
                letterSpacing: 16,
                color: theme.colorScheme.primary,
              ),
            ),
            const SizedBox(height: 12),
            GestureDetector(
              onTap: () {
                Clipboard.setData(
                  ClipboardData(text: proof.deliveryCode as String),
                );
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text('Code copié'),
                    duration: const Duration(seconds: 2),
                  ),
                );
              },
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.copy, size: 16, color: theme.colorScheme.primary),
                  const SizedBox(width: 4),
                  Text(
                    'Copier',
                    style: TextStyle(
                      color: theme.colorScheme.primary,
                      fontSize: 13,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ExpiryRow extends StatelessWidget {
  const _ExpiryRow({required this.proof});

  final dynamic proof;

  @override
  Widget build(BuildContext context) {
    DateTime? expiry;
    try {
      expiry = DateTime.parse(proof.expiresAt as String);
    } catch (_) {}

    final expired = expiry != null && expiry.isBefore(DateTime.now());
    final timeLabel = expiry != null
        ? '${expiry.hour.toString().padLeft(2, '0')}:${expiry.minute.toString().padLeft(2, '0')}'
        : '—';

    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Icon(
          expired ? Icons.warning_amber_rounded : Icons.access_time,
          size: 16,
          color: expired
              ? Theme.of(context).colorScheme.error
              : Theme.of(context).colorScheme.onSurfaceVariant,
        ),
        const SizedBox(width: 6),
        Text(
          expired
              ? AppStrings.deliveryCodeExpired
              : '${AppStrings.deliveryCodeExpiry} $timeLabel',
          style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: expired
                    ? Theme.of(context).colorScheme.error
                    : Theme.of(context).colorScheme.onSurfaceVariant,
              ),
        ),
      ],
    );
  }
}

class _AttemptsRow extends StatelessWidget {
  const _AttemptsRow({required this.attemptsRemaining});

  final int attemptsRemaining;

  @override
  Widget build(BuildContext context) {
    final lowAttempts = attemptsRemaining <= 2;
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Icon(
          Icons.warning_amber_rounded,
          size: 16,
          color: lowAttempts
              ? Theme.of(context).colorScheme.error
              : Theme.of(context).colorScheme.onSurfaceVariant,
        ),
        const SizedBox(width: 6),
        Text(
          '$attemptsRemaining ${AppStrings.deliveryCodeAttemptsLeft}',
          style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: lowAttempts
                    ? Theme.of(context).colorScheme.error
                    : Theme.of(context).colorScheme.onSurfaceVariant,
              ),
        ),
      ],
    );
  }
}

class _ShareWarningBanner extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.secondaryContainer,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            Icons.info_outline,
            size: 18,
            color: Theme.of(context).colorScheme.onSecondaryContainer,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              AppStrings.deliveryCodeShareWarning,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: Theme.of(context).colorScheme.onSecondaryContainer,
                  ),
            ),
          ),
        ],
      ),
    );
  }
}

class _RegenerateButton extends ConsumerWidget {
  const _RegenerateButton({
    required this.orderId,
    required this.regenerating,
  });

  final String orderId;
  final bool regenerating;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return OutlinedButton.icon(
      onPressed: regenerating
          ? null
          : () async {
              final confirmed = await showDialog<bool>(
                context: context,
                builder: (ctx) => AlertDialog(
                  title: Text(AppStrings.deliveryCodeRegenerateLabel),
                  content: Text(AppStrings.deliveryCodeRegenerateWarning),
                  actions: [
                    TextButton(
                      onPressed: () => Navigator.pop(ctx, false),
                      child: const Text('Annuler'),
                    ),
                    FilledButton(
                      onPressed: () => Navigator.pop(ctx, true),
                      child: const Text('Confirmer'),
                    ),
                  ],
                ),
              );
              if (confirmed == true && context.mounted) {
                ref
                    .read(deliveryCodeControllerProvider(orderId).notifier)
                    .regenerate();
              }
            },
      icon: regenerating
          ? const SizedBox(
              width: 16,
              height: 16,
              child: CircularProgressIndicator.adaptive(strokeWidth: 2),
            )
          : const Icon(Icons.refresh),
      label: Text(AppStrings.deliveryCodeRegenerateLabel),
    );
  }
}
