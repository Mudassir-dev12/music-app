import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../core/config.dart';

enum OAuthProviderKind {
  google,
  spotify;

  String get id => name;

  String get label => switch (this) {
        OAuthProviderKind.google => 'Google',
        OAuthProviderKind.spotify => 'Spotify',
      };

  static OAuthProviderKind? tryParse(String raw) {
    return switch (raw.trim().toLowerCase()) {
      'google' => OAuthProviderKind.google,
      'spotify' => OAuthProviderKind.spotify,
      _ => null,
    };
  }
}

sealed class OAuthBrokerResult {
  const OAuthBrokerResult();
}

final class OAuthBrokerSuccess extends OAuthBrokerResult {
  final String accessToken;
  const OAuthBrokerSuccess(this.accessToken);
}

final class OAuthBrokerCancelled extends OAuthBrokerResult {
  const OAuthBrokerCancelled();
}

final class OAuthBrokerFailure extends OAuthBrokerResult {
  final String message;
  const OAuthBrokerFailure(this.message);
}

/// Abstracts the external OAuth login broker (Supabase Auth in production).
abstract class OAuthBroker {
  bool get isConfigured;
  Future<OAuthBrokerResult> signIn(OAuthProviderKind provider);
  Future<void> discardSession();
}

/// Test double for [OAuthBroker] that never contacts Supabase or any provider.
class FakeOAuthBroker implements OAuthBroker {
  @override
  bool isConfigured;

  OAuthBrokerResult nextResult;
  final List<OAuthProviderKind> signInCalls = [];
  int discardCount = 0;

  FakeOAuthBroker({
    this.isConfigured = true,
    this.nextResult = const OAuthBrokerCancelled(),
  });

  @override
  Future<OAuthBrokerResult> signIn(OAuthProviderKind provider) async {
    signInCalls.add(provider);
    return nextResult;
  }

  @override
  Future<void> discardSession() async {
    discardCount++;
  }
}

/// Production [OAuthBroker] backed by `supabase_flutter` with `EmptyLocalStorage`.
///
/// Supabase is used strictly as a short-lived OAuth login broker; no session is
/// persisted by Supabase and [discardSession] clears any in-memory state right
/// after our backend exchanges the token.
class SupabaseOAuthBroker implements OAuthBroker {
  static const String mobileRedirectUrl = 'app.melodia.melodia://login-callback';
  static bool _initialized = false;

  final String _url;
  final String _anonKey;

  SupabaseOAuthBroker({
    String? url,
    String? anonKey,
  })  : _url = (url ?? supabaseUrl).trim(),
        _anonKey = (anonKey ?? supabaseAnonKey).trim();

  @override
  bool get isConfigured => _url.isNotEmpty && _anonKey.isNotEmpty;

  String get redirectUrl =>
      kIsWeb ? '${Uri.base.origin}/auth/callback' : mobileRedirectUrl;

  Future<SupabaseClient> _ensureClient() async {
    if (!isConfigured) {
      throw StateError('OAuth broker is not configured.');
    }
    if (!_initialized) {
      await Supabase.initialize(
        url: _url,
        publishableKey: _anonKey,
        authOptions: const FlutterAuthClientOptions(
          authFlowType: AuthFlowType.pkce,
          localStorage: EmptyLocalStorage(),
        ),
      );
      _initialized = true;
    }
    return Supabase.instance.client;
  }

  @override
  Future<OAuthBrokerResult> signIn(OAuthProviderKind provider) async {
    if (!isConfigured) {
      return const OAuthBrokerFailure(
        'External sign-in is not configured in this build.',
      );
    }

    StreamSubscription<AuthState>? sub;
    try {
      final client = await _ensureClient();
      final completer = Completer<OAuthBrokerResult>();

      sub = client.auth.onAuthStateChange.listen((authState) {
        final token = authState.session?.accessToken;
        if (authState.event == AuthChangeEvent.signedIn &&
            token != null &&
            token.isNotEmpty &&
            !completer.isCompleted) {
          completer.complete(OAuthBrokerSuccess(token));
        }
      });

      final supaProvider = switch (provider) {
        OAuthProviderKind.google => OAuthProvider.google,
        OAuthProviderKind.spotify => OAuthProvider.spotify,
      };

      final launched = await client.auth.signInWithOAuth(
        supaProvider,
        redirectTo: redirectUrl,
        authScreenLaunchMode: LaunchMode.externalApplication,
      );

      if (!launched) {
        return const OAuthBrokerCancelled();
      }

      return await completer.future.timeout(
        const Duration(minutes: 3),
        onTimeout: () => const OAuthBrokerCancelled(),
      );
    } catch (_) {
      return OAuthBrokerFailure(
        'Could not sign in with ${provider.label}. Please try again.',
      );
    } finally {
      await sub?.cancel();
    }
  }

  @override
  Future<void> discardSession() async {
    if (!_initialized) return;
    try {
      await Supabase.instance.client.auth.signOut(scope: SignOutScope.local);
    } catch (_) {
      // Best-effort local cleanup
    }
  }
}
