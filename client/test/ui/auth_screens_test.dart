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
import 'package:melodia/ui/screens/sign_in_screen.dart';
import 'package:melodia/ui/screens/sign_up_screen.dart';

class _TestAuthApi implements AuthApi {
  AuthConfigOut config = const AuthConfigOut(
    registrationEnabled: true,
    inviteRequired: false,
    oauthProviders: ['google', 'spotify'],
    passwordMinLength: 10,
  );
  bool throwOnSignIn = false;

  @override
  Future<AuthConfigOut> getAuthConfig() async => config;

  @override
  Future<TokenPair> signIn(String email, String password) async {
    if (throwOnSignIn) {
      throw const UnauthorizedError('Invalid email or password.');
    }
    return TokenPair(
      accessToken: 'a',
      refreshToken: 'r',
      tokenType: 'bearer',
      expiresIn: 3600,
      user: UserOut(
        id: 'u1',
        email: email,
        displayName: 'Test',
        createdAt: DateTime.parse('2026-01-01T00:00:00Z'),
      ),
    );
  }

  @override
  Future<TokenPair> signUp(
    String email,
    String password, {
    String? displayName,
    String? inviteCode,
  }) async =>
      signIn(email, password);

  @override
  Future<TokenPair> oauthExchange(String accessToken, {String? inviteCode}) async =>
      signIn('oauth@example.com', '');

  @override
  Future<TokenPair> refresh(String refreshToken) async =>
      throw const UnauthorizedError('expired');

  @override
  Future<void> signOut(String refreshToken) async {}

  @override
  Future<void> logoutAll() async {}

  @override
  Future<UserOut> getMe() async => throw UnimplementedError();

  @override
  Future<IdentitiesResponse> getIdentities() async =>
      const IdentitiesResponse(hasPassword: true, identities: []);

  @override
  Future<IdentitiesResponse> linkIdentity(String accessToken) async =>
      const IdentitiesResponse(hasPassword: true, identities: []);

  @override
  Future<IdentitiesResponse> unlinkIdentity(String provider) async =>
      const IdentitiesResponse(hasPassword: true, identities: []);

  @override
  Future<UserOut> updateProfile({String? displayName}) async =>
      throw UnimplementedError();

  @override
  Future<void> changePassword({
    required String currentPassword,
    required String newPassword,
    String? currentRefreshToken,
  }) async {}
}

class _MemoryTokenStore implements TokenStore {
  @override
  Future<void> clearRefreshToken() async {}
  @override
  Future<String?> loadRefreshToken() async => null;
  @override
  Future<void> saveRefreshToken(String refreshToken) async {}
}

Widget _wrap({
  Key? scopeKey,
  required Widget child,
  required _TestAuthApi api,
  required OAuthBroker broker,
  double textScale = 1.0,
}) {
  return ProviderScope(
    key: scopeKey,
    overrides: [
      authApiProvider.overrideWithValue(api),
      tokenStoreProvider.overrideWithValue(_MemoryTokenStore()),
      oauthBrokerProvider.overrideWithValue(broker),
    ],
    child: MaterialApp(
      theme: AppTheme.light,
      darkTheme: AppTheme.dark,
      builder: (context, c) => MediaQuery(
        data: MediaQuery.of(context).copyWith(
          textScaler: TextScaler.linear(textScale),
        ),
        child: c!,
      ),
      home: child,
    ),
  );
}

void main() {
  testWidgets('SignInScreen renders on phone at 200% text scale without overflow', (tester) async {
    tester.view.physicalSize = const Size(360, 780);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final api = _TestAuthApi();
    final broker = FakeOAuthBroker(isConfigured: true);

    await tester.pumpWidget(_wrap(
      child: const SignInScreen(),
      api: api,
      broker: broker,
      textScale: 2.0,
    ));
    await tester.pumpAndSettle();

    expect(find.text('Welcome back'), findsOneWidget);
    expect(find.text('Continue with Google'), findsOneWidget);
    expect(find.text('Continue with Spotify'), findsOneWidget);
    expect(find.text('Create an account'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('SignInScreen hides OAuth buttons when broker is unconfigured', (tester) async {
    tester.view.physicalSize = const Size(1200, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final api = _TestAuthApi();
    final broker = FakeOAuthBroker(isConfigured: false);

    await tester.pumpWidget(_wrap(
      child: const SignInScreen(),
      api: api,
      broker: broker,
    ));
    await tester.pumpAndSettle();

    expect(find.text('Continue with Google'), findsNothing);
    expect(find.text('Continue with Spotify'), findsNothing);
  });

  testWidgets('SignInScreen shows inline error on bad credentials and no error on OAuth cancel', (tester) async {
    final api = _TestAuthApi()..throwOnSignIn = true;
    final broker = FakeOAuthBroker(
      isConfigured: true,
      nextResult: const OAuthBrokerCancelled(),
    );

    await tester.pumpWidget(_wrap(
      child: const SignInScreen(),
      api: api,
      broker: broker,
    ));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Continue with Google'));
    await tester.pumpAndSettle();
    expect(broker.signInCalls, [OAuthProviderKind.google]);
    expect(find.text('Invalid email or password.'), findsNothing);

    await tester.enterText(find.byType(TextFormField).at(0), 'user@example.com');
    await tester.enterText(find.byType(TextFormField).at(1), 'WrongPassword123!');
    await tester.tap(find.widgetWithText(FilledButton, 'Sign In'));
    await tester.pumpAndSettle();

    expect(find.text('Invalid email or password.'), findsOneWidget);
  });

  testWidgets('SignUpScreen shows invite field when required and closed state when disabled', (tester) async {
    final api = _TestAuthApi()
      ..config = const AuthConfigOut(
        registrationEnabled: true,
        inviteRequired: true,
        oauthProviders: [],
        passwordMinLength: 10,
      );
    final broker = FakeOAuthBroker(isConfigured: false);

    await tester.pumpWidget(_wrap(
      child: const SignUpScreen(),
      api: api,
      broker: broker,
    ));
    await tester.pumpAndSettle();

    expect(find.text('Invite code'), findsOneWidget);
    expect(find.text('At least 10 characters.'), findsOneWidget);

    api.config = const AuthConfigOut(
      registrationEnabled: false,
      inviteRequired: false,
      oauthProviders: [],
      passwordMinLength: 10,
    );
    await tester.pumpWidget(_wrap(
      scopeKey: UniqueKey(),
      child: const SignUpScreen(),
      api: api,
      broker: broker,
    ));
    await tester.pumpAndSettle();

    expect(find.text('Sign-ups are closed'), findsOneWidget);
  });
}
