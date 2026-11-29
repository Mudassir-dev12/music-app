import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:melodia/api/auth_api.dart';
import 'package:melodia/api/errors.dart';
import 'package:melodia/api/models.dart';
import 'package:melodia/session/auth_strategy.dart';
import 'package:melodia/session/oauth_broker.dart';
import 'package:melodia/session/session_controller.dart';
import 'package:melodia/session/token_store.dart';

class FakeAuthApi implements AuthApi {
  bool refreshCalled = false;
  bool throw401OnRefresh = false;
  bool oauthExchangeCalled = false;
  bool logoutAllCalled = false;
  String? lastOAuthToken;

  final testUser = UserOut(
    id: 'user-123',
    email: 'test@example.com',
    displayName: 'Melodia User',
    createdAt: DateTime.parse('2026-01-01T00:00:00Z'),
  );

  @override
  Future<TokenPair> signIn(String email, String password) async => TokenPair(
        accessToken: 'access-123',
        refreshToken: 'refresh-123',
        tokenType: 'bearer',
        expiresIn: 3600,
        user: testUser,
      );

  @override
  Future<TokenPair> signUp(
    String email,
    String password, {
    String? displayName,
    String? inviteCode,
  }) async =>
      TokenPair(
        accessToken: 'access-created-123',
        refreshToken: 'refresh-created-123',
        tokenType: 'bearer',
        expiresIn: 3600,
        user: testUser,
      );

  @override
  Future<TokenPair> refresh(String refreshToken) async {
    refreshCalled = true;
    if (throw401OnRefresh) {
      throw const UnauthorizedError('Refresh expired');
    }
    return TokenPair(
      accessToken: 'access-refreshed',
      refreshToken: 'refresh-refreshed',
      tokenType: 'bearer',
      expiresIn: 3600,
      user: testUser,
    );
  }

  @override
  Future<void> signOut(String refreshToken) async {}

  @override
  Future<UserOut> getMe() async => testUser;

  @override
  Future<AuthConfigOut> getAuthConfig() async => const AuthConfigOut(
        registrationEnabled: true,
        inviteRequired: false,
        oauthProviders: ['google', 'spotify'],
        passwordMinLength: 10,
      );

  @override
  Future<TokenPair> oauthExchange(
    String accessToken, {
    String? inviteCode,
  }) async {
    oauthExchangeCalled = true;
    lastOAuthToken = accessToken;
    return TokenPair(
      accessToken: 'our-access',
      refreshToken: 'our-refresh',
      tokenType: 'bearer',
      expiresIn: 3600,
      user: testUser,
    );
  }

  @override
  Future<void> logoutAll() async {
    logoutAllCalled = true;
  }

  @override
  Future<IdentitiesResponse> getIdentities() async => const IdentitiesResponse(
        hasPassword: true,
        identities: [],
      );

  @override
  Future<IdentitiesResponse> linkIdentity(String accessToken) async =>
      const IdentitiesResponse(hasPassword: true, identities: []);

  @override
  Future<IdentitiesResponse> unlinkIdentity(String provider) async =>
      const IdentitiesResponse(hasPassword: true, identities: []);

  @override
  Future<UserOut> updateProfile({String? displayName}) async => UserOut(
        id: testUser.id,
        email: testUser.email,
        displayName: displayName,
        createdAt: testUser.createdAt,
      );

  @override
  Future<void> changePassword({
    required String currentPassword,
    required String newPassword,
    String? currentRefreshToken,
  }) async {}
}

class FakeTokenStore implements TokenStore {
  String? token;

  @override
  Future<String?> loadRefreshToken() async => token;

  @override
  Future<void> saveRefreshToken(String refreshToken) async {
    token = refreshToken;
  }

  @override
  Future<void> clearRefreshToken() async {
    token = null;
  }
}

void main() {
  group('InteractiveAuthStrategy & SessionController', () {
    test('needsUi is true and signed-out when no refresh token is stored', () async {
      final api = FakeAuthApi();
      final store = FakeTokenStore();
      final container = ProviderContainer(
        overrides: [
          authApiProvider.overrideWithValue(api),
          tokenStoreProvider.overrideWithValue(store),
        ],
      );
      addTearDown(container.dispose);

      final strategy = container.read(authStrategyProvider);
      expect(strategy.needsUi, isTrue);
      await strategy.ensureSignedIn();

      final session = container.read(sessionProvider);
      expect(session.isSignedIn, isFalse);
      expect(session.isLoading, isFalse);
    });

    test('restores session when valid refresh token exists', () async {
      final api = FakeAuthApi();
      final store = FakeTokenStore()..token = 'saved-refresh';
      final container = ProviderContainer(
        overrides: [
          authApiProvider.overrideWithValue(api),
          tokenStoreProvider.overrideWithValue(store),
        ],
      );
      addTearDown(container.dispose);

      await container.read(authStrategyProvider).ensureSignedIn();

      expect(api.refreshCalled, isTrue);
      expect(store.token, 'refresh-refreshed');
      final session = container.read(sessionProvider);
      expect(session.isSignedIn, isTrue);
      expect(session.accessToken, 'access-refreshed');
    });

    test('clears token and sets notice when stored refresh token is invalid', () async {
      final api = FakeAuthApi()..throw401OnRefresh = true;
      final store = FakeTokenStore()..token = 'expired-refresh';
      final container = ProviderContainer(
        overrides: [
          authApiProvider.overrideWithValue(api),
          tokenStoreProvider.overrideWithValue(store),
        ],
      );
      addTearDown(container.dispose);

      await container.read(authStrategyProvider).ensureSignedIn();

      expect(store.token, isNull);
      final session = container.read(sessionProvider);
      expect(session.isSignedIn, isFalse);
      expect(session.authNotice, 'Please sign in again.');
    });

    test('signInWithOAuth exchanges token and always discards Supabase session', () async {
      final api = FakeAuthApi();
      final store = FakeTokenStore();
      final broker = FakeOAuthBroker(
        nextResult: const OAuthBrokerSuccess('supa-short-lived-jwt'),
      );
      final container = ProviderContainer(
        overrides: [
          authApiProvider.overrideWithValue(api),
          tokenStoreProvider.overrideWithValue(store),
          oauthBrokerProvider.overrideWithValue(broker),
        ],
      );
      addTearDown(container.dispose);

      final ok = await container
          .read(sessionProvider.notifier)
          .signInWithOAuth(OAuthProviderKind.google);

      expect(ok, isTrue);
      expect(api.oauthExchangeCalled, isTrue);
      expect(api.lastOAuthToken, 'supa-short-lived-jwt');
      expect(broker.discardCount, 1);
      expect(store.token, 'our-refresh');
      expect(container.read(sessionProvider).isSignedIn, isTrue);
    });

    test('signOutAll revokes all sessions and clears local store', () async {
      final api = FakeAuthApi();
      final store = FakeTokenStore()..token = 'our-refresh';
      final container = ProviderContainer(
        overrides: [
          authApiProvider.overrideWithValue(api),
          tokenStoreProvider.overrideWithValue(store),
        ],
      );
      addTearDown(container.dispose);

      await container.read(sessionProvider.notifier).signOutAll();
      expect(api.logoutAllCalled, isTrue);
      expect(store.token, isNull);
      expect(container.read(sessionProvider).isSignedIn, isFalse);
    });
  });
}
