/// Riverpod state providers for Phase 3 user data with optimistic mutations.
library;

import 'dart:convert';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../api/errors.dart';
import '../api/models.dart';
import '../api/user_api.dart';
import '../core/connectivity/connectivity_controller.dart';
import '../downloads/offline_cache.dart';
import '../downloads/offline_mode.dart';
import '../player/history_outbox.dart';
import '../session/session_controller.dart';
import 'playlist_outbox.dart';

// ---------------------------------------------------------------------------
// 1. Liked Track IDs
// ---------------------------------------------------------------------------

final likedIdsProvider =
    AsyncNotifierProvider<LikedIdsNotifier, Set<String>>(LikedIdsNotifier.new);

class LikedIdsNotifier extends AsyncNotifier<Set<String>> {
  String get _userId => ref.read(sessionProvider).user?.id ?? 'default';

  Future<void> _saveCache(Set<String> ids) async {
    await ref.read(offlineCacheServiceProvider).save<Map<String, dynamic>>(
      endpoint: 'liked_ids',
      userId: _userId,
      data: {'ids': ids.toList()},
    );
  }

  Future<Set<String>?> _loadCache() async {
    final cached = await ref.read(offlineCacheServiceProvider).load(
      endpoint: 'liked_ids',
      userId: _userId,
    );
    if (cached == null) return null;
    final raw = cached.data['ids'] as List<dynamic>?;
    return raw?.map((e) => e.toString()).toSet();
  }

  @override
  Future<Set<String>> build() async {
    final isSignedIn = ref.watch(isSignedInProvider);
    if (!isSignedIn) return <String>{};

    final isOffline = !ref.read(connectivityProvider).isOnline ||
        ref.read(isOfflineModeProvider) ||
        ref.read(sessionProvider).isOfflineSession;
    if (isOffline) {
      return (await _loadCache()) ?? <String>{};
    }

    final api = ref.read(userApiProvider);
    try {
      final ids = (await api.getLikedIds()).toSet();
      await _saveCache(ids);
      return ids;
    } catch (_) {
      final cached = await _loadCache();
      if (cached != null) return cached;
      rethrow;
    }
  }

  /// Optimistically toggles like state for [trackOrVideoId] (either a [Track] or a [String] videoId).
  Future<void> toggleLike(dynamic trackOrVideoId) async {
    final videoId = trackOrVideoId is Track ? trackOrVideoId.videoId : trackOrVideoId as String;
    final current = state.valueOrNull ?? <String>{};
    final wasLiked = current.contains(videoId);

    // 1. Optimistic update
    final optimistic = Set<String>.from(current);
    if (wasLiked) {
      optimistic.remove(videoId);
    } else {
      optimistic.add(videoId);
    }
    state = AsyncData(optimistic);

    // 2. Perform API call
    final api = ref.read(userApiProvider);
    try {
      if (wasLiked) {
        await api.unlikeTrack(videoId);
      } else {
        await api.likeTrack(videoId);
      }
    } catch (e, st) {
      // 3. Revert on failure
      state = AsyncData(current);
      state = AsyncError(e, st);
      rethrow;
    }
  }

  bool isLiked(String videoId) {
    return state.valueOrNull?.contains(videoId) ?? false;
  }
}

// ---------------------------------------------------------------------------
// 2. Playlists List
// ---------------------------------------------------------------------------

final playlistsProvider =
    AsyncNotifierProvider<PlaylistsNotifier, List<Playlist>>(PlaylistsNotifier.new);

class PlaylistsNotifier extends AsyncNotifier<List<Playlist>> {
  String get _userId => ref.read(sessionProvider).user?.id ?? 'default';

  Future<void> _saveCache(List<Playlist> list) async {
    await ref.read(offlineCacheServiceProvider).save<Map<String, dynamic>>(
      endpoint: 'playlists',
      userId: _userId,
      data: {'items': list.map((p) => p.toJson()).toList()},
    );
  }

  Future<List<Playlist>?> _loadCache() async {
    final cached = await ref.read(offlineCacheServiceProvider).load(
      endpoint: 'playlists',
      userId: _userId,
    );
    if (cached == null) return null;
    final rawItems = cached.data['items'] as List<dynamic>?;
    if (rawItems == null) return null;
    return rawItems
        .map((e) => Playlist.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  @override
  Future<List<Playlist>> build() async {
    final isSignedIn = ref.watch(isSignedInProvider);
    if (!isSignedIn) return <Playlist>[];

    final isOffline = !ref.read(connectivityProvider).isOnline ||
        ref.read(isOfflineModeProvider) ||
        ref.read(sessionProvider).isOfflineSession;
    if (isOffline) {
      return (await _loadCache()) ?? <Playlist>[];
    }

    final api = ref.read(userApiProvider);
    try {
      final list = await api.listPlaylists();
      await _saveCache(list);
      return list;
    } catch (_) {
      final cached = await _loadCache();
      if (cached != null) return cached;
      rethrow;
    }
  }

  Future<Playlist> createPlaylist(String name, {String? description}) async {
    final isOffline = !ref.read(connectivityProvider).isOnline ||
        ref.read(isOfflineModeProvider) ||
        ref.read(sessionProvider).isOfflineSession;

    Future<Playlist> createLocally() async {
      final now = DateTime.now();
      final localId = 'local_${generateUuidV4()}';
      final pl = Playlist(
        id: localId,
        name: name,
        description: description,
        trackCount: 0,
        durationSeconds: 0,
        coverThumbnails: const [],
        createdAt: now,
        updatedAt: now,
      );
      final current = state.valueOrNull ?? <Playlist>[];
      final next = [pl, ...current];
      state = AsyncData(next);
      await _saveCache(next);

      final detail = PlaylistDetail(
        id: localId,
        name: name,
        description: description,
        trackCount: 0,
        durationSeconds: 0,
        coverThumbnails: const [],
        createdAt: now,
        updatedAt: now,
        tracks: const Page<PlaylistTrackItem>(items: [], nextCursor: null),
      );
      await ref.read(offlineCacheServiceProvider).save<Map<String, dynamic>>(
            endpoint: 'playlist_$localId',
            userId: _userId,
            data: detail.toJson(),
          );

      await ref.read(playlistOutboxProvider).enqueue(
            PlaylistOutboxOp(
              type: 'create',
              playlistId: localId,
              name: name,
              description: description,
            ),
          );
      return pl;
    }

    if (isOffline) {
      return createLocally();
    }

    final api = ref.read(userApiProvider);
    try {
      final pl = await api.createPlaylist(name, description: description);
      final current = state.valueOrNull ?? <Playlist>[];
      final next = [pl, ...current];
      state = AsyncData(next);
      await _saveCache(next);
      return pl;
    } on NetworkError {
      return createLocally();
    }
  }

  Future<void> deletePlaylist(String id) async {
    final current = state.valueOrNull ?? <Playlist>[];
    final optimistic = current.where((p) => p.id != id).toList();
    state = AsyncData(optimistic);
    await _saveCache(optimistic);

    final isOffline = !ref.read(connectivityProvider).isOnline ||
        ref.read(isOfflineModeProvider) ||
        ref.read(sessionProvider).isOfflineSession;
    if (id.startsWith('local_') || isOffline) {
      await ref.read(playlistOutboxProvider).enqueue(
            PlaylistOutboxOp(type: 'delete', playlistId: id),
          );
      return;
    }

    final api = ref.read(userApiProvider);
    try {
      await api.deletePlaylist(id);
    } on NetworkError {
      await ref.read(playlistOutboxProvider).enqueue(
            PlaylistOutboxOp(type: 'delete', playlistId: id),
          );
    } catch (e, st) {
      state = AsyncData(current);
      await _saveCache(current);
      state = AsyncError(e, st);
      rethrow;
    }
  }

  Future<void> renamePlaylist(String id, String name) async {
    await updatePlaylist(id, name: name);
  }

  Future<void> updatePlaylist(String id, {String? name, String? description}) async {
    final current = state.valueOrNull ?? <Playlist>[];
    final optimistic = current.map((p) {
      if (p.id == id) {
        return p.copyWith(name: name, description: description);
      }
      return p;
    }).toList();
    state = AsyncData(optimistic);
    await _saveCache(optimistic);

    final isOffline = !ref.read(connectivityProvider).isOnline ||
        ref.read(isOfflineModeProvider) ||
        ref.read(sessionProvider).isOfflineSession;
    if (id.startsWith('local_') || isOffline) {
      await ref.read(playlistOutboxProvider).enqueue(
            PlaylistOutboxOp(
              type: 'update',
              playlistId: id,
              name: name,
              description: description,
            ),
          );
      return;
    }

    final api = ref.read(userApiProvider);
    try {
      final updated = await api.updatePlaylist(id, name: name, description: description);
      final next = current.map((p) => p.id == id ? updated : p).toList();
      state = AsyncData(next);
      await _saveCache(next);
    } on NetworkError {
      await ref.read(playlistOutboxProvider).enqueue(
            PlaylistOutboxOp(
              type: 'update',
              playlistId: id,
              name: name,
              description: description,
            ),
          );
    } catch (e, st) {
      state = AsyncData(current);
      await _saveCache(current);
      state = AsyncError(e, st);
      rethrow;
    }
  }

  Future<void> refresh() async {
    final isOffline = !ref.read(connectivityProvider).isOnline ||
        ref.read(isOfflineModeProvider) ||
        ref.read(sessionProvider).isOfflineSession;
    if (isOffline) {
      final cached = await _loadCache();
      if (cached != null) {
        state = AsyncData(cached);
        return;
      }
    }

    state = const AsyncLoading();
    state = await AsyncValue.guard(() async {
      final api = ref.read(userApiProvider);
      try {
        final list = await api.listPlaylists();
        await _saveCache(list);
        return list;
      } catch (_) {
        final cached = await _loadCache();
        if (cached != null) return cached;
        rethrow;
      }
    });
  }
}

// ---------------------------------------------------------------------------
// 3. Playlist Detail (Family)
// ---------------------------------------------------------------------------

final playlistDetailProvider = AsyncNotifierProvider.family<
    PlaylistDetailNotifier, PlaylistDetail, String>(PlaylistDetailNotifier.new);

class PlaylistDetailNotifier
    extends FamilyAsyncNotifier<PlaylistDetail, String> {
  String get _userId => ref.read(sessionProvider).user?.id ?? 'default';

  List<String> _computeCovers(List<PlaylistTrackItem> items) {
    return items
        .map((it) => it.track.thumbnail)
        .where((t) => t != null && t.isNotEmpty)
        .cast<String>()
        .take(4)
        .toList();
  }

  Future<void> _saveCache(PlaylistDetail detail) async {
    await ref.read(offlineCacheServiceProvider).save<Map<String, dynamic>>(
      endpoint: 'playlist_$arg',
      userId: _userId,
      data: detail.toJson(),
    );
  }

  Future<PlaylistDetail?> _loadCache() async {
    final cached = await ref.read(offlineCacheServiceProvider).load(
      endpoint: 'playlist_$arg',
      userId: _userId,
    );
    if (cached == null) return null;
    return PlaylistDetail.fromJson(cached.data);
  }

  @override
  Future<PlaylistDetail> build(String arg) async {
    final isOffline = !ref.read(connectivityProvider).isOnline ||
        ref.read(isOfflineModeProvider) ||
        ref.read(sessionProvider).isOfflineSession;
    if (arg.startsWith('local_') || isOffline) {
      final cached = await _loadCache();
      if (cached != null) return _mergeClips(cached);
      if (arg.startsWith('local_')) {
        final now = DateTime.now();
        return PlaylistDetail(
          id: arg,
          name: 'Offline Playlist',
          trackCount: 0,
          durationSeconds: 0,
          coverThumbnails: const [],
          createdAt: now,
          updatedAt: now,
          tracks: const Page<PlaylistTrackItem>(items: [], nextCursor: null),
        );
      }
    }

    final api = ref.read(userApiProvider);
    try {
      final detail = await api.getPlaylist(arg);
      final merged = await _mergeClips(detail);
      await _saveCache(merged);
      return merged;
    } catch (_) {
      final cached = await _loadCache();
      if (cached != null) return _mergeClips(cached);
      rethrow;
    }
  }

  String get _clipsKey => 'playlist_clips_v1_${_userId}_$arg';

  Future<Map<String, ({int? start, int? end, List<TrackCutRange> cuts})>>
      _loadClips() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_clipsKey);
      if (raw == null || raw.isEmpty) return {};
      final decoded = jsonDecode(raw) as Map<String, dynamic>;
      return decoded.map((vid, val) {
        final m = val as Map<String, dynamic>;
        final cuts = (m['cuts'] as List<dynamic>?)
                ?.map((e) => TrackCutRange.fromJson(e as Map<String, dynamic>))
                .toList() ??
            const <TrackCutRange>[];
        return MapEntry(
          vid,
          (start: m['start'] as int?, end: m['end'] as int?, cuts: cuts),
        );
      });
    } catch (_) {
      return {};
    }
  }

  Future<PlaylistDetail> _mergeClips(PlaylistDetail detail) async {
    final clips = await _loadClips();
    if (clips.isEmpty) return detail;
    final items = detail.tracks.items.map((item) {
      final c = clips[item.track.videoId];
      if (c == null) return item;
      return item.copyWith(
        clipStartSeconds: c.start,
        clipEndSeconds: c.end,
        cutRanges: c.cuts,
      );
    }).toList();
    return PlaylistDetail(
      id: detail.id,
      name: detail.name,
      description: detail.description,
      trackCount: detail.trackCount,
      durationSeconds: detail.durationSeconds,
      coverThumbnails: detail.coverThumbnails,
      createdAt: detail.createdAt,
      updatedAt: detail.updatedAt,
      tracks: Page<PlaylistTrackItem>(
        items: items,
        nextCursor: detail.tracks.nextCursor,
      ),
    );
  }

  /// Saves or clears a custom start/end trim and mid-song cut ranges for [videoId] in this playlist only.
  Future<void> setTrackClip(
    String videoId, {
    int? startSeconds,
    int? endSeconds,
    List<TrackCutRange> cutRanges = const [],
  }) async {
    final clear =
        startSeconds == null && endSeconds == null && cutRanges.isEmpty;
    try {
      final prefs = await SharedPreferences.getInstance();
      final clips = await _loadClips();
      if (clear) {
        clips.remove(videoId);
      } else {
        clips[videoId] =
            (start: startSeconds, end: endSeconds, cuts: cutRanges);
      }
      await prefs.setString(
        _clipsKey,
        jsonEncode(
          clips.map(
            (k, v) => MapEntry(k, {
              'start': v.start,
              'end': v.end,
              if (v.cuts.isNotEmpty)
                'cuts': v.cuts.map((c) => c.toJson()).toList(),
            }),
          ),
        ),
      );
    } catch (_) {}

    final current = state.valueOrNull;
    if (current == null) return;
    final updatedItems = current.tracks.items.map((item) {
      if (item.track.videoId != videoId) return item;
      return clear
          ? item.copyWith(clearClip: true)
          : item.copyWith(
              clipStartSeconds: startSeconds,
              clipEndSeconds: endSeconds,
              cutRanges: cutRanges,
            );
    }).toList();

    final updated = PlaylistDetail(
      id: current.id,
      name: current.name,
      description: current.description,
      trackCount: current.trackCount,
      durationSeconds: current.durationSeconds,
      coverThumbnails: current.coverThumbnails,
      createdAt: current.createdAt,
      updatedAt: current.updatedAt,
      tracks: Page<PlaylistTrackItem>(
        items: updatedItems,
        nextCursor: current.tracks.nextCursor,
      ),
    );
    state = AsyncData(updated);
    await _saveCache(updated);
  }

  Future<PlaylistAddResult> addTracks(List<String> videoIds) async {
    final isOffline = !ref.read(connectivityProvider).isOnline ||
        ref.read(isOfflineModeProvider) ||
        ref.read(sessionProvider).isOfflineSession;

    Future<PlaylistAddResult> addLocally() async {
      final current = state.valueOrNull ?? await _loadCache();
      if (current != null) {
        final existingIds =
            current.tracks.items.map((e) => e.track.videoId).toSet();
        final nextItems = List<PlaylistTrackItem>.from(current.tracks.items);
        var addedCount = 0;
        for (final vid in videoIds) {
          if (existingIds.contains(vid)) continue;
          existingIds.add(vid);
          addedCount++;
          nextItems.add(
            PlaylistTrackItem(
              position: nextItems.length + 1,
              addedAt: DateTime.now(),
              track: Track(
                videoId: vid,
                title: 'Queued Track ($vid)',
                artists: const [Artist(name: 'Syncs when online')],
                artist: 'Syncs when online',
                isExplicit: false,
              ),
            ),
          );
        }
        final updated = current.copyWith(
          trackCount: current.trackCount + addedCount,
          tracks: Page(items: nextItems, nextCursor: current.tracks.nextCursor),
        );
        state = AsyncData(updated);
        await _saveCache(updated);
      }

      await ref.read(playlistOutboxProvider).enqueue(
            PlaylistOutboxOp(
              type: 'add_tracks',
              playlistId: arg,
              videoIds: videoIds,
            ),
          );
      return PlaylistAddResult(added: videoIds.length, skipped: const []);
    }

    if (arg.startsWith('local_') || isOffline) {
      return addLocally();
    }

    final api = ref.read(userApiProvider);
    try {
      final res = await api.addTracksToPlaylist(arg, videoIds);
      // Refresh detail and playlist list stats
      final fetched = await api.getPlaylist(arg);
      final covers = _computeCovers(fetched.tracks.items);
      final updated = covers.isNotEmpty
          ? fetched.copyWith(coverThumbnails: covers)
          : fetched;
      state = AsyncData(updated);
      await _saveCache(updated);
      ref.read(playlistsProvider.notifier).refresh();
      return res;
    } on NetworkError {
      return addLocally();
    }
  }

  Future<void> removeTrack(String videoId) async {
    final current = state.valueOrNull;
    if (current == null) return;

    // Optimistic removal
    final optimisticTracks = current.tracks.items
        .where((t) => t.track.videoId != videoId)
        .toList();
    // Renumber positions
    final renumbered = <PlaylistTrackItem>[];
    for (var i = 0; i < optimisticTracks.length; i++) {
      final t = optimisticTracks[i];
      renumbered.add(PlaylistTrackItem(
        position: i + 1,
        addedAt: t.addedAt,
        track: t.track,
      ));
    }

    final optimistic = current.copyWith(
      trackCount: current.trackCount > 0 ? current.trackCount - 1 : 0,
      coverThumbnails: _computeCovers(renumbered),
      tracks: Page(items: renumbered, nextCursor: current.tracks.nextCursor),
    );
    state = AsyncData(optimistic);

    final api = ref.read(userApiProvider);
    try {
      await api.removeTrackFromPlaylist(arg, videoId);
      await _saveCache(optimistic);
      ref.read(playlistsProvider.notifier).refresh();
    } catch (e, st) {
      state = AsyncData(current);
      state = AsyncError(e, st);
      rethrow;
    }
  }

  Future<void> reorder(List<String> orderedVideoIds) async {
    final current = state.valueOrNull;
    if (current == null) return;

    final byId = {for (final t in current.tracks.items) t.track.videoId: t};
    final reordered = <PlaylistTrackItem>[];
    for (var i = 0; i < orderedVideoIds.length; i++) {
      final item = byId[orderedVideoIds[i]];
      if (item != null) {
        reordered.add(PlaylistTrackItem(
          position: i + 1,
          addedAt: item.addedAt,
          track: item.track,
        ));
      }
    }

    final optimistic = current.copyWith(
      coverThumbnails: _computeCovers(reordered),
      tracks: Page(items: reordered, nextCursor: current.tracks.nextCursor),
    );
    state = AsyncData(optimistic);

    final api = ref.read(userApiProvider);
    try {
      await api.reorderPlaylist(arg, orderedVideoIds);
      await _saveCache(optimistic);
      ref.read(playlistsProvider.notifier).refresh();
    } catch (e, st) {
      state = AsyncData(current);
      state = AsyncError(e, st);
      rethrow;
    }
  }

  Future<void> loadMore() async {
    final current = state.valueOrNull;
    if (current == null || !current.tracks.hasMore) return;

    final api = ref.read(userApiProvider);
    final nextPage = await api.getPlaylist(arg, cursor: current.tracks.nextCursor);
    final updated = current.copyWith(
      tracks: Page(
        items: [...current.tracks.items, ...nextPage.tracks.items],
        nextCursor: nextPage.tracks.nextCursor,
      ),
    );
    state = AsyncData(updated);
    await _saveCache(updated);
  }
}

// ---------------------------------------------------------------------------
// 4. Recently Played Tracks
// ---------------------------------------------------------------------------

final recentProvider =
    AsyncNotifierProvider<RecentNotifier, List<Track>>(RecentNotifier.new);

class RecentNotifier extends AsyncNotifier<List<Track>> {
  String get _userId => ref.read(sessionProvider).user?.id ?? 'default';

  Future<void> _saveCache(List<Track> list) async {
    await ref.read(offlineCacheServiceProvider).save<Map<String, dynamic>>(
      endpoint: 'recent',
      userId: _userId,
      data: {'items': list.map((t) => t.toJson()).toList()},
    );
  }

  Future<List<Track>?> _loadCache() async {
    final cached = await ref.read(offlineCacheServiceProvider).load(
      endpoint: 'recent',
      userId: _userId,
    );
    if (cached == null) return null;
    final raw = cached.data['items'] as List<dynamic>?;
    return raw?.map((e) => Track.fromJson(e as Map<String, dynamic>)).toList();
  }

  @override
  Future<List<Track>> build() async {
    final isSignedIn = ref.watch(isSignedInProvider);
    if (!isSignedIn) return <Track>[];

    final isOffline = !ref.read(connectivityProvider).isOnline ||
        ref.read(isOfflineModeProvider) ||
        ref.read(sessionProvider).isOfflineSession;
    if (isOffline) {
      return (await _loadCache()) ?? <Track>[];
    }

    final api = ref.read(userApiProvider);
    try {
      final list = await api.getRecent();
      await _saveCache(list);
      return list;
    } catch (_) {
      return (await _loadCache()) ?? <Track>[];
    }
  }

  Future<void> refresh() async {
    final api = ref.read(userApiProvider);
    final data = await api.getRecent();
    await _saveCache(data);
    state = AsyncData(data);
  }
}

// ---------------------------------------------------------------------------
// 5. History (Paginated)
// ---------------------------------------------------------------------------

final historyProvider =
    AsyncNotifierProvider<HistoryNotifier, Page<HistoryItem>>(HistoryNotifier.new);

class HistoryNotifier extends AsyncNotifier<Page<HistoryItem>> {
  String get _userId => ref.read(sessionProvider).user?.id ?? 'default';

  Future<void> _saveCache(List<HistoryItem> items) async {
    await ref.read(offlineCacheServiceProvider).save<Map<String, dynamic>>(
      endpoint: 'history',
      userId: _userId,
      data: {'items': items.map((it) => it.toJson()).toList()},
    );
  }

  Future<Page<HistoryItem>?> _loadCache() async {
    final cached = await ref.read(offlineCacheServiceProvider).load(
      endpoint: 'history',
      userId: _userId,
    );
    if (cached == null) return null;
    final raw = cached.data['items'] as List<dynamic>?;
    if (raw == null) return null;
    return Page(
      items: raw
          .map((e) => HistoryItem.fromJson(e as Map<String, dynamic>))
          .toList(),
    );
  }

  @override
  Future<Page<HistoryItem>> build() async {
    final isSignedIn = ref.watch(isSignedInProvider);
    if (!isSignedIn) return const Page(items: []);

    final isOffline = !ref.read(connectivityProvider).isOnline ||
        ref.read(isOfflineModeProvider) ||
        ref.read(sessionProvider).isOfflineSession;
    if (isOffline) {
      return (await _loadCache()) ?? const Page(items: []);
    }

    final api = ref.read(userApiProvider);
    try {
      final page = await api.getHistory();
      await _saveCache(page.items);
      return page;
    } catch (_) {
      final cached = await _loadCache();
      if (cached != null) return cached;
      rethrow;
    }
  }

  Future<void> loadMore() async {
    final current = state.valueOrNull;
    if (current == null || !current.hasMore) return;

    final api = ref.read(userApiProvider);
    final next = await api.getHistory(cursor: current.nextCursor);
    final combined = [...current.items, ...next.items];
    await _saveCache(combined);
    state = AsyncData(Page(
      items: combined,
      nextCursor: next.nextCursor,
    ));
  }

  Future<void> deleteItem(int id) async {
    final current = state.valueOrNull;
    if (current == null) return;

    final optimistic = current.items.where((it) => it.id != id).toList();
    state = AsyncData(Page(items: optimistic, nextCursor: current.nextCursor));

    final api = ref.read(userApiProvider);
    try {
      await api.deleteHistoryItem(id);
      ref.read(recentProvider.notifier).refresh();
    } catch (e, st) {
      state = AsyncData(current);
      state = AsyncError(e, st);
      rethrow;
    }
  }

  Future<void> clearHistory() async {
    final current = state.valueOrNull;
    state = const AsyncData(Page(items: []));

    final api = ref.read(userApiProvider);
    try {
      await api.clearHistory();
      ref.read(recentProvider.notifier).refresh();
    } catch (e, st) {
      if (current != null) state = AsyncData(current);
      state = AsyncError(e, st);
      rethrow;
    }
  }

  Future<void> refresh() async {
    final api = ref.read(userApiProvider);
    state = AsyncData(await api.getHistory());
  }
}

// ---------------------------------------------------------------------------
// 6. Liked Songs (Page)
// ---------------------------------------------------------------------------

final likedSongsProvider =
    AsyncNotifierProvider<LikedSongsNotifier, Page<LikedItem>>(LikedSongsNotifier.new);

class LikedSongsNotifier extends AsyncNotifier<Page<LikedItem>> {
  String get _userId => ref.read(sessionProvider).user?.id ?? 'default';

  Future<void> _saveCache(List<LikedItem> items) async {
    await ref.read(offlineCacheServiceProvider).save<Map<String, dynamic>>(
      endpoint: 'liked_songs',
      userId: _userId,
      data: {'items': items.map((it) => it.toJson()).toList()},
    );
  }

  Future<Page<LikedItem>?> _loadCache() async {
    final cached = await ref.read(offlineCacheServiceProvider).load(
      endpoint: 'liked_songs',
      userId: _userId,
    );
    if (cached == null) return null;
    final raw = cached.data['items'] as List<dynamic>?;
    if (raw == null) return null;
    return Page(
      items: raw
          .map((e) => LikedItem.fromJson(e as Map<String, dynamic>))
          .toList(),
    );
  }

  @override
  Future<Page<LikedItem>> build() async {
    final isSignedIn = ref.watch(isSignedInProvider);
    if (!isSignedIn) return const Page(items: []);

    final isOffline = !ref.read(connectivityProvider).isOnline ||
        ref.read(isOfflineModeProvider) ||
        ref.read(sessionProvider).isOfflineSession;
    if (isOffline) {
      return (await _loadCache()) ?? const Page(items: []);
    }

    final api = ref.read(userApiProvider);
    try {
      final page = await api.getLikes();
      await _saveCache(page.items);
      return page;
    } catch (_) {
      final cached = await _loadCache();
      if (cached != null) return cached;
      rethrow;
    }
  }

  Future<void> loadMore() async {
    final current = state.valueOrNull;
    if (current == null || !current.hasMore) return;

    final api = ref.read(userApiProvider);
    final next = await api.getLikes(cursor: current.nextCursor);
    final combined = [...current.items, ...next.items];
    await _saveCache(combined);
    state = AsyncData(Page(
      items: combined,
      nextCursor: next.nextCursor,
    ));
  }

  Future<void> refresh() async {
    final api = ref.read(userApiProvider);
    final page = await api.getLikes();
    await _saveCache(page.items);
    state = AsyncData(page);
  }
}
