import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:cashflow/theme/theme_constants.dart';
import 'package:cashflow/services/sync/live_sync_service.dart';
import 'package:cashflow/services/sync/sync_models.dart';

import 'package:cashflow/components/custom_button.dart';

class LiveSyncScreen extends StatefulWidget {
  const LiveSyncScreen({super.key});

  @override
  State<LiveSyncScreen> createState() => _LiveSyncScreenState();
}

class _LiveSyncScreenState extends State<LiveSyncScreen> {
  final LiveSyncService _syncService = LiveSyncService.instance;
  late bool _isHostMode;
  MobileScannerController? _scannerController;
  bool _isProcessingScan = false;

  @override
  void initState() {
    super.initState();
    // Default: Desktop acts as Host (shows QR), Mobile acts as Client (scans QR)
    final isDesktop =
        !kIsWeb && (Platform.isMacOS || Platform.isWindows || Platform.isLinux);
    _isHostMode = isDesktop;

    if (_isHostMode && !_syncService.isConnected) {
      unawaited(_startHost());
    } else if (!_isHostMode) {
      _scannerController = MobileScannerController();
    }
  }

  @override
  void dispose() {
    final controller = _scannerController;
    if (controller != null) {
      unawaited(controller.dispose());
    }
    super.dispose();
  }

  Future<void> _startHost() async {
    await _syncService.startHost();
  }

  void _toggleMode(bool hostMode) async {
    setState(() {
      _isHostMode = hostMode;
      _isProcessingScan = false;
    });

    if (_isHostMode) {
      final controller = _scannerController;
      if (controller != null) {
        unawaited(controller.dispose());
      }
      _scannerController = null;
      if (!_syncService.isConnected) {
        await _startHost();
      }
    } else {
      await _syncService.disconnect();
      _scannerController = MobileScannerController();
    }
  }

  void _onDetectBarcode(BarcodeCapture capture) async {
    if (_isProcessingScan) return;
    final barcodes = capture.barcodes;
    if (barcodes.isEmpty) return;

    final rawValue = barcodes.first.rawValue;
    if (rawValue == null || rawValue.isEmpty) return;

    setState(() {
      _isProcessingScan = true;
    });

    final success = await _syncService.connectWithQr(rawValue);
    if (!success && mounted) {
      setState(() {
        _isProcessingScan = false;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Failed to connect via QR. Try entering PIN manually.'),
          backgroundColor: AppColors.danger,
        ),
      );
    }
  }

  Future<void> _showManualConnectDialog() async {
    final ipController = TextEditingController(text: '192.168.');
    final portController = TextEditingController(text: '48921');
    final pinController = TextEditingController();

    final result = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Enter connection details'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: ipController,
              decoration: const InputDecoration(
                labelText: 'Host IP address',
                hintText: 'e.g. 192.168.43.1',
              ),
              keyboardType: TextInputType.number,
            ),
            const SizedBox(height: AppSpacing.sm),
            TextField(
              controller: portController,
              decoration: const InputDecoration(
                labelText: 'Port',
                hintText: '48921',
              ),
              keyboardType: TextInputType.number,
            ),
            const SizedBox(height: AppSpacing.sm),
            TextField(
              controller: pinController,
              decoration: const InputDecoration(
                labelText: '6-digit PIN or token',
                hintText: 'e.g. 123456',
              ),
              keyboardType: TextInputType.text,
            ),
          ],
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
            child: const Text('Connect'),
          ),
        ],
      ),
    );

    if (result == true) {
      final ip = ipController.text.trim();
      final port = int.tryParse(portController.text.trim()) ?? 48921;
      final pin = pinController.text.trim();

      if (ip.isNotEmpty && pin.isNotEmpty) {
        final success = await _syncService.connectWithPin(
          host: ip,
          port: port,
          pin: pin,
        );
        if (!success && mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('Connection failed. Verify IP, PIN, and network.'),
              backgroundColor: AppColors.danger,
            ),
          );
        }
      }
    }
  }

  Color _secondary(bool isDark) =>
      isDark ? AppColors.darkTextSecondary : AppColors.gray600;
  Color _primary(bool isDark) =>
      isDark ? AppColors.darkText : AppColors.gray900;
  Color _raised(bool isDark) =>
      isDark ? AppColors.darkSurfaceElevated : AppColors.gray100;

  /// Hairline card on the graphite ramp; subtle shadow in light only.
  Widget _card(bool isDark, Widget child, {EdgeInsets? padding}) {
    return Container(
      padding: padding ?? const EdgeInsets.all(AppSpacing.lg),
      decoration: BoxDecoration(
        color: isDark ? AppColors.darkSurface : AppColors.white,
        borderRadius: AppBorderRadius.largeBorder,
        border: Border.all(
          color: isDark ? AppColors.darkBorder : AppColors.gray200,
        ),
        boxShadow: isDark ? null : const [AppShadows.subtle],
      ),
      child: child,
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Live device sync', style: AppTypography.titleLarge),
        actions: [
          IconButton(
            tooltip: 'Sync help & privacy',
            icon: const Icon(Icons.privacy_tip_outlined, size: 20),
            onPressed: () => _showPrivacyInfoDialog(context),
          ),
        ],
      ),
      body: ValueListenableBuilder<SyncStatus>(
        valueListenable: _syncService.statusNotifier,
        builder: (context, status, _) {
          return SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.lg,
              AppSpacing.lg,
              AppSpacing.lg,
              AppSpacing.xxxl,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _buildNetworkRequirementBanner(isDark),
                const SizedBox(height: AppSpacing.lg),
                if (status == SyncStatus.connected)
                  _buildConnectedView(isDark)
                else ...[
                  _buildModeToggle(isDark),
                  const SizedBox(height: AppSpacing.lg),
                  if (_isHostMode)
                    _buildHostView(isDark, status)
                  else
                    _buildScannerView(isDark, status),
                ],
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _buildNetworkRequirementBanner(bool isDark) {
    return _card(
      isDark,
      Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: AppSpacing.xxs),
            child: Icon(
              Icons.wifi_rounded,
              color: _secondary(isDark),
              size: 20,
            ),
          ),
          const SizedBox(width: AppSpacing.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Local network required',
                  style: AppTypography.bodyMedium.copyWith(
                    fontWeight: FontWeight.w500,
                    color: _primary(isDark),
                  ),
                ),
                const SizedBox(height: AppSpacing.xs),
                Text(
                  '1. Connect both devices to the same Wi-Fi router, or\n'
                  '2. Turn on phone mobile hotspot & connect desktop to it.\n'
                  'Zero data ever leaves your local network.',
                  style: AppTypography.bodySmall.copyWith(
                    color: _secondary(isDark),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildModeToggle(bool isDark) {
    return SegmentedButton<bool>(
      segments: const [
        ButtonSegment<bool>(
          value: false,
          label: Text('Scan QR code'),
          icon: Icon(Icons.qr_code_scanner_rounded, size: 18),
        ),
        ButtonSegment<bool>(
          value: true,
          label: Text('Show QR code'),
          icon: Icon(Icons.qr_code_rounded, size: 18),
        ),
      ],
      selected: {_isHostMode},
      onSelectionChanged: (Set<bool> newSelection) {
        _toggleMode(newSelection.first);
      },
    );
  }

  Widget _buildHostView(bool isDark, SyncStatus status) {
    return ValueListenableBuilder<String?>(
      valueListenable: _syncService.activeQrPayloadNotifier,
      builder: (context, qrPayload, _) {
        final ip = _syncService.activeIpNotifier.value ?? '127.0.0.1';
        final port = _syncService.activePortNotifier.value ?? 48921;
        final pin = _syncService.activePinNotifier.value ?? '------';

        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _card(
              isDark,
              Column(
                children: [
                  Text(
                    'Point the mobile app at this QR code',
                    style: AppTypography.titleMedium.copyWith(
                      color: _primary(isDark),
                    ),
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: AppSpacing.lg),
                  if (qrPayload != null && qrPayload.isNotEmpty)
                    Container(
                      padding: const EdgeInsets.all(AppSpacing.md),
                      decoration: const BoxDecoration(
                        // QR codes need a white quiet zone in both themes.
                        color: AppColors.white,
                        borderRadius: AppBorderRadius.smallBorder,
                      ),
                      child: QrImageView(
                        data: qrPayload,
                        version: QrVersions.auto,
                        size: 220.0,
                        backgroundColor: AppColors.white,
                      ),
                    )
                  else
                    const SizedBox(
                      height: 220,
                      child: Center(child: CircularProgressIndicator()),
                    ),
                  const SizedBox(height: AppSpacing.md),
                  Text(
                    'Listening on local network…',
                    style: AppTypography.bodySmall.copyWith(
                      color: _secondary(isDark),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: AppSpacing.md),
            _card(
              isDark,
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Manual connection fallback',
                    style: AppTypography.bodyMedium.copyWith(
                      fontWeight: FontWeight.w500,
                      color: _primary(isDark),
                    ),
                  ),
                  const SizedBox(height: AppSpacing.md),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        '6-digit PIN',
                        style: AppTypography.bodySmall.copyWith(
                          color: _secondary(isDark),
                        ),
                      ),
                      SelectableText(
                        pin,
                        style: AppTypography.titleMedium.copyWith(
                          color: isDark
                              ? AppColors.emerald400
                              : AppColors.emerald700,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        'IP address & port',
                        style: AppTypography.bodySmall.copyWith(
                          color: _secondary(isDark),
                        ),
                      ),
                      SelectableText(
                        '$ip:$port',
                        style: AppTypography.bodyMedium.copyWith(
                          color: _primary(isDark),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _buildScannerView(bool isDark, SyncStatus status) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _card(
          isDark,
          padding: const EdgeInsets.all(AppSpacing.sm),
          Column(
            children: [
              Container(
                height: 280,
                decoration: const BoxDecoration(
                  borderRadius: AppBorderRadius.smallBorder,
                  color: Colors.black,
                ),
                clipBehavior: Clip.antiAlias,
                child: _scannerController != null
                    ? Stack(
                        alignment: Alignment.center,
                        children: [
                          MobileScanner(
                            controller: _scannerController!,
                            onDetect: _onDetectBarcode,
                          ),
                          Container(
                            width: 200,
                            height: 200,
                            decoration: BoxDecoration(
                              border: Border.all(
                                color: AppColors.white.withValues(alpha: 0.8),
                                width: 2,
                              ),
                              borderRadius: AppBorderRadius.smallBorder,
                            ),
                          ),
                          if (_isProcessingScan)
                            Container(
                              color: Colors.black54,
                              child: const Center(
                                child: CircularProgressIndicator(
                                  color: AppColors.white,
                                ),
                              ),
                            ),
                        ],
                      )
                    : Center(
                        child: Text(
                          'Camera unavailable',
                          style: AppTypography.bodySmall.copyWith(
                            color: AppColors.gray300,
                          ),
                        ),
                      ),
              ),
              const SizedBox(height: AppSpacing.md),
              Text(
                'Scan the QR code displayed on your other device',
                style: AppTypography.bodySmall.copyWith(
                  color: _secondary(isDark),
                ),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: AppSpacing.xs),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.md),
        CustomButton(
          label: "Can't scan? Enter 6-digit PIN",
          variant: ButtonVariant.outlined,
          icon: Icons.keyboard_alt_outlined,
          onPressed: () {
            unawaited(_showManualConnectDialog());
          },
        ),
      ],
    );
  }

  Widget _buildConnectedView(bool isDark) {
    final peerName =
        _syncService.peerDeviceNameNotifier.value ?? 'Paired Device';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _card(
          isDark,
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 8,
                    height: 8,
                    decoration: const BoxDecoration(
                      color: AppColors.success,
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  Text(
                    'Live sync active',
                    style: AppTypography.titleMedium.copyWith(
                      color: _primary(isDark),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.xs),
              Text(
                'Connected to $peerName · real-time P2P encrypted socket',
                style: AppTypography.bodySmall.copyWith(
                  color: _secondary(isDark),
                ),
              ),
              ValueListenableBuilder<String?>(
                valueListenable: _syncService.lastMergeSummaryNotifier,
                builder: (context, summary, _) {
                  if (summary == null || summary.isEmpty) {
                    return const SizedBox.shrink();
                  }
                  return Container(
                    width: double.infinity,
                    margin: const EdgeInsets.only(top: AppSpacing.md),
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.md,
                      vertical: AppSpacing.sm,
                    ),
                    decoration: BoxDecoration(
                      color: _raised(isDark),
                      borderRadius: AppBorderRadius.smallBorder,
                    ),
                    child: Text(
                      summary,
                      style: AppTypography.bodySmall.copyWith(
                        color: _primary(isDark),
                      ),
                    ),
                  );
                },
              ),
              const SizedBox(height: AppSpacing.md),
              Text(
                'Every transaction, goal lock, and balance adjustment is synchronized instantly between your devices.',
                style: AppTypography.bodySmall.copyWith(
                  color: _secondary(isDark),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.lg),

        // DIRECTIONAL ACTIONS & RECOVERY
        _card(
          isDark,
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Sync & recovery actions',
                style: AppTypography.titleMedium.copyWith(
                  color: _primary(isDark),
                ),
              ),
              const SizedBox(height: AppSpacing.xs),
              Text(
                'Choose how to sync data between devices if changes differ or you need to recover deleted data:',
                style: AppTypography.bodySmall.copyWith(
                  color: _secondary(isDark),
                ),
              ),
              const SizedBox(height: AppSpacing.lg),
              CustomButton(
                label: 'Safe merge both devices (additive)',
                icon: Icons.call_merge_rounded,
                variant: ButtonVariant.primary,
                onPressed: () {
                  unawaited(_syncService.triggerSafeMerge());
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('Safe merge requested…')),
                  );
                },
              ),
              const SizedBox(height: AppSpacing.sm),
              CustomButton(
                label: 'Push & overwrite other device',
                icon: Icons.upload_rounded,
                variant: ButtonVariant.outlined,
                onPressed: () async {
                  final confirm = await showDialog<bool>(
                    context: context,
                    builder: (ctx) => AlertDialog(
                      title: const Text('Overwrite remote device?'),
                      content: const Text(
                        'This will replace ALL data on the other device with this device\'s current database.\n\n'
                        'Use this if you want this device to be the single source of truth.',
                      ),
                      actions: [
                        TextButton(
                          onPressed: () => Navigator.pop(ctx, false),
                          child: const Text('Cancel'),
                        ),
                        ElevatedButton(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: AppColors.danger,
                            foregroundColor: Colors.white,
                          ),
                          onPressed: () => Navigator.pop(ctx, true),
                          child: const Text('Overwrite remote'),
                        ),
                      ],
                    ),
                  );
                  if (confirm == true) {
                    await _syncService.triggerForcePush();
                  }
                },
              ),
              const SizedBox(height: AppSpacing.sm),
              CustomButton(
                label: 'Restore local from other device',
                icon: Icons.download_rounded,
                variant: ButtonVariant.outlined,
                onPressed: () async {
                  final confirm = await showDialog<bool>(
                    context: context,
                    builder: (ctx) => AlertDialog(
                      title: const Text('Restore from remote device?'),
                      content: const Text(
                        'This will replace ALL local data on THIS device with the other device\'s data.\n\n'
                        'Use this to recover from accidental deletions.',
                      ),
                      actions: [
                        TextButton(
                          onPressed: () => Navigator.pop(ctx, false),
                          child: const Text('Cancel'),
                        ),
                        ElevatedButton(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: AppColors.danger,
                            foregroundColor: Colors.white,
                          ),
                          onPressed: () => Navigator.pop(ctx, true),
                          child: const Text('Replace local data'),
                        ),
                      ],
                    ),
                  );
                  if (confirm == true) {
                    await _syncService.triggerRestoreFromPeer();
                  }
                },
              ),
              ValueListenableBuilder<bool>(
                valueListenable: _syncService.canUndoNotifier,
                builder: (context, canUndo, _) {
                  if (!canUndo) return const SizedBox.shrink();
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const SizedBox(height: AppSpacing.sm),
                      CustomButton(
                        label: 'Undo last sync (rollback)',
                        icon: Icons.undo_rounded,
                        variant: ButtonVariant.secondary,
                        onPressed: () async {
                          final messenger = ScaffoldMessenger.of(context);
                          final undone = await _syncService.undoLastSync();
                          if (mounted) {
                            messenger.showSnackBar(
                              SnackBar(
                                content: Text(
                                  undone
                                      ? 'Reverted to pre-sync database snapshot'
                                      : 'No snapshot to undo',
                                ),
                              ),
                            );
                          }
                        },
                      ),
                    ],
                  );
                },
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.lg),
        CustomButton(
          label: 'Disconnect live sync',
          variant: ButtonVariant.danger,
          icon: Icons.link_off_rounded,
          onPressed: () {
            unawaited(_syncService.disconnect());
          },
        ),
      ],
    );
  }

  void _showPrivacyInfoDialog(BuildContext context) {
    unawaited(
      showDialog(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Live sync privacy guarantee'),
          content: const Text(
            '• Zero cloud: sockets connect directly between your devices over local Wi-Fi or mobile hotspot.\n\n'
            '• Zero analytics / telemetry: no sync logs or personal financial data ever touch an external server.\n\n'
            '• Local authentication: connections are verified with a 1-time session token and PIN.\n\n'
            '• Offline freedom: if disconnected, both devices continue working fully offline without degradation.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Got it'),
            ),
          ],
        ),
      ),
    );
  }
}
