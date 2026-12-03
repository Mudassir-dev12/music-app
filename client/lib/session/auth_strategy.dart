import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../api/auth_api.dart';
import '../api/errors.dart';
import '../core/connectivity/connectivity_controller.dart';
import 'session_controller.dart';
import 'token_store.dart';

/// Strategy abstraction for authentication.
abstract class AuthStrategy {
  Future<void> ensureSignedIn();
  bool get needsUi;
  Future<void> signOut();
}

/// The active authentication strategy.
final authStrategyProvider = Provider<AuthStrategy>((ref) {
  return InteractiveAuthStrategy(ref);
});

/// Interactive sign-in strategy (Phase 8).
///
/// Restores an existing refresh token if present. In release builds, no
/// credentials are ever embedded; when no session exists, the app routes to
/// the sign-in screen. In debug builds only (`kDebugMode`), optional
/// `DEV_LOGIN_EMAIL` / `DEV_LOGIN_PASSWORD` defines can auto-sign-in for local
/// development.
class InteractiveAuthStrategy implements AuthStrategy {
  InteractiveAuthStrategy(this.ref);

  final Ref ref;

  @override
  bool get needsUi => true;

  @override
  Future<void> ensureSignedIn() async {
    final session = ref.read(sessionProvider.notifier);
    final auth = ref.read(authApiProvider);
    final store = ref.read(tokenStoreProvider);

    // 1. Try restoring an existing session via refresh token
    final storedRefresh = await store.loadRefreshToken();
    if (storedRefresh != null) {
      try {
        final pair = await auth.refresh(storedRefresh);
        await store.saveRefreshToken(pair.refreshToken);
        session.setAuthenticatedSession(pair.user, pair.accessToken);
        return;
      } on UnauthorizedError {
        await store.clearRefreshToken();
        session.setSignedOut(notice: 'Please sign in again.');
        return;
      } catch (e) {
        // Offline / server unreachable: open app directly with cached user data
        ref.read(connectivityProvider.notifier).reportFailure(error: e);
        await session.continueOffline();
        return;
      }
    }

    // 2. Debug-only developer shortcut (tree-shaken in release builds)
    if (kDebugMode) {
      const devEmail = String.fromEnvironment('DEV_LOGIN_EMAIL');
      const devPassword = String.fromEnvironment('DEV_LOGIN_PASSWORD');
      if (devEmail.isNotEmpty && devPassword.isNotEmpty) {
        try {
          final pair = await auth.signIn(devEmail, devPassword);
          await store.saveRefreshToken(pair.refreshToken);
          session.setAuthenticatedSession(pair.user, pair.accessToken);
          return;
        } on ApiError {
          // Fall through to interactive sign-in screen
        }
      }
    }

    // 3. No valid session -> show sign-in UI
    session.setSignedOut();
  }

  @override
  Future<void> signOut() async {
    final session = ref.read(sessionProvider.notifier);
    await session.signOut();
  }
}
