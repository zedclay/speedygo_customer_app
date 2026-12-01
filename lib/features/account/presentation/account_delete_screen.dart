import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:speedygo_customer_app/app/theme/app_theme.dart';
import 'package:speedygo_customer_app/core/constants/app_constants.dart';
import 'package:speedygo_customer_app/core/constants/app_strings.dart';
import 'package:speedygo_customer_app/core/errors/app_exception.dart';
import 'package:speedygo_customer_app/core/navigation/app_routes.dart';
import 'package:speedygo_customer_app/core/navigation/nav_actions.dart';
import 'package:speedygo_customer_app/core/utils/phone_input.dart';
import 'package:speedygo_customer_app/core/widgets/sg_snackbar.dart';
import 'package:speedygo_customer_app/features/auth/application/auth_infrastructure.dart';
import 'package:speedygo_customer_app/features/auth/application/session_controller.dart';

/// C17 — OTP-gated account deletion (no password). Matches Stitch layout while
/// preserving retention / open-order / shared-role policy copy.
class AccountDeleteScreen extends ConsumerStatefulWidget {
  const AccountDeleteScreen({super.key});

  @override
  ConsumerState<AccountDeleteScreen> createState() =>
      _AccountDeleteScreenState();
}

class _AccountDeleteScreenState extends ConsumerState<AccountDeleteScreen> {
  final _otpController = TextEditingController();
  final _otpFocus = FocusNode();
  Timer? _cooldownTicker;
  DateTime? _otpAvailableAt;
  bool _otpRequested = false;
  bool _busy = false;
  String? _selectedReason;
  String? _localError;

  static const _reasons = <String>[
    'price',
    'delivery',
    'unused',
    'other',
  ];

  void _ensureCooldownTicker() {
    if (_cooldownTicker != null || _otpAvailableAt == null) return;
    _cooldownTicker = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      if (_secondsLeft <= 0) {
        _cooldownTicker?.cancel();
        _cooldownTicker = null;
      }
      setState(() {});
    });
  }

  @override
  void dispose() {
    _cooldownTicker?.cancel();
    _otpController.dispose();
    _otpFocus.dispose();
    super.dispose();
  }

  int get _secondsLeft {
    final until = _otpAvailableAt;
    if (until == null) return 0;
    final left = until.difference(DateTime.now()).inSeconds;
    return left < 0 ? 0 : left;
  }

  bool get _canRequestOtp => _secondsLeft == 0 && !_busy;

  String? get _phoneIdentifier {
    final raw = ref.read(sessionControllerProvider).signedInPhone;
    if (raw == null || raw.trim().isEmpty) return null;
    try {
      return PhoneInput.toIdentifier(raw);
    } catch (_) {
      return raw.trim();
    }
  }

  Future<void> _requestOtp() async {
    final phone = _phoneIdentifier;
    if (phone == null) {
      setState(() => _localError = AppStrings.accountDeletePhoneMissing);
      return;
    }
    if (!_canRequestOtp) return;
    setState(() {
      _busy = true;
      _localError = null;
    });
    try {
      await ref.read(authApiProvider).requestOtp(phone);
      if (!mounted) return;
      setState(() {
        _busy = false;
        _otpRequested = true;
        _otpAvailableAt = DateTime.now().add(
          const Duration(seconds: AppConstants.otpResendCooldownSeconds),
        );
      });
      _ensureCooldownTicker();
      SgSnack.info(context, message: AppStrings.accountDeleteOtpSent);
      _otpFocus.requestFocus();
    } on AppException catch (error) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _localError = error.message;
        if (error.code == 'AUTH_RATE_LIMITED') {
          _otpAvailableAt = DateTime.now().add(
            const Duration(seconds: AppConstants.otpResendCooldownSeconds),
          );
          _ensureCooldownTicker();
        }
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _localError = AppStrings.unexpected;
      });
    }
  }

  Future<void> _confirmDelete() async {
    final code = _otpController.text.replaceAll(RegExp(r'\D'), '');
    if (code.length != AppConstants.otpLength) {
      setState(() => _localError = AppStrings.otpIncomplete);
      return;
    }
    if (!_otpRequested) {
      setState(() => _localError = AppStrings.accountDeleteRequestOtpFirst);
      return;
    }
    setState(() {
      _busy = true;
      _localError = null;
    });
    try {
      final result = await ref
          .read(authInfrastructureProvider)
          .customerApi
          .deleteAccount(code: code);
      if (!mounted) return;
      await ref
          .read(sessionControllerProvider.notifier)
          .invalidateLocalSession();
      if (!mounted) return;
      final message = result.status == 'ACCEPTED_PENDING'
          ? (result.reason ?? AppStrings.accountDeletePendingBody)
          : AppStrings.accountDeleteCompletedBody;
      SgSnack.success(context, message: message);
      context.go(AppRoutes.welcome);
    } on AppException catch (error) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _localError = error.message;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _localError = AppStrings.unexpected;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final session = ref.watch(sessionControllerProvider);
    final masked = session.signedInPhone == null
        ? '—'
        : PhoneInput.maskInternational(session.signedInPhone!);
    final code = _otpController.text.replaceAll(RegExp(r'\D'), '');
    final canConfirm =
        !_busy && _otpRequested && code.length == AppConstants.otpLength;

    return Scaffold(
      backgroundColor: AppColors.surface,
      appBar: AppBar(
        leading: IconButton(
          tooltip: AppStrings.back,
          onPressed: _busy ? null : () => popOrParent(context),
          icon: const Icon(Icons.arrow_back),
        ),
        title: Text(AppStrings.accountDeleteTitle),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
        children: [
          DecoratedBox(
            decoration: BoxDecoration(
              color: const Color(0xFFFFDAD6),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: AppColors.error.withValues(alpha: 0.12),
              ),
            ),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Icon(Icons.warning_amber_rounded, color: AppColors.error),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          AppStrings.accountDeleteWarningTitle,
                          style: Theme.of(context).textTheme.titleMedium
                              ?.copyWith(fontWeight: FontWeight.w600),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          AppStrings.accountDeleteBody,
                          style: Theme.of(context).textTheme.bodyMedium,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 24),
          Text(
            AppStrings.accountDeleteLossTitle,
            style: Theme.of(
              context,
            ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 8),
          DecoratedBox(
            decoration: BoxDecoration(
              color: AppColors.surfaceContainerLowest,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: AppColors.outlineVariant),
            ),
            child: Column(
              children: [
                _LossRow(
                  icon: Icons.no_accounts_outlined,
                  label: AppStrings.accountDeleteLossAccess,
                ),
                const Divider(height: 1),
                _LossRow(
                  icon: Icons.location_on_outlined,
                  label: AppStrings.accountDeleteLossAddresses,
                ),
                const Divider(height: 1),
                _LossRow(
                  icon: Icons.favorite_border,
                  label: AppStrings.accountDeleteLossFavorites,
                ),
                const Divider(height: 1),
                _LossRow(
                  icon: Icons.support_agent_outlined,
                  label: AppStrings.accountDeleteLossSupport,
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          Text(
            AppStrings.accountDeleteRetentionNotice,
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
              color: AppColors.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 24),
          Text(
            AppStrings.accountDeleteReasonTitle,
            style: Theme.of(
              context,
            ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 8),
          ..._reasons.map((id) {
            final selected = _selectedReason == id;
            return Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Material(
                color: AppColors.surfaceContainerLowest,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                  side: BorderSide(
                    color: selected
                        ? AppColors.primary
                        : AppColors.outlineVariant,
                  ),
                ),
                child: InkWell(
                  key: Key('account-delete-reason-$id'),
                  borderRadius: BorderRadius.circular(12),
                  onTap: _busy
                      ? null
                      : () => setState(() => _selectedReason = id),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 14,
                    ),
                    child: Row(
                      children: [
                        Icon(
                          selected
                              ? Icons.radio_button_checked
                              : Icons.radio_button_off,
                          color: selected
                              ? AppColors.primary
                              : AppColors.outline,
                          size: 22,
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            AppStrings.accountDeleteReason(id),
                            style: Theme.of(context).textTheme.bodyMedium,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            );
          }),
          const SizedBox(height: 8),
          DecoratedBox(
            decoration: BoxDecoration(
              color: AppColors.surfaceContainerLow,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    AppStrings.accountDeleteConfirmIdentityTitle,
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    AppStrings.accountDeleteConfirmIdentityBody(masked),
                    style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                      color: AppColors.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 12),
                  SizedBox(
                    width: double.infinity,
                    height: 48,
                    child: OutlinedButton(
                      key: const Key('account-delete-request-otp'),
                      onPressed: _canRequestOtp ? _requestOtp : null,
                      child: Text(
                        _otpRequested
                            ? (_secondsLeft > 0
                                  ? AppStrings.accountDeleteOtpResendIn(
                                      _secondsLeft,
                                    )
                                  : AppStrings.accountDeleteOtpResend)
                            : AppStrings.accountDeleteSendOtp,
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    key: const Key('account-delete-otp'),
                    controller: _otpController,
                    focusNode: _otpFocus,
                    enabled: !_busy,
                    keyboardType: TextInputType.number,
                    textInputAction: TextInputAction.done,
                    maxLength: AppConstants.otpLength,
                    inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                    decoration: InputDecoration(
                      counterText: '',
                      hintText: AppStrings.accountDeleteOtpHint,
                      filled: true,
                      fillColor: AppColors.surfaceContainerLowest,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    onChanged: (_) => setState(() {}),
                    onSubmitted: (_) {
                      if (canConfirm) _confirmDelete();
                    },
                  ),
                ],
              ),
            ),
          ),
          if (_localError != null) ...[
            const SizedBox(height: 12),
            Text(
              _localError!,
              key: const Key('account-delete-error'),
              style: const TextStyle(color: AppColors.error),
            ),
          ],
          const SizedBox(height: 24),
          SizedBox(
            width: double.infinity,
            height: 56,
            child: FilledButton.icon(
              key: const Key('account-delete-confirm'),
              style: FilledButton.styleFrom(
                backgroundColor: AppColors.error,
                foregroundColor: AppColors.onPrimary,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              onPressed: canConfirm ? _confirmDelete : null,
              icon: _busy
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.delete_forever),
              label: Text(AppStrings.accountDeleteAction),
            ),
          ),
          const SizedBox(height: 12),
          SizedBox(
            width: double.infinity,
            height: 56,
            child: OutlinedButton(
              key: const Key('account-delete-cancel'),
              onPressed: _busy ? null : () => popOrParent(context),
              child: Text(AppStrings.cancel),
            ),
          ),
          const SizedBox(height: 24),
          Text(
            AppStrings.accountDeleteSupportHint,
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.labelSmall?.copyWith(
              color: AppColors.outline,
            ),
          ),
        ],
      ),
    );
  }
}

class _LossRow extends StatelessWidget {
  const _LossRow({required this.icon, required this.label});

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      child: Row(
        children: [
          Icon(icon, color: AppColors.error.withValues(alpha: 0.7), size: 22),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              label,
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                color: AppColors.onSurfaceVariant,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
