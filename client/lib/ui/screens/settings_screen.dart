import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../data/user_data_providers.dart';
import '../../downloads/download_repository.dart';
import '../../downloads/offline_mode.dart';
import '../../player/autoplay_controller.dart';
import '../../player/prefetch_coordinator.dart';
import '../../theme/theme_controller.dart';
import '../../theme/tokens.dart';
import '../widgets/account_settings_section.dart';
import '../widgets/music_preferences_section.dart';

class SettingsScreen extends ConsumerStatefulWidget {
  const SettingsScreen({super.key});

  @override
  ConsumerState<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends ConsumerState<SettingsScreen> {
  Future<void> _showClearHistoryDialog(BuildContext context, WidgetRef ref) async {
    final tokens = Theme.of(context).extension<MelodiaTokens>()!;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogCtx) => AlertDialog(
        backgroundColor: tokens.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(MelodiaTokens.radiusSheet),
        ),
        title: Text(
          'Clear Listening History?',
          style: MelodiaTokens.title3.copyWith(color: tokens.text),
        ),
        content: Text(
          'This will clear your listening history across all devices.',
          style: MelodiaTokens.body.copyWith(color: tokens.textSecondary),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogCtx).pop(false),
            child: Text(
              'Cancel',
              style: MelodiaTokens.subhead.copyWith(color: tokens.textSecondary),
            ),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: tokens.destructive,
            ),
            onPressed: () => Navigator.of(dialogCtx).pop(true),
            child: Text(
              'Clear History',
              style: MelodiaTokens.subhead.copyWith(color: tokens.text),
            ),
          ),
        ],
      ),
    );

    if (confirmed == true) {
      await ref.read(historyProvider.notifier).clearHistory();
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Listening history cleared',
              style: MelodiaTokens.footnote.copyWith(color: tokens.text),
            ),
            backgroundColor: tokens.surface2,
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = Theme.of(context).extension<MelodiaTokens>()!;
    final themeAsync = ref.watch(themeControllerProvider);
    final currentTheme = themeAsync.valueOrNull ?? ThemeMode.system;

    return Scaffold(
      backgroundColor: tokens.background,
      appBar: AppBar(
        backgroundColor: tokens.background,
        surfaceTintColor: tokens.transparent,
        elevation: 0,
        leading: IconButton(
          icon: Icon(
            Icons.arrow_back_ios_new_rounded,
            color: tokens.accent,
          ),
          onPressed: () {
            if (context.canPop()) {
              context.pop();
            } else {
              context.go('/listen-now');
            }
          },
        ),
        title: Text(
          'Settings',
          style: MelodiaTokens.title2.copyWith(color: tokens.text),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.symmetric(
          horizontal: MelodiaTokens.spacingLg,
          vertical: MelodiaTokens.spacingMd,
        ),
        children: [
          // 0. ACCOUNT
          _buildSectionHeader(tokens, 'ACCOUNT'),
          const AccountSettingsSection(),
          const SizedBox(height: MelodiaTokens.spacingXl),

          // 0b. MUSIC PREFERENCES
          _buildSectionHeader(tokens, 'MUSIC PREFERENCES'),
          const MusicPreferencesSection(),
          const SizedBox(height: MelodiaTokens.spacingXl),

          // 1. APPEARANCE
          _buildSectionHeader(tokens, 'APPEARANCE'),
          Container(
            padding: const EdgeInsets.all(MelodiaTokens.spacingMd),
            decoration: BoxDecoration(
              color: tokens.surface,
              borderRadius: BorderRadius.circular(MelodiaTokens.radiusCard),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Theme',
                  style: MelodiaTokens.headline.copyWith(color: tokens.text),
                ),
                const SizedBox(height: MelodiaTokens.spacingMd),
                SizedBox(
                  width: double.infinity,
                  child: SegmentedButton<ThemeMode>(
                    style: SegmentedButton.styleFrom(
                      side: BorderSide.none,
                      backgroundColor: tokens.surface2,
                      selectedBackgroundColor: tokens.accent.withValues(alpha: 0.16),
                      selectedForegroundColor: tokens.accent,
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                    ),
                    segments: const [
                      ButtonSegment(
                        value: ThemeMode.system,
                        label: Text(
                          'System',
                          maxLines: 1,
                          softWrap: false,
                          overflow: TextOverflow.ellipsis,
                        ),
                        icon: Icon(Icons.brightness_auto_rounded),
                      ),
                      ButtonSegment(
                        value: ThemeMode.light,
                        label: Text(
                          'Light',
                          maxLines: 1,
                          softWrap: false,
                          overflow: TextOverflow.ellipsis,
                        ),
                        icon: Icon(Icons.light_mode_rounded),
                      ),
                      ButtonSegment(
                        value: ThemeMode.dark,
                        label: Text(
                          'Dark',
                          maxLines: 1,
                          softWrap: false,
                          overflow: TextOverflow.ellipsis,
                        ),
                        icon: Icon(Icons.dark_mode_rounded),
                      ),
                    ],
                    selected: {currentTheme},
                    onSelectionChanged: (selected) {
                      ref
                          .read(themeControllerProvider.notifier)
                          .setTheme(selected.first);
                    },
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: MelodiaTokens.spacingXl),

          // 2. PLAYBACK
          _buildSectionHeader(tokens, 'PLAYBACK'),
          Material(
            color: tokens.surface,
            borderRadius: BorderRadius.circular(MelodiaTokens.radiusCard),
            clipBehavior: Clip.antiAlias,
            child: Column(
              children: [
                SwitchListTile.adaptive(
                  secondary: Icon(Icons.autorenew_rounded, color: tokens.accent),
                  title: Text(
                    'Autoplay Similar Songs',
                    style: MelodiaTokens.headline.copyWith(color: tokens.text),
                  ),
                  subtitle: Text(
                    'Keep playing similar music when your queue ends',
                    style: MelodiaTokens.footnote.copyWith(color: tokens.textSecondary),
                  ),
                  value: ref.watch(autoplayEnabledProvider),
                  activeTrackColor: tokens.accent,
                  onChanged: (val) {
                    ref.read(autoplayEnabledProvider.notifier).setAutoplay(val);
                  },
                ),
                Divider(color: tokens.separator, height: 0.5, indent: 16),
                Padding(
                  padding: const EdgeInsets.all(MelodiaTokens.spacingMd),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Icon(Icons.bolt_rounded, color: tokens.accent),
                          const SizedBox(width: MelodiaTokens.spacingSm),
                          Text(
                            'Smart Prefetch',
                            style: MelodiaTokens.headline.copyWith(color: tokens.text),
                          ),
                        ],
                      ),
                      const SizedBox(height: MelodiaTokens.spacingXs),
                      Text(
                        'Pre-warm upcoming search, queue, and album tracks for instant playback',
                        style: MelodiaTokens.footnote.copyWith(color: tokens.textSecondary),
                      ),
                      const SizedBox(height: MelodiaTokens.spacingSm),
                      SizedBox(
                        width: double.infinity,
                        child: SegmentedButton<SmartPrefetchMode>(
                          style: SegmentedButton.styleFrom(
                            side: BorderSide.none,
                            backgroundColor: tokens.surface2,
                            selectedBackgroundColor: tokens.accent.withValues(alpha: 0.16),
                            selectedForegroundColor: tokens.accent,
                            padding: const EdgeInsets.symmetric(horizontal: 6),
                          ),
                          segments: const [
                            ButtonSegment(
                              value: SmartPrefetchMode.off,
                              label: Text('Off'),
                            ),
                            ButtonSegment(
                              value: SmartPrefetchMode.light,
                              label: Text('Light'),
                            ),
                            ButtonSegment(
                              value: SmartPrefetchMode.full,
                              label: Text('Full'),
                            ),
                          ],
                          selected: {ref.watch(smartPrefetchModeProvider)},
                          onSelectionChanged: (selected) {
                            ref
                                .read(smartPrefetchModeProvider.notifier)
                                .setMode(selected.first);
                          },
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: MelodiaTokens.spacingXl),

          // 3. LIBRARY
          _buildSectionHeader(tokens, 'LIBRARY'),
          Material(
            color: tokens.surface,
            borderRadius: BorderRadius.circular(MelodiaTokens.radiusCard),
            clipBehavior: Clip.antiAlias,
            child: Column(
              children: [
                ListTile(
                  leading: Icon(
                    Icons.history_rounded,
                    color: tokens.accent,
                  ),
                  title: Text(
                    'Recently Played',
                    style: MelodiaTokens.headline.copyWith(color: tokens.text),
                  ),
                  trailing: Icon(
                    Icons.chevron_right_rounded,
                    color: tokens.textTertiary,
                  ),
                  onTap: () => context.push('/history'),
                ),
                Divider(
                  color: tokens.separator,
                  height: 0.5,
                  indent: 52,
                ),
                ListTile(
                  leading: Icon(
                    Icons.delete_outline_rounded,
                    color: tokens.destructive,
                  ),
                  title: Text(
                    'Clear Listening History',
                    style: MelodiaTokens.headline.copyWith(
                      color: tokens.destructive,
                    ),
                  ),
                  onTap: () => _showClearHistoryDialog(context, ref),
                ),
              ],
            ),
          ),
          const SizedBox(height: MelodiaTokens.spacingXl),

          // 3. DOWNLOADS
          _buildSectionHeader(tokens, 'DOWNLOADS'),
          Material(
            color: tokens.surface,
            borderRadius: BorderRadius.circular(MelodiaTokens.radiusCard),
            clipBehavior: Clip.antiAlias,
            child: Column(
              children: [
                SwitchListTile(
                  secondary: Icon(
                    Icons.cloud_off_rounded,
                    color: ref.watch(isOfflineModeProvider)
                        ? tokens.accent
                        : tokens.textSecondary,
                  ),
                  title: Text(
                    'Offline Mode',
                    style: MelodiaTokens.headline.copyWith(color: tokens.text),
                  ),
                  subtitle: Text(
                    'Only play downloaded and cached music',
                    style: MelodiaTokens.caption.copyWith(color: tokens.textSecondary),
                  ),
                  value: ref.watch(isOfflineModeProvider),
                  activeTrackColor: tokens.accent,
                  onChanged: (_) {
                    ref.read(offlineModeProvider.notifier).toggleManualOffline();
                  },
                ),
                Divider(color: tokens.separator, height: 0.5, indent: 52),
                SwitchListTile(
                  secondary: Icon(
                    Icons.wifi_rounded,
                    color: tokens.textSecondary,
                  ),
                  title: Text(
                    'Download over Wi-Fi only',
                    style: MelodiaTokens.headline.copyWith(color: tokens.text),
                  ),
                  value: ref.watch(wifiOnlyProvider),
                  activeTrackColor: tokens.accent,
                  onChanged: (val) {
                    ref.read(wifiOnlyProvider.notifier).set(val);
                    ref.read(downloadManagerProvider).setWifiOnly(val);
                  },
                ),
              ],
            ),
          ),
          const SizedBox(height: 120), // Mini player inset
        ],
      ),
    );
  }

  Widget _buildSectionHeader(MelodiaTokens tokens, String title) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        MelodiaTokens.spacingSm,
        0,
        MelodiaTokens.spacingSm,
        MelodiaTokens.spacingSm,
      ),
      child: Text(
        title,
        style: MelodiaTokens.caption.copyWith(
          color: tokens.textTertiary,
          fontWeight: FontWeight.w600,
          letterSpacing: 1.0,
        ),
      ),
    );
  }
}
