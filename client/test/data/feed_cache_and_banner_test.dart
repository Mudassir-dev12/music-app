import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:melodia/api/discovery_api.dart';
import 'package:melodia/api/discovery_models.dart';
import 'package:melodia/api/models.dart';
import 'package:melodia/core/connectivity/connectivity_controller.dart';
import 'package:melodia/core/platform/download_store.dart';
import 'package:melodia/data/discovery_providers.dart';
import 'package:melodia/downloads/download_repository.dart';
import 'package:melodia/session/session_controller.dart';
import 'package:melodia/session/token_store.dart';
import 'package:melodia/theme/app_theme.dart';
import 'package:melodia/ui/shell/adaptive_shell.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _MemDownloadStore extends Fake implements DownloadStore {
  final Map<String, String> cache = {};

  @override
  bool get isSupported => true;

  @override
  Future<String?> readOfflineCache(String key) async => cache[key];

  @override
  Future<void> writeOfflineCache(String key, String jsonString) async {
    cache[key] = jsonString;
  }

  @override
  Future<void> clearOfflineCache() async => cache.clear();
}

class _FakeDiscoveryApi extends Fake implements DiscoveryApi {
  int homeCalls = 0;
  String titlePrefix = 'Fresh';

  @override
  Future<List<Shelf>> getHome() async {
    homeCalls++;
    return [
      Shelf(
        title: '$titlePrefix Home $homeCalls',
        items: const [
          MediaItem(
            id: 'v1',
            type: MediaItemType.song,
            title: 'Song 1',
            subtitle: 'Artist 1',
            videoId: 'v1',
          ),
        ],
      ),
    ];
  }
}

class _MemTokenStore implements TokenStore {
  @override
  Future<void> clearRefreshToken() async {}
  @override
  Future<String?> loadRefreshToken() async => null;
  @override
  Future<void> saveRefreshToken(String refreshToken) async {}
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  test('homeFeedProvider caches shelves for 3 hours and refreshes after 3h',
      () async {
    final store = _MemDownloadStore();
    final api = _FakeDiscoveryApi();
    final container = ProviderContainer(
      overrides: [
        downloadStoreProvider.overrideWithValue(store),
        discoveryApiProvider.overrideWithValue(api),
        tokenStoreProvider.overrideWithValue(_MemTokenStore()),
      ],
    );
    addTearDown(container.dispose);

    container.read(sessionProvider);
    await Future<void>.delayed(const Duration(milliseconds: 20));
    container.read(sessionProvider.notifier).setAuthenticatedSession(
          UserOut(
            id: 'u-1',
            email: 'u@example.com',
            displayName: 'User',
            createdAt: DateTime.parse('2026-01-01T00:00:00Z'),
          ),
          'tok',
        );

    final first = await container.read(homeFeedProvider.future);
    expect(first.first.title, 'Fresh Home 1');
    expect(api.homeCalls, 1);

    // Invalidate while cache is < 3 hours old -> served from cache without API call
    container.invalidate(homeFeedProvider);
    final cached = await container.read(homeFeedProvider.future);
    expect(cached.first.title, 'Fresh Home 1');
    expect(api.homeCalls, 1);

    // Age cached timestamp to 3h 1m ago -> triggers fresh fetch
    const cacheKey = 'cache_u-1_feed_home_v1';
    final decoded = jsonDecode(store.cache[cacheKey]!) as Map<String, dynamic>;
    decoded['updatedAt'] =
        DateTime.now().subtract(const Duration(hours: 3, minutes: 1)).toIso8601String();
    store.cache[cacheKey] = jsonEncode(decoded);

    container.invalidate(homeFeedProvider);
    final refreshed = await container.read(homeFeedProvider.future);
    expect(refreshed.first.title, 'Fresh Home 2');
    expect(api.homeCalls, 2);
  });

  testWidgets('AdaptiveShell does not show server connection error banner',
      (tester) async {
    final container = ProviderContainer(
      overrides: [
        tokenStoreProvider.overrideWithValue(_MemTokenStore()),
      ],
    );
    addTearDown(container.dispose);

    container.read(connectivityProvider.notifier).reportFailure(
          error: 'SocketException: Connection refused',
        );

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: AppTheme.light,
          home: AdaptiveShell(
            currentIndex: 0,
            onTap: (_) {},
            child: const Center(child: Text('Home Content')),
          ),
        ),
      ),
    );
    await tester.pump();

    expect(find.text('Home Content'), findsOneWidget);
    expect(find.textContaining("Can't reach the music server"), findsNothing);
    expect(find.textContaining('No internet connection'), findsNothing);

    container.dispose();
    await tester.pump();
  });
}
