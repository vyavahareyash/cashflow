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
        const SizedBox(height: AppSpacing.xxl),
        _buildPrivacyRows(isDark),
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
        'Authentication required to change app lock setting',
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
            ? 'App lock enabled with biometric / device PIN'
            : 'App lock disabled',
        isSuccess: true,
      );
    }
  }

  Widget _buildPrivacyRows(bool isDark) {
    return _settingsGroup(isDark, [
      _settingsRow(
        icon: Icons.visibility_off_outlined,
        title: 'Start in Privacy Mode',
        subtitle:
            'Mask balances and financial figures whenever the app launches',
        trailing: Switch.adaptive(
          key: const Key('start_in_privacy_mode_switch'),
          value: _startInPrivacyMode,
          activeTrackColor: _accent(isDark),
          onChanged: _updateStartInPrivacyMode,
        ),
        isDark: isDark,
      ),
      if (_canUseBiometric)
        _settingsRow(
          icon: Icons.fingerprint_rounded,
          title: 'App lock',
          subtitle: 'Require biometric or device PIN when opening or resuming Cashflow',
          trailing: Switch.adaptive(
            key: const Key('app_lock_switch'),
            value: _appLockEnabled,
            activeTrackColor: _accent(isDark),
            onChanged: _updateAppLock,
          ),
          isDark: isDark,
        ),
    ]);
  }
}
