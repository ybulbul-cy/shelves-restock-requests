import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:shelves/core/api_client.dart';
import 'package:shelves/data/models.dart';
import 'package:shelves/state/cart.dart';

import '../support/fake_backend.dart';

Shelf shelf(String id) => Shelf.fromJson(shelfJson(id, 'C-$id', 'رف $id'));
ShelfProduct link(String id, String shelfId) => ShelfProduct.fromJson(linkJson(id, shelfId, 'صنف $id'));

void main() {
  late FakeAdapter adapter;
  late CartController cart;

  setUp(() {
    adapter = FakeAdapter((_) => Reply(201, requestJson()));
    cart = CartController(fakeApi(adapter));
  });

  test('+/- starts at zero, never negative, zero removes the line (FR-R02/R03)', () {
    final s = shelf('s1');
    final a = link('a', 's1');
    expect(cart.selectShelf(s), isTrue);
    expect(cart.decrement(a), isFalse);
    expect(cart.quantityOf(a.id), 0);
    cart.increment(a);
    cart.increment(a);
    expect(cart.quantityOf(a.id), 2);
    expect(cart.lineCount, 1);
    cart.decrement(a);
    cart.decrement(a);
    expect(cart.isEmpty, isTrue);
    expect(cart.setQuantity(a, -1), isFalse);
    expect(cart.setQuantity(a, 10000), isFalse);
    expect(cart.setQuantity(a, 9999), isTrue);
    expect(cart.totalQuantity, 9999);
  });

  test('switching shelves with a non-empty cart needs confirmation', () {
    final s1 = shelf('s1');
    final s2 = shelf('s2');
    cart.selectShelf(s1);
    cart.increment(link('a', 's1'));
    expect(cart.selectShelf(s2), isFalse);
    expect(cart.shelf!.id, 's1');
    expect(cart.lineCount, 1);
    cart.switchShelf(s2);
    expect(cart.shelf!.id, 's2');
    expect(cart.isEmpty, isTrue);
  });

  test('items from another shelf are refused', () {
    cart.selectShelf(shelf('s1'));
    expect(cart.increment(link('x', 's2')), isFalse);
  });

  test('limit of 100 distinct lines', () {
    cart.selectShelf(shelf('s1'));
    for (var i = 0; i < 100; i++) {
      expect(cart.increment(link('l$i', 's1')), isTrue);
    }
    expect(cart.increment(link('l100', 's1')), isFalse);
    expect(cart.lineCount, 100);
  });

  test('note is capped at 500 characters', () {
    cart.setNote('x' * 900);
    expect(cart.note.length, 500);
  });

  test('success clears the cart only after the server confirms (UC-02.8)', () async {
    final done = Completer<Reply>();
    adapter.handler = (_) => done.future;
    cart.selectShelf(shelf('s1'));
    cart.setQuantity(link('a', 's1'), 3);
    final f = cart.submit();
    expect(cart.submitting, isTrue);
    expect(cart.isEmpty, isFalse);
    expect(cart.setQuantity(link('a', 's1'), 4), isFalse, reason: 'locked while sending');
    expect(() => cart.submit(), throwsStateError, reason: 'no double submit');
    done.complete(Reply(201, requestJson()));
    final d = await f;
    expect(d.number, 'SH-00000042');
    expect(cart.isEmpty, isTrue);
    expect(cart.idempotencyKey, isNull);
    expect(adapter.calls.length, 1);
  });

  test('timeout keeps cart and key; the retry reuses the same key (UC-02.9, TC-34)', () async {
    var n = 0;
    adapter.handler = (c) {
      n++;
      if (n == 1) throw NetworkFailure();
      return Reply(201, requestJson());
    };
    cart.selectShelf(shelf('s1'));
    cart.setQuantity(link('a', 's1'), 3);
    await expectLater(cart.submit(), throwsA(isA<ApiException>()));
    expect(cart.isEmpty, isFalse);
    final key = cart.idempotencyKey;
    expect(key, isNotNull);
    await cart.submit();
    expect(adapter.calls[0].headers['Idempotency-Key'], key);
    expect(adapter.calls[1].headers['Idempotency-Key'], key);
    expect(adapter.calls[0].body, adapter.calls[1].body);
  });

  test('changing the content after a failure uses a new key', () async {
    adapter.handler = (_) => throw NetworkFailure();
    cart.selectShelf(shelf('s1'));
    final a = link('a', 's1');
    cart.setQuantity(a, 3);
    await expectLater(cart.submit(), throwsA(isA<ApiException>()));
    final first = cart.idempotencyKey;
    cart.increment(a);
    expect(cart.idempotencyKey, isNull);
    await expectLater(cart.submit(), throwsA(isA<ApiException>()));
    expect(adapter.calls[1].headers['Idempotency-Key'], isNot(first));
  });

  test('payload mismatch conflict drops the key', () async {
    adapter.handler = (_) => Reply.error(
      409,
      'CONFLICT',
      details: [
        {'field': 'Idempotency-Key', 'reason': 'payload_mismatch'},
      ],
    );
    cart.selectShelf(shelf('s1'));
    cart.setQuantity(link('a', 's1'), 1);
    await expectLater(cart.submit(), throwsA(isA<ApiException>()));
    expect(cart.idempotencyKey, isNull);
    expect(cart.isEmpty, isFalse);
  });

  test('clear resets everything', () {
    cart.selectShelf(shelf('s1'));
    cart.setQuantity(link('a', 's1'), 1);
    cart.setNote('ملاحظة');
    cart.clear();
    expect(cart.shelf, isNull);
    expect(cart.isEmpty, isTrue);
    expect(cart.note, '');
  });
}
