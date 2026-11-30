import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../api/preferences_api.dart';
import '../../data/preferences_providers.dart';
import '../../session/session_controller.dart';
import '../../theme/tokens.dart';

class MusicPreferencesSection extends ConsumerStatefulWidget {
  const MusicPreferencesSection({super.key});

  @override
  ConsumerState<MusicPreferencesSection> createState() =>
      _MusicPreferencesSectionState();
}

class _MusicPreferencesSectionState
    extends ConsumerState<MusicPreferencesSection> {
  bool _busy = false;

  void _showSnack(String message) {
    final tokens = Theme.of(context).extension<MelodiaTokens>()!;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          message,
          style: MelodiaTokens.footnote.copyWith(color: tokens.text),
        ),
        backgroundColor: tokens.surface2,
      ),
    );
  }

  Future<void> _editListDialog({
    required String title,
    required List<String> current,
    required List<String> suggestions,
    required Future<void> Function(List<String> updated) onSave,
  }) async {
    final tokens = Theme.of(context).extension<MelodiaTokens>()!;
    final selected = Set<String>.from(current);
    final customCtrl = TextEditingController();
    final allOptions = <String>{...current, ...suggestions}.toList();

    final saved = await showDialog<bool>(
      context: context,
      builder: (dialogCtx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          backgroundColor: tokens.surface,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(MelodiaTokens.radiusSheet),
          ),
          title: Text(
            title,
            style: MelodiaTokens.title3.copyWith(color: tokens.text),
          ),
          content: SizedBox(
            width: 360,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: customCtrl,
                          decoration: const InputDecoration(
                            hintText: 'Add custom item...',
                          ),
                        ),
                      ),
                      IconButton(
                        tooltip: 'Add',
                        icon: Icon(Icons.add_circle_outline, color: tokens.accent),
                        onPressed: () {
                          final v = customCtrl.text.trim();
                          if (v.isEmpty) return;
                          setDialogState(() {
                            if (!allOptions.contains(v)) allOptions.insert(0, v);
                            selected.add(v);
                            customCtrl.clear();
                          });
                        },
                      ),
                    ],
                  ),
                  const SizedBox(height: MelodiaTokens.spacingMd),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: allOptions.map((item) {
                      final isOn = selected.contains(item);
                      return FilterChip(
                        label: Text(item),
                        selected: isOn,
                        selectedColor: tokens.accent.withValues(alpha: 0.18),
                        checkmarkColor: tokens.accent,
                        onSelected: (val) {
                          setDialogState(() {
                            if (val) {
                              selected.add(item);
                            } else {
                              selected.remove(item);
                            }
                          });
                        },
                      );
                    }).toList(),
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogCtx).pop(false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(dialogCtx).pop(true),
              child: const Text('Save'),
            ),
          ],
        ),
      ),
    );

    customCtrl.dispose();
    if (saved == true) {
      await onSave(selected.toList());
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = Theme.of(context).extension<MelodiaTokens>()!;
    final session = ref.watch(sessionProvider);
    if (!session.isSignedIn || session.user?.id == 'offline_user') {
      return const SizedBox.shrink();
    }

    final prefsAsync = ref.watch(musicPreferencesProvider);
    final prefs = prefsAsync.valueOrNull ?? const MusicPreferences();

    return Container(
      padding: const EdgeInsets.all(MelodiaTokens.spacingMd),
      decoration: BoxDecoration(
        color: tokens.surface,
        borderRadius: BorderRadius.circular(MelodiaTokens.radiusCard),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _PrefRow(
            title: 'Favourite Artists',
            values: prefs.favouriteArtists,
            onEdit: _busy
                ? null
                : () => _editListDialog(
                      title: 'Favourite Artists',
                      current: prefs.favouriteArtists,
                      suggestions: const [
                        'Atif Aslam',
                        'Arijit Singh',
                        'The Weeknd',
                        'Talha Anjum',
                        'Hasan Raheem',
                        'Young Stunners',
                        'Rahat Fateh Ali Khan',
                        'Kaifi Khalil',
                        'Shae Gill',
                        'Diljit Dosanjh',
                        'Taylor Swift',
                        'Ed Sheeran',
                      ],
                      onSave: (list) async {
                        await ref
                            .read(musicPreferencesProvider.notifier)
                            .savePreferences(
                              prefs.copyWith(favouriteArtists: list),
                            );
                        if (mounted) _showSnack('Favourite artists updated');
                      },
                    ),
          ),
          Divider(color: tokens.separator, height: 20),
          _PrefRow(
            title: 'Favourite Genres',
            values: prefs.preferredGenres,
            onEdit: _busy
                ? null
                : () => _editListDialog(
                      title: 'Favourite Genres',
                      current: prefs.preferredGenres,
                      suggestions: const [
                        'Pakistani Pop',
                        'Coke Studio',
                        'Sufi',
                        'Qawwali',
                        'Pakistani Hip-Hop',
                        'Punjabi Music',
                        'Bollywood',
                        'Pop',
                        'Hip-Hop',
                        'R&B',
                        'Rock',
                        'Lo-fi',
                      ],
                      onSave: (list) async {
                        await ref
                            .read(musicPreferencesProvider.notifier)
                            .savePreferences(
                              prefs.copyWith(preferredGenres: list),
                            );
                        if (mounted) _showSnack('Favourite genres updated');
                      },
                    ),
          ),
          Divider(color: tokens.separator, height: 20),
          _PrefRow(
            title: 'Listening Moods',
            values: prefs.preferredMoods,
            onEdit: _busy
                ? null
                : () => _editListDialog(
                      title: 'Listening Moods',
                      current: prefs.preferredMoods,
                      suggestions: const [
                        'Chill & Relaxing',
                        'Romantic',
                        'Sad & Emotional',
                        'Energetic',
                        'Party & Dance',
                        'Motivational',
                        'Focus & Study',
                        'Late Night',
                        'Workout',
                        'Spiritual & Peaceful',
                        'Travel & Road Trips',
                      ],
                      onSave: (list) async {
                        await ref
                            .read(musicPreferencesProvider.notifier)
                            .savePreferences(
                              prefs.copyWith(preferredMoods: list),
                            );
                        if (mounted) _showSnack('Listening moods updated');
                      },
                    ),
          ),
          Divider(color: tokens.separator, height: 20),
          _PrefRow(
            title: 'Preferred Languages',
            values: prefs.preferredLanguages,
            onEdit: _busy
                ? null
                : () => _editListDialog(
                      title: 'Preferred Languages',
                      current: prefs.preferredLanguages,
                      suggestions: const [
                        'Urdu',
                        'Hindi',
                        'Punjabi',
                        'English',
                        'Pashto',
                        'Sindhi',
                        'Arabic',
                        'Bengali',
                        'Other',
                      ],
                      onSave: (list) async {
                        await ref
                            .read(musicPreferencesProvider.notifier)
                            .savePreferences(
                              prefs.copyWith(preferredLanguages: list),
                            );
                        if (mounted) _showSnack('Preferred languages updated');
                      },
                    ),
          ),
          const SizedBox(height: MelodiaTokens.spacingMd),
          Divider(color: tokens.separator, height: 1),
          const SizedBox(height: MelodiaTokens.spacingMd),
          Wrap(
            spacing: MelodiaTokens.spacingSm,
            runSpacing: MelodiaTokens.spacingSm,
            children: [
              OutlinedButton.icon(
                icon: const Icon(Icons.refresh_rounded, size: 18),
                label: const Text('Refresh Personalized Recommendations'),
                onPressed: _busy
                    ? null
                    : () async {
                        setState(() => _busy = true);
                        try {
                          await ref
                              .read(musicPreferencesProvider.notifier)
                              .refreshRecommendations();
                          if (mounted) {
                            _showSnack('Recommendations refreshed');
                          }
                        } finally {
                          if (mounted) setState(() => _busy = false);
                        }
                      },
              ),
              TextButton.icon(
                icon: const Icon(Icons.tune_rounded, size: 18),
                label: const Text('Restart Music Taste Onboarding'),
                onPressed: _busy
                    ? null
                    : () async {
                        setState(() => _busy = true);
                        try {
                          await ref
                              .read(musicPreferencesProvider.notifier)
                              .resetOnboarding();
                          if (context.mounted) {
                            context.go('/onboarding');
                          }
                        } finally {
                          if (mounted) setState(() => _busy = false);
                        }
                      },
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _PrefRow extends StatelessWidget {
  const _PrefRow({
    required this.title,
    required this.values,
    required this.onEdit,
  });

  final String title;
  final List<String> values;
  final VoidCallback? onEdit;

  @override
  Widget build(BuildContext context) {
    final tokens = Theme.of(context).extension<MelodiaTokens>()!;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: MelodiaTokens.subhead.copyWith(
                  color: tokens.text,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                values.isEmpty ? 'None selected' : values.join(' • '),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: MelodiaTokens.footnote.copyWith(
                  color: tokens.textSecondary,
                ),
              ),
            ],
          ),
        ),
        TextButton(
          onPressed: onEdit,
          child: const Text('Edit'),
        ),
      ],
    );
  }
}
