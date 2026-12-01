import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:speedygo_customer_app/app/theme/app_theme.dart';
import 'package:speedygo_customer_app/core/constants/app_strings.dart';
import 'package:speedygo_customer_app/core/errors/app_exception.dart';
import 'package:speedygo_customer_app/core/navigation/app_routes.dart';
import 'package:speedygo_customer_app/core/navigation/nav_actions.dart';
import 'package:speedygo_customer_app/features/catalog/application/catalog_feed.dart';
import 'package:speedygo_customer_app/features/catalog/application/catalog_providers.dart';
import 'package:speedygo_customer_app/features/catalog/data/catalog_models.dart';
import 'package:speedygo_customer_app/features/catalog/presentation/widgets/catalog_placeholders.dart';
import 'package:speedygo_customer_app/features/catalog/presentation/widgets/open_now_filter_chip.dart';
import 'package:speedygo_customer_app/features/catalog/presentation/widgets/storefront_card.dart';

class StorefrontListScreen extends ConsumerWidget {
  const StorefrontListScreen({super.key, this.verticalId});

  /// When set, loads `GET /customer/branches?verticalId=` without touching Home.
  final String? verticalId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scopedId = verticalId?.trim();
    final useScoped = scopedId != null && scopedId.isNotEmpty;
    final feed = useScoped
        ? ref.watch(storefrontResultsControllerProvider(scopedId))
        : ref.watch(storefrontListControllerProvider);
    final openNow = ref.watch(openNowFilterProvider);
    // Vertical chips: only shown when NOT scoped to a fixed vertical.
    final selectedVerticalId = useScoped
        ? null
        : ref.watch(selectedCommerceVerticalIdProvider);
    final title = useScoped
        ? _titleForVertical(ref, scopedId)
        : AppStrings.storefrontsTitle;

    Future<void> onRefresh() {
      if (useScoped) {
        return ref
            .read(storefrontResultsControllerProvider(scopedId).notifier)
            .refresh();
      }
      return ref.read(storefrontListControllerProvider.notifier).refresh();
    }

    Future<void> onLoadMore() {
      if (useScoped) {
        return ref
            .read(storefrontResultsControllerProvider(scopedId).notifier)
            .loadMore();
      }
      return ref.read(storefrontListControllerProvider.notifier).loadMore();
    }

    return Scaffold(
      backgroundColor: AppColors.surface,
      appBar: AppBar(
        leading: IconButton(
          tooltip: AppStrings.back,
          onPressed: () => popOrParent(context),
          icon: const Icon(Icons.arrow_back),
        ),
        title: Text(title),
      ),
      body: RefreshIndicator(
        onRefresh: onRefresh,
        child: _body(
          context,
          ref,
          feed,
          openNow: openNow,
          selectedVerticalId: selectedVerticalId,
          showVerticals: !useScoped,
          onRefresh: onRefresh,
          onLoadMore: onLoadMore,
        ),
      ),
    );
  }

  String _titleForVertical(WidgetRef ref, String id) {
    final async = ref.watch(commerceVerticalsProvider);
    return async.maybeWhen(
      data: (items) {
        for (final item in items) {
          if (item.id == id) {
            return item.name;
          }
        }
        return AppStrings.storefrontsTitle;
      },
      orElse: () => AppStrings.storefrontsTitle,
    );
  }

  Widget _body(
    BuildContext context,
    WidgetRef ref,
    CatalogFeedState<StorefrontSummary> feed, {
    required bool openNow,
    required String? selectedVerticalId,
    required bool showVerticals,
    required Future<void> Function() onRefresh,
    required Future<void> Function() onLoadMore,
  }) {
    if (feed.loading && feed.items.isEmpty) {
      return const Center(child: CircularProgressIndicator());
    }
    if (feed.error != null && feed.items.isEmpty) {
      return CatalogStatusView(
        message: feed.error is AppException
            ? feed.error!.message
            : AppStrings.catalogLoadError,
        onRetry: onRefresh,
      );
    }

    // Filter bar: "Filtrer (n)" button shares openNowFilterProvider with the
    // filter sheet. Count reflects active filter count so user sees state.
    final filterBar = _StorefrontFilterBar(openNow: openNow);

    // Vertical chips row — only shown at the top-level restaurants list (C06).
    final verticalChips = showVerticals
        ? _VerticalChipsRow(selectedId: selectedVerticalId)
        : null;

    if (feed.isEmpty) {
      return ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        children: [
          ?verticalChips,
          filterBar,
          CatalogStatusView(
            icon: Icons.storefront_outlined,
            message: openNow
                ? AppStrings.storefrontsOpenNowEmpty
                : AppStrings.storefrontsEmpty,
            retryLabel: openNow
                ? AppStrings.storefrontsShowAll
                : AppStrings.refresh,
            onRetry: openNow
                ? () =>
                      ref.read(openNowFilterProvider.notifier).setEnabled(false)
                : onRefresh,
          ),
        ],
      );
    }

    // header = verticalChips (optional) + filterBar
    final headerItems = <Widget>[
      ?verticalChips,
      filterBar,
    ];
    final extra = feed.hasMore || feed.loadMoreError != null ? 1 : 0;
    return ListView.separated(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 32),
      itemCount: feed.items.length + extra + headerItems.length,
      separatorBuilder: (context, index) {
        if (index < headerItems.length) {
          return const SizedBox(height: 4);
        }
        return const SizedBox(height: 16);
      },
      itemBuilder: (context, index) {
        if (index < headerItems.length) {
          return headerItems[index];
        }
        final itemIndex = index - headerItems.length;
        if (itemIndex >= feed.items.length) {
          return CatalogLoadMoreBar(
            hasMore: feed.hasMore,
            loadingMore: feed.loadingMore,
            loadMoreError: feed.loadMoreError,
            onLoadMore: onLoadMore,
          );
        }
        final storefront = feed.items[itemIndex];
        return StorefrontCard(
          key: ValueKey(storefront.branchId),
          storefront: storefront,
          onTap: () => context.push(AppRoutes.merchant(storefront.branchId)),
        );
      },
    );
  }
}

/// Horizontal row of commerce-vertical chips — C06 category filter.
/// Shares [selectedCommerceVerticalIdProvider] with the home list controller.
class _VerticalChipsRow extends ConsumerWidget {
  const _VerticalChipsRow({required this.selectedId});

  final String? selectedId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final verticals = ref.watch(commerceVerticalsProvider);
    return verticals.maybeWhen(
      data: (items) {
        if (items.isEmpty) return const SizedBox.shrink();
        return SizedBox(
          height: 44,
          child: ListView(
            key: const Key('storefront-vertical-chips'),
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(vertical: 4),
            children: [
              _VerticalChip(
                key: const Key('vertical-chip-all'),
                label: AppStrings.storefrontAllVerticals,
                selected: selectedId == null,
                onTap: () => ref
                    .read(selectedCommerceVerticalIdProvider.notifier)
                    .select(null),
              ),
              for (final v in items) ...[
                const SizedBox(width: 8),
                _VerticalChip(
                  key: Key('vertical-chip-${v.id}'),
                  label: v.name,
                  selected: selectedId == v.id,
                  onTap: () => ref
                      .read(selectedCommerceVerticalIdProvider.notifier)
                      .select(v.id),
                ),
              ],
            ],
          ),
        );
      },
      orElse: () => const SizedBox.shrink(),
    );
  }
}

class _VerticalChip extends StatelessWidget {
  const _VerticalChip({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
        decoration: BoxDecoration(
          color: selected ? AppColors.primary : AppColors.surfaceContainerLow,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: selected ? AppColors.primary : AppColors.outlineVariant,
          ),
        ),
        child: Text(
          label,
          style: Theme.of(context).textTheme.labelLarge?.copyWith(
            color: selected ? AppColors.onPrimary : AppColors.onSurfaceVariant,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    );
  }
}

/// Filter bar shown at the top of the storefront list.
/// "Filtrer (n)" button opens a bottom sheet — both use [openNowFilterProvider]
/// so the chip and filter sheet stay in sync.
class _StorefrontFilterBar extends ConsumerWidget {
  const _StorefrontFilterBar({required this.openNow});

  final bool openNow;

  int get _activeCount => openNow ? 1 : 0;

  void _openSheet(BuildContext context) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => const _StorefrontFilterSheet(),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(0, 8, 0, 4),
      child: Row(
        children: [
          // Quick "Ouverts maintenant" toggle chip — same state as filter sheet.
          const OpenNowFilterChip(
            padding: EdgeInsets.zero,
          ),
          const SizedBox(width: 8),
          // Filter button with active count badge.
          OutlinedButton.icon(
            key: const Key('storefront-filter-button'),
            onPressed: () => _openSheet(context),
            style: OutlinedButton.styleFrom(
              foregroundColor: _activeCount > 0
                  ? AppColors.primary
                  : AppColors.onSurfaceVariant,
              side: BorderSide(
                color: _activeCount > 0
                    ? AppColors.primary
                    : AppColors.outlineVariant,
              ),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(8),
              ),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              visualDensity: VisualDensity.compact,
            ),
            icon: const Icon(Icons.tune_rounded, size: 18),
            label: Text(
              _activeCount > 0
                  ? AppStrings.storefrontFilterActive(_activeCount)
                  : AppStrings.storefrontFilter,
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
    );
  }
}

/// Bottom sheet for storefront filters. All toggles write to shared providers
/// so the chip strip on Home and the list bar stay synchronised.
class _StorefrontFilterSheet extends ConsumerWidget {
  const _StorefrontFilterSheet();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final openNow = ref.watch(openNowFilterProvider);
    return Container(
      decoration: const BoxDecoration(
        color: AppColors.surfaceContainerLowest,
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Drag handle
              Align(
                child: Container(
                  width: 32,
                  height: 4,
                  decoration: BoxDecoration(
                    color: AppColors.outlineVariant,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      AppStrings.storefrontFilterTitle,
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  TextButton(
                    key: const Key('filter-reset'),
                    onPressed: openNow
                        ? () => ref
                              .read(openNowFilterProvider.notifier)
                              .setEnabled(false)
                        : null,
                    child: Text(AppStrings.storefrontFilterReset),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              const Divider(),
              const SizedBox(height: 8),
              // "Ouverts maintenant" toggle — same provider as the quick chip.
              SwitchListTile.adaptive(
                key: const Key('filter-open-now'),
                value: openNow,
                onChanged: (value) =>
                    ref.read(openNowFilterProvider.notifier).setEnabled(value),
                title: Text(
                  AppStrings.storefrontsOpenNow,
                  style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                    fontWeight: FontWeight.w500,
                  ),
                ),
                subtitle: Text(
                  AppStrings.storefrontFilterOpenNowHint,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: AppColors.onSurfaceVariant,
                  ),
                ),
                activeTrackColor: AppColors.primary,
                contentPadding: EdgeInsets.zero,
              ),
              const SizedBox(height: 16),
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                  key: const Key('filter-apply'),
                  onPressed: () => Navigator.of(context).pop(),
                  style: FilledButton.styleFrom(
                    minimumSize: const Size.fromHeight(48),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  child: Text(AppStrings.storefrontFilterApply),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
