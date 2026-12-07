part of '../backup_restore_screen.dart';

class DataBackupSettingsSection extends StatefulWidget {
  const DataBackupSettingsSection({super.key});

  @override
  State<DataBackupSettingsSection> createState() =>
      _DataBackupSettingsSectionState();
}

class _DataBackupSettingsSectionState extends State<DataBackupSettingsSection>
    with _SettingsFeedback {
  bool _isProcessing = false;
  String _statusMessage = '';
  String? _lastBackupTimestamp;
  String _defaultBackupDirectory = '';
  String _effectiveBackupDirectory = '';

  @override
  void initState() {
    super.initState();
    unawaited(_loadStats());
  }

  Future<void> _loadStats() async {
    try {
      final db = DatabaseHelper.instance;
      final lastBackup = await db.getLastBackupTimestamp();
      final defaultDir = kIsWeb ? '' : await db.getDefaultBackupDirectory();
      final effectiveDir = await db.getEffectiveBackupDirectory();

      if (mounted) {
        setState(() {
          _lastBackupTimestamp = lastBackup;
          _defaultBackupDirectory = defaultDir;
          _effectiveBackupDirectory = effectiveDir;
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
        _buildSectionHeader('Backup & Data Portability', isDark),
        const SizedBox(height: AppSpacing.xs),
        _buildBackupGroupCard(isDark),
        if (_statusMessage.isNotEmpty) ...[
          const SizedBox(height: AppSpacing.md),
          Container(
            key: const Key('backup_status_message_banner'),
            padding: const EdgeInsets.all(AppSpacing.md),
            decoration: BoxDecoration(
              color: isDark
                  ? AppColors.darkSurfaceElevated
                  : AppColors.emerald50,
              border: Border.all(
                color: AppColors.emerald500.withValues(alpha: 0.3),
              ),
              borderRadius: AppBorderRadius.mediumBorder,
            ),
            child: Text(
              _statusMessage,
              textAlign: TextAlign.center,
              style: AppTypography.bodyMedium.copyWith(
                fontWeight: FontWeight.w600,
                color: isDark ? AppColors.emerald400 : AppColors.emerald800,
              ),
            ),
          ),
        ],
        const SizedBox(height: AppSpacing.xl),
        _buildSectionHeader('Live Device Sync', isDark),
        const SizedBox(height: AppSpacing.xs),
        _buildLiveSyncCard(isDark),
        const SizedBox(height: AppSpacing.xl),
        _buildSectionHeader('Demo & Testing', isDark),
        const SizedBox(height: AppSpacing.xs),
        _buildDemoDataCard(isDark),
        const SizedBox(height: AppSpacing.xxl),
        _buildSectionHeader('Danger Zone', isDark, isDanger: true),
        const SizedBox(height: AppSpacing.xs),
        _buildDangerZoneCard(isDark),
      ],
    );
  }

  Future<void> _showExportDialog(bool isDark) async {
    final db = DatabaseHelper.instance;
    final defaultDir = _defaultBackupDirectory.isNotEmpty
        ? _defaultBackupDirectory
        : (kIsWeb ? '' : await db.getDefaultBackupDirectory());
    final selectedDirectory = _effectiveBackupDirectory.isNotEmpty
        ? _effectiveBackupDirectory
        : (kIsWeb ? '' : await db.getEffectiveBackupDirectory());

    if (!mounted) return;

    final result = await showDialog<ExportDialogResult>(
      context: context,
      builder: (dialogCtx) => ExportBackupDialog(
        isDark: isDark,
        defaultDirectory: defaultDir,
        initialDirectory: selectedDirectory,
      ),
    );

    if (result != null) {
      if (!kIsWeb) {
        if (result.directory == defaultDir) {
          await DatabaseHelper.instance.setCustomBackupPath(null);
        } else {
          await DatabaseHelper.instance.setCustomBackupPath(result.directory);
        }
      }
      await _executeExport(result.format, result.directory, result.fileName);
    }
  }

  Future<void> _executeExport(
    ExportFormat format,
    String directory,
    String fileName,
  ) async {
    setState(() {
      _isProcessing = true;
      _statusMessage = 'Exporting ${format.name.toUpperCase()}...';
    });

    String? path;
    switch (format) {
      case ExportFormat.sqlite:
        path = await DatabaseHelper.instance.exportDatabase(
          destinationDirectory: directory.isEmpty ? null : directory,
          fileName: fileName,
        );
        break;
      case ExportFormat.json:
        path = await DatabaseHelper.instance.exportDatabaseAsJSON(
          destinationDirectory: directory.isEmpty ? null : directory,
          fileName: fileName,
        );
        break;
      case ExportFormat.csv:
        path = await DatabaseHelper.instance.exportTransactionsAsCSV(
          destinationDirectory: directory.isEmpty ? null : directory,
          fileName: fileName,
        );
        break;
    }

    if (mounted) {
      setState(() {
        _isProcessing = false;
        _statusMessage = path != null
            ? 'Backup exported successfully to:\n$path'
            : 'Export cancelled or failed';
      });
      _showFeedback(
        path != null
            ? '${format.name.toUpperCase()} exported successfully!'
            : 'Export cancelled or failed',
        isError: path == null,
      );
    }
    unawaited(_loadStats());
  }

  Future<void> _showImportDialog(bool isDark) async {
    await showDialog<void>(
      context: context,
      builder: (dialogCtx) => AlertDialog(
        backgroundColor: isDark ? AppColors.darkSurface : AppColors.white,
        title: Text(
          'Import & Restore Data',
          style: AppTypography.titleMedium.copyWith(
            fontWeight: FontWeight.bold,
          ),
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Select the backup file format you want to restore:',
              style: AppTypography.labelSmall.copyWith(
                color: isDark ? AppColors.gray400 : AppColors.gray600,
              ),
            ),
            const SizedBox(height: AppSpacing.sm),
            _buildDialogOptionTile(
              icon: Icons.storage_rounded,
              iconColor: AppColors.emerald700,
              title: 'SQLite Database (.db)',
              subtitle: 'Full binary database restore',
              isDark: isDark,
              onTap: () {
                Navigator.of(dialogCtx).pop();
                unawaited(_handleImport());
              },
            ),
            const Divider(height: 1),
            _buildDialogOptionTile(
              icon: Icons.data_object_rounded,
              iconColor: AppColors.purple,
              title: 'JSON Backup (.json)',
              subtitle: 'Restore accounts, categories & transactions',
              isDark: isDark,
              onTap: () {
                Navigator.of(dialogCtx).pop();
                unawaited(_handleImportJSON());
              },
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogCtx).pop(),
            child: const Text('Cancel'),
          ),
        ],
      ),
    );
  }

  Widget _buildDialogOptionTile({
    required IconData icon,
    required Color iconColor,
    required String title,
    required String subtitle,
    required bool isDark,
    required VoidCallback onTap,
  }) {
    return Material(
      color: Colors.transparent,
      child: ListTile(
        onTap: onTap,
        dense: true,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.xs,
          vertical: AppSpacing.xxs,
        ),
        leading: Container(
          padding: const EdgeInsets.all(AppSpacing.xs),
          decoration: BoxDecoration(
            color: iconColor.withValues(alpha: 0.12),
            borderRadius: AppBorderRadius.smallBorder,
          ),
          child: Icon(icon, color: iconColor, size: 20),
        ),
        title: Text(
          title,
          style: AppTypography.labelLarge.copyWith(
            fontWeight: FontWeight.w600,
            color: isDark ? AppColors.darkText : AppColors.gray900,
          ),
        ),
        subtitle: Text(
          subtitle,
          style: AppTypography.labelSmall.copyWith(
            color: isDark ? AppColors.gray400 : AppColors.gray600,
            fontSize: 11,
          ),
        ),
        trailing: const Icon(
          Icons.chevron_right_rounded,
          size: 18,
          color: AppColors.gray400,
        ),
      ),
    );
  }

  Future<void> _handleImport() async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Replace Database?'),
        content: const Text(
          'This will permanently replace ALL your current data '
          '(accounts, transactions, goals, budgets) with the imported file.\n\n'
          'This action cannot be undone.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            style: TextButton.styleFrom(foregroundColor: Colors.red),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Replace Everything'),
          ),
        ],
      ),
    );
    if (confirm != true) return;

    setState(() {
      _isProcessing = true;
      _statusMessage = 'Importing database...';
    });

    final success = await DatabaseHelper.instance.importDatabase();

    if (mounted) {
      final error = DatabaseHelper.instance.lastImportError;
      setState(() {
        _isProcessing = false;
        _statusMessage = success
            ? 'Database imported successfully! Please refresh screens.'
            : (error ?? 'Import cancelled');
      });
      _showFeedback(
        success
            ? 'Database imported successfully! Screens updated.'
            : (error ?? 'Import cancelled'),
        isError: !success && error != null,
      );
    }
    unawaited(_loadStats());
  }

  Future<void> _handleImportJSON() async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Replace All Data?'),
        content: const Text(
          'This will permanently delete ALL your current data '
          'and replace it with the imported JSON.\n\n'
          'This action cannot be undone.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            style: TextButton.styleFrom(foregroundColor: Colors.red),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Replace Everything'),
          ),
        ],
      ),
    );
    if (confirm != true) return;

    setState(() {
      _isProcessing = true;
      _statusMessage = 'Importing JSON...';
    });

    final success = await DatabaseHelper.instance.importDatabaseFromJSON();

    if (mounted) {
      setState(() {
        _isProcessing = false;
        _statusMessage = success
            ? 'JSON imported successfully!'
            : 'JSON import cancelled or failed';
      });
      _showFeedback(
        success
            ? 'JSON data imported successfully!'
            : 'JSON import cancelled or failed',
        isError: !success,
      );
    }
    unawaited(_loadStats());
  }

  Future<void> _handleSeedDemoData() async {
    final bool? confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Populate Sample Demo Finances?'),
        content: const Text(
          'This will reset your current local data and load a rich set of realistic accounts, monthly budgets, sinking funds, and transactions to test all features.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.emerald700,
              foregroundColor: Colors.white,
            ),
            child: const Text('Load Demo Data'),
          ),
        ],
      ),
    );

    if (confirm == true) {
      setState(() {
        _isProcessing = true;
        _statusMessage = 'Populating sample finances...';
      });

      try {
        await DatabaseHelper.instance.seedSampleData();
        if (mounted) {
          setState(() {
            _isProcessing = false;
            _statusMessage = 'Sample finances populated successfully!';
          });
          _showFeedback('Sample finances populated successfully!');
        }
        unawaited(_loadStats());
      } catch (e) {
        if (mounted) {
          setState(() {
            _isProcessing = false;
            _statusMessage = 'Failed to load sample data: $e';
          });
          _showFeedback('Failed to load sample data: $e', isError: true);
        }
      }
    }
  }

  Future<void> _handleReset() async {
    final bool? confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Row(
          children: [
            Icon(
              Icons.warning_amber_rounded,
              color: AppColors.danger,
              size: 24,
            ),
            SizedBox(width: 8),
            Expanded(child: Text('Reset All Data?')),
          ],
        ),
        content: const Text(
          'This will permanently delete all accounts, transactions, budget categories, and sinking funds from your device.\n\nThis action cannot be undone.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.danger,
              foregroundColor: Colors.white,
            ),
            child: const Text('Yes, Erase Everything'),
          ),
        ],
      ),
    );

    if (confirm == true) {
      setState(() {
        _isProcessing = true;
        _statusMessage = 'Resetting database...';
      });

      try {
        await DatabaseHelper.instance.resetDatabase();
        await DatabaseHelper.instance.seedDatabase();
        if (mounted) {
          setState(() {
            _isProcessing = false;
            _statusMessage = 'Database reset successfully!';
          });
          _showFeedback('Database reset successfully!');
        }
        unawaited(_loadStats());
      } catch (e) {
        if (mounted) {
          setState(() {
            _isProcessing = false;
            _statusMessage = 'Reset failed: $e';
          });
          _showFeedback('Reset failed: $e', isError: true);
        }
      }
    }
  }

  Widget _buildLiveSyncCard(bool isDark) {
    return ValueListenableBuilder<SyncStatus>(
      valueListenable: LiveSyncService.instance.statusNotifier,
      builder: (context, status, _) {
        final isConnected = status == SyncStatus.connected;
        final peerName =
            LiveSyncService.instance.peerDeviceNameNotifier.value ?? 'Device';

        return CustomCard(
          onTap: () {
            Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => const LiveSyncScreen()),
            );
          },
          padding: const EdgeInsets.all(AppSpacing.md),
          child: Row(
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color:
                      (isConnected ? AppColors.emerald500 : AppColors.gray500)
                          .withValues(alpha: isDark ? 0.2 : 0.1),
                  borderRadius: AppBorderRadius.mediumBorder,
                ),
                child: Icon(
                  isConnected ? Icons.sync_alt_rounded : Icons.devices_rounded,
                  color: isConnected ? AppColors.emerald600 : AppColors.gray600,
                  size: 24,
                ),
              ),
              const SizedBox(width: AppSpacing.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Text(
                          'Live Device Sync',
                          style: AppTypography.titleMedium.copyWith(
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        const SizedBox(width: AppSpacing.xs),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color:
                                (isConnected
                                        ? AppColors.emerald500
                                        : AppColors.gray400)
                                    .withValues(alpha: 0.2),
                            borderRadius: BorderRadius.circular(4),
                          ),
                          child: Text(
                            isConnected ? 'ACTIVE' : 'P2P',
                            style: AppTypography.bodySmall.copyWith(
                              fontSize: 10,
                              fontWeight: FontWeight.bold,
                              color: isConnected
                                  ? AppColors.emerald600
                                  : AppColors.gray600,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      isConnected
                          ? 'Synced live with $peerName'
                          : 'Pair desktop & mobile over Wi-Fi / Hotspot',
                      style: AppTypography.bodySmall.copyWith(
                        color: isDark ? AppColors.gray400 : AppColors.gray600,
                      ),
                    ),
                  ],
                ),
              ),
              Icon(
                Icons.chevron_right_rounded,
                color: isDark ? AppColors.gray500 : AppColors.gray400,
              ),
            ],
          ),
        );
      },
    );
  }

  // --- 3. BACKUP GROUP CARD ---
  Widget _buildBackupGroupCard(bool isDark) {
    final freshnessText = _formatBackupFreshness(_lastBackupTimestamp);
    final hasBackup =
        _lastBackupTimestamp != null && _lastBackupTimestamp!.isNotEmpty;

    return CustomCard(
      padding: EdgeInsets.zero,
      child: Column(
        children: [
          // Backup Freshness Header
          Container(
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.lg,
              vertical: AppSpacing.md,
            ),
            decoration: BoxDecoration(
              color: (hasBackup ? AppColors.emerald600 : AppColors.gray500)
                  .withValues(alpha: isDark ? 0.12 : 0.08),
              borderRadius: const BorderRadius.vertical(
                top: AppBorderRadius.large,
              ),
            ),
            child: Row(
              children: [
                Icon(
                  hasBackup
                      ? Icons.cloud_done_rounded
                      : Icons.cloud_off_rounded,
                  size: 20,
                  color: hasBackup
                      ? AppColors.emerald600
                      : (isDark ? AppColors.gray400 : AppColors.gray500),
                ),
                const SizedBox(width: AppSpacing.md),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Backup Status',
                        style: AppTypography.labelSmall.copyWith(
                          color: isDark ? AppColors.gray400 : AppColors.gray600,
                          fontSize: 10,
                        ),
                      ),
                      Text(
                        hasBackup
                            ? 'Last backup: $freshnessText'
                            : 'No backups created yet',
                        style: AppTypography.labelMedium.copyWith(
                          fontWeight: FontWeight.w600,
                          color: hasBackup
                              ? (isDark
                                    ? AppColors.emerald400
                                    : AppColors.emerald800)
                              : (isDark
                                    ? AppColors.gray400
                                    : AppColors.gray600),
                        ),
                      ),
                    ],
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.sm,
                    vertical: AppSpacing.xxs,
                  ),
                  decoration: BoxDecoration(
                    color:
                        (hasBackup ? AppColors.emerald600 : AppColors.gray500)
                            .withValues(alpha: 0.15),
                    borderRadius: AppBorderRadius.pillBorder,
                  ),
                  child: Text(
                    hasBackup ? 'Active' : 'Unsaved',
                    style: AppTypography.labelSmall.copyWith(
                      color: hasBackup
                          ? AppColors.emerald600
                          : (isDark ? AppColors.gray400 : AppColors.gray600),
                      fontWeight: FontWeight.bold,
                      fontSize: 10,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const Divider(height: 1),
          if (_isProcessing)
            const LinearProgressIndicator(
              minHeight: 3,
              backgroundColor: Colors.transparent,
              color: AppColors.emerald600,
            ),
          _buildSettingsTile(
            key: const Key('backup_export_tile'),
            icon: Icons.file_download_outlined,
            iconColor: AppColors.emerald700,
            title: 'Export Data & Backups',
            subtitle: 'Export as SQLite (.db), JSON, or CSV spreadsheet',
            onTap: _isProcessing ? null : () => _showExportDialog(isDark),
            isDark: isDark,
          ),
          const Divider(height: 1),
          _buildSettingsTile(
            key: const Key('backup_import_tile'),
            icon: Icons.file_upload_outlined,
            iconColor: AppColors.info,
            title: 'Import & Restore Data',
            subtitle: 'Restore from SQLite (.db) or JSON backup',
            onTap: _isProcessing ? null : () => _showImportDialog(isDark),
            isDark: isDark,
          ),
          if (!kIsWeb) ...[
            const Divider(height: 1),
            _buildSettingsTile(
              key: const Key('settings_default_export_directory_tile'),
              icon: Icons.folder_open_rounded,
              iconColor: AppColors.purple,
              title: 'Default Export Directory',
              subtitle: _effectiveBackupDirectory.isNotEmpty
                  ? _effectiveBackupDirectory
                  : (_defaultBackupDirectory.isNotEmpty
                        ? _defaultBackupDirectory
                        : 'System default directory'),
              onTap: _isProcessing
                  ? null
                  : () => _showConfigureDirectoryDialog(isDark),
              isDark: isDark,
            ),
          ],
        ],
      ),
    );
  }

  // --- 4. DEMO DATA CARD ---
  Widget _buildDemoDataCard(bool isDark) {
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
                  borderRadius: AppBorderRadius.smallBorder,
                ),
                child: const Icon(
                  Icons.auto_awesome_rounded,
                  color: AppColors.emerald600,
                  size: 22,
                ),
              ),
              const SizedBox(width: AppSpacing.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Load Sample Financial Data',
                      style: AppTypography.titleMedium.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    Text(
                      'Quickly test charts, budget pace, and goals',
                      style: AppTypography.labelSmall.copyWith(
                        color: isDark ? AppColors.gray400 : AppColors.gray600,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.md),
          Text(
            'Populates sample HDFC & SBI accounts, credit cards with backed & unbacked reserves, income, transfers, categorized expenses, goal activity, and history across multiple months.',
            style: AppTypography.bodyMedium.copyWith(
              color: isDark ? AppColors.gray300 : AppColors.gray700,
              fontSize: 13,
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          SizedBox(
            width: double.infinity,
            height: AppComponentSizes.buttonHeightMedium,
            child: ElevatedButton.icon(
              onPressed: _isProcessing ? null : _handleSeedDemoData,
              icon: const Icon(Icons.dataset_rounded, size: 18),
              label: const Text('Populate Sample Data'),
              style: ElevatedButton.styleFrom(
                backgroundColor: isDark
                    ? AppColors.emerald900.withValues(alpha: 0.6)
                    : AppColors.emerald50,
                foregroundColor: isDark
                    ? AppColors.emerald300
                    : AppColors.emerald800,
                elevation: 0,
                shape: RoundedRectangleBorder(
                  borderRadius: AppBorderRadius.mediumBorder,
                  side: BorderSide(
                    color: isDark ? AppColors.emerald700 : AppColors.emerald200,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  // --- 5. DANGER ZONE CARD ---
  Widget _buildDangerZoneCard(bool isDark) {
    return Container(
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF200E11) : const Color(0xFFFFF1F2),
        borderRadius: AppBorderRadius.largeBorder,
        border: Border.all(
          color: isDark
              ? AppColors.danger.withValues(alpha: 0.4)
              : const Color(0xFFFECDD3),
          width: 1.5,
        ),
      ),
      padding: const EdgeInsets.all(AppSpacing.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(AppSpacing.xs + 2),
                decoration: BoxDecoration(
                  color: AppColors.danger.withValues(alpha: 0.15),
                  shape: BoxShape.circle,
                ),
                child: const Icon(
                  Icons.delete_forever_rounded,
                  color: AppColors.danger,
                  size: 20,
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              const Text(
                'Erase All Local Data',
                style: TextStyle(
                  color: AppColors.danger,
                  fontWeight: FontWeight.bold,
                  fontSize: 16,
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.sm),
          Text(
            'Permanently deletes all bank balances, sinking fund goals, monthly budgets, and transaction ledgers from this device.',
            style: TextStyle(
              color: isDark ? const Color(0xFFFCA5A5) : const Color(0xFF991B1B),
              fontSize: 13,
              height: 1.35,
            ),
          ),
          const SizedBox(height: AppSpacing.lg),
          SizedBox(
            width: double.infinity,
            height: AppComponentSizes.buttonHeightMedium,
            child: ElevatedButton.icon(
              onPressed: _isProcessing ? null : _handleReset,
              icon: const Icon(
                Icons.delete_forever_rounded,
                size: 18,
                color: Colors.white,
              ),
              label: const Text(
                'Reset All App Data',
                style: TextStyle(
                  fontWeight: FontWeight.bold,
                  color: Colors.white,
                ),
              ),
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.danger,
                foregroundColor: Colors.white,
                elevation: 0,
                shape: const RoundedRectangleBorder(
                  borderRadius: AppBorderRadius.mediumBorder,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _showConfigureDirectoryDialog(bool isDark) async {
    final customPath = await DatabaseHelper.instance.getCustomBackupPath();
    final isCustom = customPath != null && customPath.trim().isNotEmpty;
    final currentDir = _effectiveBackupDirectory.isNotEmpty
        ? _effectiveBackupDirectory
        : await DatabaseHelper.instance.getEffectiveBackupDirectory();

    if (!mounted) return;

    await showDialog<void>(
      context: context,
      builder: (dialogCtx) => AlertDialog(
        backgroundColor: isDark ? AppColors.darkSurface : AppColors.white,
        title: Text(
          'Default Export Directory',
          style: AppTypography.titleMedium.copyWith(
            fontWeight: FontWeight.bold,
          ),
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Configured folder for database backups and CSV exports:',
              style: AppTypography.labelSmall.copyWith(
                color: isDark ? AppColors.gray400 : AppColors.gray600,
              ),
            ),
            const SizedBox(height: AppSpacing.sm),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(AppSpacing.sm),
              decoration: BoxDecoration(
                color: isDark
                    ? AppColors.darkSurfaceElevated
                    : AppColors.gray100,
                borderRadius: AppBorderRadius.smallBorder,
                border: Border.all(
                  color: isDark ? AppColors.gray700 : AppColors.gray300,
                ),
              ),
              child: Text(
                currentDir,
                key: const Key('settings_current_export_directory_text'),
                style: AppTypography.labelSmall.copyWith(
                  fontFamily: 'monospace',
                ),
              ),
            ),
          ],
        ),
        actions: [
          if (isCustom)
            TextButton.icon(
              key: const Key('settings_reset_export_directory_button'),
              icon: const Icon(Icons.refresh_rounded, size: 18),
              label: const Text('Reset to Default'),
              onPressed: () async {
                await DatabaseHelper.instance.setCustomBackupPath(null);
                await _loadStats();
                if (dialogCtx.mounted) {
                  Navigator.of(dialogCtx).pop();
                }
                _showFeedback(
                  'Reset export directory to system default',
                  isSuccess: true,
                );
              },
            ),
          FilledButton.icon(
            key: const Key('settings_browse_export_directory_button'),
            icon: const Icon(Icons.folder_open_rounded, size: 18),
            label: const Text('Browse Folder'),
            style: FilledButton.styleFrom(
              backgroundColor: AppColors.emerald600,
            ),
            onPressed: () async {
              final picked = await pickBackupDirectory(
                initialDirectory: currentDir,
              );
              if (picked != null && picked.trim().isNotEmpty) {
                await DatabaseHelper.instance.setCustomBackupPath(
                  picked.trim(),
                );
                await _loadStats();
                if (dialogCtx.mounted) {
                  Navigator.of(dialogCtx).pop();
                }
                _showFeedback('Export directory updated', isSuccess: true);
              }
            },
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogCtx).pop(),
            child: const Text('Done'),
          ),
        ],
      ),
    );
  }
}
