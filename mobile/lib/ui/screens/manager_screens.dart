import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/api_client.dart';
import '../../data/models.dart';
import '../../data/shelves_api.dart';
import '../../state/paged.dart';
import '../strings.dart';
import '../widgets/common.dart';
import 'auth_screens.dart';
import 'request_screens.dart';

void _push(BuildContext context, Widget screen) =>
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => screen));

// ======================================================================= dashboard
class ManagerDashboard extends StatefulWidget {
  const ManagerDashboard({super.key});

  @override
  State<ManagerDashboard> createState() => _ManagerDashboardState();
}

class _ManagerDashboardState extends State<ManagerDashboard> {
  DashboardSummary? _summary;
  Object? _error;
  bool _loading = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final s = await context.read<ShelvesApi>().dashboard();
      if (mounted) setState(() => _summary = s);
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _go(Widget screen) async {
    await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => screen));
    if (mounted) unawaited(_load());
  }

  @override
  Widget build(BuildContext context) {
    final s = _summary;
    return Scaffold(
      appBar: AppBar(
        title: const Text(S.dashboard),
        actions: [
          IconButton(tooltip: S.refresh, icon: const Icon(Icons.refresh), onPressed: _loading ? null : _load),
          IconButton(
            tooltip: S.profile,
            icon: const Icon(Icons.person),
            onPressed: () => _push(context, const ProfileScreen()),
          ),
        ],
      ),
      body: SafeArea(
        child: RefreshIndicator(
          onRefresh: _load,
          child: ListView(
            padding: const EdgeInsets.all(12),
            children: [
              if (_loading) const LinearProgressIndicator(),
              if (s == null && _error != null) ErrorView(error: _error!, onRetry: _load),
              if (s == null && _error == null) const LoadingView(),
              if (s != null) ...[
                if (_error != null) Text(S.error(_error!)),
                Wrap(spacing: 8, runSpacing: 8, children: [
                  for (final st in RequestStatus.values)
                    _CountCard(
                      key: Key('count-${st.name}'),
                      label: S.status(st),
                      value: s.counts[st]!,
                      onTap: () => _go(AllRequestsScreen(initialStatus: st)),
                    ),
                  _CountCard(label: 'الإجمالي', value: s.total, onTap: () => _go(const AllRequestsScreen())),
                ]),
              ],
              const Divider(height: 24),
              _NavTile(Icons.receipt_long, S.allRequests, () => _go(const AllRequestsScreen())),
              _NavTile(Icons.shelves, S.shelves, () => _go(const ShelvesAdminScreen())),
              _NavTile(Icons.inventory_2, S.products, () => _go(const ProductsScreen())),
              _NavTile(Icons.group, S.workers, () => _go(const WorkersScreen())),
            ],
          ),
        ),
      ),
    );
  }
}

class _CountCard extends StatelessWidget {
  const _CountCard({super.key, required this.label, required this.value, required this.onTap});
  final String label;
  final int value;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => SizedBox(
        width: 150,
        child: Card(
          child: InkWell(
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(label),
                Text('$value', style: Theme.of(context).textTheme.headlineMedium),
              ]),
            ),
          ),
        ),
      );
}

class _NavTile extends StatelessWidget {
  const _NavTile(this.icon, this.label, this.onTap);
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => ListTile(
        minTileHeight: kTouch,
        leading: Icon(icon),
        title: Text(label),
        trailing: const Icon(Icons.chevron_left),
        onTap: onTap,
      );
}

// ======================================================================= requests
class AllRequestsScreen extends StatefulWidget {
  const AllRequestsScreen({super.key, this.initialStatus});
  final RequestStatus? initialStatus;

  @override
  State<AllRequestsScreen> createState() => _AllRequestsScreenState();
}

class _AllRequestsScreenState extends State<AllRequestsScreen> {
  late final PagedController<RequestSummary> _list;
  RequestStatus? _status;
  String _q = '';
  Shelf? _shelf;
  User? _worker;
  DateTimeRange? _range;

  @override
  void initState() {
    super.initState();
    _status = widget.initialStatus;
    final api = context.read<ShelvesApi>();
    _list = PagedController((p) => api.requests(
          page: p,
          status: _status,
          q: _q,
          shelfId: _shelf?.id,
          workerId: _worker?.id,
          from: _range?.start,
          to: _range?.end.add(const Duration(days: 1)),
        ));
  }

  @override
  void dispose() {
    _list.dispose();
    super.dispose();
  }

  void _apply(VoidCallback change) {
    setState(change);
    unawaited(_list.refresh());
  }

  Future<void> _pickShelf() async {
    final api = context.read<ShelvesApi>();
    final s = await Navigator.of(context).push<Shelf>(MaterialPageRoute(
      builder: (_) => PickerScreen<Shelf>(
        title: S.shelf,
        fetch: (p, q) => api.shelves(page: p, q: q),
        label: (s) => '${s.name} (${s.code})',
      ),
    ));
    if (s != null) _apply(() => _shelf = s);
  }

  Future<void> _pickWorker() async {
    final api = context.read<ShelvesApi>();
    final w = await Navigator.of(context).push<User>(MaterialPageRoute(
      builder: (_) => PickerScreen<User>(
        title: S.workerName,
        fetch: (p, q) => api.workers(page: p, q: q),
        label: (u) => '${u.displayName} (${u.username})',
      ),
    ));
    if (w != null) _apply(() => _worker = w);
  }

  Future<void> _pickRange() async {
    final now = DateTime.now();
    final r = await showDateRangePicker(
      context: context,
      firstDate: DateTime(now.year - 5),
      lastDate: DateTime(now.year, now.month, now.day),
      initialDateRange: _range,
    );
    if (r != null) _apply(() => _range = r);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(
          title: const Text(S.allRequests),
          actions: [IconButton(tooltip: S.refresh, icon: const Icon(Icons.refresh), onPressed: _list.refresh)],
        ),
        body: SafeArea(
          child: Column(children: [
            SearchBox(hint: 'بحث برقم الطلب', onSearch: (q) => _apply(() => _q = q)),
            StatusFilter(value: _status, onChanged: (s) => _apply(() => _status = s)),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
              child: Row(children: [
                _FilterChip(
                  label: _shelf == null ? S.shelf : '${S.shelf}: ${_shelf!.name}',
                  active: _shelf != null,
                  onTap: _pickShelf,
                  onClear: () => _apply(() => _shelf = null),
                ),
                _FilterChip(
                  label: _worker == null ? S.workerName : '${S.workerName}: ${_worker!.displayName}',
                  active: _worker != null,
                  onTap: _pickWorker,
                  onClear: () => _apply(() => _worker = null),
                ),
                _FilterChip(
                  label: _range == null
                      ? 'الفترة'
                      : '${S.date(_range!.start).split(' ').first} – ${S.date(_range!.end).split(' ').first}',
                  active: _range != null,
                  onTap: _pickRange,
                  onClear: () => _apply(() => _range = null),
                ),
              ]),
            ),
            Expanded(
              child: PagedList<RequestSummary>(
                controller: _list,
                emptyText: 'لا توجد طلبات مطابقة',
                itemBuilder: (context, r) => RequestTile(
                  request: r,
                  showWorker: true,
                  onTap: () async {
                    await Navigator.of(context).push(MaterialPageRoute<void>(
                      builder: (_) => RequestDetailScreen(requestId: r.id, manager: true),
                    ));
                    unawaited(_list.refresh());
                  },
                ),
              ),
            ),
          ]),
        ),
      );
}

class _FilterChip extends StatelessWidget {
  const _FilterChip({required this.label, required this.active, required this.onTap, required this.onClear});
  final String label;
  final bool active;
  final VoidCallback onTap;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsetsDirectional.only(end: 6),
        child: InputChip(
          label: Text(label),
          selected: active,
          onPressed: onTap,
          onDeleted: active ? onClear : null,
        ),
      );
}

/// Searchable, paged selection list.
class PickerScreen<T> extends StatefulWidget {
  const PickerScreen({super.key, required this.title, required this.fetch, required this.label});
  final String title;
  final Future<PageResult<T>> Function(int page, String q) fetch;
  final String Function(T) label;

  @override
  State<PickerScreen<T>> createState() => _PickerScreenState<T>();
}

class _PickerScreenState<T> extends State<PickerScreen<T>> {
  late final PagedController<T> _list;
  String _q = '';

  @override
  void initState() {
    super.initState();
    _list = PagedController((p) => widget.fetch(p, _q));
  }

  @override
  void dispose() {
    _list.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(widget.title)),
        body: SafeArea(
          child: PagedList<T>(
            controller: _list,
            header: SearchBox(onSearch: (q) {
              _q = q;
              unawaited(_list.refresh());
            }),
            itemBuilder: (context, item) => ListTile(
              minTileHeight: kTouch,
              title: Text(widget.label(item)),
              onTap: () => Navigator.of(context).pop(item),
            ),
          ),
        ),
      );
}

// ======================================================================= helpers
class _ActiveFilter extends StatelessWidget {
  const _ActiveFilter({required this.value, required this.onChanged});
  final bool? value;
  final void Function(bool?) onChanged;

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        child: Row(children: [
          for (final (v, l) in [(null, 'الكل'), (true, S.active), (false, S.archived)])
            Padding(
              padding: const EdgeInsetsDirectional.only(end: 6),
              child: ChoiceChip(label: Text(l), selected: value == v, onSelected: (_) => onChanged(v)),
            ),
        ]),
      );
}

Widget _activeBadge(bool active) => Semantics(
      label: active ? S.active : S.archived,
      excludeSemantics: true,
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Icon(active ? Icons.check_circle : Icons.archive, size: 16),
        const SizedBox(width: 2),
        Text(active ? S.active : S.archived),
      ]),
    );

/// Shared form scaffold: validates, saves, shows the server error in place.
class _FormPage extends StatefulWidget {
  const _FormPage({required this.title, required this.fields, required this.onSave, this.confirmText});
  final String title;
  final List<Widget> fields;
  final Future<void> Function() onSave;

  /// When set, the user confirms this text before the save is sent.
  final String? confirmText;

  @override
  State<_FormPage> createState() => _FormPageState();
}

class _FormPageState extends State<_FormPage> {
  final _form = GlobalKey<FormState>();
  bool _busy = false;
  String? _error;

  Future<void> _save() async {
    if (_busy || !_form.currentState!.validate()) return;
    final confirmText = widget.confirmText;
    if (confirmText != null && !await confirmDialog(context, widget.title, confirmText)) return;
    if (!mounted) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.onSave();
      if (mounted) Navigator.of(context).pop(true);
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = S.error(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(widget.title)),
        body: SafeArea(
          child: Form(
            key: _form,
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                for (final f in widget.fields) Padding(padding: const EdgeInsets.only(bottom: 12), child: f),
                if (_error != null)
                  Semantics(
                    liveRegion: true,
                    child: Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
                  ),
                const SizedBox(height: 12),
                FilledButton(
                  key: const Key('form-save'),
                  onPressed: _busy ? null : _save,
                  child: Text(_busy ? S.loading : S.save),
                ),
              ],
            ),
          ),
        ),
      );
}

String? _textMax(String? v, int max, {bool required = true}) {
  final t = v?.trim() ?? '';
  if (t.isEmpty) return required ? S.required : null;
  if (t.length > max) return 'الحد الأقصى $max حرفاً';
  return null;
}

String? _intField(String? v, {int min = 0, int max = 999999}) {
  final n = int.tryParse(v?.trim() ?? '');
  if (n == null || n < min || n > max) return S.invalidNumber;
  return null;
}

final _digits = [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(6)];

Future<void> _toggleActive(
  BuildContext context, {
  required bool isActive,
  required String name,
  required Future<void> Function(bool) apply,
  required VoidCallback done,
  String activateLabel = S.restoreItem,
  String deactivateLabel = S.archive,
}) async {
  final label = isActive ? deactivateLabel : activateLabel;
  if (!await confirmDialog(context, label, '$label: $name؟', confirmLabel: label)) return;
  try {
    await apply(!isActive);
    if (context.mounted) showMessage(context, S.saved);
    done();
  } on ApiException catch (e) {
    if (context.mounted) showMessage(context, S.error(e));
  }
}

// ======================================================================= products
class ProductsScreen extends StatefulWidget {
  const ProductsScreen({super.key});

  @override
  State<ProductsScreen> createState() => _ProductsScreenState();
}

class _ProductsScreenState extends State<ProductsScreen> {
  late final PagedController<Product> _list;
  String _q = '';
  bool? _active;

  @override
  void initState() {
    super.initState();
    final api = context.read<ShelvesApi>();
    _list = PagedController((p) => api.products(page: p, q: _q, isActive: _active));
  }

  @override
  void dispose() {
    _list.dispose();
    super.dispose();
  }

  Future<void> _form([Product? p]) async {
    final ok = await Navigator.of(context)
        .push<bool>(MaterialPageRoute(builder: (_) => ProductFormScreen(product: p)));
    if (ok == true) unawaited(_list.refresh());
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text(S.products)),
        floatingActionButton: FloatingActionButton(
          tooltip: 'صنف جديد',
          onPressed: _form,
          child: const Icon(Icons.add),
        ),
        body: SafeArea(
          child: PagedList<Product>(
            controller: _list,
            header: Column(children: [
              SearchBox(onSearch: (q) {
                _q = q;
                unawaited(_list.refresh());
              }),
              _ActiveFilter(value: _active, onChanged: (v) {
                setState(() => _active = v);
                unawaited(_list.refresh());
              }),
            ]),
            itemBuilder: (context, p) => ListTile(
              minTileHeight: kTouch,
              title: Text(p.name),
              subtitle: Wrap(spacing: 8, children: [Text('${p.sku} • ${p.unit}'), _activeBadge(p.isActive)]),
              onTap: () => _form(p),
              trailing: IconButton(
                tooltip: p.isActive ? S.archive : S.restoreItem,
                icon: Icon(p.isActive ? Icons.archive_outlined : Icons.unarchive_outlined),
                onPressed: () => _toggleActive(
                  context,
                  isActive: p.isActive,
                  name: p.name,
                  apply: (v) => context.read<ShelvesApi>().updateProduct(p.id, {'is_active': v}),
                  done: _list.refresh,
                ),
              ),
            ),
          ),
        ),
      );
}

class ProductFormScreen extends StatefulWidget {
  const ProductFormScreen({super.key, this.product});
  final Product? product;

  @override
  State<ProductFormScreen> createState() => _ProductFormScreenState();
}

class _ProductFormScreenState extends State<ProductFormScreen> {
  late final _sku = TextEditingController(text: widget.product?.sku);
  late final _name = TextEditingController(text: widget.product?.name);
  late final _unit = TextEditingController(text: widget.product?.unit);

  @override
  void dispose() {
    _sku.dispose();
    _name.dispose();
    _unit.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final api = context.read<ShelvesApi>();
    final p = widget.product;
    if (p == null) {
      await api.createProduct(sku: _sku.text.trim(), name: _name.text.trim(), unit: _unit.text.trim());
    } else {
      final changes = <String, dynamic>{
        if (_sku.text.trim() != p.sku) 'sku': _sku.text.trim(),
        if (_name.text.trim() != p.name) 'name': _name.text.trim(),
        if (_unit.text.trim() != p.unit) 'unit': _unit.text.trim(),
      };
      if (changes.isNotEmpty) await api.updateProduct(p.id, changes);
    }
  }

  @override
  Widget build(BuildContext context) => _FormPage(
        title: widget.product == null ? 'صنف جديد' : 'تعديل صنف',
        onSave: _save,
        fields: [
          TextFormField(
            controller: _sku,
            decoration: const InputDecoration(labelText: S.sku),
            validator: (v) => _textMax(v, 64),
          ),
          TextFormField(
            controller: _name,
            decoration: const InputDecoration(labelText: S.name),
            validator: (v) => _textMax(v, 120),
          ),
          TextFormField(
            controller: _unit,
            decoration: const InputDecoration(labelText: S.unit),
            validator: (v) => _textMax(v, 30),
          ),
        ],
      );
}

// ======================================================================= shelves
class ShelvesAdminScreen extends StatefulWidget {
  const ShelvesAdminScreen({super.key});

  @override
  State<ShelvesAdminScreen> createState() => _ShelvesAdminScreenState();
}

class _ShelvesAdminScreenState extends State<ShelvesAdminScreen> {
  late final PagedController<Shelf> _list;
  String _q = '';
  bool? _active;

  @override
  void initState() {
    super.initState();
    final api = context.read<ShelvesApi>();
    _list = PagedController((p) => api.shelves(page: p, q: _q, isActive: _active));
  }

  @override
  void dispose() {
    _list.dispose();
    super.dispose();
  }

  Future<void> _form([Shelf? s]) async {
    final ok = await Navigator.of(context).push<bool>(MaterialPageRoute(builder: (_) => ShelfFormScreen(shelf: s)));
    if (ok == true) unawaited(_list.refresh());
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text(S.shelves)),
        floatingActionButton: FloatingActionButton(tooltip: 'رف جديد', onPressed: _form, child: const Icon(Icons.add)),
        body: SafeArea(
          child: PagedList<Shelf>(
            controller: _list,
            header: Column(children: [
              SearchBox(onSearch: (q) {
                _q = q;
                unawaited(_list.refresh());
              }),
              _ActiveFilter(value: _active, onChanged: (v) {
                setState(() => _active = v);
                unawaited(_list.refresh());
              }),
            ]),
            itemBuilder: (context, s) => ListTile(
              minTileHeight: kTouch,
              title: Text(s.name),
              subtitle: Wrap(spacing: 8, children: [
                Text([s.code, if (s.location != null) s.location!].join(' • ')),
                _activeBadge(s.isActive),
              ]),
              onTap: () => _push(context, ShelfManagementScreen(shelf: s)),
              trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                IconButton(tooltip: 'تعديل ${s.name}', icon: const Icon(Icons.edit), onPressed: () => _form(s)),
                IconButton(
                  tooltip: s.isActive ? S.archive : S.restoreItem,
                  icon: Icon(s.isActive ? Icons.archive_outlined : Icons.unarchive_outlined),
                  onPressed: () => _toggleActive(
                    context,
                    isActive: s.isActive,
                    name: s.name,
                    apply: (v) => context.read<ShelvesApi>().updateShelf(s.id, {'is_active': v}),
                    done: _list.refresh,
                  ),
                ),
              ]),
            ),
          ),
        ),
      );
}

class ShelfFormScreen extends StatefulWidget {
  const ShelfFormScreen({super.key, this.shelf});
  final Shelf? shelf;

  @override
  State<ShelfFormScreen> createState() => _ShelfFormScreenState();
}

class _ShelfFormScreenState extends State<ShelfFormScreen> {
  late final _code = TextEditingController(text: widget.shelf?.code);
  late final _name = TextEditingController(text: widget.shelf?.name);
  late final _location = TextEditingController(text: widget.shelf?.location);

  @override
  void dispose() {
    _code.dispose();
    _name.dispose();
    _location.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final api = context.read<ShelvesApi>();
    final s = widget.shelf;
    final loc = _location.text.trim();
    if (s == null) {
      await api.createShelf(code: _code.text.trim(), name: _name.text.trim(), location: loc.isEmpty ? null : loc);
    } else {
      final changes = <String, dynamic>{
        if (_code.text.trim() != s.code) 'code': _code.text.trim(),
        if (_name.text.trim() != s.name) 'name': _name.text.trim(),
        if (loc != (s.location ?? '')) 'location': loc.isEmpty ? null : loc,
      };
      if (changes.isNotEmpty) await api.updateShelf(s.id, changes);
    }
  }

  @override
  Widget build(BuildContext context) => _FormPage(
        title: widget.shelf == null ? 'رف جديد' : 'تعديل رف',
        onSave: _save,
        fields: [
          TextFormField(
            controller: _code,
            decoration: const InputDecoration(labelText: S.code),
            validator: (v) => _textMax(v, 64),
          ),
          TextFormField(
            controller: _name,
            decoration: const InputDecoration(labelText: S.name),
            validator: (v) => _textMax(v, 120),
          ),
          TextFormField(
            controller: _location,
            decoration: const InputDecoration(labelText: S.location),
            validator: (v) => _textMax(v, 200, required: false),
          ),
        ],
      );
}

/// Links of one shelf: add, edit stock and thresholds, (de)activate.
class ShelfManagementScreen extends StatefulWidget {
  const ShelfManagementScreen({super.key, required this.shelf});
  final Shelf shelf;

  @override
  State<ShelfManagementScreen> createState() => _ShelfManagementScreenState();
}

class _ShelfManagementScreenState extends State<ShelfManagementScreen> {
  late final PagedController<ShelfProduct> _list;
  String _q = '';
  StockStatus? _stock;

  @override
  void initState() {
    super.initState();
    final api = context.read<ShelvesApi>();
    _list = PagedController((p) => api.shelfProducts(widget.shelf.id, page: p, q: _q, stock: _stock));
  }

  @override
  void dispose() {
    _list.dispose();
    super.dispose();
  }

  Future<void> _edit({ShelfProduct? link}) async {
    final ok = await Navigator.of(context).push<bool>(
      MaterialPageRoute(builder: (_) => LinkFormScreen(shelf: widget.shelf, link: link)),
    );
    if (ok == true) unawaited(_list.refresh());
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text('${widget.shelf.name} (${widget.shelf.code})')),
        floatingActionButton: FloatingActionButton.extended(
          onPressed: () => _edit(),
          icon: const Icon(Icons.add_link),
          label: const Text(S.addLink),
        ),
        body: SafeArea(
          child: PagedList<ShelfProduct>(
            controller: _list,
            header: Column(children: [
              SearchBox(onSearch: (q) {
                _q = q;
                unawaited(_list.refresh());
              }),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Row(children: [
                  for (final s in <StockStatus?>[null, ...StockStatus.values])
                    Padding(
                      padding: const EdgeInsetsDirectional.only(end: 6),
                      child: ChoiceChip(
                        label: Text(s == null ? 'الكل' : S.stock(s)),
                        selected: _stock == s,
                        onSelected: (_) {
                          setState(() => _stock = s);
                          unawaited(_list.refresh());
                        },
                      ),
                    ),
                ]),
              ),
            ]),
            itemBuilder: (context, l) {
              final shortage = l.lowThreshold - l.currentQuantity;
              return ListTile(
                title: Text(l.name),
                subtitle: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('${l.sku} • ${l.unit}'),
                  Text('${S.currentQty}: ${l.currentQuantity} • ${S.critical}: ${l.criticalThreshold} • '
                      '${S.low}: ${l.lowThreshold}'),
                  Text(shortage > 0 ? 'النقص حتى حد الانخفاض: $shortage' : 'الرصيد فوق حد الانخفاض'),
                  Wrap(spacing: 8, children: [
                    StockChip(l.stockStatus),
                    _activeBadge(l.isActive && l.productIsActive),
                  ]),
                ]),
                isThreeLine: true,
                onTap: () => _edit(link: l),
              );
            },
          ),
        ),
      );
}

class LinkFormScreen extends StatefulWidget {
  const LinkFormScreen({super.key, required this.shelf, this.link});
  final Shelf shelf;
  final ShelfProduct? link;

  @override
  State<LinkFormScreen> createState() => _LinkFormScreenState();
}

class _LinkFormScreenState extends State<LinkFormScreen> {
  late final _current = TextEditingController(text: '${widget.link?.currentQuantity ?? 0}');
  late final _critical = TextEditingController(text: '${widget.link?.criticalThreshold ?? 0}');
  late final _low = TextEditingController(text: '${widget.link?.lowThreshold ?? 1}');
  late bool _active = widget.link?.isActive ?? true;
  Product? _product;

  @override
  void dispose() {
    _current.dispose();
    _critical.dispose();
    _low.dispose();
    super.dispose();
  }

  Future<void> _pickProduct(FormFieldState<Product> field) async {
    final api = context.read<ShelvesApi>();
    final p = await Navigator.of(context).push<Product>(MaterialPageRoute(
      builder: (_) => PickerScreen<Product>(
        title: S.products,
        fetch: (page, q) => api.products(page: page, q: q, isActive: true),
        label: (p) => '${p.name} (${p.sku})',
      ),
    ));
    if (p != null) {
      setState(() => _product = p);
      field.didChange(p);
    }
  }

  Future<void> _save() async {
    final api = context.read<ShelvesApi>();
    final cur = int.parse(_current.text.trim());
    final crit = int.parse(_critical.text.trim());
    final low = int.parse(_low.text.trim());
    final l = widget.link;
    if (l == null) {
      await api.createLink(widget.shelf.id, productId: _product!.id, current: cur, critical: crit, low: low);
    } else {
      final changes = <String, dynamic>{
        if (cur != l.currentQuantity) 'current_quantity': cur,
        if (crit != l.criticalThreshold) 'critical_threshold': crit,
        if (low != l.lowThreshold) 'low_threshold': low,
        if (_active != l.isActive) 'is_active': _active,
      };
      if (changes.isNotEmpty) await api.updateLink(widget.shelf.id, l.id, changes);
    }
  }

  @override
  Widget build(BuildContext context) => _FormPage(
        title: widget.link == null ? S.addLink : widget.link!.name,
        onSave: _save,
        fields: [
          if (widget.link == null)
            FormField<Product>(
              validator: (_) => _product == null ? S.required : null,
              builder: (field) => ListTile(
                shape: RoundedRectangleBorder(
                  side: BorderSide(color: field.hasError ? Theme.of(context).colorScheme.error : Colors.grey),
                  borderRadius: BorderRadius.circular(4),
                ),
                title: Text(_product == null ? 'اختر الصنف' : '${_product!.name} (${_product!.sku})'),
                subtitle: field.hasError ? Text(field.errorText!) : null,
                trailing: const Icon(Icons.search),
                onTap: () => _pickProduct(field),
              ),
            ),
          TextFormField(
            controller: _current,
            keyboardType: TextInputType.number,
            inputFormatters: _digits,
            decoration: const InputDecoration(labelText: S.currentQty),
            validator: _intField,
          ),
          TextFormField(
            controller: _critical,
            keyboardType: TextInputType.number,
            inputFormatters: _digits,
            decoration: const InputDecoration(labelText: S.critical),
            validator: _intField,
          ),
          TextFormField(
            controller: _low,
            keyboardType: TextInputType.number,
            inputFormatters: _digits,
            decoration: const InputDecoration(labelText: S.low, errorMaxLines: 2),
            validator: (v) {
              final base = _intField(v);
              if (base != null) return base;
              final crit = int.tryParse(_critical.text.trim());
              if (crit != null && int.parse(v!.trim()) <= crit) return 'يجب أن يكون أكبر من حد الحرج';
              return null;
            },
          ),
          if (widget.link != null)
            SwitchListTile(
              title: const Text('الربط نشط'),
              value: _active,
              onChanged: (v) => setState(() => _active = v),
            ),
        ],
      );
}

// ======================================================================= workers
class WorkersScreen extends StatefulWidget {
  const WorkersScreen({super.key});

  @override
  State<WorkersScreen> createState() => _WorkersScreenState();
}

class _WorkersScreenState extends State<WorkersScreen> {
  late final PagedController<User> _list;
  String _q = '';
  bool? _active;

  @override
  void initState() {
    super.initState();
    final api = context.read<ShelvesApi>();
    _list = PagedController((p) => api.workers(page: p, q: _q, isActive: _active));
  }

  @override
  void dispose() {
    _list.dispose();
    super.dispose();
  }

  Future<void> _form([User? u]) async {
    final ok = await Navigator.of(context).push<bool>(MaterialPageRoute(builder: (_) => WorkerFormScreen(worker: u)));
    if (ok == true) unawaited(_list.refresh());
  }

  Future<void> _reset(User u) async {
    final ok = await Navigator.of(context)
        .push<bool>(MaterialPageRoute(builder: (_) => ResetPasswordScreen(worker: u)));
    if (ok == true && mounted) showMessage(context, S.saved);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text(S.workers)),
        floatingActionButton: FloatingActionButton(tooltip: 'عامل جديد', onPressed: _form, child: const Icon(Icons.person_add)),
        body: SafeArea(
          child: PagedList<User>(
            controller: _list,
            header: Column(children: [
              SearchBox(onSearch: (q) {
                _q = q;
                unawaited(_list.refresh());
              }),
              _ActiveFilter(value: _active, onChanged: (v) {
                setState(() => _active = v);
                unawaited(_list.refresh());
              }),
            ]),
            itemBuilder: (context, u) => ListTile(
              title: Text(u.displayName),
              subtitle: Wrap(spacing: 8, children: [
                Text(u.username),
                Text(u.isActive ? S.active : S.disabled),
                if (u.mustChangePassword) const Text('بانتظار تغيير كلمة المرور'),
              ]),
              onTap: () => _form(u),
              trailing: PopupMenuButton<String>(
                tooltip: 'إجراءات',
                onSelected: (v) {
                  if (v == 'reset') _reset(u);
                  if (v == 'toggle') {
                    _toggleActive(
                      context,
                      isActive: u.isActive,
                      name: u.displayName,
                      apply: (a) => context.read<ShelvesApi>().updateWorker(u.id, {'is_active': a}),
                      done: _list.refresh,
                      activateLabel: S.enable,
                      deactivateLabel: S.disable,
                    );
                  }
                },
                itemBuilder: (_) => [
                  const PopupMenuItem(value: 'reset', child: Text(S.resetPassword)),
                  PopupMenuItem(value: 'toggle', child: Text(u.isActive ? S.disable : S.enable)),
                ],
              ),
            ),
          ),
        ),
      );
}

class WorkerFormScreen extends StatefulWidget {
  const WorkerFormScreen({super.key, this.worker});
  final User? worker;

  @override
  State<WorkerFormScreen> createState() => _WorkerFormScreenState();
}

class _WorkerFormScreenState extends State<WorkerFormScreen> {
  late final _username = TextEditingController(text: widget.worker?.username);
  late final _display = TextEditingController(text: widget.worker?.displayName);
  final _password = TextEditingController();

  @override
  void dispose() {
    _username.dispose();
    _display.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final api = context.read<ShelvesApi>();
    final w = widget.worker;
    if (w == null) {
      await api.createWorker(
        username: _username.text.trim(),
        displayName: _display.text.trim(),
        temporaryPassword: _password.text,
      );
      _password.clear();
    } else if (_display.text.trim() != w.displayName) {
      await api.updateWorker(w.id, {'display_name': _display.text.trim()});
    }
  }

  @override
  Widget build(BuildContext context) => _FormPage(
        title: widget.worker == null ? 'عامل جديد' : 'تعديل عامل',
        onSave: _save,
        fields: [
          TextFormField(
            controller: _username,
            enabled: widget.worker == null,
            autocorrect: false,
            enableSuggestions: false,
            decoration: const InputDecoration(
              labelText: S.username,
              helperText: 'من 3 إلى 64: أحرف لاتينية وأرقام و . _ - ؛ تجنّب الأسماء السهلة التخمين',
              helperMaxLines: 2,
            ),
            validator: (v) => RegExp(r'^[A-Za-z0-9._-]{3,64}$').hasMatch(v?.trim() ?? '')
                ? null
                : 'اسم مستخدم غير صالح',
          ),
          TextFormField(
            controller: _display,
            decoration: const InputDecoration(labelText: S.displayName),
            validator: (v) => _textMax(v, 120),
          ),
          if (widget.worker == null) ...[
            PasswordField(controller: _password, label: S.temporaryPassword, validator: passwordProblem),
            const Text('سلّم كلمة المرور المؤقتة للعامل خارج التطبيق بطريقة آمنة. سيُطلب منه تغييرها عند الدخول.'),
          ],
        ],
      );
}

class ResetPasswordScreen extends StatefulWidget {
  const ResetPasswordScreen({super.key, required this.worker});
  final User worker;

  @override
  State<ResetPasswordScreen> createState() => _ResetPasswordScreenState();
}

class _ResetPasswordScreenState extends State<ResetPasswordScreen> {
  final _password = TextEditingController();

  @override
  void dispose() {
    _password.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    await context.read<ShelvesApi>().resetWorkerPassword(widget.worker.id, _password.text);
    _password.clear();
  }

  @override
  Widget build(BuildContext context) => _FormPage(
        title: '${S.resetPassword}: ${widget.worker.displayName}',
        onSave: _save,
        confirmText: 'سيتم إنهاء جلسات ${widget.worker.displayName} وإلزامه بتغيير كلمة المرور. متابعة؟',
        fields: [PasswordField(controller: _password, label: S.temporaryPassword, validator: passwordProblem)],
      );
}
