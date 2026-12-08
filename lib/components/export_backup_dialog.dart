import 'dart:async';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:path/path.dart' as p;

import '../services/backup_platform.dart';
import '../theme/theme_constants.dart';

enum ExportFormat { sqlite, json, csv }

typedef ExportDialogResult = ({
  ExportFormat format,
  String directory,
  String fileName,
});

class ExportBackupDialog extends StatefulWidget {
  final bool isDark;
  final String defaultDirectory;
  final String initialDirectory;
  final ExportFormat initialFormat;
  final bool fixedFormat;
  final String? title;

  final String? initialFileName;

  const ExportBackupDialog({
    super.key,
    required this.isDark,
    required this.defaultDirectory,
    required this.initialDirectory,
    this.initialFormat = ExportFormat.sqlite,
    this.fixedFormat = false,
    this.title,
    this.initialFileName,
  });

  @override
  State<ExportBackupDialog> createState() => _ExportBackupDialogState();
}

class _ExportBackupDialogState extends State<ExportBackupDialog> {
  late ExportFormat _selectedFormat;
  late String _selectedDirectory;
  late TextEditingController _fileNameController;

  @override
  void initState() {
    super.initState();
    if (widget.fixedFormat) {
      _selectedFormat = widget.initialFormat;
    } else {
      _selectedFormat = widget.initialFormat;
    }
    _selectedDirectory = widget.initialDirectory;
    _fileNameController = TextEditingController(
      text: widget.initialFileName ?? _getDefaultName(_selectedFormat),
    );
  }

  @override
  void dispose() {
    _fileNameController.dispose();
    super.dispose();
  }

  String _getDefaultName(ExportFormat fmt) {
    final ts = DateFormat('yyyyMMdd_HHmmss').format(DateTime.now());
    switch (fmt) {
      case ExportFormat.sqlite:
        return 'cashflow_backup_$ts.db';
      case ExportFormat.json:
        return 'cashflow_backup_$ts.json';
      case ExportFormat.csv:
        return 'cashflow_transactions_$ts.csv';
    }
  }

  TextStyle get _sectionLabelStyle => AppTypography.labelMedium.copyWith(
    color: widget.isDark ? AppColors.darkTextSecondary : AppColors.gray600,
  );

  @override
  Widget build(BuildContext context) {
    final effectiveName = _fileNameController.text.trim().isEmpty
        ? _getDefaultName(_selectedFormat)
        : _fileNameController.text.trim();
    final previewPath = kIsWeb
        ? effectiveName
        : p.join(_selectedDirectory, effectiveName);

    return AlertDialog(
      backgroundColor: widget.isDark ? AppColors.darkSurface : AppColors.white,
      title: Text(
        widget.title ??
            (widget.fixedFormat
                ? 'Export transactions CSV'
                : 'Export data & backups'),
        style: AppTypography.titleLarge,
      ),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (!widget.fixedFormat) ...[
              Text('Choose file format', style: _sectionLabelStyle),
              const SizedBox(height: AppSpacing.sm),
              _buildOptionCard(
                title: 'SQLite database (.db)',
                subtitle: 'Full binary database backup & restore',
                icon: Icons.storage_outlined,
                isSelected: _selectedFormat == ExportFormat.sqlite,
                isDark: widget.isDark,
                onTap: () {
                  setState(() {
                    _selectedFormat = ExportFormat.sqlite;
                    _fileNameController.text = _getDefaultName(
                      ExportFormat.sqlite,
                    );
                  });
                },
              ),
              const SizedBox(height: AppSpacing.sm),
              _buildOptionCard(
                title: 'JSON backup (.json)',
                subtitle: 'Portable structured accounts & transactions',
                icon: Icons.data_object_rounded,
                isSelected: _selectedFormat == ExportFormat.json,
                isDark: widget.isDark,
                onTap: () {
                  setState(() {
                    _selectedFormat = ExportFormat.json;
                    _fileNameController.text = _getDefaultName(
                      ExportFormat.json,
                    );
                  });
                },
              ),
              const SizedBox(height: AppSpacing.sm),
              _buildOptionCard(
                title: 'Transactions CSV (.csv)',
                subtitle: 'Spreadsheet format for Excel & Google Sheets',
                icon: Icons.table_chart_outlined,
                isSelected: _selectedFormat == ExportFormat.csv,
                isDark: widget.isDark,
                onTap: () {
                  setState(() {
                    _selectedFormat = ExportFormat.csv;
                    _fileNameController.text = _getDefaultName(
                      ExportFormat.csv,
                    );
                  });
                },
              ),
            ],
            if (!kIsWeb) ...[
              if (!widget.fixedFormat) const SizedBox(height: AppSpacing.lg),
              Text('Destination directory', style: _sectionLabelStyle),
              const SizedBox(height: AppSpacing.sm),
              Container(
                padding: const EdgeInsets.only(left: AppSpacing.md),
                decoration: BoxDecoration(
                  color: widget.isDark
                      ? AppColors.darkSurfaceElevated
                      : AppColors.gray100,
                  borderRadius: AppBorderRadius.smallBorder,
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        _selectedDirectory,
                        key: const Key('export_destination_directory_text'),
                        style: AppTypography.bodySmall.copyWith(
                          color: widget.isDark
                              ? AppColors.darkText
                              : AppColors.gray900,
                        ),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    const SizedBox(width: AppSpacing.xs),
                    IconButton(
                      key: const Key('export_browse_directory_button'),
                      icon: const Icon(Icons.folder_open_outlined, size: 20),
                      tooltip: 'Browse directory',
                      onPressed: () async {
                        final picked = await pickBackupDirectory(
                          initialDirectory: _selectedDirectory,
                        );
                        if (picked != null &&
                            picked.trim().isNotEmpty &&
                            mounted) {
                          setState(() {
                            _selectedDirectory = picked.trim();
                          });
                        }
                      },
                    ),
                    if (_selectedDirectory != widget.defaultDirectory) ...[
                      IconButton(
                        key: const Key('export_reset_directory_button'),
                        icon: const Icon(Icons.refresh_rounded, size: 18),
                        tooltip: 'Reset to default folder',
                        onPressed: () {
                          setState(() {
                            _selectedDirectory = widget.defaultDirectory;
                          });
                        },
                      ),
                    ],
                  ],
                ),
              ),
            ],
            const SizedBox(height: AppSpacing.lg),
            Text('File name', style: _sectionLabelStyle),
            const SizedBox(height: AppSpacing.sm),
            TextField(
              controller: _fileNameController,
              key: const Key('export_filename_input'),
              onChanged: (_) => setState(() {}),
              decoration: const InputDecoration(isDense: true),
            ),
            const SizedBox(height: AppSpacing.lg),
            Text('Saves to', style: _sectionLabelStyle),
            const SizedBox(height: AppSpacing.sm),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(AppSpacing.md),
              decoration: BoxDecoration(
                color: widget.isDark
                    ? AppColors.darkSurfaceElevated
                    : AppColors.gray100,
                borderRadius: AppBorderRadius.smallBorder,
              ),
              child: Text(
                previewPath,
                key: const Key('export_full_path_preview'),
                style: AppTypography.bodySmall.copyWith(
                  color: widget.isDark
                      ? AppColors.darkTextSecondary
                      : AppColors.gray600,
                ),
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          key: const Key('export_cancel_button'),
          onPressed: () => Navigator.of(context).pop(null),
          child: const Text('Cancel'),
        ),
        FilledButton(
          key: const Key('export_confirm_button'),
          onPressed: () {
            final name = _fileNameController.text.trim();
            final fileName = name.isEmpty
                ? _getDefaultName(_selectedFormat)
                : name;

            if (!kIsWeb) {
              final exists = backupFileExists(
                fileName,
                destinationDirectory: _selectedDirectory,
              );
              if (exists) {
                unawaited(_showOverwriteConfirmation(fileName));
                return;
              }
            }

            Navigator.of(context).pop((
              format: _selectedFormat,
              directory: _selectedDirectory,
              fileName: fileName,
            ));
          },
          child: const Text('Confirm & save'),
        ),
      ],
    );
  }

  Future<void> _showOverwriteConfirmation(String fileName) async {
    final shouldOverwrite = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: widget.isDark
            ? AppColors.darkSurface
            : AppColors.white,
        title: const Text('Replace existing file?'),
        content: Text(
          'The file "$fileName" already exists in the selected destination.\n\nDo you want to overwrite it?',
        ),
        actions: [
          TextButton(
            key: const Key('overwrite_cancel_button'),
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            key: const Key('overwrite_replace_button'),
            style: FilledButton.styleFrom(backgroundColor: AppColors.danger),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Replace'),
          ),
        ],
      ),
    );
    if (shouldOverwrite == true && mounted) {
      Navigator.of(context).pop((
        format: _selectedFormat,
        directory: _selectedDirectory,
        fileName: fileName,
      ));
    }
  }

  Widget _buildOptionCard({
    required String title,
    required String subtitle,
    required IconData icon,
    required bool isSelected,
    required bool isDark,
    required VoidCallback onTap,
  }) {
    final accent = isDark ? AppColors.emerald400 : AppColors.emerald700;
    final secondary = isDark ? AppColors.darkTextSecondary : AppColors.gray600;
    return InkWell(
      onTap: onTap,
      borderRadius: AppBorderRadius.smallBorder,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        curve: Curves.easeOutCubic,
        padding: const EdgeInsets.all(AppSpacing.md),
        decoration: BoxDecoration(
          color: isSelected
              ? (isDark ? AppColors.darkSurfaceElevated : AppColors.emerald50)
              : null,
          borderRadius: AppBorderRadius.smallBorder,
          border: Border.all(
            color: isSelected
                ? accent
                : (isDark ? AppColors.darkBorder : AppColors.gray200),
          ),
        ),
        child: Row(
          children: [
            Icon(icon, color: isSelected ? accent : secondary, size: 20),
            const SizedBox(width: AppSpacing.md),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: AppTypography.bodyMedium.copyWith(
                      fontWeight: FontWeight.w500,
                      color: isSelected
                          ? accent
                          : (isDark ? AppColors.darkText : AppColors.gray900),
                    ),
                  ),
                  Text(
                    subtitle,
                    style: AppTypography.bodySmall.copyWith(color: secondary),
                  ),
                ],
              ),
            ),
            if (isSelected) Icon(Icons.check_rounded, color: accent, size: 18),
          ],
        ),
      ),
    );
  }
}
