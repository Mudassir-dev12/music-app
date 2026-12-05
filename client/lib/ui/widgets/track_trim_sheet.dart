import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../api/models.dart';
import '../../player/player_controller.dart';
import '../../theme/tokens.dart';

/// Bottom sheet allowing the user to play/preview a song, mark mid-song
/// segments to cut/skip, and optionally trim start/end within a playlist.
class TrackTrimSheet extends ConsumerStatefulWidget {
  const TrackTrimSheet({
    super.key,
    required this.item,
    required this.onSave,
  });

  final PlaylistTrackItem item;
  final Future<void> Function(
    int? startSeconds,
    int? endSeconds,
    List<TrackCutRange> cutRanges,
  ) onSave;

  @override
  ConsumerState<TrackTrimSheet> createState() => _TrackTrimSheetState();
}

class _TrackTrimSheetState extends ConsumerState<TrackTrimSheet> {
  late final int _maxSeconds;
  late RangeValues _keepRange;
  late RangeValues _cutDraft;
  late List<TrackCutRange> _cuts;
  int? _markedCutStart;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final rawDur = widget.item.track.durationSeconds ?? 240;
    _maxSeconds = rawDur < 10 ? 240 : rawDur;
    final start = (widget.item.clipStartSeconds ?? 0)
        .clamp(0, _maxSeconds - 1)
        .toDouble();
    final end = (widget.item.clipEndSeconds ?? _maxSeconds)
        .clamp(start.toInt() + 1, _maxSeconds)
        .toDouble();
    _keepRange = RangeValues(start, end);
    _cutDraft = RangeValues(
      (_maxSeconds * 0.25).floorToDouble(),
      (_maxSeconds * 0.45).ceilToDouble().clamp(1, _maxSeconds.toDouble()),
    );
    _cuts = List<TrackCutRange>.from(widget.item.cutRanges);
  }

  String _fmt(int seconds) {
    final m = seconds ~/ 60;
    final s = (seconds % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  void _addCut(int start, int end) {
    if (end <= start) return;
    setState(() {
      _cuts.add(TrackCutRange(startSeconds: start, endSeconds: end));
      _cuts.sort((a, b) => a.startSeconds.compareTo(b.startSeconds));
      _markedCutStart = null;
    });
  }

  Future<void> _save({bool reset = false}) async {
    setState(() => _saving = true);
    try {
      if (reset) {
        await widget.onSave(null, null, const []);
      } else {
        final start = _keepRange.start.round();
        final end = _keepRange.end.round();
        final isFull = start <= 0 && end >= _maxSeconds;
        await widget.onSave(
          isFull ? null : start,
          isFull ? null : end,
          _cuts,
        );
      }
      if (mounted) Navigator.pop(context);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = Theme.of(context).extension<MelodiaTokens>()!;
    final playerState = ref.watch(playerControllerProvider);
    final controller = ref.read(playerControllerProvider.notifier);
    final isThisPlaying =
        playerState.queue.currentTrack?.videoId == widget.item.track.videoId;
    final currentSec = isThisPlaying
        ? playerState.position.inSeconds.clamp(0, _maxSeconds)
        : 0;

    final startSec = _keepRange.start.round();
    final endSec = _keepRange.end.round();
    final cutStartSec = _cutDraft.start.round();
    final cutEndSec = _cutDraft.end.round();

    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(
          MelodiaTokens.spacingXl,
          MelodiaTokens.spacingLg,
          MelodiaTokens.spacingXl,
          MelodiaTokens.spacingXl,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Customize Song in Playlist',
              style: MelodiaTokens.title3.copyWith(
                color: tokens.text,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              '${widget.item.track.title} • ${widget.item.track.artist}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: MelodiaTokens.footnote.copyWith(
                color: tokens.textSecondary,
              ),
            ),
            const SizedBox(height: MelodiaTokens.spacingMd),

            // Live preview player bar
            Container(
              padding: const EdgeInsets.symmetric(
                horizontal: MelodiaTokens.spacingMd,
                vertical: MelodiaTokens.spacingSm,
              ),
              decoration: BoxDecoration(
                color: tokens.surface2,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Column(
                children: [
                  Row(
                    children: [
                      IconButton(
                        icon: Icon(
                          isThisPlaying && playerState.isPlaying
                              ? Icons.pause_circle_filled_rounded
                              : Icons.play_circle_filled_rounded,
                          color: tokens.accent,
                          size: 36,
                        ),
                        onPressed: () {
                          if (isThisPlaying) {
                            controller.togglePlayPause();
                          } else {
                            controller.playTrack(widget.item.track);
                          }
                        },
                      ),
                      Expanded(
                        child: Slider(
                          value: currentSec.toDouble(),
                          min: 0,
                          max: _maxSeconds.toDouble(),
                          activeColor: tokens.accent,
                          onChanged: isThisPlaying
                              ? (v) => controller
                                  .seekTo(Duration(seconds: v.round()))
                              : null,
                        ),
                      ),
                      Text(
                        _fmt(currentSec),
                        style: MelodiaTokens.caption.copyWith(
                          color: tokens.textSecondary,
                        ),
                      ),
                    ],
                  ),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          icon: const Icon(Icons.flag_rounded, size: 16),
                          label: Text(
                            _markedCutStart == null
                                ? 'Mark Cut Start'
                                : 'Start: ${_fmt(_markedCutStart!)}',
                          ),
                          onPressed: () {
                            setState(() => _markedCutStart = currentSec);
                          },
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: OutlinedButton.icon(
                          icon: const Icon(Icons.content_cut_rounded, size: 16),
                          label: const Text('Mark Cut End'),
                          onPressed: _markedCutStart != null &&
                                  currentSec > _markedCutStart!
                              ? () => _addCut(_markedCutStart!, currentSec)
                              : null,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),

            const SizedBox(height: MelodiaTokens.spacingLg),
            Text(
              'Cut Mid-Song Segment (${_fmt(cutStartSec)} – ${_fmt(cutEndSec)})',
              style: MelodiaTokens.subhead.copyWith(
                color: tokens.text,
                fontWeight: FontWeight.w600,
              ),
            ),
            Row(
              children: [
                Expanded(
                  child: RangeSlider(
                    values: _cutDraft,
                    min: 0,
                    max: _maxSeconds.toDouble(),
                    divisions: _maxSeconds,
                    activeColor: tokens.destructive,
                    inactiveColor: tokens.surface2,
                    labels: RangeLabels(_fmt(cutStartSec), _fmt(cutEndSec)),
                    onChanged: _saving
                        ? null
                        : (values) {
                            if (values.end - values.start < 1) return;
                            setState(() => _cutDraft = values);
                          },
                  ),
                ),
                TextButton(
                  onPressed: _saving
                      ? null
                      : () => _addCut(cutStartSec, cutEndSec),
                  child: Text(
                    '+ Add Cut',
                    style: MelodiaTokens.subhead.copyWith(
                      color: tokens.accent,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),

            if (_cuts.isNotEmpty) ...[
              const SizedBox(height: MelodiaTokens.spacingSm),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: _cuts.asMap().entries.map((entry) {
                  final idx = entry.key;
                  final c = entry.value;
                  return InputChip(
                    label: Text(
                      'Skip ${_fmt(c.startSeconds)}–${_fmt(c.endSeconds)}',
                      style: MelodiaTokens.caption.copyWith(color: tokens.text),
                    ),
                    backgroundColor: tokens.surface2,
                    deleteIconColor: tokens.destructive,
                    onDeleted: _saving
                        ? null
                        : () => setState(() => _cuts.removeAt(idx)),
                  );
                }).toList(),
              ),
            ],

            const SizedBox(height: MelodiaTokens.spacingLg),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  'Play Start: ${_fmt(startSec)}',
                  style: MelodiaTokens.footnote.copyWith(
                    color: tokens.textSecondary,
                  ),
                ),
                Text(
                  'Play End: ${_fmt(endSec)}',
                  style: MelodiaTokens.footnote.copyWith(
                    color: tokens.textSecondary,
                  ),
                ),
              ],
            ),
            RangeSlider(
              values: _keepRange,
              min: 0,
              max: _maxSeconds.toDouble(),
              divisions: _maxSeconds,
              activeColor: tokens.accent,
              inactiveColor: tokens.surface2,
              labels: RangeLabels(_fmt(startSec), _fmt(endSec)),
              onChanged: _saving
                  ? null
                  : (values) {
                      if (values.end - values.start < 1) return;
                      setState(() => _keepRange = values);
                    },
            ),
            const SizedBox(height: MelodiaTokens.spacingMd),
            Row(
              children: [
                TextButton(
                  onPressed: _saving ? null : () => _save(reset: true),
                  child: Text(
                    'Reset',
                    style: MelodiaTokens.body.copyWith(
                      color: tokens.textSecondary,
                    ),
                  ),
                ),
                const Spacer(),
                FilledButton(
                  style: FilledButton.styleFrom(
                    backgroundColor: tokens.accent,
                    foregroundColor: Theme.of(context).colorScheme.onPrimary,
                  ),
                  onPressed: _saving ? null : () => _save(),
                  child: Text(_saving ? 'Saving...' : 'Save to Playlist'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
