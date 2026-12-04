/// Session state management via Riverpod.
library;

import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../api/api_client.dart';
import '../api/auth_api.dart';
import '../api/errors.dart';
import '../api/models.dart';
import '../core/connectivity/connectivity_controller.dart';
import 'auth_strategy.dart';
import 'token_store.dart';

// ---------------------------------------------------------------------------
// State
// ---------------------------------------------------------------------------

/// Immutable session state.
class SessionState {
  const SessionState({
    this.user,
    this.accessToken,
    this.isLoading = false,
    this.isConnecting = false,
    this.connectingMessage,
    this.error,
    this.authNotice,
  });

  final UserOut? user;
  final String? accessToken;
  final bool isLoading;
  final bool isConnecting;
  final String? connectingMessage;
  final String? error;
  final String? authNotice;

  bool get isSignedIn => user != null && accessToken != null;
  bool get isOfflineSession => accessToken == 'offline_access_token';

  SessionState copyWith({
    UserOut? user,
    String? accessToken,
    bool? isLoading,
    bool? isConnecting,
    String? connectingMessage,
    String? error,
    String? authNotice,
    bool clearUser = false,
    bool clearToken = false,
    bool clearError = false,
    bool clearAuthNotice = false,
  }) {
    return SessionState(
      user: clearUser ? null : (user ?? this.user),
      accessToken: clearToken ? null : (accessToken ?? this.accessToken),
      isLoading: isLoading ?? this.isLoading,
      isConnecting: isConnecting ?? this.isConnecting,
      connectingMessage: connectingMessage ?? this.connectingMessage,
      error: clearError ? null : (error ?? this.error),
      authNotice: clearAuthNotice ? null : (authNotice ?? this.authNotice),
    );
  }
}

// ---------------------------------------------------------------------------
// Providers
// ---------------------------------------------------------------------------

/// Public server auth capabilities (`GET /auth/config`).
final authConfigProvider = FutureProvider<AuthConfigOut>((ref) async {
  return ref.read(authApiProvider).getAuthConfig();
});

/// The main session provider. Subscribe to this for user / auth state.
final sessionProvider =
    NotifierProvider<SessionController, SessionState>(SessionController.new);

/// Convenience derived provider — true when the user is signed in.
final isSignedInProvider = Provider<bool>((ref) {
  return ref.watch(sessionProvider).isSignedIn;
});

// ---------------------------------------------------------------------------
// Controller
// ---------------------------------------------------------------------------

/// Optional preloaded startup session from `main.dart` so signed-in users
/// skip the Flutter loading screen on frame 1.
final preloadedStartupSessionProvider =
    Provider<({UserOut? user, String? refreshToken})>((ref) {
  return (user: null, refreshToken: null);
});

/// Riverpod [Notifier] that manages the authenticated session lifecycle.
class SessionController extends Notifier<SessionState> {
  bool _disposed = false;

  @override
  SessionState build() {
    _disposed = false;
    ref.onDispose(() {
      _disposed = true;
    });
    final preloaded = ref.read(preloadedStartupSessionProvider);
    if (preloaded.user != null && preloaded.refreshToken != null) {
      Future.microtask(() async {
        if (_disposed) return;
        ref.listen<ConnectivityState>(connectivityProvider, (prev, next) {
          if (_disposed) return;
          if (next.isOnline && (prev == null || !prev.isOnline)) {
            if (state.isOfflineSession) {
              tryReconnectSession();
            }
          }
        });
        _wireApiClient('offline_access_token');
        await _client.loadCustomBaseUrl();
        if (_disposed) return;
        await tryReconnectSession();
      });
      return SessionState(
        user: preloaded.user,
        accessToken: 'offline_access_token',
        isLoading: false,
        isConnecting: false,
      );
    }
    Future.microtask(() => _initSession());
    return const SessionState(isLoading: true);
  }

  AuthApi get _auth => ref.read(authApiProvider);
  TokenStore get _store => ref.read(tokenStoreProvider);
  ApiClient get _client => ref.read(apiClientProvider);

  // ---------------------------------------------------------------------------
  // Session initialization
  // ---------------------------------------------------------------------------

  static const kCachedUserKey = 'last_signed_in_user_v1';

  Future<void> _saveCachedUser(UserOut user) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        kCachedUserKey,
        jsonEncode({
          'id': user.id,
          'email': user.email,
          'display_name': user.displayName,
          'created_at': user.createdAt.toIso8601String(),
        }),
      );
    } catch (_) {}
  }

  Future<UserOut?> _loadCachedUser() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(kCachedUserKey);
      if (raw != null && raw.isNotEmpty) {
        return UserOut.fromJson(jsonDecode(raw) as Map<String, dynamic>);
      }
    } catch (_) {}
    return null;
  }

  Future<void> _clearCachedUser() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(kCachedUserKey);
    } catch (_) {}
  }

  Future<void> _initSession() async {
    if (_disposed) return;
    ref.listen<ConnectivityState>(connectivityProvider, (prev, next) {
      if (_disposed) return;
      if (next.isOnline && (prev == null || !prev.isOnline)) {
        if (state.isOfflineSession) {
          tryReconnectSession();
        }
      }
    });

    try {
      final results = await Future.wait<dynamic>([
        _client.loadCustomBaseUrl(),
        _loadCachedUser(),
        _store.loadRefreshToken(),
      ]);
      if (_disposed) return;

      final cachedUser = results[1] as UserOut?;
      final storedRefresh = results[2] as String?;

      if (cachedUser != null && storedRefresh != null) {
        _wireApiClient('offline_access_token');
        state = SessionState(
          user: cachedUser,
          accessToken: 'offline_access_token',
          isLoading: false,
          isConnecting: false,
        );
        unawaited(tryReconnectSession());
        return;
      }

      final strategy = ref.read(authStrategyProvider);
      await strategy.ensureSignedIn();
    } catch (_) {
      if (_disposed) return;
      await continueOffline();
    }
  }

  /// Silently upgrades an offline cached session to a real online session
  /// when network connectivity returns.
  Future<void> tryReconnectSession() async {
    if (_disposed || !state.isOfflineSession) return;
    final stored = await _store.loadRefreshToken();
    if (stored == null) return;
    try {
      final pair = await _auth.refresh(stored);
      await _store.saveRefreshToken(pair.refreshToken);
      setAuthenticatedSession(pair.user, pair.accessToken);
    } on UnauthorizedError {
      await _store.clearRefreshToken();
      await _clearCachedUser();
      setSignedOut(notice: 'Please sign in again.');
    } catch (_) {
      // Still offline; keep offline cached session
    }
  }

  /// Transitions to an unauthenticated state so the router shows sign-in UI.
  void setSignedOut({String? notice}) {
    _client.clearAccessToken();
    _clearCachedUser();
    state = SessionState(isLoading: false, authNotice: notice);
  }

  /// Clears any pending one-time auth notice (e.g. "Please sign in again.").
  void clearAuthNotice() {
    if (state.authNotice != null) {
      state = state.copyWith(clearAuthNotice: true);
    }
  }

  /// Sets an active authenticated session with user profile and access token.
  void setAuthenticatedSession(UserOut user, String accessToken) {
    _wireApiClient(accessToken);
    _saveCachedUser(user);
    state = SessionState(
      user: user,
      accessToken: accessToken,
      isLoading: false,
      isConnecting: false,
    );
  }

  /// Sets connecting/retry status on startup when the backend is unreachable.
  void setConnectingStatus(String message) {
    state = state.copyWith(
      isLoading: true,
      isConnecting: true,
      connectingMessage: message,
      clearError: true,
    );
  }

  /// Continues into the application with an offline session when the server
  /// cannot be reached, preserving the last signed-in user ID so cached
  /// playlists, likes, and history remain accessible.
  Future<void> continueOffline() async {
    if (_disposed) return;
    final cachedUser = await _loadCachedUser();
    if (_disposed) return;
    _wireApiClient('offline_access_token');
    state = SessionState(
      user: cachedUser ??
          UserOut(
            id: 'offline_user',
            email: 'offline@melodia.local',
            displayName: 'Guest (Offline)',
            createdAt: DateTime.now(),
          ),
      accessToken: 'offline_access_token',
      isLoading: false,
      isConnecting: false,
    );
  }

  /// Updates and persists the backend server URL in SharedPreferences.
  Future<void> updateServerUrl(String newUrl) async {
    final trimmed = newUrl.trim().replaceAll(RegExp(r'/+$'), '');
    if (trimmed.isEmpty) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('custom_api_url', trimmed);
    } catch (_) {}
    _client.updateBaseUrl(trimmed);
    ref.invalidate(sessionProvider);
  }

  // ---------------------------------------------------------------------------
  // Public API
  // ---------------------------------------------------------------------------

  /// Signs the user in with [email] and [password].
  Future<void> signIn(String email, String password) async {
    state = state.copyWith(clearError: true, clearAuthNotice: true);
    try {
      final pair = await _auth.signIn(email, password);
      await _store.saveRefreshToken(pair.refreshToken);
      setAuthenticatedSession(pair.user, pair.accessToken);
    } on ApiError catch (e) {
      state = state.copyWith(error: e.message);
      rethrow;
    } catch (e) {
      state = state.copyWith(error: e.toString());
      rethrow;
    }
  }

  /// Registers a new account.
  Future<void> signUp(
    String email,
    String password, {
    String? displayName,
    String? inviteCode,
  }) async {
    state = state.copyWith(clearError: true, clearAuthNotice: true);
    try {
      final pair = await _auth.signUp(
        email,
        password,
        displayName: displayName,
        inviteCode: inviteCode,
      );
      await _store.saveRefreshToken(pair.refreshToken);
      setAuthenticatedSession(pair.user, pair.accessToken);
    } on ApiError catch (e) {
      state = state.copyWith(error: e.message);
      rethrow;
    } catch (e) {
      state = state.copyWith(error: e.toString());
      rethrow;
    }
  }

  /// Signs the user out, revoking the refresh token and clearing local storage.
  Future<void> signOut() async {
    final storedToken = await _store.loadRefreshToken();
    if (storedToken != null) {
      try {
        await _auth.signOut(storedToken);
      } catch (_) {
        // Best-effort
      }
    }
    await _store.clearRefreshToken();
    _client.clearAccessToken();
    state = const SessionState(isLoading: false);
    unawaited(_clearCachedUser());
  }

  /// Signs the user out of all devices and clears local credentials.
  Future<void> signOutAll() async {
    try {
      await _auth.logoutAll();
    } finally {
      await _store.clearRefreshToken();
      _client.clearAccessToken();
      state = const SessionState(isLoading: false);
      unawaited(_clearCachedUser());
    }
  }

  /// Updates the signed-in user's display name.
  Future<UserOut> updateDisplayName(String? displayName) async {
    final updated = await _auth.updateProfile(displayName: displayName);
    state = state.copyWith(user: updated);
    unawaited(_saveCachedUser(updated));
    return updated;
  }

  /// Changes the signed-in user's password while keeping the current session.
  Future<void> changePassword({
    required String currentPassword,
    required String newPassword,
  }) async {
    final currentRefresh = await _store.loadRefreshToken();
    await _auth.changePassword(
      currentPassword: currentPassword,
      newPassword: newPassword,
      currentRefreshToken: currentRefresh,
    );
  }

  // ---------------------------------------------------------------------------
  // Internal helpers
  // ---------------------------------------------------------------------------

  /// Keeps the [ApiClient] in sync with the current access token and wires the
  /// refresh + session-expired callbacks.
  void _wireApiClient(String? accessToken) {
    if (accessToken != null) {
      _client.setAccessToken(accessToken);
    } else {
      _client.clearAccessToken();
    }

    _client.onRefreshNeeded = (String _) async {
      final stored = await _store.loadRefreshToken();
      if (stored == null) return null;
      try {
        final pair = await _auth.refresh(stored);
        await _store.saveRefreshToken(pair.refreshToken);
        _client.setAccessToken(pair.accessToken);
        state = state.copyWith(
          accessToken: pair.accessToken,
          user: pair.user,
        );
        return pair.accessToken;
      } catch (_) {
        return null;
      }
    };

    _client.onSessionExpired = () async {
      await _store.clearRefreshToken();
      await _clearCachedUser();
      _client.clearAccessToken();
      state = const SessionState(
        isLoading: false,
        authNotice: 'Please sign in again.',
      );
    };
  }
}
