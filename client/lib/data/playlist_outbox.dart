/// Offline outbox for playlist creation and mutations, synced when online.
library;

import 'dart:convert';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../api/errors.dart';
import '../api/user_api.dart';
import '../core/connectivity/connectivity_controller.dart';
import '../downloads/offline_cache.dart';
import '../downloads/offline_mode.dart';
import '../session/session_controller.dart';
import 'user_data_providers.dart';

class PlaylistOutboxOp {
  const PlaylistOutboxOp({
    required this.type,
    required this.playlistId,
    this.name,
    this.description,
    this.videoIds = const [],
  });

  final String type; // 'create' | 'add_tracks' | 'update' | 'delete'
  final String playlistId;
  final String? name;
  final String? description;
  final List<String> videoIds;

  Map<String, dynamic> toJson() => {
        'type': type,
        'playlist_id': playlistId,
        if (name != null) 'name': name,
        if (description != null) 'description': description,
        if (videoIds.isNotEmpty) 'video_ids': videoIds,
      };

  factory PlaylistOutboxOp.fromJson(Map<String, dynamic> json) =>
      PlaylistOutboxOp(
        type: json['type'] as String,
        playlistId: json['playlist_id'] as String,
        name: json['name'] as String?,
        description: json['description'] as String?,
        videoIds: (json['video_ids'] as List<dynamic>?)
                ?.map((e) => e.toString())
                .toList() ??
            const [],
      );
}

final playlistOutboxProvider = Provider<PlaylistOutbox>((ref) {
  final outbox = PlaylistOutbox(ref);
  outbox.init();
  return outbox;
});

class PlaylistOutbox {
  PlaylistOutbox(this.ref);

  final Ref ref;
  Future<void>? _flushFuture;

  String _storageKey(String userId) => 'playlist_outbox_v1_$userId';

  void init() {
    ref.listen<ConnectivityState>(connectivityProvider, (prev, next) {
      if (next.isOnline && (prev == null || !prev.isOnline)) {
        flush();
      }
    });
    ref.listen<SessionState>(sessionProvider, (prev, next) {
      if (next.isSignedIn && !next.isOfflineSession) {
        flush();
      }
    });
    flush();
  }

  Future<List<PlaylistOutboxOp>> _loadOps(
    SharedPreferences prefs,
    String userId,
  ) async {
    final raw = prefs.getString(_storageKey(userId));
    if (raw == null || raw.isEmpty) return [];
    try {
      final list = jsonDecode(raw) as List<dynamic>;
      return list
          .map((e) => PlaylistOutboxOp.fromJson(e as Map<String, dynamic>))
          .toList();
    } catch (_) {
      return [];
    }
  }

  Future<void> _saveOps(
    SharedPreferences prefs,
    String userId,
    List<PlaylistOutboxOp> ops,
  ) async {
    await prefs.setString(
      _storageKey(userId),
      jsonEncode(ops.map((o) => o.toJson()).toList()),
    );
  }

  Future<void> enqueue(PlaylistOutboxOp op) async {
    final userId = ref.read(sessionProvider).user?.id;
    if (userId == null) return;
    final prefs = await SharedPreferences.getInstance();
    final ops = await _loadOps(prefs, userId);

    if (op.type == 'delete' && op.playlistId.startsWith('local_')) {
      ops.removeWhere((existing) => existing.playlistId == op.playlistId);
      await _saveOps(prefs, userId, ops);
      return;
    }

    ops.add(op);
    await _saveOps(prefs, userId, ops);
    await flush();
  }

  Future<void> flush() {
    if (_flushFuture != null) return _flushFuture!;
    final future = _doFlush();
    _flushFuture = future;
    return future.whenComplete(() {
      if (identical(_flushFuture, future)) {
        _flushFuture = null;
      }
    });
  }

  Future<void> _doFlush() async {
    await Future<void>.value();
    final session = ref.read(sessionProvider);
    if (!session.isSignedIn || session.isOfflineSession) return;
    if (!ref.read(connectivityProvider).isOnline ||
        ref.read(isOfflineModeProvider)) {
      return;
    }
    final userId = session.user?.id;
    if (userId == null) return;

    try {
      final prefs = await SharedPreferences.getInstance();
      var ops = await _loadOps(prefs, userId);
      if (ops.isEmpty) return;

      final api = ref.read(userApiProvider);
      final cache = ref.read(offlineCacheServiceProvider);
      final idMap = <String, String>{};
      final remaining = <PlaylistOutboxOp>[];
      var syncedAny = false;

      for (var i = 0; i < ops.length; i++) {
        final op = ops[i];
        final targetId = idMap[op.playlistId] ?? op.playlistId;

        try {
          switch (op.type) {
            case 'create':
              final created = await api.createPlaylist(
                op.name ?? 'New Playlist',
                description: op.description,
              );
              idMap[op.playlistId] = created.id;
              // Migrate cached detail if present
              final localDetail = await cache.load(
                endpoint: 'playlist_${op.playlistId}',
                userId: userId,
              );
              if (localDetail != null) {
                final migrated = Map<String, dynamic>.from(localDetail.data)
                  ..['id'] = created.id;
                await cache.save<Map<String, dynamic>>(
                  endpoint: 'playlist_${created.id}',
                  userId: userId,
                  data: migrated,
                );
              }
              syncedAny = true;
              break;
            case 'add_tracks':
              if (op.videoIds.isNotEmpty) {
                await api.addTracksToPlaylist(targetId, op.videoIds);
                syncedAny = true;
              }
              break;
            case 'update':
              await api.updatePlaylist(
                targetId,
                name: op.name,
                description: op.description,
              );
              syncedAny = true;
              break;
            case 'delete':
              await api.deletePlaylist(targetId);
              syncedAny = true;
              break;
          }
        } on NetworkError {
          // Stop on network loss and preserve remaining ops (mapped with idMap)
          for (var j = i; j < ops.length; j++) {
            final rem = ops[j];
            remaining.add(
              PlaylistOutboxOp(
                type: rem.type,
                playlistId: idMap[rem.playlistId] ?? rem.playlistId,
                name: rem.name,
                description: rem.description,
                videoIds: rem.videoIds,
              ),
            );
          }
          break;
        } catch (_) {
          // Drop permanently invalid ops (e.g. 404 deleted playlist) so queue doesn't wedge
        }
      }

      await _saveOps(prefs, userId, remaining);
      if (syncedAny) {
        ref.invalidate(playlistsProvider);
        for (final serverId in idMap.values) {
          ref.invalidate(playlistDetailProvider(serverId));
        }
      }
    } catch (_) {
      // Avoid unhandled errors on background flushes
    }
  }
}
