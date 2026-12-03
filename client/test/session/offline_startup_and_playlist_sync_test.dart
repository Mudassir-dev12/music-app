import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:melodia/api/auth_api.dart';
import 'package:melodia/api/errors.dart';
import 'package:melodia/api/models.dart';
import 'package:melodia/api/user_api.dart';
import 'package:melodia/core/connectivity/connectivity_controller.dart';
import 'package:melodia/data/playlist_outbox.dart';
import 'package:melodia/data/user_data_providers.dart';
import 'package:melodia/session/auth_strategy.dart';
import 'package:melodia/session/session_controller.dart';
import 'package:melodia/session/token_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _OfflineAuthApi extends Fake implements AuthApi {
  final user = UserOut(
    id: 'real-user-42',
    email: 'rehan@example.com',
    displayName: 'Rehan',
    createdAt: DateTime.parse('2026-01-01T00:00:00Z'),
  );

  @override
  Future<TokenPair> refresh(String refreshToken) async {
    throw const NetworkError('SocketException: Failed host lookup');
  }
}

class _MemTokenStore implements TokenStore {
  String? token;
  @override
  Future<void> clearRefreshToken() async => token = null;
  @override
  Future<String?> loadRefreshToken() async => token;
  @override
  Future<void> saveRefreshToken(String refreshToken) async =>
      token = refreshToken;
}

class _FakeUserApi extends Fake implements UserApi {
  final List<String> createdNames = [];
  final List<({String playlistId, List<String> videoIds})> addedTracks = [];

  @override
  Future<List<Playlist>> listPlaylists() async => const [];

  @override
  Future<Playlist> createPlaylist(String name, {String? description}) async {
    createdNames.add(name);
    return Playlist(
      id: 'srv-pl-1',
      name: name,
      description: description,
      trackCount: 0,
      durationSeconds: 0,
      coverThumbnails: const [],
      createdAt: DateTime.now(),
      updatedAt: DateTime.now(),
    );
  }

  @override
  Future<PlaylistAddResult> addTracksToPlaylist(
      String id, List<String> videoIds) async {
    addedTracks.add((playlistId: id, videoIds: videoIds));
    return PlaylistAddResult(added: videoIds.length, skipped: const []);
  }
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  test('Offline startup skips error screen and preserves real user ID', () async {
    final api = _OfflineAuthApi();
    final store = _MemTokenStore()..token = 'saved-refresh';
    final container = ProviderContainer(
      overrides: [
        authApiProvider.overrideWithValue(api),
        tokenStoreProvider.overrideWithValue(store),
      ],
    );
    addTearDown(container.dispose);

    // Simulate previous online login that persisted the user
    container.read(sessionProvider);
    await Future<void>.delayed(const Duration(milliseconds: 50));
    container
        .read(sessionProvider.notifier)
        .setAuthenticatedSession(api.user, 'old-access');

    await container.read(authStrategyProvider).ensureSignedIn();

    final session = container.read(sessionProvider);
    expect(session.isSignedIn, isTrue);
    expect(session.isOfflineSession, isTrue);
    expect(session.error, isNull);
    expect(session.user?.id, 'real-user-42');
  });

  test('Offline playlist create and addTracks queue locally and sync when online', () async {
    final userApi = _FakeUserApi();
    final container = ProviderContainer(
      overrides: [
        userApiProvider.overrideWithValue(userApi),
        tokenStoreProvider.overrideWithValue(_MemTokenStore()),
      ],
    );
    addTearDown(container.dispose);

    final realUser = UserOut(
      id: 'real-user-42',
      email: 'rehan@example.com',
      displayName: 'Rehan',
      createdAt: DateTime.parse('2026-01-01T00:00:00Z'),
    );

    // Start in offline session
    container.read(sessionProvider);
    await Future<void>.delayed(const Duration(milliseconds: 50));
    container
        .read(sessionProvider.notifier)
        .setAuthenticatedSession(realUser, 'offline_access_token');
    container
        .read(connectivityProvider.notifier)
        .reportFailure(error: 'NetworkError');

    final created = await container
        .read(playlistsProvider.notifier)
        .createPlaylist('Road Trip');
    expect(created.id.startsWith('local_'), isTrue);
    expect(userApi.createdNames, isEmpty);

    await container
        .read(playlistDetailProvider(created.id).notifier)
        .addTracks(['vid12345678']);
    expect(userApi.addedTracks, isEmpty);

    // Come back online with real access token and flush outbox
    container
        .read(sessionProvider.notifier)
        .setAuthenticatedSession(realUser, 'real-access-token');
    container.invalidate(connectivityProvider);

    await container.read(playlistOutboxProvider).flush();

    expect(userApi.createdNames, ['Road Trip']);
    expect(userApi.addedTracks.length, 1);
    expect(userApi.addedTracks.first.playlistId, 'srv-pl-1');
    expect(userApi.addedTracks.first.videoIds, ['vid12345678']);
  });
}
