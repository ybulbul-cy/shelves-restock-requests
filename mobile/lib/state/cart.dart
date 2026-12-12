import 'package:flutter/foundation.dart';

import '../core/api_client.dart';
import '../core/ids.dart';
import '../data/models.dart';
import '../data/shelves_api.dart';

class CartLine {
  CartLine(this.product, this.quantity);
  final ShelfProduct product;
  int quantity;
}

/// The worker's draft request. It lives in memory only (SRS §9.4): closing the
/// app loses it, and it is cleared on sign-out.
class CartController extends ChangeNotifier {
  CartController(this.api);

  final ShelvesApi api;

  static const int maxQuantity = 9999;
  static const int maxLines = 100;
  static const int maxNote = 500;

  Shelf? _shelf;
  final Map<String, CartLine> _lines = {};
  String _note = '';
  String? _idempotencyKey;
  bool _submitting = false;

  Shelf? get shelf => _shelf;
  String get note => _note;
  bool get submitting => _submitting;
  bool get isEmpty => _lines.isEmpty;
  int get lineCount => _lines.length;
  int get totalQuantity => _lines.values.fold(0, (s, l) => s + l.quantity);
  List<CartLine> get lines => List.unmodifiable(_lines.values);

  /// The key used for the current content; kept across retries of the same
  /// content and replaced when the content changes.
  String? get idempotencyKey => _idempotencyKey;

  int quantityOf(String linkId) => _lines[linkId]?.quantity ?? 0;

  /// Returns false when another shelf already has items: the caller must ask
  /// the user before calling [switchShelf] (FR-R03).
  bool selectShelf(Shelf shelf) {
    if (_shelf?.id == shelf.id) {
      _shelf = shelf;
      return true;
    }
    if (_lines.isNotEmpty) return false;
    _shelf = shelf;
    _changed();
    return true;
  }

  void switchShelf(Shelf shelf) {
    _lines.clear();
    _note = '';
    _shelf = shelf;
    _changed();
  }

  /// Sets the quantity of [product]; 0 removes the line. Returns false when the
  /// value cannot be applied (negative, too large, or the line limit is hit).
  bool setQuantity(ShelfProduct product, int quantity) {
    if (_submitting) return false;
    if (quantity < 0 || quantity > maxQuantity) return false;
    if (_shelf == null || product.shelfId != _shelf!.id) return false;
    final line = _lines[product.id];
    if (quantity == 0) {
      if (line == null) return true;
      _lines.remove(product.id);
    } else if (line == null) {
      if (_lines.length >= maxLines) return false;
      _lines[product.id] = CartLine(product, quantity);
    } else {
      if (line.quantity == quantity) return true;
      line.quantity = quantity;
    }
    _changed();
    return true;
  }

  bool increment(ShelfProduct p) => setQuantity(p, quantityOf(p.id) + 1);

  bool decrement(ShelfProduct p) {
    final q = quantityOf(p.id);
    return q == 0 ? false : setQuantity(p, q - 1);
  }

  void setNote(String value) {
    if (_submitting) return;
    final v = value.length > maxNote ? value.substring(0, maxNote) : value;
    if (v == _note) return;
    _note = v;
    _changed();
  }

  /// Sends the request. The cart is cleared only after the server confirms it
  /// (UC-02.8); on any failure the cart and the key stay for a retry (UC-02.9).
  Future<RequestDetail> submit() async {
    if (_submitting) throw StateError('already submitting');
    final shelf = _shelf;
    if (shelf == null || _lines.isEmpty) throw StateError('empty cart');
    _submitting = true;
    _idempotencyKey ??= uuidV4();
    notifyListeners();
    try {
      final detail = await api.createRequest(
        shelfId: shelf.id,
        items: {for (final l in _lines.values) l.product.id: l.quantity},
        note: _note,
        idempotencyKey: _idempotencyKey!,
      );
      _submitting = false;
      _lines.clear();
      _note = '';
      _idempotencyKey = null;
      notifyListeners();
      return detail;
    } on ApiException catch (e) {
      _submitting = false;
      final mismatch =
          e.kind == ApiErrorKind.conflict && e.detailFor('Idempotency-Key')?['reason'] == 'payload_mismatch';
      if (mismatch) _idempotencyKey = null;
      notifyListeners();
      rethrow;
    } catch (_) {
      _submitting = false;
      notifyListeners();
      rethrow;
    }
  }

  void clear() {
    _lines.clear();
    _note = '';
    _shelf = null;
    _idempotencyKey = null;
    _submitting = false;
    notifyListeners();
  }

  void _changed() {
    _idempotencyKey = null;
    notifyListeners();
  }
}
