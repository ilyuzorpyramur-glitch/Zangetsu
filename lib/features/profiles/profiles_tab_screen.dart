import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/di/injector.dart';
import '../../core/profiles/profile_lock_store.dart';
import '../../core/profiles/viewer_profile.dart';
import '../../core/profiles/viewer_profile_avatar.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_text.dart';
import '../settings/settings_screen.dart';
import '../sync/sync_screen.dart';
import 'profile_lock_gate.dart';
import 'viewer_profiles_screen.dart';

/// The dock's profile tab: the way between profiles, and the door to
/// Settings. It replaced the old profile page (bio, counters, menu) with a
/// plain switcher — the owner asked for exactly that.
class ProfilesTabScreen extends StatefulWidget {
  const ProfilesTabScreen({super.key, this.onProfileSelected});

  final VoidCallback? onProfileSelected;

  @override
  State<ProfilesTabScreen> createState() => _ProfilesTabScreenState();
}

class _ProfilesTabScreenState extends State<ProfilesTabScreen> {
  Set<String> _locked = const {};
  bool _busy = false;
  String? _switchingTo;

  ViewerProfileStore get _profiles => sl<ViewerProfileStore>();

  @override
  void initState() {
    super.initState();
    _profiles.revision.addListener(_onChanged);
    unawaited(_loadLocks());
  }

  @override
  void dispose() {
    _profiles.revision.removeListener(_onChanged);
    super.dispose();
  }

  void _onChanged() {
    if (mounted) setState(() {});
  }

  Future<void> _loadLocks() async {
    if (!sl.isRegistered<ProfileLockStore>()) return;
    try {
      final locked = await sl<ProfileLockStore>().lockedProfileIds(
        _profiles.profiles.map((p) => p.id),
      );
      if (mounted) setState(() => _locked = locked);
    } catch (_) {}
  }

  Future<void> _select(ViewerProfile profile) async {
    if (_busy) return;
    if (_profiles.activeId == profile.id) return;
    setState(() {
      _busy = true;
      _switchingTo = profile.id;
    });
    try {
      final owner = _profiles.ownerKey;
      if (!await ensureProfileUnlocked(context, profile)) return;
      if (!mounted || _profiles.ownerKey != owner) return;
      if (!_profiles.profiles.any((p) => p.id == profile.id)) return;
      final locks = sl.isRegistered<ProfileLockStore>()
          ? sl<ProfileLockStore>()
          : null;
      locks?.approveSwitch(profile.id);
      await _profiles.switchTo(profile.id);
      widget.onProfileSelected?.call();
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _switchingTo = null;
        });
      }
    }
  }

  void _openSettings() {
    Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => const SettingsScreen(showBackButton: true),
      ),
    );
  }

  Future<void> _manage() async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(builder: (_) => const ViewerProfilesScreen()),
    );
    if (mounted) unawaited(_loadLocks());
  }

  void _sync() {
    Navigator.of(context).push<void>(
      MaterialPageRoute<void>(builder: (_) => const SyncScreen()),
    );
  }

  @override
  Widget build(BuildContext context) {
    final profiles = _profiles.profiles;
    return Scaffold(
      backgroundColor: AppColors.bg,
      body: SafeArea(
        bottom: false,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 120),
          children: [
            Row(
              children: [
                Expanded(child: Text('Профили', style: AppText.title)),
                IconButton(
                  tooltip: 'Настройки',
                  onPressed: _openSettings,
                  icon: const Icon(
                    Icons.settings_outlined,
                    color: AppColors.textSecondary,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              'Кто смотрит? Профили хранят «Мой список», прогресс и настройки '
              'каждого отдельно.',
              style: AppText.caption.copyWith(color: AppColors.textSecondary),
            ),
            const SizedBox(height: 18),
            for (final profile in profiles)
              _ProfileRow(
                profile: profile,
                active: profile.id == _profiles.activeId,
                locked: _locked.contains(profile.id),
                busy: _busy && _switchingTo == profile.id,
                onTap: () => _select(profile),
              ),
            const SizedBox(height: 6),
            if (profiles.length < ViewerProfileStore.maxProfiles)
              _ActionTile(
                icon: Icons.person_add_alt_1_rounded,
                title: 'Добавить профиль',
                subtitle: 'Новый профиль со своим списком и прогрессом',
                onTap: _manage,
              ),
            _ActionTile(
              icon: Icons.manage_accounts_outlined,
              title: 'Управление профилями',
              subtitle: 'Имя, аватар, пин-код, удаление',
              onTap: _manage,
            ),
            _ActionTile(
              icon: Icons.sync_rounded,
              title: 'Синхронизация с ТВ',
              subtitle: 'Перенести список, прогресс и настройки по Wi-Fi',
              onTap: _sync,
            ),
          ],
        ),
      ),
    );
  }
}

class _ProfileRow extends StatelessWidget {
  const _ProfileRow({
    required this.profile,
    required this.active,
    required this.locked,
    required this.busy,
    required this.onTap,
  });

  final ViewerProfile profile;
  final bool active;
  final bool locked;
  final bool busy;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Material(
        color: active
            ? AppColors.accent.withValues(alpha: 0.14)
            : AppColors.surface,
        borderRadius: BorderRadius.circular(18),
        child: InkWell(
          borderRadius: BorderRadius.circular(18),
          onTap: busy ? null : onTap,
          child: Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(18),
              border: Border.all(
                color: active ? AppColors.accent : AppColors.hairline,
                width: active ? 1.2 : 0.8,
              ),
            ),
            child: Row(
              children: [
                CircleAvatar(
                  radius: 24,
                  backgroundColor: viewerProfileAvatarColor(profile.avatar),
                  child: ProfileAvatarFace(
                    profile: profile,
                    photoUrl: profile.photoUrl,
                    iconSize: 24,
                    photoDiameter: 48,
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(profile.name, style: AppText.headline),
                      const SizedBox(height: 2),
                      Text(
                        active ? 'Сейчас смотрит' : 'Нажмите, чтобы переключиться',
                        style: AppText.caption.copyWith(
                          color: AppColors.textSecondary,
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
                else if (locked)
                  Icon(
                    Icons.lock_outline_rounded,
                    size: 20,
                    color: AppColors.textSecondary,
                  )
                else if (active)
                  Icon(
                    Icons.check_circle_rounded,
                    size: 20,
                    color: AppColors.accent,
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ActionTile extends StatelessWidget {
  const _ActionTile({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Material(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(18),
        child: InkWell(
          borderRadius: BorderRadius.circular(18),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Row(
              children: [
                Icon(icon, color: AppColors.accent, size: 24),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(title, style: AppText.body),
                      const SizedBox(height: 2),
                      Text(
                        subtitle,
                        style: AppText.caption.copyWith(
                          color: AppColors.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
                const Icon(
                  Icons.chevron_right_rounded,
                  color: AppColors.textTertiary,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
