import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:melodia/api/auth_api.dart';
import 'package:melodia/api/errors.dart';
import 'package:melodia/api/models.dart';
import 'package:melodia/session/oauth_broker.dart';
import 'package:melodia/session/session_controller.dart';
import 'package:melodia/session/token_store.dart';
import 'package:melodia/theme/app_theme.dart';
import 'package:melodia/ui/widgets/account_settings_section.dart';

class _FakeAcctAuthApi implements AuthApi {
  IdentitiesResponse identities = const IdentitiesResponse(
    hasPassword: false,
    identities: [],
  );
  bool updateProfileCalled = false;
  bool logoutAllCalled = false;

  @override
  Future<AuthConfigOut> getAuthConfig() async => const AuthConfigOut(
        registrationEnabled: true,
        inviteRequired: false,
        oauthProviders: ['google', 'spotify'],
        passwordMinLength: 10,
      );

  @override
  Future<IdentitiesResponse> getIdentities() async => identities;

  @override
  Future<IdentitiesResponse> linkIdentity(String accessToken) async {
    identities = IdentitiesResponse(
      hasPassword: identities.hasPassword,
      identities: [
        ...identities.identities,
        AuthIdentityOut(
          provider: 'spotify',
          email: 'user@example.com',
          createdAt: DateTime.parse('2026-01-01T00:00:00Z'),
        ),
      ],
    );
    return identities;
  }

  @override
  Future<IdentitiesResponse> unlinkIdentity(String provider) async {
    identities = IdentitiesResponse(
      hasPassword: identities.hasPassword,
      identities: identities.identities
          .where((i) => i.provider != provider)
          .toList(),
    );
    return identities;
  }

  @override
  Future<UserOut> updateProfile({String? displayName}) async {
    updateProfileCalled = true;
    return UserOut(
      id: 'u1',
      email: 'user@example.com',
      displayName: displayName,
      createdAt: DateTime.parse('2026-01-01T00:00:00Z'),
    );
  }

  @override
  Future<void> logoutAll() async {
    logoutAllCalled = true;
  }

  @override
  Future<void> changePassword({
    required String currentPassword,
    required String newPassword,
    String? currentRefreshToken,
  }) async {}

  @override
  Future<TokenPair> signIn(String email, String password) async =>
      throw UnimplementedError();

  @override
  Future<TokenPair> signUp(String email, String password,
          {String? displayName, String? inviteCode}) async =>
      throw UnimplementedError();

  @override
  Future<TokenPair> oauthExchange(String accessToken, {String? inviteCode}) async =>
      throw UnimplementedError();

  @override
  Future<TokenPair> refresh(String refreshToken) async =>
      throw const UnauthorizedError('expired');

  @override
  Future<void> signOut(String refreshToken) async {}

  @override
  Future<UserOut> getMe() async => throw UnimplementedError();
}

class _MemStore implements TokenStore {
  @override
  Future<void> clearRefreshToken() async {}
  @override
  Future<String?> loadRefreshToken() async => null;
  @override
  Future<void> saveRefreshToken(String refreshToken) async {}
}

void main() {
  testWidgets('AccountSettingsSection enforces last-method guard and edits display name', (tester) async {
    final api = _FakeAcctAuthApi()
      ..identities = IdentitiesResponse(
        hasPassword: false,
        identities: [
          AuthIdentityOut(
            provider: 'google',
            email: 'user@example.com',
            createdAt: DateTime.parse('2026-01-01T00:00:00Z'),
          ),
        ],
      );
    final broker = FakeOAuthBroker(
      isConfigured: true,
      nextResult: const OAuthBrokerSuccess('tok-link'),
    );

    final container = ProviderContainer(
      overrides: [
        authApiProvider.overrideWithValue(api),
        tokenStoreProvider.overrideWithValue(_MemStore()),
        oauthBrokerProvider.overrideWithValue(broker),
      ],
    );
    addTearDown(container.dispose);

    container.read(sessionProvider.notifier).setAuthenticatedSession(
          UserOut(
            id: 'u1',
            email: 'user@example.com',
            displayName: 'Rehan Khan',
            createdAt: DateTime.parse('2026-01-01T00:00:00Z'),
          ),
          'access-1',
        );

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: AppTheme.light,
          home: const Scaffold(body: SingleChildScrollView(child: AccountSettingsSection())),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('RK'), findsOneWidget);
    expect(find.text('Rehan Khan'), findsOneWidget);
    expect(find.text('Password: Not set'), findsOneWidget);
    expect(find.text('Only method'), findsOneWidget);
    expect(find.text('Change Password'), findsNothing);

    // Edit display name inline
    await tester.tap(find.byTooltip('Edit display name'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'New Name');
    await tester.tap(find.widgetWithText(FilledButton, 'Save'));
    await tester.pumpAndSettle();

    expect(api.updateProfileCalled, isTrue);
    expect(container.read(sessionProvider).user?.displayName, 'New Name');
  });

  testWidgets('AccountSettingsSection shows Change Password and Sign Out Everywhere confirmation', (tester) async {
    final api = _FakeAcctAuthApi()
      ..identities = const IdentitiesResponse(hasPassword: true, identities: []);
    final broker = FakeOAuthBroker(isConfigured: true);

    final container = ProviderContainer(
      overrides: [
        authApiProvider.overrideWithValue(api),
        tokenStoreProvider.overrideWithValue(_MemStore()),
        oauthBrokerProvider.overrideWithValue(broker),
      ],
    );
    addTearDown(container.dispose);

    container.read(sessionProvider.notifier).setAuthenticatedSession(
          UserOut(
            id: 'u1',
            email: 'user@example.com',
            displayName: 'User',
            createdAt: DateTime.parse('2026-01-01T00:00:00Z'),
          ),
          'access-1',
        );

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: AppTheme.light,
          home: const Scaffold(body: SingleChildScrollView(child: AccountSettingsSection())),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Password: Set'), findsOneWidget);
    expect(find.text('Change Password'), findsOneWidget);

    await tester.tap(find.text('Sign Out Everywhere'));
    await tester.pumpAndSettle();
    expect(find.text('Sign out everywhere?'), findsOneWidget);

    await tester.tap(find.widgetWithText(FilledButton, 'Sign Out Everywhere'));
    await tester.pumpAndSettle();
    expect(api.logoutAllCalled, isTrue);
    expect(container.read(sessionProvider).isSignedIn, isFalse);
  });
}
