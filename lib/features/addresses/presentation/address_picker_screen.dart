import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:speedygo_customer_app/app/theme/app_theme.dart';
import 'package:speedygo_customer_app/core/constants/app_strings.dart';
import 'package:speedygo_customer_app/core/navigation/app_routes.dart';
import 'package:speedygo_customer_app/core/navigation/nav_actions.dart';
import 'package:speedygo_customer_app/features/addresses/application/address_controller.dart';
import 'package:speedygo_customer_app/features/addresses/data/address_models.dart';
import 'package:speedygo_customer_app/features/addresses/data/location_client.dart';
import 'package:speedygo_customer_app/features/addresses/domain/address_policy.dart';
import 'package:speedygo_customer_app/features/addresses/presentation/location_picker_screen.dart';
import 'package:speedygo_customer_app/features/auth/data/models.dart';
import 'package:speedygo_customer_app/features/catalog/presentation/widgets/catalog_placeholders.dart';

/// Checkout / Home delivery address picker.
///
/// Smart Drop-off: current GPS, manual map pin, or saved addresses. Confirmed
/// pin is persisted via Address CRUD then selected so checkout re-quotes.
class AddressPickerScreen extends ConsumerStatefulWidget {
  const AddressPickerScreen({super.key});

  @override
  ConsumerState<AddressPickerScreen> createState() =>
      _AddressPickerScreenState();
}

class _AddressPickerScreenState extends ConsumerState<AddressPickerScreen> {
  var _busy = false;
  String? _message;

  Future<void> _useCurrentPosition() async {
    if (_busy) {
      return;
    }
    setState(() {
      _busy = true;
      _message = null;
    });
    final client = ref.read(locationClientProvider);
    try {
      final access = await client.requestAccess();
      if (!mounted) {
        return;
      }
      switch (access) {
        case LocationAccess.denied:
        case LocationAccess.deniedForever:
        case LocationAccess.servicesDisabled:
          setState(() {
            _busy = false;
            _message = AppStrings.locationGpsDenied;
          });
          await _openManualPicker();
          return;
        case LocationAccess.granted:
          break;
      }
      final fix = await client.readCurrent();
      if (!mounted) {
        return;
      }
      if (!AddressPolicy.isUsablePoint(fix.latitude, fix.longitude)) {
        setState(() {
          _busy = false;
          _message = AppStrings.locationUnavailable;
        });
        await _openManualPicker();
        return;
      }
      final hint = fix.isSufficientlyAccurate
          ? null
          : AppStrings.checkoutGpsLowAccuracy;
      setState(() {
        _busy = false;
        _message = hint;
      });
      await _confirmPinAndSave(
        initialLatitude: fix.latitude,
        initialLongitude: fix.longitude,
      );
    } on LocationUnavailableException {
      if (!mounted) {
        return;
      }
      setState(() {
        _busy = false;
        _message = AppStrings.locationUnavailable;
      });
      await _openManualPicker();
    } catch (_) {
      if (!mounted) {
        return;
      }
      setState(() {
        _busy = false;
        _message = AppStrings.locationUnavailable;
      });
      await _openManualPicker();
    }
  }

  Future<void> _openManualPicker() async {
    await _confirmPinAndSave();
  }

  Future<void> _confirmPinAndSave({
    double? initialLatitude,
    double? initialLongitude,
  }) async {
    final result = await Navigator.of(context).push<LocationPickResult>(
      MaterialPageRoute(
        builder: (_) => LocationPickerScreen(
          initialLatitude: initialLatitude,
          initialLongitude: initialLongitude,
        ),
      ),
    );
    if (!mounted || result == null) {
      return;
    }
    if (!AddressPolicy.isUsablePoint(result.latitude, result.longitude)) {
      setState(() => _message = AppStrings.locationUnavailable);
      return;
    }
    setState(() => _busy = true);
    final addressText =
        (result.formattedAddress?.trim().isNotEmpty ?? false)
            ? result.formattedAddress!.trim()
            : '${result.latitude.toStringAsFixed(5)}, '
                '${result.longitude.toStringAsFixed(5)}';
    final created = await ref.read(addressBookProvider.notifier).create(
          CreateAddressRequest(
            label: AppStrings.checkoutDropoffPointLabel,
            addressText: addressText,
            latitude: result.latitude,
            longitude: result.longitude,
          ),
        );
    if (!mounted) {
      return;
    }
    if (!created) {
      setState(() {
        _busy = false;
        _message = ref.read(addressBookProvider).actionError ??
            AppStrings.addressSaveUnconfirmed;
      });
      return;
    }
    CustomerAddress? match;
    for (final address in ref.read(addressBookProvider).addresses) {
      if (AddressPolicy.sameDraft(
        label: AppStrings.checkoutDropoffPointLabel,
        addressText: addressText,
        latitude: result.latitude,
        longitude: result.longitude,
        building: '',
        floor: '',
        entrance: '',
        landmark: '',
        otherLabel: address.label,
        otherAddressText: address.addressText,
        otherLatitude: address.latitude,
        otherLongitude: address.longitude,
        otherBuilding: address.building,
        otherFloor: address.floor,
        otherEntrance: address.entrance,
        otherLandmark: address.landmark,
      )) {
        match = address;
        break;
      }
    }
    match ??= ref.read(addressBookProvider).addresses.isEmpty
        ? null
        : ref.read(addressBookProvider).addresses.first;
    if (match == null) {
      setState(() {
        _busy = false;
        _message = AppStrings.addressSaveUnconfirmed;
      });
      return;
    }
    await ref.read(addressSelectionProvider.notifier).select(match.id);
    if (!mounted) {
      return;
    }
    setState(() => _busy = false);
    popOrParent(context);
  }

  @override
  Widget build(BuildContext context) {
    final book = ref.watch(addressBookProvider);
    final selection = ref.watch(addressSelectionProvider);
    return Scaffold(
      backgroundColor: AppColors.surface,
      appBar: AppBar(
        leading: IconButton(
          tooltip: AppStrings.back,
          onPressed: () => popOrParent(context),
          icon: const Icon(Icons.arrow_back),
        ),
        title: Text(AppStrings.addressPickerTitle),
        actions: [
          TextButton(
            onPressed: _busy ? null : () => context.push(AppRoutes.addressForm),
            child: Text(AppStrings.addAddressShort),
          ),
        ],
      ),
      body: _body(context, book, selection.addressId),
    );
  }

  Widget _body(
    BuildContext context,
    AddressUiState book,
    String? selectedId,
  ) {
    if (book.loading && book.addresses.isEmpty && !_busy) {
      return const Center(child: CircularProgressIndicator());
    }
    if (book.error != null && book.addresses.isEmpty && !_busy) {
      return CatalogStatusView(
        message: book.error!,
        onRetry: () => ref.read(addressBookProvider.notifier).refresh(),
      );
    }
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
      children: [
        Text(
          AppStrings.addressSelectionHint,
          style: const TextStyle(color: AppColors.onSurfaceVariant),
        ),
        const SizedBox(height: 12),
        FilledButton.tonalIcon(
          key: const Key('checkout-use-current-position'),
          onPressed: _busy ? null : _useCurrentPosition,
          icon: _busy
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Icon(Icons.my_location),
          label: Text(AppStrings.useMyCurrentPosition),
        ),
        const SizedBox(height: 8),
        OutlinedButton.icon(
          key: const Key('checkout-choose-on-map'),
          onPressed: _busy ? null : _openManualPicker,
          icon: const Icon(Icons.map_outlined),
          label: Text(AppStrings.addressChooseOnMap),
        ),
        if (_message != null) ...[
          const SizedBox(height: 12),
          Text(
            _message!,
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: AppColors.error,
                ),
          ),
        ],
        const SizedBox(height: 16),
        if (book.addresses.isEmpty)
          CatalogStatusView(
            key: const Key('picker-empty'),
            icon: Icons.location_on_outlined,
            message: AppStrings.addressPickerEmpty,
            retryLabel: AppStrings.addAddress,
            onRetry: () => context.push(AppRoutes.addressForm),
          )
        else
          for (final address in book.addresses) ...[
            _PickerTile(
              address: address,
              selected: address.id == selectedId,
              enabled: !book.mutating && !_busy,
              onTap: () async {
                await ref
                    .read(addressSelectionProvider.notifier)
                    .select(address.id);
                if (context.mounted) {
                  popOrParent(context);
                }
              },
            ),
            const SizedBox(height: 12),
          ],
      ],
    );
  }
}

class _PickerTile extends StatelessWidget {
  const _PickerTile({
    required this.address,
    required this.selected,
    required this.enabled,
    required this.onTap,
  });

  final CustomerAddress address;
  final bool selected;
  final bool enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      key: Key('picker-address-${address.id}'),
      color: AppColors.surfaceContainerLowest,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        onTap: enabled ? onTap : null,
        borderRadius: BorderRadius.circular(16),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            children: [
              Icon(
                selected ? Icons.radio_button_checked : Icons.radio_button_off,
                color: selected ? AppColors.primary : AppColors.outline,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      address.displayLabel,
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                    ),
                    if (address.addressText.trim().isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Text(
                        address.addressText,
                        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                              color: AppColors.onSurfaceVariant,
                            ),
                      ),
                    ],
                    if (address.recipientName != null &&
                        address.recipientName!.trim().isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Text(
                        address.recipientName!.trim(),
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                              fontWeight: FontWeight.w600,
                            ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
