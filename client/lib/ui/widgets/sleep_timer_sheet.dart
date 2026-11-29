import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../player/sleep_timer.dart';
import '../../theme/tokens.dart';

class SleepTimerSheet extends ConsumerStatefulWidget {
  const SleepTimerSheet({super.key});

  static Future<void> show(BuildContext context) {
    return showModalBottomSheet<void>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      builder: (_) => const SleepTimerSheet(),
    );
  }

  @override
  ConsumerState<SleepTimerSheet> createState() => _SleepTimerSheetState();
}

class _SleepTimerSheetState extends ConsumerState<SleepTimerSheet> {
  final TextEditingController _customController = TextEditingController();
  String? _customError;

  @override
  void dispose() {
    _customController.dispose();
    super.dispose();
  }

  void _applyCustomMinutes() {
    final val = int.tryParse(_customController.text.trim());
    if (val == null || val < 1 || val > 240) {
      setState(() {
        _customError = 'Enter 1 to 240 minutes';
      });
      return;
    }
    ref.read(sleepTimerProvider.notifier).start(Duration(minutes: val));
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final tokens = Theme.of(context).extension<MelodiaTokens>()!;
    final timerState = ref.watch(sleepTimerProvider);
    final notifier = ref.read(sleepTimerProvider.notifier);

    final bottomInset = MediaQuery.of(context).viewInsets.bottom;

    return Material(
      color: tokens.surface,
      borderRadius: const BorderRadius.vertical(
        top: Radius.circular(MelodiaTokens.radiusSheet),
      ),
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          MelodiaTokens.spacingLg,
          MelodiaTokens.spacingMd,
          MelodiaTokens.spacingLg,
          MelodiaTokens.spacingLg + bottomInset,
        ),
        child: SafeArea(
        top: false,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 36,
                  height: 4,
                  margin: const EdgeInsets.only(bottom: MelodiaTokens.spacingMd),
                  decoration: BoxDecoration(
                    color: tokens.separator,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              Row(
                children: [
                  Icon(Icons.bedtime_rounded, color: tokens.accent, size: 22),
                  const SizedBox(width: MelodiaTokens.spacingSm),
                  Text(
                    'Sleep timer',
                    style: MelodiaTokens.title3.copyWith(color: tokens.text),
                  ),
                  const Spacer(),
                  if (timerState.isActive)
                    Text(
                      timerState.formattedRemaining,
                      style: MelodiaTokens.subhead.copyWith(
                        color: tokens.accent,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                ],
              ),
              const SizedBox(height: MelodiaTokens.spacingMd),
              _buildOptionTile(
                tokens: tokens,
                title: 'Off',
                selected: !timerState.isActive,
                onTap: () {
                  notifier.cancel();
                  Navigator.of(context).pop();
                },
              ),
              for (final mins in const [15, 30, 45, 60])
                _buildOptionTile(
                  tokens: tokens,
                  title: '$mins minutes',
                  selected: false,
                  onTap: () {
                    notifier.start(Duration(minutes: mins));
                    Navigator.of(context).pop();
                  },
                ),
              _buildOptionTile(
                tokens: tokens,
                title: 'End of song',
                selected: timerState.isEndOfSong,
                onTap: () {
                  notifier.startEndOfSong();
                  Navigator.of(context).pop();
                },
              ),
              const SizedBox(height: MelodiaTokens.spacingSm),
              Divider(height: 1, thickness: 0.5, color: tokens.separator),
              const SizedBox(height: MelodiaTokens.spacingMd),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _customController,
                      keyboardType: TextInputType.number,
                      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                      style: MelodiaTokens.body.copyWith(color: tokens.text),
                      decoration: InputDecoration(
                        labelText: 'Custom (1–240 min)',
                        labelStyle: MelodiaTokens.footnote
                            .copyWith(color: tokens.textSecondary),
                        errorText: _customError,
                        isDense: true,
                        enabledBorder: OutlineInputBorder(
                          borderRadius:
                              BorderRadius.circular(MelodiaTokens.radiusCard),
                          borderSide: BorderSide(color: tokens.separator),
                        ),
                        focusedBorder: OutlineInputBorder(
                          borderRadius:
                              BorderRadius.circular(MelodiaTokens.radiusCard),
                          borderSide: BorderSide(color: tokens.accent),
                        ),
                      ),
                      onSubmitted: (_) => _applyCustomMinutes(),
                    ),
                  ),
                  const SizedBox(width: MelodiaTokens.spacingSm),
                  FilledButton(
                    style: FilledButton.styleFrom(backgroundColor: tokens.accent),
                    onPressed: _applyCustomMinutes,
                    child: Text(
                      'Set',
                      style: MelodiaTokens.subhead.copyWith(
                        color: Theme.of(context).colorScheme.onPrimary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
      ),
    );
  }

  Widget _buildOptionTile({
    required MelodiaTokens tokens,
    required String title,
    required bool selected,
    required VoidCallback onTap,
  }) {
    return ListTile(
      contentPadding: EdgeInsets.zero,
      title: Text(
        title,
        style: MelodiaTokens.body.copyWith(
          color: selected ? tokens.accent : tokens.text,
          fontWeight: selected ? FontWeight.w600 : FontWeight.normal,
        ),
      ),
      trailing: selected
          ? Icon(Icons.check_rounded, color: tokens.accent, size: 20)
          : null,
      onTap: onTap,
    );
  }
}
