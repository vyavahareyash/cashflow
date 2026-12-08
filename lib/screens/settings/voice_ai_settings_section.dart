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
            duration: const Duration(milliseconds: 300),
            curve: Curves.easeOutCubic,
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
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _buildSectionHeader('Voice & SMS AI offline models', isDark),
              const SizedBox(height: AppSpacing.xs),
              _buildVoiceAiModelPackCard(isDark),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.xxxl),
        _buildSectionHeader('SMS transaction tracking (offline)', isDark),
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

  // --- SMS TRANSACTION TRACKING ---
  Widget _buildSmsTrackingCard(bool isDark) {
    final smsService = SmsTrackerService.instance;

    return AnimatedBuilder(
      animation: smsService,
      builder: (context, _) {
        final isEnabled = smsService.isTrackingEnabled;
        final isScanning = smsService.isScanning;
        final pendingCount = smsService.pendingSmsMessages.length;

        return _settingsGroup(isDark, [
          _settingsRow(
            icon: Icons.sms_outlined,
            title: 'Background SMS tracking',
            subtitle: '100% offline parsing of bank debit/credit messages',
            trailing: Switch.adaptive(
              value: isEnabled,
              activeTrackColor: _accent(isDark),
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
            isDark: isDark,
          ),
          _groupBlock(
            Text(
              'Detects bank transactions from SMS (HDFC, SBI, ICICI, Axis, UPI) locally on your device without sending any messages over the network. Transactions are drafted for your approval in the staging sheet.',
              style: AppTypography.bodySmall.copyWith(
                color: _textSecondary(isDark),
              ),
            ),
          ),
          if (smsService.isSlmDownloaded)
            _settingsRow(
              icon: Icons.memory_outlined,
              title: 'Use offline SLM for SMS',
              subtitle: 'Classifies complex messages and maps them to accounts & categories',
              trailing: Switch.adaptive(
                key: const Key('sms_use_slm_switch'),
                value: smsService.useSlm,
                activeTrackColor: _accent(isDark),
                onChanged: smsService.setUseSlm,
              ),
              isDark: isDark,
            ),
          _groupBlock(
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Unreviewed SMS drafts',
                            style: AppTypography.bodyMedium.copyWith(
                              fontWeight: FontWeight.w500,
                              color: _textPrimary(isDark),
                            ),
                          ),
                          Text(
                            '$pendingCount message${pendingCount == 1 ? '' : 's'} waiting for review',
                            style: AppTypography.bodySmall.copyWith(
                              color: _textSecondary(isDark),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: AppSpacing.sm),
                    Tooltip(
                      message: smsService.isSlmDownloaded
                          ? 'Scan SMS messages using on-device SLM AI'
                          : 'Scan SMS messages (download the offline AI model to improve accuracy & categorization)',
                      child: OutlinedButton.icon(
                        key: const Key('sms_sync_messages_button'),
                        onPressed: (isScanning || !isEnabled)
                            ? null
                            : () => _showSmsScanOptionsDialog(isDark),
                        icon: isScanning
                            ? const SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              )
                            : const Icon(Icons.sync_rounded, size: 16),
                        label: Text(isScanning ? 'Scanning…' : 'Scan messages'),
                      ),
                    ),
                  ],
                ),
                if (smsService.isSlmActive) ...[
                  const SizedBox(height: AppSpacing.sm),
                  _statusText('SLM AI active', AppColors.success, isDark),
                ],
              ],
            ),
          ),
          if (!smsService.isSlmDownloaded)
            _groupBlock(
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Improve SMS handling with SLM',
                          style: AppTypography.bodyMedium.copyWith(
                            fontWeight: FontWeight.w500,
                            color: _textPrimary(isDark),
                          ),
                        ),
                        const SizedBox(height: AppSpacing.xxs),
                        Text(
                          'Download the on-device AI model to handle complex message types, extract transactions, and map them to custom accounts and categories.',
                          style: AppTypography.bodySmall.copyWith(
                            color: _textSecondary(isDark),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  TextButton(
                    key: const Key('sms_download_slm_hint_button'),
                    onPressed: () {
                      final sectionContext =
                          _voiceModelSectionKey.currentContext;
                      if (sectionContext != null) {
                        Scrollable.ensureVisible(
                          sectionContext,
                          duration: const Duration(milliseconds: 300),
                          curve: Curves.easeOutCubic,
                        );
                      } else {
                        unawaited(VoiceModelDownloadSheet.show(context));
                      }
                    },
                    child: const Text('Download'),
                  ),
                ],
              ),
            ),
        ]);
      },
    );
  }

  Future<void> _showSmsScanOptionsDialog(bool isDark) async {
    await showModalBottomSheet(
      context: context,
      backgroundColor: isDark ? AppColors.darkSurface : AppColors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: AppBorderRadius.xlarge),
      ),
      builder: (bottomSheetCtx) {
        final smsService = SmsTrackerService.instance;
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
                _sheetHandle(isDark),
                const SizedBox(height: AppSpacing.md),
                const Text(
                  'Scan SMS messages',
                  style: AppTypography.titleLarge,
                ),
                const SizedBox(height: AppSpacing.xs),
                Text(
                  'Choose a timeframe or select custom dates to detect bank transactions offline.',
                  style: AppTypography.bodySmall.copyWith(
                    color: _textSecondary(isDark),
                  ),
                ),
                const SizedBox(height: AppSpacing.md),
                if (smsService.isSlmActive) ...[
                  _statusText(
                    'SLM active: enhanced extraction & auto-categorization',
                    AppColors.success,
                    isDark,
                  ),
                  const SizedBox(height: AppSpacing.sm),
                ] else if (!smsService.isSlmDownloaded) ...[
                  _mutedNote(
                    'Tip: download the offline SLM to improve recognition & category mapping',
                    isDark,
                    icon: Icons.info_outline_rounded,
                  ),
                  const SizedBox(height: AppSpacing.sm),
                ],
                ListTile(
                  leading: Icon(
                    Icons.today_outlined,
                    size: 20,
                    color: _textSecondary(isDark),
                  ),
                  title: const Text('Today'),
                  subtitle: const Text('Scan transactions received today'),
                  dense: true,
                  contentPadding: EdgeInsets.zero,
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
                  leading: Icon(
                    Icons.edit_calendar_outlined,
                    size: 20,
                    color: _textSecondary(isDark),
                  ),
                  title: const Text('Custom date range…'),
                  subtitle: const Text('Pick start & end date'),
                  dense: true,
                  contentPadding: EdgeInsets.zero,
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
        _showFeedback('Scanned messages: found $count new transactions');
      } else if (smsService.unreviewedDraftCount > 0) {
        _showFeedback(
          'Scan complete: no new transactions found (${smsService.unreviewedDraftCount} draft${smsService.unreviewedDraftCount == 1 ? '' : 's'} waiting for review).',
        );
      } else {
        _showFeedback('Scan complete: no new bank transactions found.');
      }
    }
  }

  Widget _modelPackHeader(String title, String subtitle, bool isDark) {
    return _settingsRow(
      icon: Icons.graphic_eq_rounded,
      title: title,
      subtitle: subtitle,
      isDark: isDark,
    );
  }

  Widget _storageRow(String value, Color color, bool isDark) {
    return _settingsRow(
      icon: Icons.sd_storage_outlined,
      title: 'Local storage footprint',
      trailing: Text(
        value,
        key: const Key('voice_model_storage_text'),
        style: AppTypography.bodyMedium.copyWith(
          fontWeight: FontWeight.w500,
          color: color,
        ),
      ),
      isDark: isDark,
    );
  }

  // --- 4. OFFLINE VOICE AI MODEL PACK ---
  Widget _buildVoiceAiModelPackCard(bool isDark) {
    final effectiveIsWeb = widget.isWeb ?? kIsWeb;
    if (effectiveIsWeb) {
      return _settingsGroup(key: const Key('voice_model_card'), isDark, [
        _modelPackHeader(
          'Voice AI model pack',
          'Web Speech API + client-side parser (0 MB download)',
          isDark,
        ),
        _settingsRow(
          icon: Icons.check_circle_outline_rounded,
          title: 'Status',
          trailing: _statusText(
            'Ready (zero download)',
            AppColors.success,
            isDark,
            key: const Key('voice_model_status_badge'),
          ),
          isDark: isDark,
        ),
        _storageRow('0.0 MB footprint', _textPrimary(isDark), isDark),
        _groupBlock(
          _mutedNote(
            'Browser-native Web Speech recognition is active. '
            'Speech transcription and transaction extraction run directly in your browser with zero model downloads.',
            isDark,
            icon: Icons.mic_none_rounded,
            key: const Key('web_speech_active_banner'),
          ),
        ),
      ]);
    }

    final modelService = ModelManagementService.instance;
    final status = modelService.status;
    final isInstalled = status == ModelPackStatus.installed;
    final isDownloading = status == ModelPackStatus.downloading;
    final isVerifying = status == ModelPackStatus.verifying;

    String statusLabel;
    Color statusColor;

    switch (status) {
      case ModelPackStatus.installed:
        statusLabel = 'Installed & ready';
        statusColor = AppColors.success;
        break;
      case ModelPackStatus.downloading:
        statusLabel =
            'Downloading ${(modelService.progress * 100).toStringAsFixed(0)}%';
        statusColor = _accent(isDark);
        break;
      case ModelPackStatus.verifying:
        statusLabel = 'Verifying SHA-256…';
        statusColor = AppColors.warning;
        break;
      case ModelPackStatus.checking:
        statusLabel = 'Checking…';
        statusColor = _textMuted(isDark);
        break;
      case ModelPackStatus.error:
        statusLabel = 'Download error';
        statusColor = AppColors.danger;
        break;
      case ModelPackStatus.notInstalled:
        statusLabel = 'Not installed';
        statusColor = _textMuted(isDark);
        break;
    }

    final usageMb = (_voiceModelsDiskUsage / (1024 * 1024)).toStringAsFixed(1);

    return _settingsGroup(key: const Key('voice_model_card'), isDark, [
      _modelPackHeader(
        'Voice & SMS AI model pack',
        'On-device SmolLM2 neural model (~270 MB) for voice & bank SMS',
        isDark,
      ),
      _settingsRow(
        icon: Icons.info_outline_rounded,
        title: 'Status',
        trailing: _statusText(
          statusLabel,
          statusColor,
          isDark,
          key: const Key('voice_model_status_badge'),
        ),
        isDark: isDark,
      ),
      _storageRow(
        isInstalled ? '$usageMb MB' : '0 MB (purely optional)',
        isInstalled ? _textPrimary(isDark) : _textMuted(isDark),
        isDark,
      ),
      _settingsRow(
        icon: Icons.wifi_rounded,
        title: 'Download over Wi-Fi only',
        subtitle: 'Prevents downloading large model weights on cellular data',
        trailing: Switch.adaptive(
          key: const Key('voice_models_wifi_only_switch'),
          value: _voiceModelsWifiOnly,
          activeTrackColor: _accent(isDark),
          onChanged: isDownloading
              ? null
              : (val) async {
                  await DatabaseHelper.instance.setVoiceModelsWifiOnly(val);
                  if (mounted) {
                    setState(() {
                      _voiceModelsWifiOnly = val;
                    });
                  }
                },
        ),
        isDark: isDark,
      ),
      _groupBlock(
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _mutedNote(
              'Powers voice speech-to-draft extraction and offline bank SMS intelligence with automatic account & category mapping.',
              isDark,
            ),

            // Progress bar & details during download / verify
            if (isDownloading || isVerifying) ...[
              const SizedBox(height: AppSpacing.md),
              LinearProgressIndicator(
                key: const Key('voice_model_download_progress_bar'),
                value: isVerifying ? null : modelService.progress,
                backgroundColor: _raised(isDark),
                valueColor: AlwaysStoppedAnimation<Color>(
                  isVerifying ? AppColors.warning : _accent(isDark),
                ),
                borderRadius: AppBorderRadius.pillBorder,
                minHeight: 6,
              ),
              const SizedBox(height: AppSpacing.xs),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: Text(
                      modelService.statusDetail,
                      style: AppTypography.bodySmall.copyWith(
                        color: _textSecondary(isDark),
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  if (isDownloading && modelService.totalBytes > 0)
                    Text(
                      '${(modelService.bytesDownloaded / (1024 * 1024)).toStringAsFixed(1)} / ${(modelService.totalBytes / (1024 * 1024)).toStringAsFixed(1)} MB',
                      style: AppTypography.bodySmall.copyWith(
                        color: _textSecondary(isDark),
                      ),
                    ),
                ],
              ),
            ],

            // Error message if any
            if (modelService.errorMessage != null && !isDownloading) ...[
              const SizedBox(height: AppSpacing.md),
              Row(
                key: const Key('voice_model_error_banner'),
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Icon(
                    Icons.error_outline_rounded,
                    color: AppColors.danger,
                    size: 16,
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  Expanded(
                    child: Text(
                      modelService.errorMessage!,
                      style: AppTypography.bodySmall.copyWith(
                        color: AppColors.danger,
                      ),
                    ),
                  ),
                ],
              ),
            ],

            const SizedBox(height: AppSpacing.lg),

            // Actions
            if (isDownloading || isVerifying)
              OutlinedButton.icon(
                key: const Key('voice_model_cancel_button'),
                onPressed: modelService.cancelDownload,
                icon: const Icon(Icons.close_rounded, size: 18),
                label: const Text('Cancel download'),
              )
            else if (isInstalled)
              OutlinedButton.icon(
                key: const Key('voice_model_delete_button'),
                onPressed: () => _handleDeleteModels(context, isDark),
                icon: const Icon(Icons.delete_outline_rounded, size: 18),
                label: const Text('Delete models to reclaim space'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: AppColors.danger,
                ),
              )
            else
              ElevatedButton.icon(
                key: const Key('voice_model_download_button'),
                onPressed: () => _handleDownloadModels(context),
                icon: const Icon(Icons.download_rounded, size: 18),
                label: const Text('Download model pack (~270 MB)'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: _accent(isDark),
                  foregroundColor: isDark
                      ? AppColors.emerald900
                      : AppColors.white,
                ),
              ),
          ],
        ),
      ),
    ]);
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
              Icon(
                Icons.network_cell_rounded,
                color: AppColors.warning,
                size: 20,
              ),
              SizedBox(width: 8),
              Expanded(child: Text('Cellular data warning')),
            ],
          ),
          content: const Text(
            'You are currently connected to a cellular mobile network. '
            'Downloading the voice AI model pack will use approximately 270 MB of mobile data.\n\n'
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
                backgroundColor: AppColors.warning,
                foregroundColor: Colors.white,
              ),
              child: const Text('Download anyway'),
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
      _showFeedback('Voice AI model pack installed successfully');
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
              size: 20,
            ),
            SizedBox(width: 8),
            Expanded(child: Text('Delete voice AI models?')),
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
            child: const Text('Delete models'),
          ),
        ],
      ),
    );

    if (confirm == true) {
      await ModelManagementService.instance.deleteModels();
      if (mounted) {
        _showFeedback('Voice AI models deleted to free disk space');
        unawaited(_refreshModelDiskUsage());
      }
    }
  }
}
