import 'dart:convert';

import 'package:material_ui/material_ui.dart';

import '../../data/models.dart';
import '../../state/paged.dart';
import '../strings.dart';

/// Minimum touch size for main controls (SRS §9.4).
const double kTouch = 48;

class LoadingView extends StatelessWidget {
  const LoadingView({super.key});

  @override
  Widget build(BuildContext context) => Center(
        child: Semantics(
          label: S.loading,
          child: const Padding(padding: EdgeInsets.all(24), child: CircularProgressIndicator()),
        ),
      );
}

class MessageView extends StatelessWidget {
  const MessageView({super.key, required this.message, this.icon, this.onRetry});

  final String message;
  final IconData? icon;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) => Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (icon != null) Icon(icon, size: 40),
              const SizedBox(height: 12),
              Text(message, textAlign: TextAlign.center),
              if (onRetry != null) ...[
                const SizedBox(height: 16),
                FilledButton.icon(
                  onPressed: onRetry,
                  icon: const Icon(Icons.refresh),
                  label: const Text(S.retry),
                ),
              ],
            ],
          ),
        ),
      );
}

class ErrorView extends StatelessWidget {
  const ErrorView({super.key, required this.error, required this.onRetry});
  final Object error;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) =>
      MessageView(message: S.error(error), icon: Icons.error_outline, onRetry: onRetry);
}

Color _statusColor(RequestStatus s, ColorScheme c) => switch (s) {
      RequestStatus.pending => Colors.orange.shade800,
      RequestStatus.processing => Colors.blue.shade800,
      RequestStatus.completed => Colors.green.shade800,
      RequestStatus.cancelled => Colors.grey.shade800,
    };

IconData _statusIcon(RequestStatus s) => switch (s) {
      RequestStatus.pending => Icons.schedule,
      RequestStatus.processing => Icons.autorenew,
      RequestStatus.completed => Icons.check_circle,
      RequestStatus.cancelled => Icons.block,
    };

/// Status shown as icon + text, so colour is never the only signal.
class StatusChip extends StatelessWidget {
  const StatusChip(this.status, {super.key});
  final RequestStatus status;

  @override
  Widget build(BuildContext context) {
    final color = _statusColor(status, Theme.of(context).colorScheme);
    return Semantics(
      container: true,
      label: 'الحالة: ${S.status(status)}',
      excludeSemantics: true,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        decoration: BoxDecoration(
          border: Border.all(color: color),
          borderRadius: BorderRadius.circular(16),
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(_statusIcon(status), size: 16, color: color),
          const SizedBox(width: 4),
          Flexible(child: Text(S.status(status), style: TextStyle(color: color))),
        ]),
      ),
    );
  }
}

class StockChip extends StatelessWidget {
  const StockChip(this.stock, {super.key});
  final StockStatus stock;

  @override
  Widget build(BuildContext context) {
    final (color, icon) = switch (stock) {
      StockStatus.critical => (Colors.red.shade800, Icons.priority_high),
      StockStatus.low => (Colors.orange.shade900, Icons.trending_down),
      StockStatus.available => (Colors.green.shade800, Icons.check),
    };
    return Semantics(
      container: true,
      label: 'المخزون: ${S.stock(stock)}',
      excludeSemantics: true,
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Icon(icon, size: 16, color: color),
        const SizedBox(width: 2),
        Flexible(child: Text(S.stock(stock), style: TextStyle(color: color))),
      ]),
    );
  }
}

/// A lazily built, paged list with refresh, loading, empty and error states.
class PagedList<T> extends StatefulWidget {
  const PagedList({
    super.key,
    required this.controller,
    required this.itemBuilder,
    this.emptyText = S.empty,
    this.header,
  });

  final PagedController<T> controller;
  final Widget Function(BuildContext, T) itemBuilder;
  final String emptyText;
  final Widget? header;

  @override
  State<PagedList<T>> createState() => _PagedListState<T>();
}

class _PagedListState<T> extends State<PagedList<T>> {
  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_changed);
    if (!widget.controller.loadedOnce && !widget.controller.loading) {
      widget.controller.loadMore();
    }
  }

  @override
  void dispose() {
    widget.controller.removeListener(_changed);
    super.dispose();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    Widget body;
    if (!c.loadedOnce && c.loading) {
      body = const LoadingView();
    } else if (!c.loadedOnce && c.error != null) {
      body = ErrorView(error: c.error!, onRetry: c.refresh);
    } else if (c.isEmpty) {
      body = RefreshIndicator(
        onRefresh: c.refresh,
        child: ListView(children: [
          const SizedBox(height: 48),
          MessageView(message: widget.emptyText, icon: Icons.inbox_outlined),
        ]),
      );
    } else {
      final extra = c.hasMore || c.loading || c.error != null ? 1 : 0;
      body = RefreshIndicator(
        onRefresh: c.refresh,
        child: ListView.builder(
          physics: const AlwaysScrollableScrollPhysics(),
          itemCount: c.items.length + extra,
          itemBuilder: (context, i) {
            if (i < c.items.length) return widget.itemBuilder(context, c.items[i]);
            if (c.error != null) {
              return Padding(
                padding: const EdgeInsets.all(8),
                child: ErrorView(error: c.error!, onRetry: c.loadMore),
              );
            }
            WidgetsBinding.instance.addPostFrameCallback((_) => c.loadMore());
            return const LoadingView();
          },
        ),
      );
    }
    if (widget.header == null) return body;
    return Column(children: [widget.header!, Expanded(child: body)]);
  }
}

Future<bool> confirmDialog(BuildContext context, String title, String body,
    {String confirmLabel = S.confirm}) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(title),
      content: Text(body),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text(S.cancel)),
        FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(confirmLabel)),
      ],
    ),
  );
  return ok ?? false;
}

void showMessage(BuildContext context, String text) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(text)));
}

/// Same rule as the server: 12–64 characters and at most 72 UTF-8 bytes.
String? passwordProblem(String? v) {
  if (v == null || v.isEmpty) return S.required;
  final chars = v.runes.length;
  if (chars < 12 || chars > 64 || utf8.encode(v).length > 72) return S.passwordRule;
  return null;
}

String? requiredText(String? v) => (v == null || v.trim().isEmpty) ? S.required : null;

class PasswordField extends StatefulWidget {
  const PasswordField({
    super.key,
    required this.controller,
    required this.label,
    this.validator,
    this.textInputAction,
    this.onSubmitted,
    this.autofillHints,
  });

  final TextEditingController controller;
  final String label;
  final String? Function(String?)? validator;
  final TextInputAction? textInputAction;
  final void Function(String)? onSubmitted;
  final Iterable<String>? autofillHints;

  @override
  State<PasswordField> createState() => _PasswordFieldState();
}

class _PasswordFieldState extends State<PasswordField> {
  bool _hidden = true;

  @override
  Widget build(BuildContext context) => TextFormField(
        controller: widget.controller,
        obscureText: _hidden,
        enableSuggestions: false,
        autocorrect: false,
        keyboardType: TextInputType.visiblePassword,
        textInputAction: widget.textInputAction,
        onFieldSubmitted: widget.onSubmitted,
        autofillHints: widget.autofillHints,
        validator: widget.validator,
        decoration: InputDecoration(
          labelText: widget.label,
          errorMaxLines: 3,
          suffixIcon: IconButton(
            tooltip: _hidden ? S.showPassword : S.hidePassword,
            icon: Icon(_hidden ? Icons.visibility : Icons.visibility_off),
            onPressed: () => setState(() => _hidden = !_hidden),
          ),
        ),
      );
}

class SearchBox extends StatefulWidget {
  const SearchBox({super.key, required this.onSearch, this.hint = S.search});
  final void Function(String) onSearch;
  final String hint;

  @override
  State<SearchBox> createState() => _SearchBoxState();
}

class _SearchBoxState extends State<SearchBox> {
  final _c = TextEditingController();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
        child: TextField(
          controller: _c,
          textInputAction: TextInputAction.search,
          maxLength: 100,
          onSubmitted: (v) => widget.onSearch(v.trim()),
          decoration: InputDecoration(
            counterText: '',
            hintText: widget.hint,
            prefixIcon: const Icon(Icons.search),
            suffixIcon: IconButton(
              tooltip: S.clearFilters,
              icon: const Icon(Icons.clear),
              onPressed: () {
                _c.clear();
                widget.onSearch('');
              },
            ),
          ),
        ),
      );
}
