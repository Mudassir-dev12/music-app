import 'dart:async';
import 'dart:convert';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../api/models.dart';
import 'player_state.dart';
import 'queue.dart';

final persistenceServiceProvider = Provider<PersistenceService>((ref) {
  return PersistenceService();
});

class PersistenceService {
  static const int maxStoredQueueItems = 500;
  static const String _kQueueKey = 'player_queue';
  static const String _kCurrentIndexKey = 'player_current_index';
  static const String _kShuffleKey = 'player_shuffle';
  static const String _kRepeatKey = 'player_repeat';
  static const String _kVolumeKey = 'player_volume';
  static const String _kPositionMsKey = 'player_position_ms';
  static const String _kRecentlyPlayedKey = 'recently_played_tracks';

  Timer? _debounceTimer;

  void saveStateDebounced(PlayerStateData state) {
    _debounceTimer?.cancel();
    _debounceTimer = Timer(const Duration(seconds: 1), () {
      saveState(state);
    });
  }

  Future<void> saveState(PlayerStateData state) async {
    _debounceTimer?.cancel();
    final prefs = await SharedPreferences.getInstance();
    var tracks = state.queue.queue;
    var index = state.queue.currentIndex;

    if (tracks.length > maxStoredQueueItems) {
      // Keep window centered around currentIndex up to maxStoredQueueItems
      final safeIdx = index.clamp(0, tracks.length - 1);
      const half = maxStoredQueueItems ~/ 2;
      final start = (safeIdx - half).clamp(0, tracks.length - maxStoredQueueItems);
      tracks = tracks.sublist(start, start + maxStoredQueueItems);
      index = (safeIdx - start).clamp(0, tracks.length - 1);
    }

    final queueJson = jsonEncode(
      tracks.map((t) => t.toJson()).toList(),
    );
    await prefs.setString(_kQueueKey, queueJson);
    await prefs.setInt(_kCurrentIndexKey, index);
    await prefs.setBool(_kShuffleKey, state.queue.shuffle);
    await prefs.setString(_kRepeatKey, state.queue.repeat.name);
    await prefs.setDouble(_kVolumeKey, state.volume);
    await prefs.setInt(_kPositionMsKey, state.position.inMilliseconds);
  }

  Future<void> clearSession() async {
    _debounceTimer?.cancel();
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_kQueueKey);
    await prefs.remove(_kCurrentIndexKey);
    await prefs.remove(_kShuffleKey);
    await prefs.remove(_kRepeatKey);
    await prefs.remove(_kVolumeKey);
    await prefs.remove(_kPositionMsKey);
  }

  Future<({QueueState queue, Duration position, double volume})?> restoreState() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final queueStr = prefs.getString(_kQueueKey);
      if (queueStr == null || queueStr.isEmpty) return null;

      final list = jsonDecode(queueStr) as List<dynamic>;
      var tracks = <Track>[];
      for (final item in list) {
        try {
          if (item is Map<String, dynamic>) {
            final parsed = Track.fromJson(item);
            if (parsed.videoId.isNotEmpty) {
              tracks.add(parsed);
            }
          }
        } catch (_) {
          // Skip unavailable/corrupted track entry silently
        }
      }
      if (tracks.isEmpty) return null;
      if (tracks.length > maxStoredQueueItems) {
        tracks = tracks.sublist(0, maxStoredQueueItems);
      }

      final rawIndex = prefs.getInt(_kCurrentIndexKey) ?? 0;
      final index = rawIndex.clamp(0, tracks.length - 1);
      final shuffle = prefs.getBool(_kShuffleKey) ?? false;
      final repeatName = prefs.getString(_kRepeatKey) ?? 'off';
      final volume = (prefs.getDouble(_kVolumeKey) ?? 1.0).clamp(0.0, 1.0);
      final positionMs = (prefs.getInt(_kPositionMsKey) ?? 0).clamp(0, 86400000);

      final repeat = RepeatMode.values.firstWhere(
        (r) => r.name == repeatName,
        orElse: () => RepeatMode.off,
      );

      final queueState = QueueState(
        queue: tracks,
        currentIndex: index,
        playNextQueue: const [],
        history: const [],
        shuffle: shuffle,
        repeat: repeat,
        originalOrder: tracks,
      );

      return (
        queue: queueState,
        position: Duration(milliseconds: positionMs),
        volume: volume,
      );
    } catch (_) {
      return null;
    }
  }

  Future<void> addToRecentlyPlayed(Track track) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final currentList = await getRecentlyPlayed();
      final updated = [
        track,
        ...currentList.where((t) => t.videoId != track.videoId),
      ];
      final trimmed = updated.take(20).toList();
      final json = jsonEncode(trimmed.map((t) => t.toJson()).toList());
      await prefs.setString(_kRecentlyPlayedKey, json);
    } catch (_) {}
  }

  Future<List<Track>> getRecentlyPlayed() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final jsonStr = prefs.getString(_kRecentlyPlayedKey);
      if (jsonStr == null) return const [];
      final list = jsonDecode(jsonStr) as List<dynamic>;
      return list.map((e) => Track.fromJson(e as Map<String, dynamic>)).toList();
    } catch (_) {
      return const [];
    }
  }
}

