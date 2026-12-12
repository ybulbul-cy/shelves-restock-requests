import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/api_client.dart';
import '../../data/models.dart';
import '../../data/shelves_api.dart';
import '../strings.dart';
import '../widgets/common.dart';

class RequestTile extends StatelessWidget {
  const RequestTile({super.key, required this.request, required this.onTap, this.showWorker = false});

  final RequestSummary request;
  final VoidCallback onTap;
  final bool showWorker;

  @override
  Widget build(BuildContext context) => Card(
        margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
        child: InkWell(
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: kTouch),
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    spacing: 8,
                    runSpacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(request.number, style: Theme.of(context).textTheme.titleMedium),
                      StatusChip(request.status),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text('${S.shelf}: ${request.shelfName}'),
                  if (showWorker) Text('${S.workerName}: ${request.workerName}'),
                  Text('${S.itemsCount(request.itemCount)} • ${S.totalQuantity}: ${request.totalQuantity}'),
                  Text(S.date(request.createdAt), style: Theme.of(context).textTheme.bodySmall),
                ],
              ),
            ),
          ),
        ),
      );
}

/// Request detail for both roles. A worker gets no edit or cancel buttons; a
/// manager gets only the transitions allowed from the current status.
class RequestDetailScreen extends StatefulWidget {
  const RequestDetailScreen({super.key, required this.requestId, this.manager = false});

  final String requestId;
  final bool manager;

  @override
  State<RequestDetailScreen> createState() => _RequestDetailScreenState();
}

class _RequestDetailScreenState extends State<RequestDetailScreen> {
  RequestDetail? _detail;
  Object? _error;
  bool _loading = true;
  bool _acting = false;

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
      final d = await context.read<ShelvesApi>().request(widget.requestId);
      if (mounted) setState(() => _detail = d);
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _transition(RequestStatus to) async {
    final d = _detail!;
    String? note;
    if (to == RequestStatus.cancelled) {
      note = await _askText(context, S.cancelRequest, S.cancelReason, required: true);
      if (note == null) return;
    } else if (to == RequestStatus.completed) {
      if (!mounted || !await confirmDialog(context, S.complete, S.completeConfirm)) return;
    } else {
      if (!mounted || !await confirmDialog(context, S.startProcessing, '${d.number} → ${S.status(to)}')) {
        return;
      }
    }
    if (!mounted) return;
    setState(() => _acting = true);
    try {
      final updated = await context
          .read<ShelvesApi>()
          .changeStatus(d.id, to: to, expectedVersion: d.version, note: note);
      if (mounted) {
        setState(() => _detail = updated);
        showMessage(context, S.saved);
      }
    } on ApiException catch (e) {
      if (!mounted) return;
      showMessage(context, S.error(e));
      if (e.kind == ApiErrorKind.conflict || e.kind == ApiErrorKind.notFound) await _load();
    } finally {
      if (mounted) setState(() => _acting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final d = _detail;
    return Scaffold(
      appBar: AppBar(
        title: Text(d?.number ?? S.requestNumber),
        actions: [
          IconButton(tooltip: S.refresh, icon: const Icon(Icons.refresh), onPressed: _loading ? null : _load),
        ],
      ),
      body: SafeArea(
        child: switch ((d, _error, _loading)) {
          (null, _, true) => const LoadingView(),
          (null, final Object e, false) => ErrorView(error: e, onRetry: _load),
          (final RequestDetail d, _, _) => _body(context, d),
          _ => const LoadingView(),
        },
      ),
    );
  }

  Widget _body(BuildContext context, RequestDetail d) {
    final text = Theme.of(context).textTheme;
    final next = widget.manager ? transitions[d.status]! : const <RequestStatus>[];
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        padding: const EdgeInsets.all(12),
        children: [
          if (_loading) const LinearProgressIndicator(),
          Wrap(spacing: 8, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
            Text(d.number, style: text.titleLarge),
            StatusChip(d.status),
          ]),
          const SizedBox(height: 8),
          Text('${S.shelf}: ${d.shelfName} (${d.shelfCode})'),
          Text('${S.workerName}: ${d.workerName}'),
          Text('${S.created}: ${S.date(d.createdAt)}'),
          Text('${S.updated}: ${S.date(d.updatedAt)}'),
          Text('${S.itemsCount(d.itemCount)} • ${S.totalQuantity}: ${d.totalQuantity}'),
          if (d.note != null) ...[
            const SizedBox(height: 8),
            Text('ملاحظة: ${d.note}'),
          ],
          if (next.isNotEmpty) ...[
            const SizedBox(height: 12),
            Wrap(spacing: 8, runSpacing: 8, children: [
              for (final s in next)
                FilledButton.tonal(
                  key: Key('to-${s.name}'),
                  style: FilledButton.styleFrom(minimumSize: const Size(kTouch, kTouch)),
                  onPressed: _acting ? null : () => _transition(s),
                  child: Text(switch (s) {
                    RequestStatus.processing => S.startProcessing,
                    RequestStatus.completed => S.complete,
                    RequestStatus.cancelled => S.cancelRequest,
                    RequestStatus.pending => S.status(s),
                  }),
                ),
            ]),
          ],
          const Divider(height: 24),
          Text(S.items, style: text.titleMedium),
          for (final i in d.items)
            ListTile(
              title: Text(i.name),
              subtitle: Text('${i.sku} • ${i.unit}'),
              trailing: Text('${i.quantity}', style: text.titleMedium),
            ),
          const Divider(height: 24),
          Text(S.history, style: text.titleMedium),
          for (final h in d.history)
            ListTile(
              leading: const Icon(Icons.timeline),
              title: Text(h.from == null ? S.status(h.to) : '${S.status(h.from!)} ← ${S.status(h.to)}'),
              subtitle: Text([
                h.actorName,
                S.date(h.createdAt),
                if (h.note != null) h.note!,
              ].join('\n')),
            ),
        ],
      ),
    );
  }
}

Future<String?> _askText(BuildContext context, String title, String label, {bool required = false}) {
  final c = TextEditingController();
  final form = GlobalKey<FormState>();
  return showDialog<String>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(title),
      content: Form(
        key: form,
        child: TextFormField(
          controller: c,
          autofocus: true,
          maxLength: 500,
          maxLines: 3,
          decoration: InputDecoration(labelText: label),
          validator: required ? requiredText : null,
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx), child: const Text(S.cancel)),
        FilledButton(
          onPressed: () {
            if (form.currentState!.validate()) Navigator.pop(ctx, c.text.trim());
          },
          child: const Text(S.confirm),
        ),
      ],
    ),
  );
}

class StatusFilter extends StatelessWidget {
  const StatusFilter({super.key, required this.value, required this.onChanged});
  final RequestStatus? value;
  final void Function(RequestStatus?) onChanged;

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        child: Row(children: [
          for (final s in <RequestStatus?>[null, ...RequestStatus.values])
            Padding(
              padding: const EdgeInsetsDirectional.only(end: 6),
              child: ChoiceChip(
                label: Text(s == null ? S.allStatuses : S.status(s)),
                selected: value == s,
                onSelected: (_) => onChanged(s),
              ),
            ),
        ]),
      );
}
