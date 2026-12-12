import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/api_client.dart';
import '../../state/session.dart';
import '../strings.dart';
import '../widgets/common.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _form = GlobalKey<FormState>();
  final _user = TextEditingController();
  final _pass = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _user.dispose();
    _pass.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_busy) return;
    if (!_form.currentState!.validate()) return;
    final session = context.read<SessionController>();
    setState(() {
      _busy = true;
      _error = null;
    });
    session.clearNotice();
    try {
      await session.login(_user.text.trim(), _pass.text);
      _pass.clear();
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = S.error(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final notice = context.select<SessionController, SessionNotice>((s) => s.notice);
    final noticeText = switch (notice) {
      SessionNotice.expired => S.sessionExpired,
      SessionNotice.passwordChanged => S.passwordChanged,
      SessionNotice.logoutNotConfirmed => S.logoutNotConfirmed,
      SessionNotice.none => null,
    };
    return Scaffold(
      appBar: AppBar(title: const Text(S.appName)),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 480),
              child: AutofillGroup(
                child: Form(
                  key: _form,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(S.signIn, style: Theme.of(context).textTheme.headlineSmall),
                      const SizedBox(height: 16),
                      if (noticeText != null) ...[
                        Card(child: Padding(padding: const EdgeInsets.all(12), child: Text(noticeText))),
                        const SizedBox(height: 12),
                      ],
                      TextFormField(
                        controller: _user,
                        decoration: const InputDecoration(labelText: S.username),
                        autocorrect: false,
                        enableSuggestions: false,
                        textInputAction: TextInputAction.next,
                        autofillHints: const [AutofillHints.username],
                        maxLength: 64,
                        validator: requiredText,
                      ),
                      const SizedBox(height: 12),
                      PasswordField(
                        controller: _pass,
                        label: S.password,
                        textInputAction: TextInputAction.done,
                        autofillHints: const [AutofillHints.password],
                        onSubmitted: (_) => _submit(),
                        validator: (v) => (v == null || v.isEmpty) ? S.required : null,
                      ),
                      if (_error != null) ...[
                        const SizedBox(height: 12),
                        Semantics(
                          liveRegion: true,
                          child: Text(_error!,
                              style: TextStyle(color: Theme.of(context).colorScheme.error)),
                        ),
                      ],
                      const SizedBox(height: 20),
                      FilledButton(
                        key: const Key('login-submit'),
                        onPressed: _busy ? null : _submit,
                        child: _busy
                            ? const SizedBox.square(
                                dimension: 20, child: CircularProgressIndicator(strokeWidth: 2))
                            : const Text(S.signIn),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class ChangePasswordScreen extends StatefulWidget {
  const ChangePasswordScreen({super.key, this.forced = false});

  /// Forced after a temporary password: no other screen is reachable (FR-A08).
  final bool forced;

  @override
  State<ChangePasswordScreen> createState() => _ChangePasswordScreenState();
}

class _ChangePasswordScreenState extends State<ChangePasswordScreen> {
  final _form = GlobalKey<FormState>();
  final _current = TextEditingController();
  final _next = TextEditingController();
  final _again = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _current.dispose();
    _next.dispose();
    _again.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_busy || !_form.currentState!.validate()) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await context.read<SessionController>().changePassword(_current.text, _next.text);
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = S.error(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _logout() async {
    await context.read<SessionController>().logout();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(
          title: const Text(S.changePassword),
          automaticallyImplyLeading: !widget.forced,
          actions: [
            if (widget.forced)
              IconButton(tooltip: S.signOut, icon: const Icon(Icons.logout), onPressed: _logout),
          ],
        ),
        body: SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: Form(
              key: _form,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (widget.forced) ...[
                    const Card(child: Padding(padding: EdgeInsets.all(12), child: Text(S.mustChange))),
                    const SizedBox(height: 12),
                  ],
                  PasswordField(
                    controller: _current,
                    label: S.currentPassword,
                    textInputAction: TextInputAction.next,
                    validator: (v) => (v == null || v.isEmpty) ? S.required : null,
                  ),
                  const SizedBox(height: 12),
                  PasswordField(
                    controller: _next,
                    label: S.newPassword,
                    textInputAction: TextInputAction.next,
                    validator: passwordProblem,
                  ),
                  const SizedBox(height: 4),
                  const Text(S.passwordRule),
                  const SizedBox(height: 12),
                  PasswordField(
                    controller: _again,
                    label: S.confirmPassword,
                    textInputAction: TextInputAction.done,
                    onSubmitted: (_) => _submit(),
                    validator: (v) => v != _next.text ? S.passwordsDiffer : null,
                  ),
                  if (_error != null) ...[
                    const SizedBox(height: 12),
                    Semantics(
                      liveRegion: true,
                      child: Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
                    ),
                  ],
                  const SizedBox(height: 20),
                  FilledButton(
                    onPressed: _busy ? null : _submit,
                    child: Text(_busy ? S.loading : S.save),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
}

class ProfileScreen extends StatelessWidget {
  const ProfileScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final session = context.watch<SessionController>();
    final user = session.user;
    if (user == null) return const Scaffold(body: SizedBox.shrink());
    return Scaffold(
      appBar: AppBar(title: const Text(S.profile)),
      body: ListView(
        children: [
          ListTile(title: const Text(S.displayName), subtitle: Text(user.displayName)),
          ListTile(title: const Text(S.username), subtitle: Text(user.username)),
          ListTile(title: const Text(S.role), subtitle: Text(S.roleName(user.role))),
          const Divider(),
          ListTile(
            leading: const Icon(Icons.password),
            title: const Text(S.changePassword),
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute<void>(builder: (_) => const ChangePasswordScreen()),
            ),
          ),
          ListTile(
            leading: const Icon(Icons.logout),
            title: const Text(S.signOut),
            onTap: () async {
              if (await confirmDialog(context, S.signOut, S.signOutConfirm, confirmLabel: S.signOut)) {
                await session.logout();
              }
            },
          ),
        ],
      ),
    );
  }
}
