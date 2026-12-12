import 'package:flutter/foundation.dart';

import '../core/api_client.dart';
import '../core/token_store.dart';
import '../data/models.dart';
import '../data/shelves_api.dart';

enum SessionStatus { restoring, restoreFailed, signedOut, signedIn }

enum SessionNotice { none, expired, passwordChanged, logoutNotConfirmed }

/// Owns the signed-in account. Anything tied to one account (the cart, cached
/// lists) is reset through [onSignedOut] so a new user never sees old data.
class SessionController extends ChangeNotifier {
  SessionController({required this.api, required this.tokens}) {
    api.client.onUnauthorized = _expire;
  }

  final ShelvesApi api;
  final TokenStore tokens;
  final List<VoidCallback> _signOutHooks = [];

  SessionStatus status = SessionStatus.restoring;
  SessionNotice notice = SessionNotice.none;
  User? user;
  ApiException? restoreError;

  void onSignedOut(VoidCallback hook) => _signOutHooks.add(hook);

  /// Restores a saved token. A network failure is not treated as a sign-out:
  /// the user gets a retry instead (SRS §9.1, Session Gate).
  Future<void> restore() async {
    status = SessionStatus.restoring;
    restoreError = null;
    notifyListeners();
    final token = await tokens.read();
    if (token == null || token.isEmpty) {
      _setSignedOut(SessionNotice.none);
      return;
    }
    try {
      user = await api.me();
      status = SessionStatus.signedIn;
      notifyListeners();
    } on ApiException catch (e) {
      if (e.kind == ApiErrorKind.unauthorized || e.kind == ApiErrorKind.forbidden) {
        await tokens.clear();
        _setSignedOut(SessionNotice.none);
      } else {
        restoreError = e;
        status = SessionStatus.restoreFailed;
        notifyListeners();
      }
    }
  }

  Future<User> login(String username, String password) async {
    final result = await api.login(username, password);
    await tokens.write(result.token);
    user = result.user;
    notice = SessionNotice.none;
    status = SessionStatus.signedIn;
    notifyListeners();
    return result.user;
  }

  /// Changing the password revokes every token of the account, so the user
  /// signs in again with the new password.
  Future<void> changePassword(String current, String next) async {
    await api.changePassword(current, next);
    await tokens.clear();
    _setSignedOut(SessionNotice.passwordChanged);
  }

  /// Returns whether the server confirmed the revocation (FR-A06). The local
  /// token is removed either way.
  Future<bool> logout() async {
    var confirmed = true;
    try {
      await api.logout();
    } on ApiException catch (e) {
      confirmed = e.kind == ApiErrorKind.unauthorized;
    }
    await tokens.clear();
    _setSignedOut(confirmed ? SessionNotice.none : SessionNotice.logoutNotConfirmed);
    return confirmed;
  }

  void clearNotice() {
    if (notice == SessionNotice.none) return;
    notice = SessionNotice.none;
    notifyListeners();
  }

  void _expire() {
    if (status != SessionStatus.signedIn) return;
    tokens.clear();
    _setSignedOut(SessionNotice.expired);
  }

  void _setSignedOut(SessionNotice n) {
    final wasIn = user != null;
    user = null;
    status = SessionStatus.signedOut;
    notice = n;
    if (wasIn) {
      for (final h in _signOutHooks) {
        h();
      }
    }
    notifyListeners();
  }
}
