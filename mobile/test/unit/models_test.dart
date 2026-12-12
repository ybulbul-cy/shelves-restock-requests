import 'package:flutter_test/flutter_test.dart';
import 'package:shelves/data/models.dart';

import '../support/fake_backend.dart';

void main() {
  test('transition table matches SRS §5.1', () {
    expect(transitions[RequestStatus.pending], [RequestStatus.processing, RequestStatus.cancelled]);
    expect(transitions[RequestStatus.processing], [RequestStatus.completed, RequestStatus.cancelled]);
    expect(transitions[RequestStatus.completed], isEmpty);
    expect(transitions[RequestStatus.cancelled], isEmpty);
  });

  test('parses request detail, dates become local', () {
    final d = RequestDetail.fromJson(requestJson(status: 'PROCESSING', version: 2));
    expect(d.status, RequestStatus.processing);
    expect(d.items.single.quantity, 2);
    expect(d.createdAt.isUtc, isFalse);
    expect(d.createdAt.toUtc(), DateTime.utc(2026, 12, 1, 8));
  });

  test('unknown status is rejected', () {
    expect(() => parseStatus('DONE'), throwsFormatException);
  });

  test('page result knows when more pages exist', () {
    final p = PageResult.fromJson(page([], pageSize: 20, total: 41), (j) => j);
    expect(p.hasMore, isTrue);
    expect(PageResult.fromJson(page([], page: 3, total: 41), (j) => j).hasMore, isFalse);
  });

  test('dashboard counts', () {
    final s = DashboardSummary.fromJson({'PENDING': 1, 'PROCESSING': 2, 'COMPLETED': 3, 'CANCELLED': 4, 'total': 10});
    expect(s.counts[RequestStatus.completed], 3);
    expect(s.total, 10);
  });

  test('shelf product stock status', () {
    final l = ShelfProduct.fromJson(linkJson('l-1', 's-1', 'ماء', stock: 'CRITICAL'));
    expect(l.stockStatus, StockStatus.critical);
  });
}
