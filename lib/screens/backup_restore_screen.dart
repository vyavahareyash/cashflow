import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:intl/intl.dart';
import 'package:cashflow/services/backup_platform.dart';
import 'package:cashflow/services/database_helper.dart';
import 'package:cashflow/services/model_management_service.dart';
import 'package:cashflow/services/platform_security_service.dart';

import '../components/export_backup_dialog.dart';
import '../models/salary_cycle.dart';
import '../theme/theme_constants.dart';
import '../components/custom_card.dart';
import '../components/walkthrough/walkthrough_controller.dart';
import '../config/app_config.dart';
import '../services/billing_service.dart';

import 'package:cashflow/screens/live_sync_screen.dart';
import 'package:cashflow/services/sync/live_sync_service.dart';
import 'package:cashflow/services/sync/sync_models.dart';
import 'package:cashflow/services/sms_tracker_service.dart';

import '../components/voice_model_download_sheet.dart';

import 'package:url_launcher/url_launcher.dart';

part 'settings/privacy_settings_section.dart';
part 'settings/cycle_settings_section.dart';
part 'settings/data_backup_settings_section.dart';
part 'settings/voice_ai_settings_section.dart';
part 'settings/about_settings_section.dart';

enum SettingsSection { privacy, cycle, dataBackup, voiceAi, about }

class BackupRestoreScreen extends StatefulWidget {
  final bool scrollToVoiceModels;
  final bool? isWeb;
  final SettingsSection? initialSection;

  const BackupRestoreScreen({
    super.key,
    this.scrollToVoiceModels = false,
    this.isWeb,
    this.initialSection,
  });

  @override
  State<BackupRestoreScreen> createState() => _BackupRestoreScreenState();
}

/// Settings hub: routes between sections; each section owns its own state.
class _BackupRestoreScreenState extends State<BackupRestoreScreen> {
  final ScrollController _scrollController = ScrollController();

  // Only what the hub's category badges show.
  int _salaryDay = 1;
  bool _startInPrivacyMode = false;
  String? _lastBackupTimestamp;

  @override
  void initState() {
    super.initState();
    if (_effectiveSection == null) unawaited(_loadStats());
  }

  SettingsSection? get _effectiveSection =>
      widget.initialSection ??
      (widget.scrollToVoiceModels ? SettingsSection.voiceAi : null);

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  Future<void> _loadStats() async {
    try {
      final db = DatabaseHelper.instance;
      final salaryDay = await db.getSalaryDay();
      final startInPrivacy = await db.getStartInPrivacyMode();
      final lastBackup = await db.getLastBackupTimestamp();

      if (mounted) {
        setState(() {
          _salaryDay = salaryDay;
          _startInPrivacyMode = startInPrivacy;
          _lastBackupTimestamp = lastBackup;
        });
      }
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final effectiveSection = _effectiveSection;
    if (effectiveSection != null) {
      return Scaffold(
        appBar: AppBar(
          title: Text(
            _sectionTitle(effectiveSection),
            style: AppTypography.titleLarge,
          ),
        ),
        body: SingleChildScrollView(
          controller: _scrollController,
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.lg,
            vertical: AppSpacing.md,
          ),
          child: _buildSection(effectiveSection),
        ),
      );
    }

    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Settings & Data', style: AppTypography.titleLarge),
      ),
      body: _buildRootSettings(context, isDark),
    );
  }

  Widget _buildSection(SettingsSection section) {
    switch (section) {
      case SettingsSection.privacy:
        return const PrivacySettingsSection();
      case SettingsSection.cycle:
        return const CycleSettingsSection();
      case SettingsSection.dataBackup:
        return const DataBackupSettingsSection();
      case SettingsSection.voiceAi:
        return VoiceAiSettingsSection(
          isWeb: widget.isWeb,
          scrollToModels: widget.scrollToVoiceModels,
        );
      case SettingsSection.about:
        return const AboutSettingsSection();
    }
  }

  String _sectionTitle(SettingsSection section) {
    switch (section) {
      case SettingsSection.privacy:
        return 'Privacy & Security';
      case SettingsSection.cycle:
        return 'Financial Cycle & Storage';
      case SettingsSection.dataBackup:
        return 'Data, Sync & Backups';
      case SettingsSection.voiceAi:
        return 'Voice AI & Offline Models';
      case SettingsSection.about:
        return 'About & Support';
    }
  }

  void _openSection(BuildContext context, SettingsSection section) {
    unawaited(
      Navigator.of(context)
          .push(
            MaterialPageRoute(
              builder: (routeContext) {
                return Scaffold(
                  appBar: AppBar(
                    title: Text(
                      _sectionTitle(section),
                      style: AppTypography.titleLarge,
                    ),
                  ),
                  body: SingleChildScrollView(
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.lg,
                      vertical: AppSpacing.md,
                    ),
                    child: _buildSection(section),
                  ),
                );
              },
            ),
          )
          // Badges reflect changes made inside the section.
          .then((_) => _loadStats()),
    );
  }

  Widget _buildRootSettings(BuildContext context, bool isDark) {
    final freshnessText = _formatBackupFreshness(_lastBackupTimestamp);
    final hasBackup =
        _lastBackupTimestamp != null && _lastBackupTimestamp!.isNotEmpty;

    return SingleChildScrollView(
      controller: _scrollController,
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.lg,
        vertical: AppSpacing.md,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _buildPrivacyHeroCard(isDark),
          const SizedBox(height: AppSpacing.lg),

          _buildSectionHeader('Preferences', isDark),
          const SizedBox(height: AppSpacing.xs),
          _buildRootCategoryCard(
            context: context,
            key: const Key('settings_category_privacy'),
            title: 'Privacy & Security',
            subtitle: 'Start in privacy mode, app lock & biometrics',
            icon: Icons.shield_outlined,
            section: SettingsSection.privacy,
            isDark: isDark,
            badge: _startInPrivacyMode ? 'Masked' : null,
          ),
          _buildRootCategoryCard(
            context: context,
            key: const Key('settings_category_cycle'),
            title: 'Financial Cycle & Storage',
            subtitle:
                'Monthly payday (Day $_salaryDay) & stored records snapshot',
            icon: Icons.calendar_month_outlined,
            section: SettingsSection.cycle,
            isDark: isDark,
            badge: 'Day $_salaryDay',
          ),
          const SizedBox(height: AppSpacing.md),

          _buildSectionHeader('Data & Automation', isDark),
          const SizedBox(height: AppSpacing.xs),
          _buildRootCategoryCard(
            context: context,
            key: const Key('settings_category_data_backup'),
            title: 'Data, Sync & Backups',
            subtitle: 'Export (JSON/CSV/DB), import, live sync & danger zone',
            icon: Icons.backup_outlined,
            section: SettingsSection.dataBackup,
            isDark: isDark,
            badge: hasBackup ? freshnessText : 'Unsaved',
            badgeColor: hasBackup ? AppColors.emerald600 : AppColors.gray500,
          ),
          _buildRootCategoryCard(
            context: context,
            key: const Key('settings_category_voice_ai'),
            title: 'Voice AI & Offline Models',
            subtitle: 'Offline Whisper STT, SLM parsing & SMS tracking',
            icon: Icons.psychology_outlined,
            section: SettingsSection.voiceAi,
            isDark: isDark,
          ),
          const SizedBox(height: AppSpacing.xl),

          const AboutSettingsSection(),
        ],
      ),
    );
  }

  Widget _buildRootCategoryCard({
    required BuildContext context,
    required Key key,
    required String title,
    required String subtitle,
    required IconData icon,
    required SettingsSection section,
    required bool isDark,
    String? badge,
    Color? badgeColor,
  }) {
    return CustomCard(
      key: key,
      margin: const EdgeInsets.only(bottom: AppSpacing.md),
      onTap: () => _openSection(context, section),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(AppSpacing.md),
            decoration: BoxDecoration(
              color: AppColors.emerald500.withValues(alpha: 0.12),
              borderRadius: AppBorderRadius.mediumBorder,
            ),
            child: Icon(icon, color: AppColors.emerald600, size: 24),
          ),
          const SizedBox(width: AppSpacing.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        title,
                        style: AppTypography.titleMedium.copyWith(
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                    if (badge != null)
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: AppSpacing.sm,
                          vertical: AppSpacing.xxs,
                        ),
                        decoration: BoxDecoration(
                          color: (badgeColor ?? AppColors.emerald600)
                              .withValues(alpha: 0.15),
                          borderRadius: AppBorderRadius.pillBorder,
                        ),
                        child: Text(
                          badge,
                          style: AppTypography.labelSmall.copyWith(
                            color: badgeColor ?? AppColors.emerald600,
                            fontWeight: FontWeight.bold,
                            fontSize: 10,
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 3),
                Text(
                  subtitle,
                  style: AppTypography.labelSmall.copyWith(
                    color: isDark ? AppColors.gray400 : AppColors.gray600,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: AppSpacing.sm),
          Icon(
            Icons.chevron_right_rounded,
            color: isDark ? AppColors.gray500 : AppColors.gray400,
            size: 22,
          ),
        ],
      ),
    );
  }
}

/// Snackbar feedback shared by the settings sections.
mixin _SettingsFeedback<T extends StatefulWidget> on State<T> {
  void _showFeedback(
    String message, {
    bool isError = false,
    bool isSuccess = true,
  }) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: isError
            ? AppColors.danger
            : (isSuccess ? AppColors.emerald700 : AppColors.gray700),
        duration: const Duration(seconds: 3),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }
}

String _formatBackupFreshness(String? isoString) {
  if (isoString == null || isoString.isEmpty) {
    return 'Never backed up';
  }
  final dt = DateTime.tryParse(isoString);
  if (dt == null) return 'Never backed up';

  final now = DateTime.now();
  final difference = now.difference(dt);

  if (difference.inSeconds < 60) {
    return 'Just now';
  } else if (difference.inMinutes < 60) {
    final mins = difference.inMinutes;
    return '$mins ${mins == 1 ? "minute" : "minutes"} ago';
  } else if (difference.inHours < 24 && now.day == dt.day) {
    final hrs = difference.inHours;
    return '$hrs ${hrs == 1 ? "hour" : "hours"} ago';
  } else if (difference.inDays == 1 ||
      (difference.inHours < 48 && now.day != dt.day)) {
    return 'Yesterday at ${DateFormat("h:mm a").format(dt)}';
  } else {
    return DateFormat('MMM d, yyyy • h:mm a').format(dt);
  }
}

Widget _buildSectionHeader(String title, bool isDark, {bool isDanger = false}) {
  return Padding(
    padding: const EdgeInsets.only(left: 4, bottom: 4),
    child: Text(
      title,
      style: AppTypography.labelLarge.copyWith(
        color: isDanger
            ? AppColors.danger
            : (isDark ? AppColors.gray400 : AppColors.gray700),
        fontWeight: FontWeight.bold,
      ),
    ),
  );
}

// --- 1. PRIVACY HERO CARD ---
Widget _buildPrivacyHeroCard(bool isDark) {
  return Container(
    decoration: const BoxDecoration(
      gradient: LinearGradient(
        colors: [Color(0xFF064E3B), Color(0xFF047857)],
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
      ),
      borderRadius: AppBorderRadius.largeBorder,
      boxShadow: [AppShadows.level1],
    ),
    padding: const EdgeInsets.all(AppSpacing.lg),
    child: Row(
      children: [
        Container(
          padding: const EdgeInsets.all(AppSpacing.md),
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.18),
            shape: BoxShape.circle,
          ),
          child: const Icon(
            Icons.shield_rounded,
            color: Colors.white,
            size: 26,
          ),
        ),
        const SizedBox(width: AppSpacing.md),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                '100% Local & Offline',
                style: TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.bold,
                  fontSize: 16,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                'Your financial data never leaves this device. No servers, trackers, or cloud subscriptions.',
                style: TextStyle(
                  color: Colors.white.withValues(alpha: 0.85),
                  fontSize: 12,
                  height: 1.3,
                ),
              ),
            ],
          ),
        ),
      ],
    ),
  );
}

Widget _buildSettingsTile({
  Key? key,
  required IconData icon,
  required Color iconColor,
  required String title,
  required String subtitle,
  required VoidCallback? onTap,
  required bool isDark,
}) {
  return Material(
    color: Colors.transparent,
    child: ListTile(
      key: key,
      onTap: onTap,
      leading: Container(
        padding: const EdgeInsets.all(AppSpacing.sm),
        decoration: BoxDecoration(
          color: iconColor.withValues(alpha: 0.12),
          borderRadius: AppBorderRadius.smallBorder,
        ),
        child: Icon(icon, color: iconColor, size: 20),
      ),
      title: Text(
        title,
        style: AppTypography.bodyLarge.copyWith(fontWeight: FontWeight.w600),
      ),
      subtitle: Text(
        subtitle,
        style: AppTypography.labelSmall.copyWith(
          color: isDark ? AppColors.gray400 : AppColors.gray600,
        ),
      ),
      trailing: const Icon(
        Icons.chevron_right_rounded,
        size: 20,
        color: AppColors.gray400,
      ),
      contentPadding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.md,
        vertical: 4,
      ),
    ),
  );
}
