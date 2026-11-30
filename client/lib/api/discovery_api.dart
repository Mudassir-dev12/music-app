import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'api_client.dart';
import 'discovery_models.dart';
import 'errors.dart';
import 'models.dart';

final discoveryApiProvider = Provider<DiscoveryApi>((ref) {
  return DiscoveryApi(ref.watch(apiClientProvider));
});

class DiscoveryApi {
  const DiscoveryApi(this._client);

  final ApiClient _client;

  /// GET /search/suggestions?q=
  Future<List<String>> getSuggestions(String q) async {
    final res = await _client.get('/search/suggestions', queryParams: {'q': q});
    if (res is Map<String, dynamic>) {
      final list = res['suggestions'] as List<dynamic>?;
      return list?.map((e) => e.toString()).toList() ?? const [];
    }
    return const [];
  }

  /// GET /search?q= (no filter -> grouped)
  Future<SearchGrouped> searchGrouped(String q) async {
    final res = await _client.get('/search', queryParams: {'q': q});
    return SearchGrouped.fromJson(res as Map<String, dynamic>);
  }

  /// GET /search?q=&filter= (filter in songs, albums, artists, playlists)
  Future<SearchFilter> searchFilter(String q, String filter) async {
    final res = await _client.get('/search', queryParams: {'q': q, 'filter': filter});
    return SearchFilter.fromJson(res as Map<String, dynamic>);
  }

  Future<void> _saveCache(String key, Map<String, dynamic> data) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(key, jsonEncode(data));
    } catch (_) {}
  }

  Future<Map<String, dynamic>?> _loadCache(String key) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(key);
      if (raw != null && raw.isNotEmpty) {
        return jsonDecode(raw) as Map<String, dynamic>;
      }
    } catch (_) {}
    return null;
  }

  Future<Map<String, dynamic>> _getCachedOrFetch(
    String cacheKey,
    Future<dynamic> Function() fetchFn,
  ) async {
    try {
      final res = await fetchFn();
      if (res is Map<String, dynamic>) {
        await _saveCache(cacheKey, res);
        return res;
      }
    } catch (e) {
      final cached = await _loadCache(cacheKey);
      if (cached != null) return cached;
      rethrow;
    }
    return const {};
  }

  /// GET /discover/home
  Future<List<Shelf>> getHome() async {
    final res = await _getCachedOrFetch(
      'disc_cache_home_v1',
      () => _client.get('/discover/home'),
    );
    final shelves = res['shelves'] as List<dynamic>?;
    return shelves?.map((e) => Shelf.fromJson(e as Map<String, dynamic>)).toList() ?? const [];
  }

  /// GET /discover/charts
  Future<List<Shelf>> getCharts([String? country]) async {
    final params = country != null ? {'country': country} : null;
    final res = await _getCachedOrFetch(
      'disc_cache_charts_${country ?? 'default'}_v1',
      () => _client.get('/discover/charts', queryParams: params),
    );
    final shelves = res['shelves'] as List<dynamic>?;
    return shelves?.map((e) => Shelf.fromJson(e as Map<String, dynamic>)).toList() ?? const [];
  }

  /// GET /discover/moods
  Future<MoodsResponse> getMoods() async {
    final res = await _getCachedOrFetch(
      'disc_cache_moods_v1',
      () => _client.get('/discover/moods'),
    );
    return MoodsResponse.fromJson(res);
  }

  /// GET /discover/moods/{params}/playlists
  Future<List<MediaItem>> getMoodPlaylists(String params) async {
    final encoded = Uri.encodeComponent(params);
    final res = await _getCachedOrFetch(
      'disc_cache_mood_${params}_v1',
      () => _client.get('/discover/moods/$encoded/playlists'),
    );
    final items = (res['items'] ?? res['playlists']) as List<dynamic>?;
    return items?.map((e) => MediaItem.fromJson(e as Map<String, dynamic>)).toList() ?? const [];
  }

  /// GET /albums/{browse_id}
  Future<AlbumDetail> getAlbum(String browseId) async {
    final res = await _getCachedOrFetch(
      'disc_cache_album_${browseId}_v1',
      () => _client.get('/albums/$browseId'),
    );
    return AlbumDetail.fromJson(res);
  }

  /// GET /artists/{channel_id}
  Future<ArtistDetail> getArtist(String channelId) async {
    final res = await _getCachedOrFetch(
      'disc_cache_artist_${channelId}_v1',
      () => _client.get('/artists/$channelId'),
    );
    return ArtistDetail.fromJson(res);
  }

  /// GET /ytplaylists/{playlist_id}
  Future<YtPlaylistDetail> getYtPlaylist(String playlistId) async {
    final res = await _getCachedOrFetch(
      'disc_cache_ytpl_${playlistId}_v1',
      () => _client.get('/ytplaylists/$playlistId'),
    );
    return YtPlaylistDetail.fromJson(res);
  }

  /// GET /watch/{video_id}/radio
  Future<List<Track>> getWatchRadio(String videoId) async {
    final res = await _client.get('/watch/$videoId/radio');
    if (res is Map<String, dynamic>) {
      final tracks = res['tracks'] as List<dynamic>?;
      return tracks?.map((e) => Track.fromJson(e as Map<String, dynamic>)).toList() ?? const [];
    }
    return const [];
  }

  /// GET /lyrics/{video_id}
  Future<Lyrics?> getLyrics(String videoId) async {
    try {
      final res = await _client.get('/lyrics/$videoId');
      if (res is Map<String, dynamic>) {
        return Lyrics.fromJson(res);
      }
      return null;
    } on UnknownError {
      // 404 resource not found
      return null;
    } catch (_) {
      return null;
    }
  }

  /// GET /discover/personalized?batch=
  Future<List<Shelf>> getPersonalizedFeed({int batch = 0}) async {
    final res = await _getCachedOrFetch(
      'disc_cache_personalized_${batch}_v1',
      () => _client.get(
        '/discover/personalized',
        queryParams: {'batch': batch.toString()},
      ),
    );
    final list = res['shelves'] as List<dynamic>? ?? [];
    return list.map((e) => Shelf.fromJson(e as Map<String, dynamic>)).toList();
  }

  /// GET /discover/trending-pk
  Future<List<Shelf>> getTrendingPakistan() async {
    final res = await _getCachedOrFetch(
      'disc_cache_trending_pk_v1',
      () => _client.get('/discover/trending-pk'),
    );
    final list = res['shelves'] as List<dynamic>? ?? [];
    return list.map((e) => Shelf.fromJson(e as Map<String, dynamic>)).toList();
  }
}
