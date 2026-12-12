import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/api_client.dart';
import '../../data/models.dart';
import '../../data/shelves_api.dart';
import '../../state/cart.dart';
import '../../state/paged.dart';
import '../strings.dart';
import '../widgets/common.dart';
import 'auth_screens.dart';
import 'request_screens.dart';

class WorkerHome extends StatefulWidget {
  const WorkerHome({super.key});

  @override
  State<WorkerHome> createState() => _WorkerHomeState();
}

class _WorkerHomeState extends State<WorkerHome> {
  int _tab = 0;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(_tab == 0 ? S.shelves : S.myRequests),
      actions: [
        IconButton(
          tooltip: S.profile,
          icon: const Icon(Icons.person),
          onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const ProfileScreen())),
        ),
      ],
    ),
    body: SafeArea(
      child: IndexedStack(index: _tab, children: const [WorkerShelvesTab(), MyRequestsTab()]),
    ),
    bottomNavigationBar: NavigationBar(
      selectedIndex: _tab,
      onDestinationSelected: (i) => setState(() => _tab = i),
      destinations: const [
        NavigationDestination(icon: Icon(Icons.shelves), label: S.shelves),
        NavigationDestination(icon: Icon(Icons.receipt_long), label: S.myRequests),
      ],
    ),
  );
}

class WorkerShelvesTab extends StatefulWidget {
  const WorkerShelvesTab({super.key});

  @override
  State<WorkerShelvesTab> createState() => _WorkerShelvesTabState();
}

class _WorkerShelvesTabState extends State<WorkerShelvesTab> {
  late final PagedController<Shelf> _list;
  String _q = '';

  @override
  void initState() {
    super.initState();
    final api = context.read<ShelvesApi>();
    _list = PagedController((p) => api.shelves(page: p, q: _q));
  }

  @override
  void dispose() {
    _list.dispose();
    super.dispose();
  }

  Future<void> _open(Shelf shelf) async {
    final cart = context.read<CartController>();
    if (!cart.selectShelf(shelf)) {
      final ok = await confirmDialog(context, S.switchShelfTitle, S.switchShelfBody);
      if (!ok) return;
      cart.switchShelf(shelf);
    }
    if (!mounted) return;
    await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => ShelfProductsScreen(shelf: shelf)));
  }

  @override
  Widget build(BuildContext context) => Column(
    children: [
      SearchBox(
        onSearch: (q) {
          _q = q;
          unawaited(_list.refresh());
        },
      ),
      const CartBar(),
      Expanded(
        child: PagedList<Shelf>(
          controller: _list,
          itemBuilder: (context, s) => ListTile(
            minTileHeight: kTouch,
            leading: const Icon(Icons.shelves),
            title: Text(s.name),
            subtitle: Text([s.code, if (s.location != null) s.location!].join(' • ')),
            onTap: () => _open(s),
          ),
        ),
      ),
    ],
  );
}

/// Shows the cart's line count and opens the review screen.
class CartBar extends StatelessWidget {
  const CartBar({super.key});

  @override
  Widget build(BuildContext context) {
    final cart = context.watch<CartController>();
    if (cart.isEmpty) return const SizedBox.shrink();
    return Material(
      color: Theme.of(context).colorScheme.secondaryContainer,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        child: Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 8,
          runSpacing: 4,
          children: [
            Text(
              '${cart.shelf?.name ?? ''} • ${S.itemsCount(cart.lineCount)} • '
              '${S.totalQuantity}: ${cart.totalQuantity}',
            ),
            FilledButton(
              key: const Key('open-review'),
              onPressed: () =>
                  Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const ReviewRequestScreen())),
              child: const Text(S.reviewRequest),
            ),
          ],
        ),
      ),
    );
  }
}

class QuantityStepper extends StatelessWidget {
  const QuantityStepper({super.key, required this.product});
  final ShelfProduct product;

  Future<void> _edit(BuildContext context, CartController cart) async {
    final c = TextEditingController(text: '${cart.quantityOf(product.id)}');
    final form = GlobalKey<FormState>();
    final value = await showDialog<int>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(product.name),
        content: Form(
          key: form,
          child: TextFormField(
            controller: c,
            autofocus: true,
            keyboardType: TextInputType.number,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(4)],
            decoration: const InputDecoration(labelText: 'الكمية (0 إلى 9999)'),
            validator: (v) {
              final n = int.tryParse(v ?? '');
              return (n == null || n < 0 || n > CartController.maxQuantity) ? S.invalidNumber : null;
            },
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text(S.cancel)),
          FilledButton(
            onPressed: () {
              if (form.currentState!.validate()) Navigator.pop(ctx, int.parse(c.text));
            },
            child: const Text(S.confirm),
          ),
        ],
      ),
    );
    if (value != null && !cart.setQuantity(product, value) && context.mounted) {
      showMessage(context, 'لا يمكن تطبيق هذه الكمية (الحد 100 بند و9999 لكل بند).');
    }
  }

  @override
  Widget build(BuildContext context) {
    final cart = context.watch<CartController>();
    final q = cart.quantityOf(product.id);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        IconButton(
          key: Key('dec-${product.id}'),
          tooltip: 'إنقاص كمية ${product.name}',
          icon: const Icon(Icons.remove_circle_outline),
          onPressed: q == 0 || cart.submitting ? null : () => cart.decrement(product),
        ),
        Semantics(
          container: true,
          label: 'كمية ${product.name}: $q',
          button: true,
          excludeSemantics: true,
          child: InkWell(
            onTap: cart.submitting ? null : () => _edit(context, cart),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minWidth: kTouch, minHeight: kTouch),
              child: Center(
                child: Text('$q', key: Key('qty-${product.id}'), style: Theme.of(context).textTheme.titleMedium),
              ),
            ),
          ),
        ),
        IconButton(
          key: Key('inc-${product.id}'),
          tooltip: 'زيادة كمية ${product.name}',
          icon: const Icon(Icons.add_circle_outline),
          onPressed: q >= CartController.maxQuantity || cart.submitting
              ? null
              : () {
                  if (!cart.increment(product)) {
                    showMessage(context, 'وصلت السلة إلى الحد الأقصى 100 بند.');
                  }
                },
        ),
      ],
    );
  }
}

class ShelfProductsScreen extends StatefulWidget {
  const ShelfProductsScreen({super.key, required this.shelf});
  final Shelf shelf;

  @override
  State<ShelfProductsScreen> createState() => _ShelfProductsScreenState();
}

class _ShelfProductsScreenState extends State<ShelfProductsScreen> {
  late final PagedController<ShelfProduct> _list;
  String _q = '';

  @override
  void initState() {
    super.initState();
    final api = context.read<ShelvesApi>();
    _list = PagedController((p) => api.shelfProducts(widget.shelf.id, page: p, q: _q));
  }

  @override
  void dispose() {
    _list.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(widget.shelf.name)),
    body: SafeArea(
      child: Column(
        children: [
          SearchBox(
            onSearch: (q) {
              _q = q;
              unawaited(_list.refresh());
            },
          ),
          Expanded(
            child: PagedList<ShelfProduct>(
              controller: _list,
              itemBuilder: (context, p) => Card(
                margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                child: Padding(
                  padding: const EdgeInsets.all(8),
                  child: Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    runSpacing: 4,
                    children: [
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(p.name, style: Theme.of(context).textTheme.titleMedium),
                          Text('${p.sku} • ${p.unit}'),
                          StockChip(p.stockStatus),
                        ],
                      ),
                      QuantityStepper(product: p),
                    ],
                  ),
                ),
              ),
            ),
          ),
          const CartBar(),
        ],
      ),
    ),
  );
}

class ReviewRequestScreen extends StatefulWidget {
  const ReviewRequestScreen({super.key});

  @override
  State<ReviewRequestScreen> createState() => _ReviewRequestScreenState();
}

class _ReviewRequestScreenState extends State<ReviewRequestScreen> {
  late final TextEditingController _note;
  String? _error;
  bool _unknownOutcome = false;

  @override
  void initState() {
    super.initState();
    _note = TextEditingController(text: context.read<CartController>().note);
  }

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final cart = context.read<CartController>();
    if (cart.submitting || cart.isEmpty) return;
    setState(() {
      _error = null;
      _unknownOutcome = false;
    });
    try {
      final detail = await cart.submit();
      if (!mounted) return;
      await Navigator.of(context)
          .pushReplacement(MaterialPageRoute<void>(builder: (_) => RequestSuccessScreen(request: detail)));
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _unknownOutcome = e.isNetwork || e.kind == ApiErrorKind.server;
        _error = _unknownOutcome ? S.submitUnknown : S.error(e);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final cart = context.watch<CartController>();
    return Scaffold(
      appBar: AppBar(title: const Text(S.reviewRequest)),
      body: SafeArea(
        child: cart.isEmpty
            ? const MessageView(message: 'السلة فارغة', icon: Icons.shopping_basket_outlined)
            : ListView(
                padding: const EdgeInsets.all(12),
                children: [
                  Text('${S.shelf}: ${cart.shelf?.name}', style: Theme.of(context).textTheme.titleMedium),
                  Text('${S.itemsCount(cart.lineCount)} • ${S.totalQuantity}: ${cart.totalQuantity}'),
                  const SizedBox(height: 8),
                  for (final l in cart.lines)
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(8),
                        child: Wrap(
                          alignment: WrapAlignment.spaceBetween,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisSize: MainAxisSize.min,
                              children: [Text(l.product.name), Text('${l.product.sku} • ${l.product.unit}')],
                            ),
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                QuantityStepper(product: l.product),
                                IconButton(
                                  tooltip: '${S.remove} ${l.product.name}',
                                  icon: const Icon(Icons.delete_outline),
                                  onPressed: cart.submitting ? null : () => cart.setQuantity(l.product, 0),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: _note,
                    enabled: !cart.submitting,
                    maxLength: CartController.maxNote,
                    maxLines: 3,
                    onChanged: cart.setNote,
                    decoration: const InputDecoration(labelText: S.note),
                  ),
                  const Text(S.cartLost),
                  if (_error != null) ...[
                    const SizedBox(height: 8),
                    Semantics(
                      liveRegion: true,
                      child: Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
                    ),
                  ],
                  const SizedBox(height: 12),
                  FilledButton.icon(
                    key: const Key('send-request'),
                    onPressed: cart.submitting ? null : _send,
                    icon: cart.submitting
                        ? const SizedBox.square(dimension: 18, child: CircularProgressIndicator(strokeWidth: 2))
                        : Icon(_unknownOutcome ? Icons.refresh : Icons.send),
                    label: Text(cart.submitting ? S.sending : (_unknownOutcome ? S.retry : S.send)),
                  ),
                ],
              ),
      ),
    );
  }
}

class RequestSuccessScreen extends StatelessWidget {
  const RequestSuccessScreen({super.key, required this.request});
  final RequestDetail request;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text(S.requestSent), automaticallyImplyLeading: false),
    body: SafeArea(
      child: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.check_circle_outline, size: 56),
              const SizedBox(height: 12),
              const Text(S.requestSent),
              Text(
                '${S.requestNumber}: ${request.number}',
                key: const Key('success-number'),
                style: Theme.of(context).textTheme.titleLarge,
              ),
              const SizedBox(height: 8),
              StatusChip(request.status),
              const SizedBox(height: 24),
              FilledButton(
                onPressed: () => Navigator.of(
                  context,
                ).pushReplacement(MaterialPageRoute<void>(builder: (_) => RequestDetailScreen(requestId: request.id))),
                child: const Text(S.openDetails),
              ),
              const SizedBox(height: 8),
              OutlinedButton(
                style: OutlinedButton.styleFrom(minimumSize: const Size(kTouch, kTouch)),
                onPressed: () => Navigator.of(context).popUntil((r) => r.isFirst),
                child: const Text(S.backHome),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

class MyRequestsTab extends StatefulWidget {
  const MyRequestsTab({super.key});

  @override
  State<MyRequestsTab> createState() => _MyRequestsTabState();
}

class _MyRequestsTabState extends State<MyRequestsTab> {
  late final PagedController<RequestSummary> _list;
  RequestStatus? _status;

  @override
  void initState() {
    super.initState();
    final api = context.read<ShelvesApi>();
    _list = PagedController((p) => api.requests(page: p, status: _status));
  }

  @override
  void dispose() {
    _list.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Column(
    children: [
      Row(
        children: [
          Expanded(
            child: StatusFilter(
              value: _status,
              onChanged: (s) {
                setState(() => _status = s);
                unawaited(_list.refresh());
              },
            ),
          ),
          IconButton(tooltip: S.refresh, icon: const Icon(Icons.refresh), onPressed: _list.refresh),
        ],
      ),
      Expanded(
        child: PagedList<RequestSummary>(
          controller: _list,
          emptyText: 'لا توجد طلبات',
          itemBuilder: (context, r) => RequestTile(
            request: r,
            onTap: () async {
              await Navigator.of(context)
                  .push(MaterialPageRoute<void>(builder: (_) => RequestDetailScreen(requestId: r.id)));
              unawaited(_list.refresh());
            },
          ),
        ),
      ),
    ],
  );
}
