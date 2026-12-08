import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../screens/backup_restore_screen.dart';
import '../services/model_management_service.dart';
import '../theme/theme_constants.dart';
import 'voice_recording_modal.dart';

/// Modal bottom sheet informing the user about the required Offline AI Model Pack (US 14, US 19).
///
/// Explains that voice journaling runs 100% locally on-device without cloud servers,
/// displaying the download size (~230 MB) and routing the user to [BackupRestoreScreen]
/// to initiate the verified Wi-Fi download, or displaying active progress if already downloading.
class VoiceModelDownloadSheet extends StatelessWidget {
  final bool? isWeb;

  const VoiceModelDownloadSheet({super.key, this.isWeb});

  /// Displays the download prompt modal bottom sheet.
  static Future<void> show(BuildContext context, {bool? isWeb}) async {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: isDark ? AppColors.darkSurface : AppColors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: AppBorderRadius.xlarge),
      ),
      builder: (ctx) => VoiceModelDownloadSheet(isWeb: isWeb),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final effectiveIsWeb = isWeb ?? kIsWeb;
    final accent = isDark ? AppColors.emerald400 : AppColors.emerald700;
    final secondaryText = isDark
        ? AppColors.darkTextSecondary
        : AppColors.gray600;

    return AnimatedBuilder(
      animation: ModelManagementService.instance,
      builder: (context, _) {
        final modelService = ModelManagementService.instance;
        final isDownloading = modelService.isDownloading;
        final isVerifying = modelService.status == ModelPackStatus.verifying;
        final isActive = isDownloading || isVerifying;

        return SafeArea(
          child: SingleChildScrollView(
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.xxl,
                vertical: AppSpacing.lg,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // Drag Handle
                  Center(
                    child: Container(
                      width: 40,
                      height: 4,
                      margin: const EdgeInsets.only(bottom: AppSpacing.lg),
                      decoration: BoxDecoration(
                        color: isDark
                            ? AppColors.darkBorder
                            : AppColors.gray300,
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  ),

                  // Title Header
                  Semantics(
                    header: true,
                    child: Text(
                      effectiveIsWeb
                          ? 'Web speech engine ready'
                          : (isActive
                                ? (isVerifying
                                      ? 'Verifying AI model pack…'
                                      : 'Downloading AI model pack')
                                : 'Offline AI models required'),
                      style: AppTypography.titleLarge.copyWith(
                        color: isDark ? AppColors.darkText : AppColors.gray900,
                      ),
                      textAlign: TextAlign.center,
                    ),
                  ),
                  const SizedBox(height: AppSpacing.sm),

                  // Subtitle / Value Proposition or Status Detail
                  Text(
                    effectiveIsWeb
                        ? 'Cashflow Web uses your browser\'s built-in Web Speech API and client-side deterministic parsing with zero model downloads.'
                        : (isActive
                              ? (modelService.statusDetail.isNotEmpty
                                    ? modelService.statusDetail
                                    : 'Downloading neural weights for on-device voice journaling…')
                              : 'To protect your financial privacy, voice transaction extraction and intelligent bank SMS parsing run 100% on your device with zero cloud servers.'),
                    style: AppTypography.bodyMedium.copyWith(
                      color: isDark
                          ? AppColors.darkTextSecondary
                          : AppColors.gray600,
                      height: 1.45,
                    ),
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: AppSpacing.lg),

                  // Feature Highlights Box or Active Progress Box
                  Container(
                    padding: const EdgeInsets.all(AppSpacing.lg),
                    decoration: BoxDecoration(
                      color: isDark
                          ? AppColors.darkSurfaceElevated
                          : AppColors.gray50,
                      borderRadius: AppBorderRadius.largeBorder,
                      border: Border.all(
                        color: isDark
                            ? AppColors.darkBorder
                            : AppColors.gray200,
                      ),
                    ),
                    child: effectiveIsWeb
                        ? Column(
                            children: [
                              _buildFeatureRow(
                                icon: Icons.wifi_off_rounded,
                                title: '100% client-side & private',
                                subtitle: 'Audio and transactions never leave your browser.',
                                isDark: isDark,
                              ),
                              const SizedBox(height: AppSpacing.md),
                              _buildFeatureRow(
                                icon: Icons.speed_rounded,
                                title: 'Zero download required',
                                subtitle: 'Built-in browser Web Speech API. No 230 MB model download needed on Web.',
                                isDark: isDark,
                              ),
                              const SizedBox(height: AppSpacing.md),
                              _buildFeatureRow(
                                icon: Icons.tune_rounded,
                                title: 'Deterministic heuristic parser',
                                subtitle: 'Instant entity extraction for amounts, dates, accounts, and categories.',
                                isDark: isDark,
                              ),
                            ],
                          )
                        : isActive
                        ? Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Row(
                                mainAxisAlignment:
                                    MainAxisAlignment.spaceBetween,
                                children: [
                                  Text(
                                    isVerifying
                                        ? 'Verifying SHA-256'
                                        : 'Download progress',
                                    style: AppTypography.labelMedium.copyWith(
                                      color: isDark
                                          ? AppColors.darkText
                                          : AppColors.gray900,
                                    ),
                                  ),
                                  Text(
                                    isVerifying
                                        ? 'Integrity check'
                                        : '${(modelService.progress * 100).toStringAsFixed(0)}%',
                                    style: AppTypography.labelMedium.copyWith(
                                      fontWeight: FontWeight.w500,
                                      color: accent,
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: AppSpacing.sm),
                              ClipRRect(
                                borderRadius: AppBorderRadius.pillBorder,
                                child: LinearProgressIndicator(
                                  value: isVerifying
                                      ? null
                                      : modelService.progress,
                                  backgroundColor: isDark
                                      ? AppColors.darkBorder
                                      : AppColors.gray200,
                                  valueColor: AlwaysStoppedAnimation<Color>(
                                    accent,
                                  ),
                                  minHeight: 8,
                                ),
                              ),
                              const SizedBox(height: AppSpacing.sm),
                              Text(
                                '${(modelService.bytesDownloaded / (1024 * 1024)).toStringAsFixed(1)} MB / ${(modelService.totalBytes / (1024 * 1024)).toStringAsFixed(1)} MB',
                                style: AppTypography.bodySmall.copyWith(
                                  color: isDark
                                      ? AppColors.darkTextSecondary
                                      : AppColors.gray600,
                                ),
                                textAlign: TextAlign.right,
                              ),
                            ],
                          )
                        : Column(
                            children: [
                              _buildFeatureRow(
                                icon: Icons.wifi_off_rounded,
                                title: '100% offline & private',
                                subtitle: 'Voice audio, SMS, and transactions never leave your phone.',
                                isDark: isDark,
                              ),
                              const SizedBox(height: AppSpacing.md),
                              _buildFeatureRow(
                                icon: Icons.storage_rounded,
                                title: 'One-time download (~230 MB)',
                                subtitle: 'SmolLM2 SLM neural model powers both voice journaling and intelligent SMS parsing.',
                                isDark: isDark,
                              ),
                              const SizedBox(height: AppSpacing.md),
                              _buildFeatureRow(
                                icon: Icons.memory_rounded,
                                title: 'On-demand memory',
                                subtitle: 'Models load into RAM only while processing voice or SMS and free automatically when done.',
                                isDark: isDark,
                              ),
                            ],
                          ),
                  ),
                  const SizedBox(height: AppSpacing.xl),

                  // Primary Action
                  Semantics(
                    button: true,
                    label: effectiveIsWeb
                        ? 'Start voice journaling'
                        : (isActive
                              ? 'View download details in Settings'
                              : 'Download the AI models in Settings'),
                    child: SizedBox(
                      height: 48,
                      child: ElevatedButton.icon(
                        key: const Key('voice_model_download_settings_button'),
                        onPressed: () {
                          Navigator.of(context).pop();
                          if (effectiveIsWeb) {
                            unawaited(VoiceRecordingModal.show(context));
                          } else {
                            Navigator.of(context).push(
                              MaterialPageRoute(
                                builder: (_) => const BackupRestoreScreen(
                                  scrollToVoiceModels: true,
                                ),
                              ),
                            );
                          }
                        },
                        icon: Icon(
                          effectiveIsWeb
                              ? Icons.mic_rounded
                              : (isActive
                                    ? Icons.settings_outlined
                                    : Icons.download_rounded),
                          size: 20,
                        ),
                        label: Text(
                          effectiveIsWeb
                              ? 'Start voice journaling'
                              : (isActive
                                    ? 'View in Settings'
                                    : 'Download in Settings'),
                        ),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: accent,
                          foregroundColor: isDark
                              ? AppColors.darkBg
                              : AppColors.white,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: AppSpacing.sm),

                  // Secondary Action
                  Semantics(
                    button: true,
                    label: isActive
                        ? 'Cancel download'
                        : 'Dismiss offline model pack prompt',
                    child: SizedBox(
                      height: 48,
                      child: TextButton(
                        key: const Key('voice_model_download_cancel_button'),
                        onPressed: () {
                          if (isActive) {
                            modelService.cancelDownload();
                          } else {
                            Navigator.of(context).pop();
                          }
                        },
                        child: Text(
                          effectiveIsWeb
                              ? 'Dismiss'
                              : (isActive ? 'Cancel download' : 'Not now'),
                          style: TextStyle(color: secondaryText),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildFeatureRow({
    required IconData icon,
    required String title,
    required String subtitle,
    required bool isDark,
  }) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(
          icon,
          size: 20,
          color: isDark ? AppColors.darkTextSecondary : AppColors.gray600,
        ),
        const SizedBox(width: AppSpacing.md),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: AppTypography.bodyLarge.copyWith(
                  fontWeight: FontWeight.w500,
                  color: isDark ? AppColors.darkText : AppColors.gray900,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                subtitle,
                style: AppTypography.bodySmall.copyWith(
                  color: isDark
                      ? AppColors.darkTextSecondary
                      : AppColors.gray600,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
