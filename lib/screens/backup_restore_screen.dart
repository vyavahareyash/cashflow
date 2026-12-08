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

  // Only what the hub's category rows show.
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

  static const EdgeInsets _pagePadding = EdgeInsets.fromLTRB(
    AppSpacing.lg,
    AppSpacing.md,
    AppSpacing.lg,
    AppSpacing.xxxl,
  );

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
          padding: _pagePadding,
          child: _buildSection(effectiveSection),
        ),
      );
    }

    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Settings & data', style: AppTypography.titleLarge),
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
        return 'Privacy & security';
      case SettingsSection.cycle:
        return 'Financial cycle & storage';
      case SettingsSection.dataBackup:
        return 'Data, sync & backups';
      case SettingsSection.voiceAi:
        return 'Voice AI & offline models';
      case SettingsSection.about:
        return 'About & support';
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
                    padding: _pagePadding,
                    child: _buildSection(section),
                  ),
                );
              },
            ),
          )
          // Row values reflect changes made inside the section.
          .then((_) => _loadStats()),
    );
  }

  Widget _buildRootSettings(BuildContext context, bool isDark) {
    final hasBackup =
        _lastBackupTimestamp != null && _lastBackupTimestamp!.isNotEmpty;

    return SingleChildScrollView(
      controller: _scrollController,
      padding: _pagePadding,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _buildPrivacyHeroCard(isDark),
          const SizedBox(height: AppSpacing.xxl),

          _buildSectionHeader('Preferences', isDark),
          const SizedBox(height: AppSpacing.xs),
          _settingsGroup(isDark, [
            _settingsRow(
              key: const Key('settings_category_privacy'),
              icon: Icons.shield_outlined,
              title: 'Privacy & security',
              value: _startInPrivacyMode ? 'Masked' : null,
              onTap: () => _openSection(context, SettingsSection.privacy),
              isDark: isDark,
            ),
            _settingsRow(
              key: const Key('settings_category_cycle'),
              icon: Icons.calendar_month_outlined,
              title: 'Financial cycle & storage',
              value: 'Day $_salaryDay',
              onTap: () => _openSection(context, SettingsSection.cycle),
              isDark: isDark,
            ),
          ]),
          const SizedBox(height: AppSpacing.xxxl),

          _buildSectionHeader('Data & automation', isDark),
          const SizedBox(height: AppSpacing.xs),
          _settingsGroup(isDark, [
            _settingsRow(
              key: const Key('settings_category_data_backup'),
              icon: Icons.backup_outlined,
              title: 'Data, sync & backups',
              value: hasBackup
                  ? _formatBackupFreshness(_lastBackupTimestamp)
                  : 'Unsaved',
              onTap: () => _openSection(context, SettingsSection.dataBackup),
              isDark: isDark,
            ),
            _settingsRow(
              key: const Key('settings_category_voice_ai'),
              icon: Icons.psychology_outlined,
              title: 'Voice AI & offline models',
              onTap: () => _openSection(context, SettingsSection.voiceAi),
              isDark: isDark,
            ),
          ]),
          const SizedBox(height: AppSpacing.xxxl),

          const AboutSettingsSection(),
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

// --- Shared settings look: quiet grouped list on the graphite ramp ---

Color _textPrimary(bool isDark) =>
    isDark ? AppColors.darkText : AppColors.gray900;
Color _textSecondary(bool isDark) =>
    isDark ? AppColors.darkTextSecondary : AppColors.gray600;
Color _textMuted(bool isDark) =>
    isDark ? AppColors.darkTextSecondary : AppColors.gray500;
Color _hairline(bool isDark) =>
    isDark ? AppColors.darkBorder : AppColors.gray200;
Color _raised(bool isDark) =>
    isDark ? AppColors.darkSurfaceElevated : AppColors.gray100;
Color _accent(bool isDark) =>
    isDark ? AppColors.emerald400 : AppColors.emerald700;

Widget _buildSectionHeader(String title, bool isDark, {bool isDanger = false}) {
  return Padding(
    padding: const EdgeInsets.only(left: AppSpacing.xs, bottom: AppSpacing.sm),
    child: Text(
      title,
      style: AppTypography.labelMedium.copyWith(
        color: isDanger ? AppColors.danger : _textSecondary(isDark),
      ),
    ),
  );
}

/// One hairline card holding a group of settings rows, split by hairlines.
Widget _settingsGroup(bool isDark, List<Widget> children, {Key? key}) {
  return DecoratedBox(
    key: key,
    decoration: BoxDecoration(
      borderRadius: AppBorderRadius.largeBorder,
      boxShadow: isDark ? null : const [AppShadows.subtle],
    ),
    child: Material(
      color: isDark ? AppColors.darkSurface : AppColors.white,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: AppBorderRadius.largeBorder,
        side: BorderSide(color: _hairline(isDark)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var i = 0; i < children.length; i++) ...[
            if (i > 0) Divider(height: 1, color: _hairline(isDark)),
            children[i],
          ],
        ],
      ),
    ),
  );
}

/// Free-form content inside a settings group, padded like a row.
Widget _groupBlock(Widget child) =>
    Padding(padding: const EdgeInsets.all(AppSpacing.lg), child: child);

/// A settings row: 20px secondary icon, title, optional subtitle and muted
/// value, then a trailing control or a chevron when tappable.
Widget _settingsRow({
  Key? key,
  IconData? icon,
  required String title,
  String? subtitle,
  String? value,
  Widget? trailing,
  VoidCallback? onTap,
  bool showChevron = true,
  required bool isDark,
}) {
  final end =
      trailing ??
      (onTap != null && showChevron
          ? Icon(
              Icons.chevron_right_rounded,
              size: 20,
              color: _textMuted(isDark),
            )
          : null);
  return InkWell(
    key: key,
    onTap: onTap,
    child: ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 56),
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.lg,
          vertical: AppSpacing.sm,
        ),
        child: Row(
          children: [
            if (icon != null) ...[
              Icon(icon, size: 20, color: _textSecondary(isDark)),
              const SizedBox(width: AppSpacing.lg),
            ],
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: AppTypography.bodyLarge.copyWith(
                      color: _textPrimary(isDark),
                    ),
                  ),
                  if (subtitle != null) ...[
                    const SizedBox(height: AppSpacing.xxs),
                    Text(
                      subtitle,
                      style: AppTypography.bodySmall.copyWith(
                        color: _textSecondary(isDark),
                      ),
                    ),
                  ],
                ],
              ),
            ),
            if (value != null) ...[
              const SizedBox(width: AppSpacing.md),
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 160),
                child: Text(
                  value,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTypography.bodyMedium.copyWith(
                    color: _textMuted(isDark),
                  ),
                ),
              ),
            ],
            if (end != null) ...[const SizedBox(width: AppSpacing.sm), end],
          ],
        ),
      ),
    ),
  );
}

/// Quiet status text led by an 8px semantic dot.
Widget _statusText(String label, Color dot, bool isDark, {Key? key}) {
  return Row(
    key: key,
    mainAxisSize: MainAxisSize.min,
    children: [
      Container(
        width: 8,
        height: 8,
        decoration: BoxDecoration(color: dot, shape: BoxShape.circle),
      ),
      const SizedBox(width: AppSpacing.sm),
      Flexible(
        child: Text(
          label,
          style: AppTypography.bodySmall.copyWith(
            color: _textSecondary(isDark),
          ),
        ),
      ),
    ],
  );
}

/// Muted note: optional 16px icon and a short secondary-text paragraph.
Widget _mutedNote(String text, bool isDark, {IconData? icon, Key? key}) {
  return Row(
    key: key,
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      if (icon != null) ...[
        Padding(
          padding: const EdgeInsets.only(top: AppSpacing.xxs),
          child: Icon(icon, size: 16, color: _textMuted(isDark)),
        ),
        const SizedBox(width: AppSpacing.sm),
      ],
      Expanded(
        child: Text(
          text,
          style: AppTypography.bodySmall.copyWith(
            color: _textSecondary(isDark),
          ),
        ),
      ),
    ],
  );
}

/// Drag handle for the settings bottom sheets.
Widget _sheetHandle(bool isDark) => Center(
  child: Container(
    width: 40,
    height: 4,
    decoration: BoxDecoration(
      color: isDark ? AppColors.darkBorder : AppColors.gray300,
      borderRadius: AppBorderRadius.pillBorder,
    ),
  ),
);

// --- PRIVACY NOTE ---
Widget _buildPrivacyHeroCard(bool isDark) {
  return Padding(
    padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xs),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: AppSpacing.xxs),
          child: Icon(
            Icons.shield_outlined,
            size: 18,
            color: _textSecondary(isDark),
          ),
        ),
        const SizedBox(width: AppSpacing.md),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '100% local & offline',
                style: AppTypography.bodyMedium.copyWith(
                  fontWeight: FontWeight.w500,
                  color: _textPrimary(isDark),
                ),
              ),
              const SizedBox(height: AppSpacing.xxs),
              Text(
                'Your financial data never leaves this device. No servers, trackers, or cloud subscriptions.',
                style: AppTypography.bodySmall.copyWith(
                  color: _textSecondary(isDark),
                ),
              ),
            ],
          ),
        ),
      ],
    ),
  );
}
