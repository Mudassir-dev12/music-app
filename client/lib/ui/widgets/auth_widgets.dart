import 'package:flutter/material.dart';
import '../../core/brand.dart';
import '../../session/oauth_broker.dart';
import '../../theme/tokens.dart';
import '../widgets/server_url_dialog.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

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
              isError ? Icons.info_outline_rounded : Icons.notifications_none_rounded,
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

/// Renders "Continue with Google" / "Continue with Spotify" buttons when enabled.
class OAuthButtonsSection extends StatelessWidget {
  const OAuthButtonsSection({
    super.key,
    required this.providers,
    required this.busyProvider,
    required this.disabled,
    required this.onPressed,
  });

  final List<OAuthProviderKind> providers;
  final OAuthProviderKind? busyProvider;
  final bool disabled;
  final void Function(OAuthProviderKind provider) onPressed;

  @override
  Widget build(BuildContext context) {
    if (providers.isEmpty) return const SizedBox.shrink();
    final tokens = Theme.of(context).extension<MelodiaTokens>()!;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(child: Divider(color: tokens.separator)),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: MelodiaTokens.spacingMd),
              child: Text(
                'or',
                style: MelodiaTokens.footnote.copyWith(color: tokens.textSecondary),
              ),
            ),
            Expanded(child: Divider(color: tokens.separator)),
          ],
        ),
        const SizedBox(height: MelodiaTokens.spacingMd),
        for (var i = 0; i < providers.length; i++) ...[
          if (i > 0) const SizedBox(height: MelodiaTokens.spacingSm + 2),
          _OAuthProviderButton(
            provider: providers[i],
            isLoading: busyProvider == providers[i],
            disabled: disabled,
            onPressed: () => onPressed(providers[i]),
          ),
        ],
      ],
    );
  }
}

class _OAuthProviderButton extends StatelessWidget {
  const _OAuthProviderButton({
    required this.provider,
    required this.isLoading,
    required this.disabled,
    required this.onPressed,
  });

  final OAuthProviderKind provider;
  final bool isLoading;
  final bool disabled;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final tokens = Theme.of(context).extension<MelodiaTokens>()!;
    final label = 'Continue with ${provider.label}';

    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 48),
      child: OutlinedButton(
        onPressed: disabled ? null : onPressed,
        style: OutlinedButton.styleFrom(
          backgroundColor: tokens.surface,
          foregroundColor: tokens.text,
          side: BorderSide(color: tokens.separator),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(MelodiaTokens.radiusCard),
          ),
        ),
        child: isLoading
            ? SizedBox(
                width: 20,
                height: 20,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: tokens.accent,
                ),
              )
            : Row(
                mainAxisAlignment: MainAxisAlignment.center,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    provider == OAuthProviderKind.google
                        ? Icons.g_mobiledata_rounded
                        : Icons.graphic_eq_rounded,
                    size: 22,
                    color: provider == OAuthProviderKind.spotify
                        ? const Color(0xFF1DB954)
                        : tokens.text,
                  ),
                  const SizedBox(width: MelodiaTokens.spacingSm),
                  Flexible(
                    child: Text(
                      label,
                      overflow: TextOverflow.ellipsis,
                      style: MelodiaTokens.body.copyWith(
                        fontWeight: FontWeight.w600,
                        color: tokens.text,
                      ),
                    ),
                  ),
                ],
              ),
      ),
    );
  }
}
