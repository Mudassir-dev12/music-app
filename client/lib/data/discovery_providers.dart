import 'dart:async';
import 'dart:collection';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../api/discovery_api.dart';
import '../api/discovery_models.dart';
import '../api/models.dart';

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

/// Listen Now / Home feed shelves
final homeFeedProvider = FutureProvider<List<Shelf>>((ref) async {
  return ref.watch(discoveryApiProvider).getHome();
});

/// Charts shelves
final chartsProvider =
    FutureProvider.family<List<Shelf>, String?>((ref, country) async {
  return ref.watch(discoveryApiProvider).getCharts(country);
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

final _thumbQueue = _ConcurrencyGate(maxConcurrent: 2);

class _ConcurrencyGate {
  _ConcurrencyGate({required this.maxConcurrent});
  final int maxConcurrent;
  int _active = 0;
  final Queue<Completer<void>> _waiters = Queue<Completer<void>>();

  Future<T> run<T>(Future<T> Function() fn) async {
    if (_active >= maxConcurrent) {
      final c = Completer<void>();
      _waiters.add(c);
      await c.future;
    }
    _active++;
    try {
      final result = await fn();
      // Gentle pacing to avoid 429 rate limits when loading 40+ Browse cards.
      await Future<void>.delayed(const Duration(milliseconds: 120));
      return result;
    } finally {
      _active--;
      if (_waiters.isNotEmpty) {
        _waiters.removeFirst().complete();
      }
    }
  }
}

const _kCategoryThumbsPrefsKey = 'browse_category_thumbs_v1';
Map<String, String>? _memCategoryThumbs;

Future<Map<String, String>> _loadCategoryThumbCache() async {
  if (_memCategoryThumbs != null) return _memCategoryThumbs!;
  try {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_kCategoryThumbsPrefsKey);
    if (raw != null && raw.isNotEmpty) {
      final decoded = jsonDecode(raw) as Map<String, dynamic>;
      _memCategoryThumbs = decoded.map((k, v) => MapEntry(k, v.toString()));
      return _memCategoryThumbs!;
    }
  } catch (_) {}
  _memCategoryThumbs = <String, String>{};
  return _memCategoryThumbs!;
}

Future<void> _saveCategoryThumb(String params, String url) async {
  try {
    final cache = await _loadCategoryThumbCache();
    cache[params] = url;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_kCategoryThumbsPrefsKey, jsonEncode(cache));
  } catch (_) {}
}

/// Cached first cover thumbnail for a mood/genre category card on Browse.
/// Reads persisted URLs from SharedPreferences first so already-seen
/// categories load from phone cache without hitting the server again.
/// Falls back to playlist search by category title if mood playlists are
/// unavailable (e.g., certain Genre params).
final categoryThumbnailProvider = FutureProvider.family<String?,
    ({String params, String title})>((ref, arg) async {
  final cacheKey = arg.params.isNotEmpty ? arg.params : arg.title;
  if (cacheKey.isEmpty) return null;

  final cache = await _loadCategoryThumbCache();
  final cached = cache[cacheKey];
  if (cached != null && cached.isNotEmpty) {
    ref.keepAlive();
    return cached;
  }

  String? foundUrl;
  if (arg.params.isNotEmpty) {
    try {
      final items = await _thumbQueue.run(
        () => ref.watch(moodPlaylistsProvider(arg.params).future),
      );
      for (final item in items) {
        if (item.thumbnail != null && item.thumbnail!.isNotEmpty) {
          foundUrl = item.thumbnail;
          break;
        }
      }
    } catch (_) {
      // Fall through to searchFilter fallback.
    }
  }

  if (foundUrl == null && arg.title.trim().isNotEmpty) {
    final api = ref.watch(discoveryApiProvider);
    final query = arg.title.trim();
    for (final filter in const ['playlists', 'songs']) {
      if (foundUrl != null) break;
      for (var attempt = 0; attempt < 2; attempt++) {
        try {
          final searchRes = await _thumbQueue.run(
            () => api.searchFilter(query, filter),
          );
          for (final item in searchRes.results) {
            if (item.thumbnail != null && item.thumbnail!.isNotEmpty) {
              foundUrl = item.thumbnail;
              break;
            }
          }
          break;
        } catch (_) {
          if (attempt == 0) {
            await Future<void>.delayed(const Duration(seconds: 2));
          }
        }
      }
    }
  }

  if (foundUrl != null && foundUrl.isNotEmpty) {
    await _saveCategoryThumb(cacheKey, foundUrl);
    ref.keepAlive();
    return foundUrl;
  }
  return null;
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
