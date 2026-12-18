import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:speedygo_customer_app/core/constants/app_strings.dart';
import 'package:speedygo_customer_app/core/errors/app_exception.dart';
import 'package:speedygo_customer_app/features/addresses/application/address_controller.dart';
import 'package:speedygo_customer_app/features/auth/application/session_controller.dart';
import 'package:speedygo_customer_app/features/catalog/application/catalog_feed.dart';
import 'package:speedygo_customer_app/features/catalog/application/catalog_providers.dart';
import 'package:speedygo_customer_app/features/catalog/data/catalog_api.dart';
import 'package:speedygo_customer_app/features/catalog/data/catalog_ids.dart';
import 'package:speedygo_customer_app/features/catalog/data/catalog_models.dart';
import 'package:speedygo_customer_app/features/catalog/data/search_history_store.dart';

enum SearchPhase { idle, typing, loading, data, empty, error }

enum SearchHitTab { storefronts, products }

class CatalogSearchState {
  const CatalogSearchState({
    this.rawQuery = '',
    this.phase = SearchPhase.idle,
    this.page,
    this.error,
    this.loadingMore = false,
    this.loadMoreError,
    this.tab = SearchHitTab.storefronts,
    this.openNow = false,
    this.recents = const [],
    this.serverNextOffset = 0,
    this.serverTotal = 0,
  });

  final String rawQuery;
  final SearchPhase phase;
  final CatalogPage<CatalogSearchHit>? page;
  final AppException? error;
  final bool loadingMore;
  final AppException? loadMoreError;
  final SearchHitTab tab;
  final bool openNow;
  final List<String> recents;

  /// Server paging cursor; [page] holds only hits kept by the local tab filter.
  final int serverNextOffset;
  final int serverTotal;

  bool get hasMore => page != null && serverNextOffset < serverTotal;

  int get activeFilterCount => openNow ? 1 : 0;

  String? get hitType =>
      tab == SearchHitTab.storefronts ? 'STOREFRONT' : 'PRODUCT';

  CatalogSearchState copyWith({
    String? rawQuery,
    SearchPhase? phase,
    CatalogPage<CatalogSearchHit>? page,
    AppException? error,
    bool? loadingMore,
    AppException? loadMoreError,
    SearchHitTab? tab,
    bool? openNow,
    List<String>? recents,
    int? serverNextOffset,
    int? serverTotal,
    bool clearPage = false,
    bool clearError = false,
    bool clearLoadMoreError = false,
  }) {
    return CatalogSearchState(
      rawQuery: rawQuery ?? this.rawQuery,
      phase: phase ?? this.phase,
      page: clearPage ? null : page ?? this.page,
      error: clearError ? null : error ?? this.error,
      loadingMore: loadingMore ?? this.loadingMore,
      loadMoreError: clearLoadMoreError
          ? null
          : loadMoreError ?? this.loadMoreError,
      tab: tab ?? this.tab,
      openNow: openNow ?? this.openNow,
      recents: recents ?? this.recents,
      serverNextOffset: serverNextOffset ?? this.serverNextOffset,
      serverTotal: serverTotal ?? this.serverTotal,
    );
  }
}

final searchHistoryStoreProvider = Provider<SearchHistoryStore>((ref) {
  return SecureSearchHistoryStore();
});

class CatalogSearchController extends Notifier<CatalogSearchState> {
  Timer? _debounce;
  int _seq = 0;

  @override
  CatalogSearchState build() {
    ref.onDispose(() => _debounce?.cancel());
    ref.watch(catalogScopeProvider);
    ref.listen<AddressSelectionState>(addressSelectionProvider, (
      previous,
      next,
    ) {
      if (previous?.addressId == next.addressId) {
        return;
      }
      final normalized = normalizeCatalogSearchQuery(state.rawQuery);
      if (normalized.length >= catalogSearchMinLength) {
        unawaited(_run(normalized));
      }
    });
    ref.listen<AddressUiState>(addressBookProvider, (previous, next) {
      final selection = ref.read(addressSelectionProvider);
      final before = previous == null
          ? null
          : effectiveCatalogAddressId(book: previous, selection: selection);
      final after = effectiveCatalogAddressId(
        book: next,
        selection: selection,
      );
      if (before == after) {
        return;
      }
      final normalized = normalizeCatalogSearchQuery(state.rawQuery);
      if (normalized.length >= catalogSearchMinLength) {
        unawaited(_run(normalized));
      }
    });
    Future<void>.microtask(_loadRecents);
    return const CatalogSearchState();
  }

  String _profileId() {
    return ref.read(sessionControllerProvider).customer?.profile?.id ?? '';
  }

  Future<void> _loadRecents() async {
    final items = await ref.read(searchHistoryStoreProvider).read(_profileId());
    if (!ref.mounted) {
      return;
    }
    state = state.copyWith(recents: items);
  }

  void setQuery(String raw) {
    state = state.copyWith(rawQuery: raw, phase: SearchPhase.typing);
    _debounce?.cancel();
    final normalized = normalizeCatalogSearchQuery(raw);
    if (normalized.length < catalogSearchMinLength) {
      _seq += 1;
      state = state.copyWith(
        phase: SearchPhase.idle,
        loadingMore: false,
        clearPage: true,
        clearError: true,
        clearLoadMoreError: true,
      );
      return;
    }
    if (normalized.length > catalogSearchMaxLength) {
      _seq += 1;
      _debounce = null;
      state = state.copyWith(
        phase: SearchPhase.error,
        error: ApiException(
          AppStrings.searchQueryInvalid,
          code: 'CUSTOMER_SEARCH_QUERY_INVALID',
        ),
        clearPage: true,
      );
      return;
    }
    _debounce = Timer(const Duration(milliseconds: 300), () {
      unawaited(_run(normalized));
    });
  }

  /// Explicit submit (recent chip / committed query). Skips debounce so the
  /// results state is not left on the idle recents body.
  void submitQuery(String raw) {
    _debounce?.cancel();
    state = state.copyWith(rawQuery: raw);
    final normalized = normalizeCatalogSearchQuery(raw);
    if (normalized.length < catalogSearchMinLength) {
      _seq += 1;
      state = state.copyWith(
        phase: SearchPhase.idle,
        loadingMore: false,
        clearPage: true,
        clearError: true,
        clearLoadMoreError: true,
      );
      return;
    }
    if (normalized.length > catalogSearchMaxLength) {
      _seq += 1;
      state = state.copyWith(
        phase: SearchPhase.error,
        error: ApiException(
          AppStrings.searchQueryInvalid,
          code: 'CUSTOMER_SEARCH_QUERY_INVALID',
        ),
        clearPage: true,
      );
      return;
    }
    unawaited(_run(normalized));
  }

  void setTab(SearchHitTab tab) {
    if (state.tab == tab) {
      return;
    }
    state = state.copyWith(tab: tab);
    final normalized = normalizeCatalogSearchQuery(state.rawQuery);
    if (normalized.length >= catalogSearchMinLength) {
      unawaited(_run(normalized));
    }
  }

  void setOpenNow(bool enabled) {
    if (state.openNow == enabled) {
      return;
    }
    state = state.copyWith(openNow: enabled);
    final normalized = normalizeCatalogSearchQuery(state.rawQuery);
    if (normalized.length >= catalogSearchMinLength) {
      unawaited(_run(normalized));
    }
  }

  Future<void> clearRecents() async {
    await ref.read(searchHistoryStoreProvider).clear(_profileId());
    if (!ref.mounted) {
      return;
    }
    state = state.copyWith(recents: const []);
  }

  Future<void> retry() {
    return _run(normalizeCatalogSearchQuery(state.rawQuery));
  }

  CatalogQuery _query({int offset = 0}) {
    // Pagination only — search ignores addressId/hitType/openNow server-side;
    // tabs and open-now are applied locally so mixed hits still surface.
    return CatalogQuery(limit: 50, offset: offset);
  }

  List<CatalogSearchHit> _filterHits(List<CatalogSearchHit> items) {
    final wantStorefronts = state.tab == SearchHitTab.storefronts;
    return [
      for (final item in items)
        if (wantStorefronts
            ? item.type == CatalogHitType.storefront &&
                (!state.openNow ||
                    (item.storefront?.hours.isOpenNow ?? false))
            : item.type == CatalogHitType.product)
          item,
    ];
  }

  /// Prefer the tab that actually has hits so "Bread" is not empty on Magasins.
  SearchHitTab _tabForResults(List<CatalogSearchHit> items) {
    final filtered = _filterHits(items);
    if (filtered.isNotEmpty) {
      return state.tab;
    }
    final hasStores = items.any((i) => i.type == CatalogHitType.storefront);
    final hasProducts = items.any((i) => i.type == CatalogHitType.product);
    if (state.tab == SearchHitTab.storefronts && hasProducts) {
      return SearchHitTab.products;
    }
    if (state.tab == SearchHitTab.products && hasStores) {
      return SearchHitTab.storefronts;
    }
    return state.tab;
  }

  CatalogPage<CatalogSearchHit> _presentPage(
    CatalogPage<CatalogSearchHit> page,
  ) {
    final tab = _tabForResults(page.items);
    if (tab != state.tab) {
      state = state.copyWith(tab: tab);
    }
    final items = _filterHits(page.items);
    return CatalogPage(
      items: items,
      limit: page.limit,
      offset: page.offset,
      total: items.length,
      coverage: page.coverage,
    );
  }

  Future<void> _run(String normalized) async {
    if (normalized.length < catalogSearchMinLength ||
        normalized.length > catalogSearchMaxLength) {
      return;
    }
    final seq = ++_seq;
    state = state.copyWith(
      phase: SearchPhase.loading,
      loadingMore: false,
      clearError: true,
      clearLoadMoreError: true,
    );
    try {
      final page = await ref
          .read(catalogApiProvider)
          .search(normalized, query: _query());
      if (seq != _seq) {
        return;
      }
      final recents = await ref
          .read(searchHistoryStoreProvider)
          .record(_profileId(), normalized);
      if (seq != _seq || !ref.mounted) {
        return;
      }
      final presented = _presentPage(page);
      state = state.copyWith(
        phase: presented.items.isEmpty ? SearchPhase.empty : SearchPhase.data,
        page: presented,
        recents: recents,
        serverNextOffset: page.offset + page.items.length,
        serverTotal: page.total,
        loadingMore: false,
        clearError: true,
        clearLoadMoreError: true,
      );
    } catch (error) {
      if (seq != _seq) {
        return;
      }
      state = state.copyWith(
        phase: SearchPhase.error,
        error: error is AppException
            ? error
            : UnexpectedException(AppStrings.unexpected),
        loadingMore: false,
        clearPage: true,
      );
    }
  }

  Future<void> loadMore() async {
    final current = state.page;
    if (state.phase != SearchPhase.data ||
        state.loadingMore ||
        current == null ||
        !state.hasMore) {
      return;
    }
    final normalized = normalizeCatalogSearchQuery(state.rawQuery);
    if (normalized.length < catalogSearchMinLength ||
        normalized.length > catalogSearchMaxLength) {
      return;
    }
    final seq = _seq;
    state = state.copyWith(loadingMore: true, clearLoadMoreError: true);
    try {
      final page = await ref
          .read(catalogApiProvider)
          .search(
            normalized,
            query: _query(offset: state.serverNextOffset),
          );
      if (seq != _seq) {
        return;
      }
      final presented = _presentPage(page);
      final merged = appendUniqueById(current.items, presented.items, _hitId);
      state = state.copyWith(
        phase: merged.isEmpty ? SearchPhase.empty : SearchPhase.data,
        page: CatalogPage(
          items: merged,
          limit: page.limit,
          offset: 0,
          total: merged.length,
        ),
        serverNextOffset: state.serverNextOffset + page.items.length,
        serverTotal: page.total,
        loadingMore: false,
        clearLoadMoreError: true,
      );
    } catch (error) {
      if (seq != _seq) {
        return;
      }
      state = state.copyWith(
        loadingMore: false,
        loadMoreError: error is AppException
            ? error
            : UnexpectedException(AppStrings.unexpected),
      );
    }
  }
}

String _hitId(CatalogSearchHit hit) {
  if (hit.type == CatalogHitType.storefront) {
    return 's:${hit.storefront!.branchId}';
  }
  return 'p:${hit.product!.productId}';
}

final catalogSearchControllerProvider =
    NotifierProvider<CatalogSearchController, CatalogSearchState>(
      CatalogSearchController.new,
    );
