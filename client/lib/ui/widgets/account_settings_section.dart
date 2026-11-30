import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../api/errors.dart';
import '../../api/models.dart';
import '../../session/session_controller.dart';
import '../../theme/tokens.dart';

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
    final parts =
        source.split(RegExp(r'\s+')).where((p) => p.isNotEmpty).toList();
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

  Future<void> _showChangePasswordDialog(int minLength) async {
    final updated = await showDialog<bool>(
      context: context,
      builder: (_) => _ChangePasswordDialog(minLength: minLength),
    );
    if (updated == true && mounted) {
      _showSnack('Password updated. Other devices signed out.');
    }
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
    final authConfig = ref.watch(authConfigProvider).valueOrNull;
    final minPwdLen = authConfig?.passwordMinLength ?? 10;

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
            Wrap(
              spacing: MelodiaTokens.spacingSm,
              runSpacing: MelodiaTokens.spacingSm,
              children: [
                FilledButton.tonal(
                  style: FilledButton.styleFrom(
                    backgroundColor: tokens.surface2,
                    foregroundColor: tokens.text,
                    elevation: 0,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(MelodiaTokens.radiusCard),
                      side: BorderSide.none,
                    ),
                  ),
                  onPressed: _signingOut
                      ? null
                      : () => _showChangePasswordDialog(minPwdLen),
                  child: const Text('Change Password'),
                ),
                FilledButton.tonal(
                  style: FilledButton.styleFrom(
                    backgroundColor: tokens.surface2,
                    foregroundColor: tokens.text,
                    elevation: 0,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(MelodiaTokens.radiusCard),
                      side: BorderSide.none,
                    ),
                  ),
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
              "We don't send emails yet, so keep your password safe. "
              'Forgot your password? Ask the owner of this server to reset it.',
              style: MelodiaTokens.caption.copyWith(color: tokens.textSecondary),
            ),
            const SizedBox(height: 4),
            Text(
              'Deleting your account is not available yet.',
              style: MelodiaTokens.caption.copyWith(color: tokens.textTertiary),
            ),
          ],
        ],
      ),
    );
  }
}

class _ChangePasswordDialog extends ConsumerStatefulWidget {
  const _ChangePasswordDialog({required this.minLength});

  final int minLength;

  @override
  ConsumerState<_ChangePasswordDialog> createState() =>
      _ChangePasswordDialogState();
}

class _ChangePasswordDialogState extends ConsumerState<_ChangePasswordDialog> {
  final _formKey = GlobalKey<FormState>();
  final _currentCtrl = TextEditingController();
  final _newCtrl = TextEditingController();
  final _confirmCtrl = TextEditingController();

  String? _dialogError;
  bool _saving = false;

  @override
  void dispose() {
    _currentCtrl.dispose();
    _newCtrl.dispose();
    _confirmCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() {
      _saving = true;
      _dialogError = null;
    });
    try {
      await ref.read(sessionProvider.notifier).changePassword(
            currentPassword: _currentCtrl.text,
            newPassword: _newCtrl.text,
          );
      if (mounted) {
        Navigator.of(context).pop(true);
      }
    } on ApiError catch (e) {
      if (mounted) {
        setState(() {
          _saving = false;
          _dialogError = e.message;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _saving = false;
          _dialogError = 'Could not update password.';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = Theme.of(context).extension<MelodiaTokens>()!;

    return AlertDialog(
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
          key: _formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (_dialogError != null) ...[
                Text(
                  _dialogError!,
                  style: MelodiaTokens.footnote.copyWith(color: tokens.accent),
                ),
                const SizedBox(height: MelodiaTokens.spacingSm),
              ],
              TextFormField(
                controller: _currentCtrl,
                obscureText: true,
                decoration: const InputDecoration(labelText: 'Current password'),
                validator: (v) => (v == null || v.isEmpty)
                    ? 'Enter your current password.'
                    : null,
              ),
              const SizedBox(height: MelodiaTokens.spacingMd),
              TextFormField(
                controller: _newCtrl,
                obscureText: true,
                decoration: InputDecoration(
                  labelText: 'New password',
                  helperText: 'At least ${widget.minLength} characters.',
                ),
                validator: (v) => (v == null || v.length < widget.minLength)
                    ? 'Use at least ${widget.minLength} characters.'
                    : null,
              ),
              const SizedBox(height: MelodiaTokens.spacingMd),
              TextFormField(
                controller: _confirmCtrl,
                obscureText: true,
                decoration:
                    const InputDecoration(labelText: 'Confirm new password'),
                validator: (v) =>
                    v != _newCtrl.text ? 'Passwords do not match.' : null,
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _saving ? null : () => Navigator.of(context).pop(false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: _saving ? null : _submit,
          child: _saving
              ? const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Text('Save'),
        ),
      ],
    );
  }
}
