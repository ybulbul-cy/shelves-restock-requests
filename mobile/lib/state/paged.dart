import 'package:flutter/foundation.dart';

import '../core/api_client.dart';
import '../data/models.dart';

typedef PageFetcher<T> = Future<PageResult<T>> Function(int page);

/// Server-side paging for list screens (FR-D03): first page, more pages on
/// scroll, manual refresh, and explicit loading/empty/error states (FR-X01).
class PagedController<T> extends ChangeNotifier {
  PagedController(this._fetch);

  PageFetcher<T> _fetch;
  final List<T> items = [];
  int _page = 0;
  int total = 0;
  bool loading = false;
  ApiException? error;
  bool _loadedOnce = false;
  int _generation = 0;

  bool get loadedOnce => _loadedOnce;
  bool get hasMore => !_loadedOnce || items.length < total;
  bool get isEmpty => _loadedOnce && items.isEmpty && error == null;

  set fetcher(PageFetcher<T> f) => _fetch = f;

  Future<void> refresh() async {
    _generation++;
    items.clear();
    _page = 0;
    total = 0;
    _loadedOnce = false;
    error = null;
    loading = false;
    await loadMore();
  }

  Future<void> loadMore() async {
    if (loading || (_loadedOnce && !hasMore)) return;
    final gen = _generation;
    loading = true;
    error = null;
    notifyListeners();
    try {
      final res = await _fetch(_page + 1);
      if (gen != _generation) return;
      items.addAll(res.items);
      total = res.total;
      _page = res.page;
      _loadedOnce = true;
    } on ApiException catch (e) {
      if (gen != _generation) return;
      error = e;
    } finally {
      if (gen == _generation) {
        loading = false;
        notifyListeners();
      }
    }
  }
}
