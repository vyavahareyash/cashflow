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
        _buildSectionHeader('Backup & data portability', isDark),
        const SizedBox(height: AppSpacing.xs),
        _buildBackupGroupCard(isDark),
        if (_statusMessage.isNotEmpty) ...[
          const SizedBox(height: AppSpacing.md),
          Container(
            key: const Key('backup_status_message_banner'),
            padding: const EdgeInsets.all(AppSpacing.md),
            decoration: BoxDecoration(
              color: _raised(isDark),
              borderRadius: AppBorderRadius.smallBorder,
            ),
            child: Text(
              _statusMessage,
              textAlign: TextAlign.center,
              style: AppTypography.bodySmall.copyWith(
                color: _textSecondary(isDark),
              ),
            ),
          ),
        ],
        const SizedBox(height: AppSpacing.xxxl),
        _buildSectionHeader('Live device sync', isDark),
        const SizedBox(height: AppSpacing.xs),
        _buildLiveSyncCard(isDark),
        const SizedBox(height: AppSpacing.xxxl),
        _buildSectionHeader('Demo & testing', isDark),
        const SizedBox(height: AppSpacing.xs),
        _buildDemoDataCard(isDark),
        const SizedBox(height: AppSpacing.xxxl),
        _buildSectionHeader('Danger zone', isDark, isDanger: true),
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
      _statusMessage = 'Exporting ${format.name.toUpperCase()}…';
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
            ? '${format.name.toUpperCase()} exported successfully'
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
        title: const Text(
          'Import & restore data',
          style: AppTypography.titleMedium,
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Select the backup file format you want to restore:',
              style: AppTypography.bodySmall.copyWith(
                color: _textSecondary(isDark),
              ),
            ),
            const SizedBox(height: AppSpacing.sm),
            _buildDialogOptionTile(
              icon: Icons.storage_outlined,
              title: 'SQLite database (.db)',
              subtitle: 'Full binary database restore',
              isDark: isDark,
              onTap: () {
                Navigator.of(dialogCtx).pop();
                unawaited(_handleImport());
              },
            ),
            Divider(height: 1, color: _hairline(isDark)),
            _buildDialogOptionTile(
              icon: Icons.data_object_rounded,
              title: 'JSON backup (.json)',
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
    required String title,
    required String subtitle,
    required bool isDark,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: AppBorderRadius.smallBorder,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 56),
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.xs,
            vertical: AppSpacing.sm,
          ),
          child: Row(
            children: [
              Icon(icon, size: 20, color: _textSecondary(isDark)),
              const SizedBox(width: AppSpacing.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: AppTypography.bodyMedium.copyWith(
                        fontWeight: FontWeight.w500,
                        color: _textPrimary(isDark),
                      ),
                    ),
                    Text(
                      subtitle,
                      style: AppTypography.bodySmall.copyWith(
                        color: _textSecondary(isDark),
                      ),
                    ),
                  ],
                ),
              ),
              Icon(
                Icons.chevron_right_rounded,
                size: 20,
                color: _textMuted(isDark),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _handleImport() async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Replace database?'),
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
            style: TextButton.styleFrom(foregroundColor: AppColors.danger),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Replace everything'),
          ),
        ],
      ),
    );
    if (confirm != true) return;

    setState(() {
      _isProcessing = true;
      _statusMessage = 'Importing database…';
    });

    final success = await DatabaseHelper.instance.importDatabase();

    if (mounted) {
      final error = DatabaseHelper.instance.lastImportError;
      setState(() {
        _isProcessing = false;
        _statusMessage = success
            ? 'Database imported successfully. Please refresh screens.'
            : (error ?? 'Import cancelled');
      });
      _showFeedback(
        success
            ? 'Database imported successfully. Screens updated.'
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
        title: const Text('Replace all data?'),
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
            style: TextButton.styleFrom(foregroundColor: AppColors.danger),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Replace everything'),
          ),
        ],
      ),
    );
    if (confirm != true) return;

    setState(() {
      _isProcessing = true;
      _statusMessage = 'Importing JSON…';
    });

    final success = await DatabaseHelper.instance.importDatabaseFromJSON();

    if (mounted) {
      setState(() {
        _isProcessing = false;
        _statusMessage = success
            ? 'JSON imported successfully'
            : 'JSON import cancelled or failed';
      });
      _showFeedback(
        success
            ? 'JSON data imported successfully'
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
        title: const Text('Populate sample demo finances?'),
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
              backgroundColor: Theme.of(context).colorScheme.primary,
              foregroundColor: Theme.of(context).colorScheme.onPrimary,
            ),
            child: const Text('Load demo data'),
          ),
        ],
      ),
    );

    if (confirm == true) {
      setState(() {
        _isProcessing = true;
        _statusMessage = 'Populating sample finances…';
      });

      try {
        await DatabaseHelper.instance.seedSampleData();
        if (mounted) {
          setState(() {
            _isProcessing = false;
            _statusMessage = 'Sample finances populated successfully';
          });
          _showFeedback('Sample finances populated successfully');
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
              size: 20,
            ),
            SizedBox(width: 8),
            Expanded(child: Text('Reset all data?')),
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
            child: const Text('Yes, erase everything'),
          ),
        ],
      ),
    );

    if (confirm == true) {
      setState(() {
        _isProcessing = true;
        _statusMessage = 'Resetting database…';
      });

      try {
        await DatabaseHelper.instance.resetDatabase();
        await DatabaseHelper.instance.seedDatabase();
        if (mounted) {
          setState(() {
            _isProcessing = false;
            _statusMessage = 'Database reset successfully';
          });
          _showFeedback('Database reset successfully');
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

        return _settingsGroup(isDark, [
          _settingsRow(
            icon: isConnected ? Icons.sync_alt_rounded : Icons.devices_outlined,
            title: 'Live device sync',
            subtitle: isConnected
                ? 'Synced live with $peerName'
                : 'Pair desktop & mobile over Wi-Fi / Hotspot',
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                isConnected
                    ? _statusText('Active', AppColors.success, isDark)
                    : Text(
                        'P2P',
                        style: AppTypography.bodyMedium.copyWith(
                          color: _textMuted(isDark),
                        ),
                      ),
                const SizedBox(width: AppSpacing.sm),
                Icon(
                  Icons.chevron_right_rounded,
                  size: 20,
                  color: _textMuted(isDark),
                ),
              ],
            ),
            onTap: () {
              Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => const LiveSyncScreen()),
              );
            },
            isDark: isDark,
          ),
        ]);
      },
    );
  }

  // --- 3. BACKUP GROUP ---
  Widget _buildBackupGroupCard(bool isDark) {
    final freshnessText = _formatBackupFreshness(_lastBackupTimestamp);
    final hasBackup =
        _lastBackupTimestamp != null && _lastBackupTimestamp!.isNotEmpty;

    return _settingsGroup(isDark, [
      _settingsRow(
        icon: hasBackup ? Icons.cloud_done_outlined : Icons.cloud_off_outlined,
        title: 'Backup status',
        subtitle: hasBackup
            ? 'Last backup: $freshnessText'
            : 'No backups created yet',
        trailing: _statusText(
          hasBackup ? 'Active' : 'Unsaved',
          hasBackup ? AppColors.success : _textMuted(isDark),
          isDark,
        ),
        isDark: isDark,
      ),
      if (_isProcessing)
        LinearProgressIndicator(
          minHeight: 4,
          backgroundColor: _raised(isDark),
          color: _accent(isDark),
        ),
      _settingsRow(
        key: const Key('backup_export_tile'),
        icon: Icons.file_download_outlined,
        title: 'Export data & backups',
        subtitle: 'Export as SQLite (.db), JSON, or CSV spreadsheet',
        onTap: _isProcessing ? null : () => _showExportDialog(isDark),
        isDark: isDark,
      ),
      _settingsRow(
        key: const Key('backup_import_tile'),
        icon: Icons.file_upload_outlined,
        title: 'Import & restore data',
        subtitle: 'Restore from SQLite (.db) or JSON backup',
        onTap: _isProcessing ? null : () => _showImportDialog(isDark),
        isDark: isDark,
      ),
      if (!kIsWeb)
        _settingsRow(
          key: const Key('settings_default_export_directory_tile'),
          icon: Icons.folder_open_outlined,
          title: 'Default export directory',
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
    ]);
  }

  // --- 4. DEMO DATA ---
  Widget _buildDemoDataCard(bool isDark) {
    return _settingsGroup(isDark, [
      _settingsRow(
        icon: Icons.dataset_outlined,
        title: 'Load sample financial data',
        subtitle: 'Quickly test charts, budget pace, and goals',
        isDark: isDark,
      ),
      _groupBlock(
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Populates sample HDFC & SBI accounts, credit cards with backed & unbacked reserves, income, transfers, categorized expenses, goal activity, and history across multiple months.',
              style: AppTypography.bodySmall.copyWith(
                color: _textSecondary(isDark),
              ),
            ),
            const SizedBox(height: AppSpacing.md),
            ElevatedButton.icon(
              onPressed: _isProcessing ? null : _handleSeedDemoData,
              icon: const Icon(Icons.dataset_outlined, size: 18),
              label: const Text('Populate sample data'),
              style: ElevatedButton.styleFrom(
                backgroundColor: _raised(isDark),
                foregroundColor: _textPrimary(isDark),
              ),
            ),
          ],
        ),
      ),
    ]);
  }

  // --- 5. DANGER ZONE ---
  Widget _buildDangerZoneCard(bool isDark) {
    return _settingsGroup(isDark, [
      _groupBlock(
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Erase all local data',
              style: AppTypography.bodyLarge.copyWith(
                fontWeight: FontWeight.w500,
                color: _textPrimary(isDark),
              ),
            ),
            const SizedBox(height: AppSpacing.xs),
            Text(
              'Permanently deletes all bank balances, sinking fund goals, monthly budgets, and transaction ledgers from this device.',
              style: AppTypography.bodySmall.copyWith(
                color: _textSecondary(isDark),
              ),
            ),
            const SizedBox(height: AppSpacing.lg),
            ElevatedButton.icon(
              onPressed: _isProcessing ? null : _handleReset,
              icon: const Icon(Icons.delete_outline_rounded, size: 18),
              label: const Text('Reset all app data'),
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.danger,
                foregroundColor: Colors.white,
              ),
            ),
          ],
        ),
      ),
    ]);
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
        title: const Text(
          'Default export directory',
          style: AppTypography.titleMedium,
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Configured folder for database backups and CSV exports:',
              style: AppTypography.bodySmall.copyWith(
                color: _textSecondary(isDark),
              ),
            ),
            const SizedBox(height: AppSpacing.sm),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(AppSpacing.sm),
              decoration: BoxDecoration(
                color: _raised(isDark),
                borderRadius: AppBorderRadius.smallBorder,
                border: Border.all(color: _hairline(isDark)),
              ),
              child: Text(
                currentDir,
                key: const Key('settings_current_export_directory_text'),
                style: AppTypography.bodySmall.copyWith(
                  fontFamily: 'monospace',
                  color: _textPrimary(isDark),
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
              label: const Text('Reset to default'),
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
            icon: const Icon(Icons.folder_open_outlined, size: 18),
            label: const Text('Browse folder'),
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
