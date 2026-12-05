import 'package:flutter/material.dart';

import '../../theme/tokens.dart';

/// Branded startup / loading splash.
///
/// The logo is rendered at [logoSize] (96dp) — 60% smaller than the 240dp
/// launcher icon the Android 12 splash used before — and mirrors the native
/// splash icon so the hand-off into Flutter is seamless.
class StartupSplash extends StatelessWidget {
  const StartupSplash({super.key, this.action});

  /// Optional control shown below the spinner (for example "Continue Offline").
  final Widget? action;

  static const double logoSize = 96;
  static const double spinnerSize = 20;

  @override
  Widget build(BuildContext context) {
    const tokens = MelodiaTokens.dark;

    return Semantics(
      label: 'Melodia is loading',
      child: ColoredBox(
        color: tokens.background,
        child: Center(
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: MelodiaTokens.spacingXl,
            ),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              mainAxisSize: MainAxisSize.min,
              children: [
                ClipOval(
                  child: Image.asset(
                    'assets/brand/icon.png',
                    width: logoSize,
                    height: logoSize,
                    cacheWidth: 288,
                    cacheHeight: 288,
                    filterQuality: FilterQuality.high,
                  ),
                ),
                const SizedBox(height: MelodiaTokens.spacingXl),
                SizedBox(
                  width: spinnerSize,
                  height: spinnerSize,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    valueColor: AlwaysStoppedAnimation<Color>(tokens.accent),
                  ),
                ),
                if (action != null) ...[
                  const SizedBox(height: MelodiaTokens.spacingLg),
                  action!,
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
