import 'dart:async';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../api/discovery_api.dart';
import '../api/discovery_models.dart';
import '../api/models.dart';
import '../core/connectivity/connectivity_controller.dart';
import '../downloads/offline_cache.dart';
import '../downloads/offline_mode.dart';
import '../session/session_controller.dart';

/// How long feed shelves stay valid in local cache before auto-refreshing.
const Duration kFeedCacheTtl = Duration(hours: 3);

Future<List<Shelf>> _loadCachedOrFetchShelves(
  Ref ref, {
  required String cacheKey,
  required Future<List<Shelf>> Function() fetch,
}) async {
  final session = ref.watch(sessionProvider);
  final userId = session.user?.id ?? 'guest';
  final cache = ref.read(offlineCacheServiceProvider);
  final isOffline = !ref.read(connectivityProvider).isOnline ||
      ref.read(isOfflineModeProvider) ||
      session.isOfflineSession;

  final cached = await cache.load(endpoint: cacheKey, userId: userId);
  List<Shelf>? cachedShelves;
  if (cached != null) {
    final rawList = cached.data['shelves'] as List<dynamic>?;
    if (rawList != null) {
      cachedShelves = rawList
          .map((e) => Shelf.fromJson(e as Map<String, dynamic>))
          .toList();
    }
  }

  void scheduleRefresh(Duration delay) {
    final timer = Timer(delay, () {
      ref.invalidateSelf();
    });
    ref.onDispose(timer.cancel);
  }

  if (cached != null && cachedShelves != null) {
    final age = DateTime.now().difference(cached.updatedAt);
    if (age < kFeedCacheTtl || isOffline) {
      if (age < kFeedCacheTtl) {
        scheduleRefresh(kFeedCacheTtl - age);
      }
      return cachedShelves;
    }
  }

  try {
    final fresh = await fetch();
    if (fresh.isNotEmpty) {
      await cache.save<Map<String, dynamic>>(
        endpoint: cacheKey,
        userId: userId,
        data: {'shelves': fresh.map((s) => s.toJson()).toList()},
      );
    }
    scheduleRefresh(kFeedCacheTtl);
    return fresh;
  } catch (e) {
    if (cachedShelves != null) {
      scheduleRefresh(const Duration(minutes: 5));
      return cachedShelves;
    }
    rethrow;
  }
}

/// Checks if the cached personalized/home feed is >= 3 hours old and invalidates
/// feed providers if stale.
Future<void> refreshFeedsIfStale(WidgetRef ref) async {
  final userId = ref.read(sessionProvider).user?.id ?? 'guest';
  final cache = ref.read(offlineCacheServiceProvider);
  final isOffline = !ref.read(connectivityProvider).isOnline ||
      ref.read(isOfflineModeProvider) ||
      ref.read(sessionProvider).isOfflineSession;
  if (isOffline) return;

  final cached = await cache.load(
    endpoint: 'feed_personalized_b0_v1',
    userId: userId,
  );
  if (cached == null ||
      DateTime.now().difference(cached.updatedAt) >= kFeedCacheTtl) {
    ref.invalidate(personalizedBatch0Provider);
    ref.invalidate(personalizedBatch1Provider);
    ref.invalidate(trendingPkProvider);
    ref.invalidate(homeFeedProvider);
    ref.invalidate(chartsProvider(null));
  }
}

/// Suggestions for the given search query.
final searchSuggestionsProvider =
    FutureProvider.family<List<String>, String>((ref, query) async {
  final trimmed = query.trim();
  if (trimmed.isEmpty) return const [];
  return ref.watch(discoveryApiProvider).getSuggestions(trimmed);
});

/// Grouped search results (no filter)
final searchGroupedProvider =
    FutureProvider.family<SearchGrouped, String>((ref, query) async {
  final trimmed = query.trim();
  if (trimmed.isEmpty) {
    return const SearchGrouped(query: '', sections: []);
  }
  return ref.watch(discoveryApiProvider).searchGrouped(trimmed);
});

/// Filtered search results
final searchFilterProvider =
    FutureProvider.family<SearchFilter, ({String query, String filter})>(
        (ref, arg) async {
  final trimmed = arg.query.trim();
  if (trimmed.isEmpty) {
    return SearchFilter(query: '', filter: arg.filter, results: const []);
  }
  return ref.watch(discoveryApiProvider).searchFilter(trimmed, arg.filter);
});

/// Listen Now / Home feed shelves (cached for 3 hours)
final homeFeedProvider = FutureProvider<List<Shelf>>((ref) async {
  final api = ref.watch(discoveryApiProvider);
  return _loadCachedOrFetchShelves(
    ref,
    cacheKey: 'feed_home_v1',
    fetch: api.getHome,
  );
});

/// Personalized feed batch 0 (fast core shelves, cached for 3 hours)
final personalizedBatch0Provider = FutureProvider<List<Shelf>>((ref) async {
  final api = ref.watch(discoveryApiProvider);
  return _loadCachedOrFetchShelves(
    ref,
    cacheKey: 'feed_personalized_b0_v1',
    fetch: () => api.getPersonalizedFeed(batch: 0),
  );
});

/// Personalized feed batch 1 (extended lazy-loaded shelves, cached for 3 hours)
final personalizedBatch1Provider = FutureProvider<List<Shelf>>((ref) async {
  final api = ref.watch(discoveryApiProvider);
  return _loadCachedOrFetchShelves(
    ref,
    cacheKey: 'feed_personalized_b1_v1',
    fetch: () => api.getPersonalizedFeed(batch: 1),
  );
});

/// Trending & Popular Picks in Pakistan (cached for 3 hours)
final trendingPkProvider = FutureProvider<List<Shelf>>((ref) async {
  final api = ref.watch(discoveryApiProvider);
  return _loadCachedOrFetchShelves(
    ref,
    cacheKey: 'feed_trending_pk_v1',
    fetch: api.getTrendingPakistan,
  );
});

/// Charts shelves (cached for 3 hours)
final chartsProvider =
    FutureProvider.family<List<Shelf>, String?>((ref, country) async {
  final api = ref.watch(discoveryApiProvider);
  return _loadCachedOrFetchShelves(
    ref,
    cacheKey: 'feed_charts_${country ?? 'global'}_v1',
    fetch: () => api.getCharts(country),
  );
});

/// Browse moods & genres categories
final moodsProvider = FutureProvider<MoodsResponse>((ref) async {
  return ref.watch(discoveryApiProvider).getMoods();
});

/// Playlists for a specific mood/genre
final moodPlaylistsProvider =
    FutureProvider.family<List<MediaItem>, String>((ref, params) async {
  return ref.watch(discoveryApiProvider).getMoodPlaylists(params);
});

/// Album detail & track list
final albumDetailProvider =
    FutureProvider.family<AlbumDetail, String>((ref, browseId) async {
  return ref.watch(discoveryApiProvider).getAlbum(browseId);
});

/// Artist detail, top songs, albums, related
final artistDetailProvider =
    FutureProvider.family<ArtistDetail, String>((ref, channelId) async {
  return ref.watch(discoveryApiProvider).getArtist(channelId);
});

/// Public YouTube playlist detail & tracks
final ytPlaylistDetailProvider =
    FutureProvider.family<YtPlaylistDetail, String>((ref, playlistId) async {
  return ref.watch(discoveryApiProvider).getYtPlaylist(playlistId);
});

/// Radio queue for a seed videoId
final watchRadioProvider =
    FutureProvider.family<List<Track>, String>((ref, videoId) async {
  return ref.watch(discoveryApiProvider).getWatchRadio(videoId);
});

/// Lyrics for a track
final lyricsProvider =
    FutureProvider.family<Lyrics?, String>((ref, videoId) async {
  return ref.watch(discoveryApiProvider).getLyrics(videoId);
});
