import 'package:flutter/material.dart';

import '../../api/models.dart';
import '../../theme/tokens.dart';

/// Bottom sheet allowing the user to trim/cut a song's start and end times
/// for playback within a specific custom playlist.
class TrackTrimSheet extends StatefulWidget {
  const TrackTrimSheet({
    super.key,
    required this.item,
    required this.onSave,
  });

  final PlaylistTrackItem item;
  final Future<void> Function(int? startSeconds, int? endSeconds) onSave;

  @override
  State<TrackTrimSheet> createState() => _TrackTrimSheetState();
}

class _TrackTrimSheetState extends State<TrackTrimSheet> {
  late final int _maxSeconds;
  late RangeValues _range;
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
    _range = RangeValues(start, end);
  }

  String _fmt(int seconds) {
    final m = seconds ~/ 60;
    final s = (seconds % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  Future<void> _save({bool reset = false}) async {
    setState(() => _saving = true);
    try {
      if (reset) {
        await widget.onSave(null, null);
      } else {
        final start = _range.start.round();
        final end = _range.end.round();
        final isFull = start <= 0 && end >= _maxSeconds;
        await widget.onSave(
          isFull ? null : start,
          isFull ? null : end,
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
    final startSec = _range.start.round();
    final endSec = _range.end.round();

    return SafeArea(
      child: Padding(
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
            const SizedBox(height: MelodiaTokens.spacingXl),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  'Start: ${_fmt(startSec)}',
                  style: MelodiaTokens.subhead.copyWith(
                    color: tokens.text,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                Text(
                  'End: ${_fmt(endSec)}',
                  style: MelodiaTokens.subhead.copyWith(
                    color: tokens.text,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
            const SizedBox(height: MelodiaTokens.spacingSm),
            RangeSlider(
              values: _range,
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
                      setState(() => _range = values);
                    },
            ),
            const SizedBox(height: MelodiaTokens.spacingLg),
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
