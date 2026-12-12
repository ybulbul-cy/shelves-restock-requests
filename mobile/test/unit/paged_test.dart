import 'package:flutter_test/flutter_test.dart';
import 'package:shelves/core/api_client.dart';
import 'package:shelves/data/models.dart';
import 'package:shelves/state/paged.dart';

void main() {
  test('loads pages until total and refresh starts again', () async {
    var calls = 0;
    final c = PagedController<int>((p) async {
      calls++;
      final start = (p - 1) * 2;
      return PageResult([for (var i = start; i < start + 2 && i < 5; i++) i], p, 2, 5);
    });
    await c.loadMore();
    await c.loadMore();
    await c.loadMore();
    await c.loadMore();
    expect(c.items, [0, 1, 2, 3, 4]);
    expect(c.hasMore, isFalse);
    expect(calls, 3);
    await c.refresh();
    expect(c.items, [0, 1]);
  });

  test('error is kept with items, and empty is reported', () async {
    final c = PagedController<int>((p) async => throw ApiException(ApiErrorKind.network));
    await c.loadMore();
    expect(c.error, isNotNull);
    expect(c.isEmpty, isFalse);
    c.fetcher = (p) async => PageResult(<int>[], 1, 20, 0);
    await c.refresh();
    expect(c.isEmpty, isTrue);
  });
}
