import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:melodia/api/models.dart';
import 'package:melodia/player/persistence.dart';
import 'package:melodia/player/player_state.dart';
import 'package:melodia/player/queue.dart';
import 'package:shared_preferences/shared_preferences.dart';

Track _makeTrack(String id) => Track(
      videoId: id,
      title: 'Track $id',
      artists: const [Artist(name: 'Artist')],
      artist: 'Artist',
      isExplicit: false,
    );

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('PersistenceService session restore', () {
    test('round-trips queue, index, position, shuffle, repeat, and volume', () async {
      final service = PersistenceService();
      final tracks = [_makeTrack('a'), _makeTrack('b'), _makeTrack('c')];
      final state = PlayerStateData(
        status: PlayerStatus.playing,
        position: const Duration(seconds: 42),
        volume: 0.65,
        queue: QueueState(
          queue: tracks,
          currentIndex: 1,
          playNextQueue: const [],
          history: const [],
          shuffle: true,
          repeat: RepeatMode.all,
          originalOrder: tracks,
        ),
      );

      await service.saveState(state);
      final restored = await service.restoreState();

      expect(restored, isNotNull);
      expect(restored!.queue.queue.map((t) => t.videoId).toList(), equals(['a', 'b', 'c']));
      expect(restored.queue.currentIndex, equals(1));
      expect(restored.position, equals(const Duration(seconds: 42)));
      expect(restored.queue.shuffle, isTrue);
      expect(restored.queue.repeat, equals(RepeatMode.all));
      expect(restored.volume, closeTo(0.65, 0.001));
    });

    test('caps stored queue at 500 items while keeping currentIndex valid', () async {
      final service = PersistenceService();
      final tracks = List.generate(650, (i) => _makeTrack('v$i'));
      final state = PlayerStateData(
        status: PlayerStatus.paused,
        position: const Duration(seconds: 10),
        volume: 1.0,
        queue: QueueState(
          queue: tracks,
          currentIndex: 550,
          playNextQueue: const [],
          history: const [],
          shuffle: false,
          repeat: RepeatMode.off,
          originalOrder: tracks,
        ),
      );

      await service.saveState(state);
      final restored = await service.restoreState();

      expect(restored, isNotNull);
      expect(restored!.queue.queue.length, equals(PersistenceService.maxStoredQueueItems));
      expect(restored.queue.currentTrack?.videoId, equals('v550'));
    });

    test('ignores corrupted JSON safely and returns null', () async {
      SharedPreferences.setMockInitialValues({
        'player_queue': '{not valid json[[',
        'player_current_index': 0,
      });

      final service = PersistenceService();
      final restored = await service.restoreState();
      expect(restored, isNull);
    });

    test('skips corrupted individual track entries silently', () async {
      SharedPreferences.setMockInitialValues({
        'player_queue': jsonEncode([
          {'bad': 'entry'},
          _makeTrack('ok1').toJson(),
        ]),
        'player_current_index': 1,
      });

      final service = PersistenceService();
      final restored = await service.restoreState();
      expect(restored, isNotNull);
      expect(restored!.queue.queue.length, equals(1));
      expect(restored.queue.queue.first.videoId, equals('ok1'));
      expect(restored.queue.currentIndex, equals(0));
    });

    test('clearSession removes all stored session keys', () async {
      final service = PersistenceService();
      final tracks = [_makeTrack('a')];
      await service.saveState(PlayerStateData(
        queue: QueueState(
          queue: tracks,
          currentIndex: 0,
          playNextQueue: const [],
          history: const [],
          shuffle: false,
          repeat: RepeatMode.off,
          originalOrder: tracks,
        ),
      ));

      expect(await service.restoreState(), isNotNull);
      await service.clearSession();
      expect(await service.restoreState(), isNull);
    });
  });
}
