import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../api/auth_api.dart';
import '../../api/errors.dart';
import '../../api/models.dart';
import '../../core/brand.dart';
import '../../session/oauth_broker.dart';
import '../../session/session_controller.dart';
import '../../theme/tokens.dart';

/// Provider for the signed-in user's linked identities (`GET /me/identities`).
final identitiesProvider = FutureProvider.autoDispose<IdentitiesResponse>((ref) async {
  final session = ref.watch(sessionProvider);
  if (!session.isSignedIn || session.user?.id == 'offline_user') {
    return const IdentitiesResponse(hasPassword: false, identities: []);
  }
  return ref.read(authApiProvider).getIdentities();
});

class AccountSettingsSection extends ConsumerStatefulWidget {
  const AccountSettingsSection({super.key});

  @override
  ConsumerState<AccountSettingsSection> createState() =>
      _AccountSettingsSectionState();
}

class _AccountSettingsSectionState
    extends ConsumerState<AccountSettingsSection> {
  bool _editingName = false;
  bool _savingName = false;
  String? _nameError;
  final _nameCtrl = TextEditingController();

  OAuthProviderKind? _busyProvider;
  bool _signingOut = false;

  @override
  void dispose() {
    _nameCtrl.dispose();
    super.dispose();
  }

  String _initials(UserOut user) {
    final source = (user.displayName?.trim().isNotEmpty ?? false)
        ? user.displayName!.trim()
        : user.email;
    final parts = source.split(RegExp(r'\s+')).where((p) => p.isNotEmpty).toList();
    if (parts.length >= 2) {
      return '${parts[0][0]}${parts[1][0]}'.toUpperCase();
    }
    return source.substring(0, source.length >= 2 ? 2 : 1).toUpperCase();
  }

  Future<void> _saveDisplayName() async {
    final trimmed = _nameCtrl.text.trim();
    if (trimmed.isEmpty) {
      setState(() => _nameError = 'Display name cannot be empty.');
      return;
    }
    if (trimmed.length > 60) {
      setState(() => _nameError = 'Display name must be 60 characters or fewer.');
      return;
    }
    setState(() {
      _savingName = true;
      _nameError = null;
    });
    try {
      await ref.read(sessionProvider.notifier).updateDisplayName(trimmed);
      if (mounted) {
        setState(() => _editingName = false);
        _showSnack('Display name updated');
      }
    } on ApiError catch (e) {
      if (mounted) setState(() => _nameError = e.message);
    } catch (_) {
      if (mounted) setState(() => _nameError = 'Could not update display name.');
    } finally {
      if (mounted) setState(() => _savingName = false);
    }
  }

  Future<void> _handleLink(OAuthProviderKind provider) async {
    setState(() => _busyProvider = provider);
    try {
      final res = await ref.read(sessionProvider.notifier).linkOAuth(provider);
      if (res != null && mounted) {
        ref.invalidate(identitiesProvider);
        _showSnack('${provider.label} linked');
      }
    } on ApiError catch (e) {
      if (mounted) _showSnack(e.message);
    } catch (_) {
      if (mounted) _showSnack('Could not link ${provider.label}.');
    } finally {
      if (mounted) setState(() => _busyProvider = null);
    }
  }

  Future<void> _handleUnlink(OAuthProviderKind provider) async {
    setState(() => _busyProvider = provider);
    try {
      await ref.read(sessionProvider.notifier).unlinkOAuth(provider.id);
      if (mounted) {
        ref.invalidate(identitiesProvider);
        _showSnack('${provider.label} unlinked');
      }
    } on ApiError catch (e) {
      if (mounted) _showSnack(e.message);
    } catch (_) {
      if (mounted) _showSnack('Could not unlink ${provider.label}.');
    } finally {
      if (mounted) setState(() => _busyProvider = null);
    }
  }

  Future<void> _showChangePasswordDialog(int minLength) async {
    final tokens = Theme.of(context).extension<MelodiaTokens>()!;
    final formKey = GlobalKey<FormState>();
    final currentCtrl = TextEditingController();
    final newCtrl = TextEditingController();
    final confirmCtrl = TextEditingController();
    String? dialogError;
    bool saving = false;

    await showDialog<void>(
      context: context,
      builder: (dialogCtx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          backgroundColor: tokens.surface,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(MelodiaTokens.radiusSheet),
          ),
          title: Text(
            'Change Password',
            style: MelodiaTokens.title3.copyWith(color: tokens.text),
          ),
          content: SingleChildScrollView(
            child: Form(
              key: formKey,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (dialogError != null) ...[
                    Text(
                      dialogError!,
                      style: MelodiaTokens.footnote.copyWith(color: tokens.accent),
                    ),
                    const SizedBox(height: MelodiaTokens.spacingSm),
                  ],
                  TextFormField(
                    controller: currentCtrl,
                    obscureText: true,
                    decoration: const InputDecoration(labelText: 'Current password'),
                    validator: (v) =>
                        (v == null || v.isEmpty) ? 'Enter your current password.' : null,
                  ),
                  const SizedBox(height: MelodiaTokens.spacingMd),
                  TextFormField(
                    controller: newCtrl,
                    obscureText: true,
                    decoration: InputDecoration(
                      labelText: 'New password',
                      helperText: 'At least $minLength characters.',
                    ),
                    validator: (v) => (v == null || v.length < minLength)
                        ? 'Use at least $minLength characters.'
                        : null,
                  ),
                  const SizedBox(height: MelodiaTokens.spacingMd),
                  TextFormField(
                    controller: confirmCtrl,
                    obscureText: true,
                    decoration: const InputDecoration(labelText: 'Confirm new password'),
                    validator: (v) =>
                        v != newCtrl.text ? 'Passwords do not match.' : null,
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: saving ? null : () => Navigator.of(dialogCtx).pop(),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: saving
                  ? null
                  : () async {
                      if (!formKey.currentState!.validate()) return;
                      setDialogState(() {
                        saving = true;
                        dialogError = null;
                      });
                      try {
                        await ref.read(sessionProvider.notifier).changePassword(
                              currentPassword: currentCtrl.text,
                              newPassword: newCtrl.text,
                            );
                        if (dialogCtx.mounted) {
                          Navigator.of(dialogCtx).pop();
                        }
                        if (mounted) {
                          _showSnack('Password updated. Other devices signed out.');
                        }
                      } on ApiError catch (e) {
                        setDialogState(() {
                          saving = false;
                          dialogError = e.message;
                        });
                      } catch (_) {
                        setDialogState(() {
                          saving = false;
                          dialogError = 'Could not update password.';
                        });
                      }
                    },
              child: saving
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Text('Save'),
            ),
          ],
        ),
      ),
    );

    currentCtrl.dispose();
    newCtrl.dispose();
    confirmCtrl.dispose();
  }

  Future<void> _confirmSignOutAll() async {
    final tokens = Theme.of(context).extension<MelodiaTokens>()!;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogCtx) => AlertDialog(
        backgroundColor: tokens.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(MelodiaTokens.radiusSheet),
        ),
        title: Text(
          'Sign out everywhere?',
          style: MelodiaTokens.title3.copyWith(color: tokens.text),
        ),
        content: Text(
          'This will sign you out on this device and all other phones, tablets, and browsers.',
          style: MelodiaTokens.body.copyWith(color: tokens.textSecondary),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogCtx).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: tokens.destructive),
            onPressed: () => Navigator.of(dialogCtx).pop(true),
            child: const Text('Sign Out Everywhere'),
          ),
        ],
      ),
    );

    if (confirmed == true) {
      setState(() => _signingOut = true);
      try {
        await ref.read(sessionProvider.notifier).signOutAll();
      } finally {
        if (mounted) setState(() => _signingOut = false);
      }
    }
  }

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

  @override
  Widget build(BuildContext context) {
    final tokens = Theme.of(context).extension<MelodiaTokens>()!;
    final session = ref.watch(sessionProvider);
    final user = session.user;
    if (user == null) return const SizedBox.shrink();

    final isOfflineGuest = user.id == 'offline_user';
    final identitiesAsync = ref.watch(identitiesProvider);
    final authConfigAsync = ref.watch(authConfigProvider);
    final broker = ref.watch(oauthBrokerProvider);

    final identitiesData = identitiesAsync.valueOrNull;
    final authConfig = authConfigAsync.valueOrNull;
    final minPwdLen = authConfig?.passwordMinLength ?? 10;

    final enabledProviders = broker.isConfigured && authConfig != null
        ? authConfig.oauthProviders
            .map(OAuthProviderKind.tryParse)
            .whereType<OAuthProviderKind>()
            .toSet()
        : <OAuthProviderKind>{};

    final linkedMap = <OAuthProviderKind, AuthIdentityOut>{};
    if (identitiesData != null) {
      for (final item in identitiesData.identities) {
        final kind = OAuthProviderKind.tryParse(item.provider);
        if (kind != null) linkedMap[kind] = item;
      }
    }

    final visibleProviders = <OAuthProviderKind>{
      ...enabledProviders,
      ...linkedMap.keys,
    }.toList();

    return Container(
      padding: const EdgeInsets.all(MelodiaTokens.spacingMd),
      decoration: BoxDecoration(
        color: tokens.surface,
        borderRadius: BorderRadius.circular(MelodiaTokens.radiusCard),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              CircleAvatar(
                radius: 24,
                backgroundColor: tokens.accent.withValues(alpha: 0.16),
                child: Text(
                  _initials(user),
                  style: MelodiaTokens.headline.copyWith(
                    color: tokens.accent,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              const SizedBox(width: MelodiaTokens.spacingMd),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      (user.displayName?.trim().isNotEmpty ?? false)
                          ? user.displayName!.trim()
                          : 'No display name',
                      style: MelodiaTokens.headline.copyWith(color: tokens.text),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      user.email,
                      style: MelodiaTokens.footnote.copyWith(
                        color: tokens.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              if (!isOfflineGuest && !_editingName)
                IconButton(
                  tooltip: 'Edit display name',
                  icon: Icon(Icons.edit_outlined, color: tokens.accent),
                  onPressed: () {
                    _nameCtrl.text = user.displayName ?? '';
                    setState(() {
                      _editingName = true;
                      _nameError = null;
                    });
                  },
                ),
            ],
          ),
          if (_editingName) ...[
            const SizedBox(height: MelodiaTokens.spacingMd),
            TextField(
              controller: _nameCtrl,
              maxLength: 60,
              decoration: InputDecoration(
                labelText: 'Display name',
                errorText: _nameError,
                counterText: '',
              ),
            ),
            const SizedBox(height: MelodiaTokens.spacingSm),
            Wrap(
              alignment: WrapAlignment.end,
              spacing: MelodiaTokens.spacingSm,
              children: [
                TextButton(
                  onPressed: _savingName
                      ? null
                      : () => setState(() => _editingName = false),
                  child: const Text('Cancel'),
                ),
                FilledButton(
                  onPressed: _savingName ? null : _saveDisplayName,
                  child: _savingName
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Text('Save'),
                ),
              ],
            ),
          ],
          if (!isOfflineGuest) ...[
            const SizedBox(height: MelodiaTokens.spacingMd),
            Divider(color: tokens.separator, height: 1),
            const SizedBox(height: MelodiaTokens.spacingMd),
            Text(
              'Sign-in Methods',
              style: MelodiaTokens.subhead.copyWith(
                color: tokens.text,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: MelodiaTokens.spacingSm),
            if (identitiesAsync.isLoading)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: LinearProgressIndicator(color: tokens.accent),
              )
            else ...[
              Row(
                children: [
                  Icon(Icons.password_rounded, size: 18, color: tokens.textSecondary),
                  const SizedBox(width: MelodiaTokens.spacingSm),
                  Expanded(
                    child: Text(
                      identitiesData?.hasPassword == true
                          ? 'Password: Set'
                          : 'Password: Not set',
                      style: MelodiaTokens.footnote.copyWith(
                        color: tokens.textSecondary,
                      ),
                    ),
                  ),
                  if (identitiesData?.hasPassword == true)
                    TextButton(
                      onPressed: () => _showChangePasswordDialog(minPwdLen),
                      child: const Text('Change Password'),
                    ),
                ],
              ),
              for (final kind in visibleProviders) ...[
                const SizedBox(height: 6),
                Builder(builder: (context) {
                  final linked = linkedMap[kind];
                  final isLinked = linked != null;
                  final isOnlyMethod = isLinked &&
                      identitiesData?.hasPassword != true &&
                      linkedMap.length <= 1;
                  final busy = _busyProvider == kind;

                  return Row(
                    children: [
                      Icon(
                        kind == OAuthProviderKind.google
                            ? Icons.g_mobiledata_rounded
                            : Icons.graphic_eq_rounded,
                        size: 20,
                        color: kind == OAuthProviderKind.spotify
                            ? AppBrand.spotifyGreen
                            : tokens.text,
                      ),
                      const SizedBox(width: MelodiaTokens.spacingSm),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              kind.label,
                              style: MelodiaTokens.subhead.copyWith(color: tokens.text),
                            ),
                            if (isLinked && linked.email != null)
                              Text(
                                linked.email!,
                                style: MelodiaTokens.caption.copyWith(
                                  color: tokens.textSecondary,
                                ),
                              ),
                          ],
                        ),
                      ),
                      if (busy)
                        const SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      else if (isLinked)
                        TextButton(
                          onPressed: isOnlyMethod
                              ? null
                              : () => _handleUnlink(kind),
                          child: Text(
                            isOnlyMethod ? 'Only method' : 'Unlink',
                          ),
                        )
                      else if (broker.isConfigured)
                        TextButton(
                          onPressed: _busyProvider != null
                              ? null
                              : () => _handleLink(kind),
                          child: const Text('Link'),
                        ),
                    ],
                  );
                }),
              ],
            ],
            const SizedBox(height: MelodiaTokens.spacingMd),
            Divider(color: tokens.separator, height: 1),
            const SizedBox(height: MelodiaTokens.spacingMd),
            Wrap(
              spacing: MelodiaTokens.spacingSm,
              runSpacing: MelodiaTokens.spacingSm,
              children: [
                OutlinedButton(
                  onPressed: _signingOut
                      ? null
                      : () async {
                          setState(() => _signingOut = true);
                          try {
                            await ref.read(sessionProvider.notifier).signOut();
                          } finally {
                            if (mounted) setState(() => _signingOut = false);
                          }
                        },
                  child: const Text('Sign Out'),
                ),
                TextButton(
                  onPressed: _signingOut ? null : _confirmSignOutAll,
                  style: TextButton.styleFrom(
                    foregroundColor: tokens.destructive,
                  ),
                  child: const Text('Sign Out Everywhere'),
                ),
              ],
            ),
            const SizedBox(height: MelodiaTokens.spacingSm),
            Text(
              'Need to delete your account? Contact your server administrator.',
              style: MelodiaTokens.caption.copyWith(color: tokens.textTertiary),
            ),
          ],
        ],
      ),
    );
  }
}
