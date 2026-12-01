import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:speedygo_customer_app/app/theme/app_theme.dart';
import 'package:speedygo_customer_app/core/constants/app_strings.dart';
import 'package:speedygo_customer_app/core/navigation/nav_actions.dart';
import 'package:speedygo_customer_app/core/widgets/sg_snackbar.dart';
import 'package:speedygo_customer_app/features/auth/application/auth_infrastructure.dart';
import 'package:url_launcher/url_launcher.dart';

/// C01 — signed-out help. No OTP required. Does not invent phone/email.
class LoginHelpScreen extends ConsumerStatefulWidget {
  const LoginHelpScreen({super.key});

  @override
  ConsumerState<LoginHelpScreen> createState() => _LoginHelpScreenState();
}

class _LoginHelpScreenState extends ConsumerState<LoginHelpScreen> {
  bool _loading = true;
  String _email = '';
  String _phone = '';
  String? _loadError;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _loadError = null;
    });
    try {
      final dio = ref.read(authInfrastructureProvider).dio;
      final response = await dio.get<Map<String, dynamic>>(
        '/public/support-contact',
      );
      final data = response.data ?? const <String, dynamic>{};
      if (!mounted) return;
      setState(() {
        _email = data['email']?.toString().trim() ?? '';
        _phone = data['phone']?.toString().trim() ?? '';
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _loadError = AppStrings.loginHelpLoadFailed;
      });
    }
  }

  Future<void> _launch(Uri uri) async {
    try {
      final ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
      if (!ok && mounted) {
        SgSnack.warning(context, message: AppStrings.loginHelpLaunchFailed);
      }
    } catch (_) {
      if (mounted) {
        SgSnack.warning(context, message: AppStrings.loginHelpLaunchFailed);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final hasEmail = _email.isNotEmpty;
    final hasPhone = _phone.isNotEmpty;

    return Scaffold(
      backgroundColor: AppColors.surface,
      appBar: AppBar(
        leading: IconButton(
          tooltip: AppStrings.back,
          onPressed: () => popOrParent(context),
          icon: const Icon(Icons.arrow_back),
        ),
        title: Text(AppStrings.loginHelpTitle),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 24, 16, 32),
        children: [
          Text(
            AppStrings.loginHelpBody,
            style: Theme.of(context).textTheme.bodyLarge,
          ),
          const SizedBox(height: 24),
          if (_loading)
            const Center(child: CircularProgressIndicator())
          else ...[
            if (_loadError != null) ...[
              Text(
                _loadError!,
                style: const TextStyle(color: AppColors.error),
              ),
              const SizedBox(height: 12),
              OutlinedButton(
                key: const Key('login-help-retry'),
                onPressed: _load,
                child: Text(AppStrings.retry),
              ),
              const SizedBox(height: 16),
            ],
            if (hasPhone)
              ListTile(
                key: const Key('login-help-phone'),
                leading: const Icon(Icons.phone_outlined),
                title: Text(AppStrings.loginHelpCall),
                subtitle: Text(_phone),
                onTap: () => _launch(Uri(scheme: 'tel', path: _phone)),
              ),
            if (hasEmail)
              ListTile(
                key: const Key('login-help-email'),
                leading: const Icon(Icons.mail_outline),
                title: Text(AppStrings.loginHelpEmail),
                subtitle: Text(_email),
                onTap: () => _launch(Uri(scheme: 'mailto', path: _email)),
              ),
            if (!hasPhone && !hasEmail)
              DecoratedBox(
                decoration: BoxDecoration(
                  color: AppColors.surfaceContainerLow,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Text(
                    AppStrings.loginHelpNoContactConfigured,
                    key: const Key('login-help-fallback'),
                    style: Theme.of(context).textTheme.bodyMedium,
                  ),
                ),
              ),
          ],
        ],
      ),
    );
  }
}
