import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/brand.dart';
import '../../theme/tokens.dart';
import '../widgets/server_url_dialog.dart';

/// Shared responsive container for Sign In and Sign Up screens.
class AuthScaffold extends ConsumerWidget {
  const AuthScaffold({
    super.key,
    required this.title,
    required this.subtitle,
    required this.child,
  });

  final String title;
  final String subtitle;
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tokens = Theme.of(context).extension<MelodiaTokens>()!;

    return Scaffold(
      backgroundColor: tokens.background,
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(
              horizontal: MelodiaTokens.spacingLg,
              vertical: MelodiaTokens.spacingXl,
            ),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Center(
                    child: Container(
                      width: 60,
                      height: 60,
                      decoration: BoxDecoration(
                        color: tokens.accent.withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(16),
                      ),
                      child: Icon(
                        Icons.music_note_rounded,
                        size: 32,
                        color: tokens.accent,
                      ),
                    ),
                  ),
                  const SizedBox(height: MelodiaTokens.spacingMd),
                  Text(
                    AppBrand.displayName,
                    textAlign: TextAlign.center,
                    style: MelodiaTokens.title2.copyWith(
                      color: tokens.text,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    AppBrand.tagline,
                    textAlign: TextAlign.center,
                    style: MelodiaTokens.footnote.copyWith(
                      color: tokens.textSecondary,
                    ),
                  ),
                  const SizedBox(height: MelodiaTokens.spacingXl),
                  Text(
                    title,
                    style: MelodiaTokens.title3.copyWith(
                      color: tokens.text,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    subtitle,
                    style: MelodiaTokens.subhead.copyWith(
                      color: tokens.textSecondary,
                    ),
                  ),
                  const SizedBox(height: MelodiaTokens.spacingLg),
                  child,
                  const SizedBox(height: MelodiaTokens.spacingLg),
                  Center(
                    child: TextButton(
                      onPressed: () => showServerUrlDialog(context, ref),
                      child: Text(
                        'Change Server URL',
                        style: MelodiaTokens.footnote.copyWith(
                          color: tokens.textSecondary,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Blame-free inline banner for auth notices or errors.
class AuthMessageBanner extends StatelessWidget {
  const AuthMessageBanner({
    super.key,
    required this.message,
    this.isError = true,
  });

  final String message;
  final bool isError;

  @override
  Widget build(BuildContext context) {
    final tokens = Theme.of(context).extension<MelodiaTokens>()!;
    final color = isError ? tokens.accent : tokens.text;
    final bg = isError
        ? tokens.accent.withValues(alpha: 0.12)
        : tokens.surface;

    return Semantics(
      liveRegion: true,
      child: Container(
        padding: const EdgeInsets.symmetric(
          horizontal: MelodiaTokens.spacingMd,
          vertical: MelodiaTokens.spacingSm + 2,
        ),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(MelodiaTokens.radiusCard),
          border: Border.all(
            color: isError
                ? tokens.accent.withValues(alpha: 0.35)
                : tokens.separator,
          ),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(
              isError
                  ? Icons.info_outline_rounded
                  : Icons.notifications_none_rounded,
              size: 18,
              color: color,
            ),
            const SizedBox(width: MelodiaTokens.spacingSm),
            Expanded(
              child: Text(
                message,
                style: MelodiaTokens.footnote.copyWith(color: tokens.text),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
