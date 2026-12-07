part of '../backup_restore_screen.dart';

class PrivacySettingsSection extends StatefulWidget {
  const PrivacySettingsSection({super.key});

  @override
  State<PrivacySettingsSection> createState() => _PrivacySettingsSectionState();
}

class _PrivacySettingsSectionState extends State<PrivacySettingsSection>
    with _SettingsFeedback {
  bool _startInPrivacyMode = false;
  bool _appLockEnabled = false;
  bool _canUseBiometric = false;

  @override
  void initState() {
    super.initState();
    unawaited(_loadStats());
  }

  Future<void> _loadStats() async {
    try {
      final db = DatabaseHelper.instance;
      final startInPrivacy = await db.getStartInPrivacyMode();
      final appLockVal = await db.getSetting('app_lock_enabled');
      final canBiometric = await PlatformSecurityService.instance
          .canAuthenticate();

      if (mounted) {
        setState(() {
          _startInPrivacyMode = startInPrivacy;
          _appLockEnabled = appLockVal == '1';
          _canUseBiometric = canBiometric;
        });
      }
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _buildPrivacyHeroCard(isDark),
        const SizedBox(height: AppSpacing.md),
        _buildPrivacyPreferencesCard(isDark),
        if (_canUseBiometric) ...[
          const SizedBox(height: AppSpacing.md),
          _buildAppLockCard(isDark),
        ],
      ],
    );
  }

  Future<void> _updateStartInPrivacyMode(bool value) async {
    await DatabaseHelper.instance.setStartInPrivacyMode(value);
    if (mounted) {
      setState(() {
        _startInPrivacyMode = value;
      });
      _showFeedback(
        value
            ? 'Balances will be masked on app startup'
            : 'Balances will be visible on app startup',
        isSuccess: true,
      );
    }
  }

  Future<void> _updateAppLock(bool value) async {
    final authenticated = await PlatformSecurityService.instance.authenticate();
    if (!authenticated) {
      _showFeedback(
        'Authentication required to change App Lock setting',
        isError: true,
      );
      return;
    }
    await DatabaseHelper.instance.setSetting(
      'app_lock_enabled',
      value ? '1' : '0',
    );
    if (mounted) {
      setState(() {
        _appLockEnabled = value;
      });
      _showFeedback(
        value
            ? 'App Lock enabled with biometric / device PIN'
            : 'App Lock disabled',
        isSuccess: true,
      );
    }
  }

  // --- 1b. PRIVACY PREFERENCES CARD ---
  Widget _buildPrivacyPreferencesCard(bool isDark) {
    return CustomCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(AppSpacing.sm),
                decoration: BoxDecoration(
                  color: AppColors.emerald500.withValues(alpha: 0.12),
                  borderRadius: AppBorderRadius.mediumBorder,
                ),
                child: const Icon(
                  Icons.visibility_off_outlined,
                  color: AppColors.emerald600,
                  size: 20,
                ),
              ),
              const SizedBox(width: AppSpacing.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Start in Privacy Mode',
                      style: AppTypography.titleMedium,
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Mask balances and financial figures whenever the app launches',
                      style: AppTypography.labelSmall.copyWith(
                        color: isDark ? AppColors.gray400 : AppColors.gray600,
                      ),
                    ),
                  ],
                ),
              ),
              Switch.adaptive(
                key: const Key('start_in_privacy_mode_switch'),
                value: _startInPrivacyMode,
                activeTrackColor: AppColors.emerald600,
                onChanged: _updateStartInPrivacyMode,
              ),
            ],
          ),
        ],
      ),
    );
  }

  // --- 1c. APP LOCK PREFERENCES CARD ---
  Widget _buildAppLockCard(bool isDark) {
    return CustomCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(AppSpacing.sm),
                decoration: BoxDecoration(
                  color: AppColors.emerald500.withValues(alpha: 0.12),
                  borderRadius: AppBorderRadius.mediumBorder,
                ),
                child: const Icon(
                  Icons.fingerprint_rounded,
                  color: AppColors.emerald600,
                  size: 20,
                ),
              ),
              const SizedBox(width: AppSpacing.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('App Lock', style: AppTypography.titleMedium),
                    const SizedBox(height: 2),
                    Text(
                      'Require Biometric or Device PIN when opening or resuming Cashflow',
                      style: AppTypography.labelSmall.copyWith(
                        color: isDark ? AppColors.gray400 : AppColors.gray600,
                      ),
                    ),
                  ],
                ),
              ),
              Switch.adaptive(
                key: const Key('app_lock_switch'),
                value: _appLockEnabled,
                activeTrackColor: AppColors.emerald600,
                onChanged: _updateAppLock,
              ),
            ],
          ),
        ],
      ),
    );
  }
}
