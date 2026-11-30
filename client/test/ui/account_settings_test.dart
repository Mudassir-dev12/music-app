import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:melodia/api/auth_api.dart';
import 'package:melodia/api/errors.dart';
import 'package:melodia/api/models.dart';
import 'package:melodia/session/session_controller.dart';
import 'package:melodia/session/token_store.dart';
import 'package:melodia/theme/app_theme.dart';
import 'package:melodia/ui/widgets/account_settings_section.dart';

class _FakeAcctAuthApi implements AuthApi {
  bool updateProfileCalled = false;
  bool logoutAllCalled = false;

  @override
  Future<AuthConfigOut> getAuthConfig() async => const AuthConfigOut(
        registrationEnabled: true,
        inviteRequired: false,
        passwordMinLength: 10,
      );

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
  testWidgets('AccountSettingsSection renders profile, edits display name, and shows help text', (tester) async {
    final api = _FakeAcctAuthApi();

    final container = ProviderContainer(
      overrides: [
        authApiProvider.overrideWithValue(api),
        tokenStoreProvider.overrideWithValue(_MemStore()),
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
          home: const Scaffold(
            body: SingleChildScrollView(child: AccountSettingsSection()),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('RK'), findsOneWidget);
    expect(find.text('Rehan Khan'), findsOneWidget);
    expect(find.text('Change Password'), findsOneWidget);
    expect(
      find.textContaining('Forgot your password? Ask the owner of this server to reset it.'),
      findsOneWidget,
    );

    await tester.tap(find.byTooltip('Edit display name'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'New Name');
    await tester.tap(find.widgetWithText(FilledButton, 'Save'));
    await tester.pumpAndSettle();

    expect(api.updateProfileCalled, isTrue);
    expect(container.read(sessionProvider).user?.displayName, 'New Name');
  });

  testWidgets('AccountSettingsSection Sign Out Everywhere confirmation', (tester) async {
    final api = _FakeAcctAuthApi();

    final container = ProviderContainer(
      overrides: [
        authApiProvider.overrideWithValue(api),
        tokenStoreProvider.overrideWithValue(_MemStore()),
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
          home: const Scaffold(
            body: SingleChildScrollView(child: AccountSettingsSection()),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Sign Out Everywhere'));
    await tester.pumpAndSettle();
    expect(find.text('Sign out everywhere?'), findsOneWidget);

    await tester.tap(find.widgetWithText(FilledButton, 'Sign Out Everywhere'));
    await tester.pumpAndSettle();
    expect(api.logoutAllCalled, isTrue);
    expect(container.read(sessionProvider).isSignedIn, isFalse);
  });

  testWidgets('Change Password dialog opens, submits, and closes without assertion errors', (tester) async {
    final api = _FakeAcctAuthApi();

    final container = ProviderContainer(
      overrides: [
        authApiProvider.overrideWithValue(api),
        tokenStoreProvider.overrideWithValue(_MemStore()),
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
          home: const Scaffold(
            body: SingleChildScrollView(child: AccountSettingsSection()),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Change Password'));
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextFormField).at(0), 'OldPassword123!');
    await tester.enterText(find.byType(TextFormField).at(1), 'NewPassword456!');
    await tester.enterText(find.byType(TextFormField).at(2), 'NewPassword456!');
    await tester.tap(find.widgetWithText(FilledButton, 'Save'));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.text('Password updated. Other devices signed out.'), findsOneWidget);
  });
}
