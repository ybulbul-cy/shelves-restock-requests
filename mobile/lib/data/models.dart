enum Role { worker, manager }

Role _role(String v) => v == 'MANAGER' ? Role.manager : Role.worker;

enum RequestStatus { pending, processing, completed, cancelled }

RequestStatus parseStatus(String v) => switch (v) {
      'PENDING' => RequestStatus.pending,
      'PROCESSING' => RequestStatus.processing,
      'COMPLETED' => RequestStatus.completed,
      'CANCELLED' => RequestStatus.cancelled,
      _ => throw FormatException('Unknown status $v'),
    };

String statusWire(RequestStatus s) => s.name.toUpperCase();

/// Transitions allowed by SRS §5.1. The server enforces them too.
const Map<RequestStatus, List<RequestStatus>> transitions = {
  RequestStatus.pending: [RequestStatus.processing, RequestStatus.cancelled],
  RequestStatus.processing: [RequestStatus.completed, RequestStatus.cancelled],
  RequestStatus.completed: [],
  RequestStatus.cancelled: [],
};

enum StockStatus { critical, low, available }

StockStatus parseStock(String v) => switch (v) {
      'CRITICAL' => StockStatus.critical,
      'LOW' => StockStatus.low,
      _ => StockStatus.available,
    };

DateTime _dt(Object? v) => DateTime.parse(v as String).toLocal();
DateTime? _dtOrNull(Object? v) => v == null ? null : _dt(v);

class User {
  User({
    required this.id,
    required this.username,
    required this.displayName,
    required this.role,
    required this.isActive,
    required this.mustChangePassword,
    this.createdAt,
  });

  factory User.fromJson(Map<String, dynamic> j) => User(
        id: j['id'] as String,
        username: j['username'] as String,
        displayName: j['display_name'] as String,
        role: _role(j['role'] as String),
        isActive: j['is_active'] as bool,
        mustChangePassword: j['must_change_password'] as bool,
        createdAt: _dtOrNull(j['created_at']),
      );

  final String id;
  final String username;
  final String displayName;
  final Role role;
  final bool isActive;
  final bool mustChangePassword;
  final DateTime? createdAt;

  bool get isManager => role == Role.manager;
}

class Product {
  Product({
    required this.id,
    required this.sku,
    required this.name,
    required this.unit,
    required this.isActive,
  });

  factory Product.fromJson(Map<String, dynamic> j) => Product(
        id: j['id'] as String,
        sku: j['sku'] as String,
        name: j['name'] as String,
        unit: j['unit'] as String,
        isActive: j['is_active'] as bool,
      );

  final String id;
  final String sku;
  final String name;
  final String unit;
  final bool isActive;
}

class Shelf {
  Shelf({
    required this.id,
    required this.code,
    required this.name,
    required this.location,
    required this.isActive,
  });

  factory Shelf.fromJson(Map<String, dynamic> j) => Shelf(
        id: j['id'] as String,
        code: j['code'] as String,
        name: j['name'] as String,
        location: j['location'] as String?,
        isActive: j['is_active'] as bool,
      );

  final String id;
  final String code;
  final String name;
  final String? location;
  final bool isActive;
}

class ShelfProduct {
  ShelfProduct({
    required this.id,
    required this.shelfId,
    required this.productId,
    required this.sku,
    required this.name,
    required this.unit,
    required this.currentQuantity,
    required this.criticalThreshold,
    required this.lowThreshold,
    required this.stockStatus,
    required this.isActive,
    required this.productIsActive,
  });

  factory ShelfProduct.fromJson(Map<String, dynamic> j) => ShelfProduct(
        id: j['id'] as String,
        shelfId: j['shelf_id'] as String,
        productId: j['product_id'] as String,
        sku: j['sku'] as String,
        name: j['name'] as String,
        unit: j['unit'] as String,
        currentQuantity: j['current_quantity'] as int,
        criticalThreshold: j['critical_threshold'] as int,
        lowThreshold: j['low_threshold'] as int,
        stockStatus: parseStock(j['stock_status'] as String),
        isActive: j['is_active'] as bool,
        productIsActive: j['product_is_active'] as bool,
      );

  final String id;
  final String shelfId;
  final String productId;
  final String sku;
  final String name;
  final String unit;
  final int currentQuantity;
  final int criticalThreshold;
  final int lowThreshold;
  final StockStatus stockStatus;
  final bool isActive;
  final bool productIsActive;
}

class RequestSummary {
  RequestSummary({
    required this.id,
    required this.number,
    required this.workerName,
    required this.shelfName,
    required this.status,
    required this.itemCount,
    required this.totalQuantity,
    required this.version,
    required this.createdAt,
    required this.updatedAt,
  });

  factory RequestSummary.fromJson(Map<String, dynamic> j) => RequestSummary(
        id: j['id'] as String,
        number: j['request_number'] as String,
        workerName: j['worker_name'] as String,
        shelfName: j['shelf_name'] as String,
        status: parseStatus(j['status'] as String),
        itemCount: j['item_count'] as int,
        totalQuantity: j['total_quantity'] as int,
        version: j['version'] as int,
        createdAt: _dt(j['created_at']),
        updatedAt: _dt(j['updated_at']),
      );

  final String id;
  final String number;
  final String workerName;
  final String shelfName;
  final RequestStatus status;
  final int itemCount;
  final int totalQuantity;
  final int version;
  final DateTime createdAt;
  final DateTime updatedAt;
}

class RequestItem {
  RequestItem({
    required this.id,
    required this.productId,
    required this.sku,
    required this.name,
    required this.unit,
    required this.quantity,
  });

  factory RequestItem.fromJson(Map<String, dynamic> j) => RequestItem(
        id: j['id'] as String,
        productId: j['product_id'] as String,
        sku: j['sku'] as String,
        name: j['name'] as String,
        unit: j['unit'] as String,
        quantity: j['quantity'] as int,
      );

  final String id;
  final String productId;
  final String sku;
  final String name;
  final String unit;
  final int quantity;
}

class HistoryEntry {
  HistoryEntry({
    required this.sequence,
    required this.from,
    required this.to,
    required this.actorName,
    required this.note,
    required this.createdAt,
  });

  factory HistoryEntry.fromJson(Map<String, dynamic> j) => HistoryEntry(
        sequence: j['sequence'] as int,
        from: j['from_status'] == null ? null : parseStatus(j['from_status'] as String),
        to: parseStatus(j['to_status'] as String),
        actorName: j['actor_name'] as String,
        note: j['note'] as String?,
        createdAt: _dt(j['created_at']),
      );

  final int sequence;
  final RequestStatus? from;
  final RequestStatus to;
  final String actorName;
  final String? note;
  final DateTime createdAt;
}

class RequestDetail extends RequestSummary {
  RequestDetail({
    required super.id,
    required super.number,
    required super.workerName,
    required super.shelfName,
    required super.status,
    required super.itemCount,
    required super.totalQuantity,
    required super.version,
    required super.createdAt,
    required super.updatedAt,
    required this.shelfId,
    required this.shelfCode,
    required this.workerId,
    required this.note,
    required this.items,
    required this.history,
  });

  factory RequestDetail.fromJson(Map<String, dynamic> j) {
    final s = RequestSummary.fromJson(j);
    return RequestDetail(
      id: s.id,
      number: s.number,
      workerName: s.workerName,
      shelfName: s.shelfName,
      status: s.status,
      itemCount: s.itemCount,
      totalQuantity: s.totalQuantity,
      version: s.version,
      createdAt: s.createdAt,
      updatedAt: s.updatedAt,
      shelfId: j['shelf_id'] as String,
      shelfCode: j['shelf_code'] as String,
      workerId: j['worker_id'] as String,
      note: j['note'] as String?,
      items: (j['items'] as List).map((e) => RequestItem.fromJson(e as Map<String, dynamic>)).toList(),
      history:
          (j['history'] as List).map((e) => HistoryEntry.fromJson(e as Map<String, dynamic>)).toList(),
    );
  }

  final String shelfId;
  final String shelfCode;
  final String workerId;
  final String? note;
  final List<RequestItem> items;
  final List<HistoryEntry> history;
}

class DashboardSummary {
  DashboardSummary(this.counts, this.total);

  factory DashboardSummary.fromJson(Map<String, dynamic> j) => DashboardSummary(
        {for (final s in RequestStatus.values) s: j[statusWire(s)] as int},
        j['total'] as int,
      );

  final Map<RequestStatus, int> counts;
  final int total;
}

class PageResult<T> {
  PageResult(this.items, this.page, this.pageSize, this.total);

  factory PageResult.fromJson(Map<String, dynamic> j, T Function(Map<String, dynamic>) parse) =>
      PageResult(
        (j['items'] as List).map((e) => parse(e as Map<String, dynamic>)).toList(),
        j['page'] as int,
        j['page_size'] as int,
        j['total'] as int,
      );

  final List<T> items;
  final int page;
  final int pageSize;
  final int total;

  bool get hasMore => page * pageSize < total;
}

class LoginResult {
  LoginResult(this.token, this.expiresIn, this.user);
  final String token;
  final int expiresIn;
  final User user;
}
