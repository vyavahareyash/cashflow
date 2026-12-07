part of '../backup_restore_screen.dart';

class VoiceAiSettingsSection extends StatefulWidget {
  final bool? isWeb;
  final bool scrollToModels;

  const VoiceAiSettingsSection({
    super.key,
    this.isWeb,
    this.scrollToModels = false,
  });

  @override
  State<VoiceAiSettingsSection> createState() => _VoiceAiSettingsSectionState();
}

class _VoiceAiSettingsSectionState extends State<VoiceAiSettingsSection>
    with _SettingsFeedback {
  final GlobalKey _voiceModelSectionKey = GlobalKey();
  bool _voiceModelsWifiOnly = true;
  int _voiceModelsDiskUsage = 0;

  @override
  void initState() {
    super.initState();
    ModelManagementService.instance.addListener(_onModelManagementChanged);
    unawaited(_initModelManagement());

    if (widget.scrollToModels) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        final sectionContext = _voiceModelSectionKey.currentContext;
        if (sectionContext != null) {
          Scrollable.ensureVisible(
            sectionContext,
            duration: const Duration(milliseconds: 600),
            curve: Curves.easeInOutCubic,
            alignment: 0.05,
          );
        }
      });
    }
  }

  @override
  void dispose() {
    ModelManagementService.instance.removeListener(_onModelManagementChanged);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        KeyedSubtree(
          key: _voiceModelSectionKey,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _buildSectionHeader('Voice & SMS AI Offline Models', isDark),
              const SizedBox(height: AppSpacing.xs),
              _buildVoiceAiModelPackCard(isDark),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.xl),
        _buildSectionHeader('SMS Transaction Tracking (Offline)', isDark),
        const SizedBox(height: AppSpacing.xs),
        _buildSmsTrackingCard(isDark),
      ],
    );
  }

  void _onModelManagementChanged() {
    if (mounted) {
      unawaited(_refreshModelDiskUsage());
      setState(() {});
    }
  }

  Future<void> _initModelManagement() async {
    try {
      final db = DatabaseHelper.instance;
      final wifiOnly = await db.getVoiceModelsWifiOnly();
      await ModelManagementService.instance.checkInstalledStatus();
      final usage = await ModelManagementService.instance.getModelsDiskUsage();
      if (mounted) {
        setState(() {
          _voiceModelsWifiOnly = wifiOnly;
          _voiceModelsDiskUsage = usage;
        });
      }
    } catch (_) {}
  }

  Future<void> _refreshModelDiskUsage() async {
    try {
      final usage = await ModelManagementService.instance.getModelsDiskUsage();
      if (mounted && usage != _voiceModelsDiskUsage) {
        setState(() {
          _voiceModelsDiskUsage = usage;
        });
      }
    } catch (_) {}
  }

  // --- SMS TRANSACTION TRACKING CARD ---
  Widget _buildSmsTrackingCard(bool isDark) {
    final smsService = SmsTrackerService.instance;

    return AnimatedBuilder(
      animation: smsService,
      builder: (context, _) {
        final isEnabled = smsService.isTrackingEnabled;
        final isScanning = smsService.isScanning;
        final pendingCount = smsService.pendingSmsMessages.length;

        return CustomCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(AppSpacing.sm),
                    decoration: BoxDecoration(
                      color: AppColors.info.withValues(alpha: 0.12),
                      borderRadius: AppBorderRadius.mediumBorder,
                    ),
                    child: const Icon(
                      Icons.sms_rounded,
                      color: AppColors.info,
                      size: 20,
                    ),
                  ),
                  const SizedBox(width: AppSpacing.md),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Background SMS Tracking',
                          style: AppTypography.titleMedium,
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '100% offline parsing of bank debit/credit messages',
                          style: AppTypography.labelSmall.copyWith(
                            color: isDark
                                ? AppColors.gray400
                                : AppColors.gray600,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Switch.adaptive(
                    value: isEnabled,
                    activeTrackColor: AppColors.emerald700,
                    onChanged: (val) async {
                      if (val) {
                        final granted = await smsService.requestPermissions();
                        if (!granted && mounted) {
                          _showFeedback(
                            'SMS permissions are required to enable tracking.',
                            isError: true,
                          );
                          return;
                        }
                      }
                      await smsService.setTrackingEnabled(val);
                    },
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.md),
              Text(
                'Detects bank transactions from SMS (HDFC, SBI, ICICI, Axis, UPI) locally on your device without sending any messages over the network. Transactions are drafted for your approval in the staging sheet.',
                style: AppTypography.bodySmall.copyWith(
                  color: isDark ? AppColors.gray300 : AppColors.gray700,
                  height: 1.35,
                ),
              ),
              if (smsService.isSlmDownloaded) ...[
                const SizedBox(height: AppSpacing.md),
                const Divider(height: 1),
                const SizedBox(height: AppSpacing.sm),
                Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              const Icon(
                                Icons.auto_awesome_rounded,
                                size: 16,
                                color: AppColors.emerald600,
                              ),
                              const SizedBox(width: 6),
                              Text(
                                'Use Offline SLM for SMS',
                                style: AppTypography.bodyMedium.copyWith(
                                  fontWeight: FontWeight.w600,
                                  color: isDark
                                      ? AppColors.darkText
                                      : AppColors.gray900,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 2),
                          Text(
                            'Intelligently classifies complex messages and maps to accounts & categories',
                            style: AppTypography.labelSmall.copyWith(
                              color: isDark
                                  ? AppColors.gray400
                                  : AppColors.gray600,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Switch.adaptive(
                      key: const Key('sms_use_slm_switch'),
                      value: smsService.useSlm,
                      activeTrackColor: AppColors.emerald700,
                      onChanged: smsService.setUseSlm,
                    ),
                  ],
                ),
              ],
              const SizedBox(height: AppSpacing.md),
              const Divider(height: 1),
              const SizedBox(height: AppSpacing.md),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Wrap(
                          crossAxisAlignment: WrapCrossAlignment.center,
                          spacing: 6,
                          runSpacing: 4,
                          children: [
                            Text(
                              'Unreviewed SMS drafts',
                              style: AppTypography.labelMedium.copyWith(
                                fontWeight: FontWeight.bold,
                                color: isDark
                                    ? AppColors.darkText
                                    : AppColors.gray900,
                              ),
                            ),
                            if (smsService.isSlmActive)
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 6,
                                  vertical: 2,
                                ),
                                decoration: BoxDecoration(
                                  color: AppColors.emerald600.withValues(
                                    alpha: 0.12,
                                  ),
                                  borderRadius: AppBorderRadius.pillBorder,
                                  border: Border.all(
                                    color: AppColors.emerald600.withValues(
                                      alpha: 0.3,
                                    ),
                                    width: 1,
                                  ),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    const Icon(
                                      Icons.auto_awesome_rounded,
                                      size: 11,
                                      color: AppColors.emerald600,
                                    ),
                                    const SizedBox(width: 3),
                                    Text(
                                      'SLM AI Active',
                                      style: AppTypography.labelSmall.copyWith(
                                        color: AppColors.emerald600,
                                        fontWeight: FontWeight.bold,
                                        fontSize: 10,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                          ],
                        ),
                        Text(
                          '$pendingCount message${pendingCount == 1 ? '' : 's'} waiting for review',
                          style: AppTypography.labelSmall.copyWith(
                            color: isDark
                                ? AppColors.gray400
                                : AppColors.gray600,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  Tooltip(
                    message: smsService.isSlmDownloaded
                        ? 'Scan SMS messages using on-device SLM AI'
                        : 'Scan SMS messages (Hint: Download Offline AI Model to improve accuracy & categorization)',
                    child: OutlinedButton.icon(
                      key: const Key('sms_sync_messages_button'),
                      onPressed: (isScanning || !isEnabled)
                          ? null
                          : () => _showSmsScanOptionsDialog(isDark),
                      icon: isScanning
                          ? const SizedBox(
                              width: 14,
                              height: 14,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.sync_rounded, size: 16),
                      label: Text(isScanning ? 'Scanning...' : 'Scan Messages'),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: AppColors.info,
                        side: const BorderSide(color: AppColors.info),
                        padding: const EdgeInsets.symmetric(
                          horizontal: AppSpacing.sm,
                          vertical: AppSpacing.xs,
                        ),
                        visualDensity: VisualDensity.compact,
                      ),
                    ),
                  ),
                ],
              ),
              if (!smsService.isSlmDownloaded) ...[
                const SizedBox(height: AppSpacing.md),
                Container(
                  padding: const EdgeInsets.all(AppSpacing.sm),
                  decoration: BoxDecoration(
                    color: isDark
                        ? AppColors.darkSurfaceElevated
                        : AppColors.gray50,
                    borderRadius: AppBorderRadius.smallBorder,
                    border: Border.all(
                      color: isDark ? AppColors.darkBorder : AppColors.gray200,
                    ),
                  ),
                  child: Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(4),
                        decoration: BoxDecoration(
                          color: AppColors.emerald500.withValues(alpha: 0.15),
                          shape: BoxShape.circle,
                        ),
                        child: const Icon(
                          Icons.auto_awesome_rounded,
                          color: AppColors.emerald600,
                          size: 16,
                        ),
                      ),
                      const SizedBox(width: AppSpacing.sm),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Improve SMS Handling with SLM',
                              style: AppTypography.labelSmall.copyWith(
                                fontWeight: FontWeight.bold,
                                color: isDark
                                    ? AppColors.darkText
                                    : AppColors.gray900,
                              ),
                            ),
                            const SizedBox(height: 1),
                            Text(
                              'Download the on-device AI model to handle complex message types, extract transactions, and map them to custom accounts and categories.',
                              style: AppTypography.labelSmall.copyWith(
                                color: isDark
                                    ? AppColors.gray400
                                    : AppColors.gray600,
                                fontSize: 11,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: AppSpacing.xs),
                      TextButton(
                        key: const Key('sms_download_slm_hint_button'),
                        onPressed: () {
                          final sectionContext =
                              _voiceModelSectionKey.currentContext;
                          if (sectionContext != null) {
                            Scrollable.ensureVisible(
                              sectionContext,
                              duration: const Duration(milliseconds: 600),
                              curve: Curves.easeInOutCubic,
                            );
                          } else {
                            unawaited(VoiceModelDownloadSheet.show(context));
                          }
                        },
                        style: TextButton.styleFrom(
                          visualDensity: VisualDensity.compact,
                          foregroundColor: AppColors.emerald600,
                        ),
                        child: const Text('Download'),
                      ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        );
      },
    );
  }

  Future<void> _showSmsScanOptionsDialog(bool isDark) async {
    await showModalBottomSheet(
      context: context,
      backgroundColor: isDark ? AppColors.darkSurface : AppColors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (bottomSheetCtx) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.lg,
              vertical: AppSpacing.md,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Center(
                  child: Container(
                    width: 40,
                    height: 4,
                    decoration: BoxDecoration(
                      color: isDark ? AppColors.gray700 : AppColors.gray300,
                      borderRadius: AppBorderRadius.pillBorder,
                    ),
                  ),
                ),
                const SizedBox(height: AppSpacing.md),
                Text(
                  'Scan SMS Messages',
                  style: AppTypography.titleMedium.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: AppSpacing.xs),
                Text(
                  'Choose a timeframe or select custom dates to detect bank transactions offline.',
                  style: AppTypography.labelSmall.copyWith(
                    color: isDark ? AppColors.gray400 : AppColors.gray600,
                  ),
                ),
                const SizedBox(height: AppSpacing.sm),
                Builder(
                  builder: (_) {
                    final smsService = SmsTrackerService.instance;
                    if (smsService.isSlmActive) {
                      return Container(
                        margin: const EdgeInsets.only(bottom: AppSpacing.sm),
                        padding: const EdgeInsets.symmetric(
                          horizontal: AppSpacing.sm,
                          vertical: 6,
                        ),
                        decoration: BoxDecoration(
                          color: AppColors.emerald500.withValues(alpha: 0.1),
                          borderRadius: AppBorderRadius.smallBorder,
                          border: Border.all(
                            color: AppColors.emerald500.withValues(alpha: 0.3),
                          ),
                        ),
                        child: Row(
                          children: [
                            const Icon(
                              Icons.auto_awesome_rounded,
                              size: 16,
                              color: AppColors.emerald600,
                            ),
                            const SizedBox(width: AppSpacing.xs),
                            Expanded(
                              child: Text(
                                'SLM Active: Enhanced extraction & auto-categorization',
                                style: AppTypography.labelSmall.copyWith(
                                  color: isDark
                                      ? AppColors.emerald400
                                      : AppColors.emerald800,
                                  fontWeight: FontWeight.w600,
                                  fontSize: 11,
                                ),
                              ),
                            ),
                          ],
                        ),
                      );
                    } else if (!smsService.isSlmDownloaded) {
                      return Container(
                        margin: const EdgeInsets.only(bottom: AppSpacing.sm),
                        padding: const EdgeInsets.symmetric(
                          horizontal: AppSpacing.sm,
                          vertical: 6,
                        ),
                        decoration: BoxDecoration(
                          color: isDark
                              ? AppColors.darkSurfaceElevated
                              : AppColors.gray50,
                          borderRadius: AppBorderRadius.smallBorder,
                          border: Border.all(
                            color: isDark
                                ? AppColors.darkBorder
                                : AppColors.gray200,
                          ),
                        ),
                        child: Row(
                          children: [
                            const Icon(
                              Icons.tips_and_updates_outlined,
                              size: 16,
                              color: AppColors.emerald600,
                            ),
                            const SizedBox(width: AppSpacing.xs),
                            Expanded(
                              child: Text(
                                'Tip: Download offline SLM to improve recognition & category mapping.',
                                style: AppTypography.labelSmall.copyWith(
                                  color: isDark
                                      ? AppColors.gray400
                                      : AppColors.gray600,
                                  fontSize: 11,
                                ),
                              ),
                            ),
                          ],
                        ),
                      );
                    }
                    return const SizedBox.shrink();
                  },
                ),
                ListTile(
                  leading: const Icon(
                    Icons.today_rounded,
                    color: AppColors.info,
                  ),
                  title: const Text('Today'),
                  subtitle: const Text('Scan transactions received today'),
                  dense: true,
                  onTap: () async {
                    Navigator.pop(bottomSheetCtx);
                    final now = DateTime.now();
                    final startOfToday = DateTime(now.year, now.month, now.day);
                    await _executeScan(
                      days: 1,
                      startDate: startOfToday,
                      endDate: now,
                    );
                  },
                ),
                ListTile(
                  leading: const Icon(
                    Icons.edit_calendar_rounded,
                    color: AppColors.purple,
                  ),
                  title: const Text('Custom Date Range...'),
                  subtitle: const Text('Pick start & end date'),
                  dense: true,
                  onTap: () async {
                    Navigator.pop(bottomSheetCtx);
                    final now = DateTime.now();
                    final pickedRange = await showDateRangePicker(
                      context: context,
                      firstDate: DateTime(now.year - 2),
                      lastDate: now,
                      initialDateRange: DateTimeRange(
                        start: now.subtract(const Duration(days: 7)),
                        end: now,
                      ),
                      builder: (pickerCtx, child) {
                        return Theme(
                          data: Theme.of(pickerCtx).copyWith(
                            colorScheme: Theme.of(pickerCtx).colorScheme
                                .copyWith(primary: AppColors.emerald700),
                          ),
                          child: child!,
                        );
                      },
                    );
                    if (pickedRange != null) {
                      await _executeScan(
                        startDate: pickedRange.start,
                        endDate: pickedRange.end,
                      );
                    }
                  },
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Future<void> _executeScan({
    int days = 14,
    DateTime? startDate,
    DateTime? endDate,
  }) async {
    final smsService = SmsTrackerService.instance;
    final count = await smsService.scanInbox(
      days: days,
      startDate: startDate,
      endDate: endDate,
    );
    if (mounted) {
      if (count > 0) {
        _showFeedback('Scanned messages: found $count new transactions!');
      } else if (smsService.unreviewedDraftCount > 0) {
        _showFeedback(
          'Scan complete: no new transactions found (${smsService.unreviewedDraftCount} draft${smsService.unreviewedDraftCount == 1 ? '' : 's'} waiting for review).',
        );
      } else {
        _showFeedback('Scan complete: no new bank transactions found.');
      }
    }
  }

  // --- 4. OFFLINE VOICE AI MODEL PACK CARD ---
  Widget _buildVoiceAiModelPackCard(bool isDark) {
    final effectiveIsWeb = widget.isWeb ?? kIsWeb;
    if (effectiveIsWeb) {
      return CustomCard(
        key: const Key('voice_model_card'),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Header Row
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(AppSpacing.sm),
                  decoration: BoxDecoration(
                    color: AppColors.emerald500.withValues(alpha: 0.12),
                    borderRadius: AppBorderRadius.mediumBorder,
                  ),
                  child: const Icon(
                    Icons.graphic_eq_rounded,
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
                        'Voice AI Model Pack',
                        style: AppTypography.titleMedium,
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'Web Speech API + client-side parser (0 MB download)',
                        style: AppTypography.labelSmall.copyWith(
                          color: isDark ? AppColors.gray400 : AppColors.gray600,
                        ),
                      ),
                    ],
                  ),
                ),
                Container(
                  key: const Key('voice_model_status_badge'),
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.sm,
                    vertical: AppSpacing.xxs,
                  ),
                  decoration: BoxDecoration(
                    color: AppColors.emerald600.withValues(alpha: 0.12),
                    borderRadius: AppBorderRadius.pillBorder,
                    border: Border.all(
                      color: AppColors.emerald600.withValues(alpha: 0.3),
                      width: 1,
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(
                        Icons.check_circle_outline_rounded,
                        size: 14,
                        color: AppColors.emerald600,
                      ),
                      const SizedBox(width: 4),
                      Text(
                        'Ready (Zero Download)',
                        style: AppTypography.labelSmall.copyWith(
                          color: AppColors.emerald600,
                          fontWeight: FontWeight.w600,
                          fontSize: 11,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.md),
            const Divider(height: 1),
            const SizedBox(height: AppSpacing.md),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: Text(
                    'Local Storage Footprint',
                    style: AppTypography.bodyMedium.copyWith(
                      color: isDark ? AppColors.darkText : AppColors.gray900,
                    ),
                  ),
                ),
                const SizedBox(width: AppSpacing.sm),
                Text(
                  '0.0 MB Footprint',
                  key: const Key('voice_model_storage_text'),
                  style: AppTypography.bodyMedium.copyWith(
                    fontWeight: FontWeight.w600,
                    color: AppColors.emerald600,
                  ),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.md),
            Container(
              key: const Key('web_speech_active_banner'),
              padding: const EdgeInsets.all(AppSpacing.sm),
              decoration: BoxDecoration(
                color: AppColors.emerald500.withValues(alpha: 0.08),
                borderRadius: AppBorderRadius.smallBorder,
                border: Border.all(
                  color: AppColors.emerald500.withValues(alpha: 0.25),
                ),
              ),
              child: Row(
                children: [
                  const Icon(
                    Icons.mic_none_rounded,
                    color: AppColors.emerald600,
                    size: 20,
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  Expanded(
                    child: Text(
                      'Browser-native Web Speech recognition is active. '
                      'Speech transcription and transaction extraction run directly in your browser with zero model downloads.',
                      style: AppTypography.labelSmall.copyWith(
                        color: isDark ? AppColors.gray300 : AppColors.gray700,
                        height: 1.35,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      );
    }

    final modelService = ModelManagementService.instance;
    final status = modelService.status;
    final isInstalled = status == ModelPackStatus.installed;
    final isDownloading = status == ModelPackStatus.downloading;
    final isVerifying = status == ModelPackStatus.verifying;

    String statusLabel;
    Color statusColor;
    IconData statusIcon;

    switch (status) {
      case ModelPackStatus.installed:
        statusLabel = 'Installed & Ready';
        statusColor = AppColors.emerald600;
        statusIcon = Icons.check_circle_outline_rounded;
        break;
      case ModelPackStatus.downloading:
        statusLabel =
            'Downloading ${(modelService.progress * 100).toStringAsFixed(0)}%';
        statusColor = Colors.blue;
        statusIcon = Icons.downloading_rounded;
        break;
      case ModelPackStatus.verifying:
        statusLabel = 'Verifying SHA-256...';
        statusColor = Colors.orange;
        statusIcon = Icons.security_rounded;
        break;
      case ModelPackStatus.checking:
        statusLabel = 'Checking...';
        statusColor = AppColors.gray500;
        statusIcon = Icons.hourglass_top_rounded;
        break;
      case ModelPackStatus.error:
        statusLabel = 'Download Error';
        statusColor = AppColors.danger;
        statusIcon = Icons.error_outline_rounded;
        break;
      case ModelPackStatus.notInstalled:
        statusLabel = 'Not Installed';
        statusColor = isDark ? AppColors.gray400 : AppColors.gray600;
        statusIcon = Icons.cloud_download_outlined;
        break;
    }

    final usageMb = (_voiceModelsDiskUsage / (1024 * 1024)).toStringAsFixed(1);

    return CustomCard(
      key: const Key('voice_model_card'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Header Row
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(AppSpacing.sm),
                decoration: BoxDecoration(
                  color: AppColors.emerald500.withValues(alpha: 0.12),
                  borderRadius: AppBorderRadius.mediumBorder,
                ),
                child: const Icon(
                  Icons.graphic_eq_rounded,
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
                      'Voice & SMS AI Model Pack',
                      style: AppTypography.titleMedium,
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'On-device SmolLM2 neural model (~270 MB) for voice & bank SMS',
                      style: AppTypography.labelSmall.copyWith(
                        color: isDark ? AppColors.gray400 : AppColors.gray600,
                      ),
                    ),
                  ],
                ),
              ),
              // Status Badge
              Container(
                key: const Key('voice_model_status_badge'),
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.sm,
                  vertical: AppSpacing.xxs,
                ),
                decoration: BoxDecoration(
                  color: statusColor.withValues(alpha: 0.12),
                  borderRadius: AppBorderRadius.pillBorder,
                  border: Border.all(
                    color: statusColor.withValues(alpha: 0.3),
                    width: 1,
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(statusIcon, size: 14, color: statusColor),
                    const SizedBox(width: 4),
                    Text(
                      statusLabel,
                      style: AppTypography.labelSmall.copyWith(
                        color: statusColor,
                        fontWeight: FontWeight.w600,
                        fontSize: 11,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),

          const SizedBox(height: AppSpacing.md),
          const Divider(height: 1),
          const SizedBox(height: AppSpacing.md),

          // Details summary: storage usage & zero-cloud guarantee
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Text(
                  'Local Storage Footprint',
                  style: AppTypography.bodyMedium.copyWith(
                    color: isDark ? AppColors.darkText : AppColors.gray900,
                  ),
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              Text(
                isInstalled ? '$usageMb MB' : '0 MB (Purely optional)',
                key: const Key('voice_model_storage_text'),
                style: AppTypography.bodyMedium.copyWith(
                  fontWeight: FontWeight.w600,
                  color: isInstalled
                      ? AppColors.emerald600
                      : (isDark ? AppColors.gray400 : AppColors.gray600),
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.sm),
          Container(
            padding: const EdgeInsets.all(AppSpacing.sm),
            decoration: BoxDecoration(
              color: isDark ? AppColors.darkSurfaceElevated : AppColors.gray50,
              borderRadius: AppBorderRadius.smallBorder,
              border: Border.all(
                color: isDark ? AppColors.darkBorder : AppColors.gray200,
              ),
            ),
            child: Row(
              children: [
                const Icon(
                  Icons.auto_awesome_rounded,
                  size: 16,
                  color: AppColors.emerald600,
                ),
                const SizedBox(width: AppSpacing.xs),
                Expanded(
                  child: Text(
                    'Powers voice speech-to-draft extraction and offline bank SMS intelligence with automatic account & category mapping.',
                    style: AppTypography.labelSmall.copyWith(
                      color: isDark ? AppColors.gray300 : AppColors.gray700,
                      fontSize: 11,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.sm),

          // Download over Wi-Fi only switch
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Download over Wi-Fi only',
                      style: AppTypography.bodyMedium.copyWith(
                        color: isDark ? AppColors.darkText : AppColors.gray900,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Prevents downloading large model weights on cellular data',
                      style: AppTypography.labelSmall.copyWith(
                        color: isDark ? AppColors.gray400 : AppColors.gray600,
                      ),
                    ),
                  ],
                ),
              ),
              Switch.adaptive(
                key: const Key('voice_models_wifi_only_switch'),
                value: _voiceModelsWifiOnly,
                activeTrackColor: AppColors.emerald600,
                onChanged: isDownloading
                    ? null
                    : (val) async {
                        await DatabaseHelper.instance.setVoiceModelsWifiOnly(
                          val,
                        );
                        if (mounted) {
                          setState(() {
                            _voiceModelsWifiOnly = val;
                          });
                        }
                      },
              ),
            ],
          ),

          // Progress Bar & Details during download / verify
          if (isDownloading || isVerifying) ...[
            const SizedBox(height: AppSpacing.md),
            LinearProgressIndicator(
              key: const Key('voice_model_download_progress_bar'),
              value: isVerifying ? null : modelService.progress,
              backgroundColor: isDark
                  ? AppColors.darkBorder
                  : AppColors.gray200,
              valueColor: AlwaysStoppedAnimation<Color>(
                isVerifying ? Colors.orange : AppColors.emerald600,
              ),
              borderRadius: AppBorderRadius.smallBorder,
              minHeight: 6,
            ),
            const SizedBox(height: AppSpacing.xs),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: Text(
                    modelService.statusDetail,
                    style: AppTypography.labelSmall.copyWith(
                      color: isDark ? AppColors.gray400 : AppColors.gray600,
                      fontSize: 11,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                if (isDownloading && modelService.totalBytes > 0)
                  Text(
                    '${(modelService.bytesDownloaded / (1024 * 1024)).toStringAsFixed(1)} / ${(modelService.totalBytes / (1024 * 1024)).toStringAsFixed(1)} MB',
                    style: AppTypography.labelSmall.copyWith(
                      fontWeight: FontWeight.w600,
                      color: isDark ? AppColors.gray400 : AppColors.gray600,
                      fontSize: 11,
                    ),
                  ),
              ],
            ),
          ],

          // Error Message if any
          if (modelService.errorMessage != null && !isDownloading) ...[
            const SizedBox(height: AppSpacing.sm),
            Container(
              key: const Key('voice_model_error_banner'),
              padding: const EdgeInsets.all(AppSpacing.sm),
              decoration: BoxDecoration(
                color: AppColors.danger.withValues(alpha: 0.1),
                borderRadius: AppBorderRadius.smallBorder,
                border: Border.all(
                  color: AppColors.danger.withValues(alpha: 0.3),
                ),
              ),
              child: Row(
                children: [
                  const Icon(
                    Icons.warning_amber_rounded,
                    color: AppColors.danger,
                    size: 18,
                  ),
                  const SizedBox(width: AppSpacing.xs),
                  Expanded(
                    child: Text(
                      modelService.errorMessage!,
                      style: AppTypography.labelSmall.copyWith(
                        color: AppColors.danger,
                        fontSize: 11,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],

          const SizedBox(height: AppSpacing.md),

          // Actions
          if (isDownloading || isVerifying) ...[
            SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                key: const Key('voice_model_cancel_button'),
                onPressed: modelService.cancelDownload,
                icon: const Icon(Icons.close_rounded, size: 18),
                label: const Text('Cancel Download'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: AppColors.danger,
                  side: const BorderSide(color: AppColors.danger),
                  padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
                  shape: const RoundedRectangleBorder(
                    borderRadius: AppBorderRadius.mediumBorder,
                  ),
                ),
              ),
            ),
          ] else if (isInstalled) ...[
            SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                key: const Key('voice_model_delete_button'),
                onPressed: () => _handleDeleteModels(context, isDark),
                icon: const Icon(Icons.delete_outline_rounded, size: 18),
                label: const Text('Delete Models to Reclaim Space'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: AppColors.danger,
                  side: BorderSide(
                    color: AppColors.danger.withValues(alpha: 0.5),
                  ),
                  padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
                  shape: const RoundedRectangleBorder(
                    borderRadius: AppBorderRadius.mediumBorder,
                  ),
                ),
              ),
            ),
          ] else ...[
            SizedBox(
              width: double.infinity,
              child: ElevatedButton.icon(
                key: const Key('voice_model_download_button'),
                onPressed: () => _handleDownloadModels(context),
                icon: const Icon(Icons.download_rounded, size: 18),
                label: const Text('Download Model Pack (~270 MB)'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.emerald700,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
                  shape: const RoundedRectangleBorder(
                    borderRadius: AppBorderRadius.mediumBorder,
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Future<void> _handleDownloadModels(BuildContext context) async {
    final modelService = ModelManagementService.instance;
    final connectivity = await modelService.checkNetworkType();
    final wifiOnly = _voiceModelsWifiOnly;

    bool allowCellular = false;

    if (wifiOnly && connectivity == NetworkType.cellular) {
      if (!context.mounted) return;
      final bool? proceedOverCellular = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          key: const Key('cellular_warning_dialog'),
          title: const Row(
            children: [
              Icon(Icons.network_cell_rounded, color: Colors.orange, size: 22),
              SizedBox(width: 8),
              Expanded(child: Text('Cellular Data Warning')),
            ],
          ),
          content: const Text(
            'You are currently connected to a cellular mobile network. '
            'Downloading the Voice AI Model Pack will use approximately 270 MB of mobile data.\n\n'
            'Do you want to proceed over cellular data?',
          ),
          actions: [
            TextButton(
              key: const Key('cellular_warning_cancel_button'),
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel'),
            ),
            ElevatedButton(
              key: const Key('cellular_warning_proceed_button'),
              onPressed: () => Navigator.pop(ctx, true),
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.orange.shade800,
                foregroundColor: Colors.white,
              ),
              child: const Text('Download Anyway'),
            ),
          ],
        ),
      );

      if (proceedOverCellular != true) {
        return;
      }
      allowCellular = true;
    }

    final success = await modelService.downloadModelPack(
      allowCellular: allowCellular,
    );

    if (success && mounted) {
      _showFeedback('Voice AI Model Pack installed successfully!');
      unawaited(_refreshModelDiskUsage());
    }
  }

  Future<void> _handleDeleteModels(BuildContext context, bool isDark) async {
    final bool? confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        key: const Key('delete_models_dialog'),
        title: const Row(
          children: [
            Icon(
              Icons.delete_outline_rounded,
              color: AppColors.danger,
              size: 22,
            ),
            SizedBox(width: 8),
            Expanded(child: Text('Delete Voice AI Models?')),
          ],
        ),
        content: const Text(
          'This will delete the on-device AI model files (~270 MB) to free disk space.\n\n'
          'Manual transaction entry remains 100% functional. You can re-download models anytime.',
        ),
        actions: [
          TextButton(
            key: const Key('delete_models_cancel_button'),
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            key: const Key('delete_models_confirm_button'),
            onPressed: () => Navigator.pop(ctx, true),
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.danger,
              foregroundColor: Colors.white,
            ),
            child: const Text('Delete Models'),
          ),
        ],
      ),
    );

    if (confirm == true) {
      await ModelManagementService.instance.deleteModels();
      if (mounted) {
        _showFeedback('Voice AI Models deleted to free disk space.');
        unawaited(_refreshModelDiskUsage());
      }
    }
  }
}
