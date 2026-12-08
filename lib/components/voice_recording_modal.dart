import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../services/audio_capture_service.dart';
import '../services/database_helper.dart';
import '../services/speech_to_text_service.dart';
import '../services/voice_pipeline_coordinator.dart';
import '../theme/theme_constants.dart';
import 'voice_transaction_staging_sheet.dart';

/// Modal state representing the active recording and processing lifecycle.
enum VoiceModalState { initiating, recording, processing, error }

/// Interactive modal bottom sheet for voice recording and AI pipeline orchestration (US 1, 3, 13, 16).
///
/// Features a live microphone level meter, live duration timer, WCAG AA accessibility
/// live region announcements, graceful microphone permission error handling, and a
/// transition to [VoiceTransactionStagingSheet].
class VoiceRecordingModal extends StatefulWidget {
  final VoicePipelineCoordinator? coordinator;
  final DateTime? anchorDate;
  final bool previewMode;
  final bool? isWeb;

  const VoiceRecordingModal({
    super.key,
    this.coordinator,
    this.anchorDate,
    this.previewMode = false,
    this.isWeb,
  });

  /// Displays the voice recording modal bottom sheet.
  static Future<void> show(
    BuildContext context, {
    VoicePipelineCoordinator? coordinator,
    DateTime? anchorDate,
    bool previewMode = false,
    bool? isWeb,
  }) async {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: isDark ? AppColors.darkSurface : AppColors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: AppBorderRadius.xlarge),
      ),
      builder: (ctx) => VoiceRecordingModal(
        coordinator: coordinator,
        anchorDate: anchorDate,
        previewMode: previewMode,
        isWeb: isWeb,
      ),
    );
  }

  @override
  State<VoiceRecordingModal> createState() => _VoiceRecordingModalState();
}

class _VoiceRecordingModalState extends State<VoiceRecordingModal> {
  late final VoicePipelineCoordinator _coordinator;
  late final TextEditingController _transcriptTextController;
  StreamSubscription<double>? _amplitudeSubscription;
  StreamSubscription<String>? _errorSubscription;
  double _currentAmplitude = 0.0;
  // Rolling history of mic levels for the meter; the last entry is live.
  final List<double> _levels = List.filled(28, 0.0, growable: true);
  bool _isMicActive = true;

  bool get _effectiveIsWeb => widget.isWeb ?? kIsWeb;

  VoiceModalState _state = VoiceModalState.initiating;
  late String _statusMessage;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    _statusMessage = _effectiveIsWeb
        ? 'Web speech engine ready (zero download)'
        : 'Preparing offline voice models…';
    _coordinator = widget.coordinator ?? VoicePipelineCoordinator();
    _transcriptTextController = TextEditingController();
    _coordinator.isMicActiveListenable.addListener(_handleMicActiveChanged);
    _errorSubscription = _coordinator.errorStream.listen((err) {
      if (mounted) {
        setState(() {
          _state = VoiceModalState.error;
          _errorMessage = err;
        });
      }
    });

    WidgetsBinding.instance.addPostFrameCallback((_) {
      unawaited(_initSession());
    });
  }

  @override
  void dispose() {
    _coordinator.isMicActiveListenable.removeListener(_handleMicActiveChanged);
    _transcriptTextController.dispose();
    unawaited(_amplitudeSubscription?.cancel());
    unawaited(_errorSubscription?.cancel());
    if (_coordinator.isRecording) {
      unawaited(_coordinator.cancelRecording());
    }
    super.dispose();
  }

  void _handleMicActiveChanged() {
    if (!mounted) return;
    final isActive = _coordinator.isMicActiveListenable.value;
    if (_isMicActive != isActive) {
      if (!isActive) {
        // Populate controller with latest live transcript when mic pauses
        final currentText = _coordinator.currentLiveTranscript.trim();
        _transcriptTextController.text = currentText;
        _transcriptTextController.selection = TextSelection.fromPosition(
          TextPosition(offset: currentText.length),
        );
      } else {
        // When mic reactivates, sync any user edits back into the coordinator and engine
        final edited = _transcriptTextController.text.trim();
        if (edited.isNotEmpty) {
          _coordinator.updateTranscript(edited);
        }
      }

      setState(() {
        _isMicActive = isActive;
        if (!isActive) {
          _currentAmplitude = 0.0;
          _statusMessage = 'Microphone paused. Tap mic to resume';
        } else {
          _statusMessage = 'Listening… Speak your transactions in rupees';
        }
      });
    }
  }

  Future<void> _initSession() async {
    if (widget.previewMode) {
      if (!mounted) return;
      _coordinator.updateTranscript('Lunch 250 rupees on HDFC, groceries 1200');
      setState(() {
        _isMicActive = true;
        _currentAmplitude = 0.45;
        _levels.setAll(
          0,
          List.generate(_levels.length, (i) => 0.1 + 0.08 * (i % 5)),
        );
        _state = VoiceModalState.recording;
        _statusMessage = 'Listening… Speak your transactions in rupees';
      });
      return;
    }
    try {
      setState(() {
        _statusMessage = _effectiveIsWeb
            ? 'Web speech engine ready (zero download)'
            : 'Preparing offline voice models…';
      });
      await _coordinator.prepareSession();
      await _coordinator.startRecording();

      if (!mounted) return;
      setState(() {
        _isMicActive = _coordinator.isMicActiveListenable.value;
        _state = VoiceModalState.recording;
        _statusMessage = _isMicActive
            ? 'Listening… Speak your transactions in rupees'
            : 'Microphone paused. Tap mic to resume';
      });

      _amplitudeSubscription = _coordinator.amplitudeStream.listen((amp) {
        if (mounted) {
          setState(() {
            _currentAmplitude = amp;
            _levels
              ..removeAt(0)
              ..add(amp);
          });
        }
      });
    } on AudioCapturePermissionException catch (e) {
      if (!mounted) return;
      setState(() {
        _state = VoiceModalState.error;
        _errorMessage = e.message;
      });
    } on SttPermissionDeniedException catch (e) {
      if (!mounted) return;
      setState(() {
        _state = VoiceModalState.error;
        _errorMessage = e.message;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _state = VoiceModalState.error;
        _errorMessage = 'Could not start recording: $e';
      });
    }
  }

  Future<void> _toggleMic() async {
    if (_state != VoiceModalState.recording) return;

    if (_isMicActive) {
      await _coordinator.pauseListening();
    } else {
      // Sync any user edits made while paused before resuming
      final edited = _transcriptTextController.text.trim();
      if (edited.isNotEmpty) {
        _coordinator.updateTranscript(edited);
      }
      await _coordinator.resumeListening();
    }
  }

  Future<void> _stopAndProcess() async {
    unawaited(_amplitudeSubscription?.cancel());
    final editedTranscript = _transcriptTextController.text.trim();
    if (editedTranscript.isNotEmpty) {
      _coordinator.updateTranscript(editedTranscript);
    }

    setState(() {
      _isMicActive = false;
      _state = VoiceModalState.processing;
      _statusMessage = 'Transcribing speech & extracting transactions…';
    });

    try {
      final drafts = await _coordinator.stopAndProcess(
        anchorDate: widget.anchorDate,
        overrideTranscript: editedTranscript.isNotEmpty
            ? editedTranscript
            : null,
      );

      if (!mounted) return;

      // Close recording modal
      Navigator.of(context).pop();

      if (drafts.isEmpty) {
        final isDark = Theme.of(context).brightness == Brightness.dark;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Row(
              children: [
                Icon(
                  Icons.info_outline_rounded,
                  color: isDark ? AppColors.darkText : AppColors.white,
                  size: 20,
                ),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: Text(
                    'No transactions recognized. Please speak clearly with amounts in rupees and items.',
                    style: TextStyle(
                      color: isDark ? AppColors.darkText : AppColors.white,
                      fontSize: 13,
                    ),
                  ),
                ),
              ],
            ),
            backgroundColor: isDark
                ? AppColors.darkSurfaceElevated
                : AppColors.gray900,
            behavior: SnackBarBehavior.floating,
            shape: RoundedRectangleBorder(
              borderRadius: AppBorderRadius.smallBorder,
              side: BorderSide(
                color: isDark ? AppColors.darkBorder : Colors.transparent,
                width: 1,
              ),
            ),
            duration: const Duration(seconds: 4),
          ),
        );
        await _coordinator.endSession();
        return;
      }

      // Transition smoothly to Staging Sheet
      await VoiceTransactionStagingSheet.show(
        context,
        drafts: drafts,
        onCommit: (approved) async {
          await DatabaseHelper.instance.commitDraftTransactions(approved);
        },
        onDismiss: () async {
          await _coordinator.endSession();
        },
      );
    } on SttSilentAudioException catch (_) {
      if (!mounted) return;
      setState(() {
        _state = VoiceModalState.error;
        _errorMessage = 'No decipherable speech detected. Please speak clearly into the microphone.';
      });
    } on AudioCapturePermissionException catch (e) {
      if (!mounted) return;
      setState(() {
        _state = VoiceModalState.error;
        _errorMessage = e.message;
      });
    } on SttPermissionDeniedException catch (e) {
      if (!mounted) return;
      setState(() {
        _state = VoiceModalState.error;
        _errorMessage = e.message;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _state = VoiceModalState.error;
        _errorMessage = 'Voice extraction failed: $e';
      });
    }
  }

  Future<void> _cancel() async {
    unawaited(_amplitudeSubscription?.cancel());
    try {
      await _coordinator.cancelRecording();
      await _coordinator.endSession();
    } catch (_) {}
    if (mounted) {
      Navigator.of(context).pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return SafeArea(
      child: Container(
        key: const Key('voice_recording_modal'),
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.xxl,
          vertical: AppSpacing.lg,
        ),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // Drag Handle
              Container(
                width: 40,
                height: 4,
                margin: const EdgeInsets.only(bottom: AppSpacing.lg),
                decoration: BoxDecoration(
                  color: isDark ? AppColors.darkBorder : AppColors.gray300,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),

              // Header Title
              Semantics(
                header: true,
                child: Text(
                  'Voice transaction journaling',
                  style: AppTypography.titleMedium.copyWith(
                    color: isDark ? AppColors.darkText : AppColors.gray900,
                  ),
                  textAlign: TextAlign.center,
                ),
              ),
              const SizedBox(height: AppSpacing.sm),

              // Status Announcement with liveRegion for screen readers
              Semantics(
                container: true,
                liveRegion: true,
                child: Text(
                  _state == VoiceModalState.error ? 'Error' : _statusMessage,
                  key: const Key('voice_recording_status_text'),
                  style: AppTypography.bodyMedium.copyWith(
                    color: _state == VoiceModalState.error
                        ? AppColors.danger
                        : isDark
                        ? AppColors.darkTextSecondary
                        : AppColors.gray600,
                  ),
                  textAlign: TextAlign.center,
                ),
              ),
              const SizedBox(height: AppSpacing.xxl),

              // Central Visual Content
              if (_state == VoiceModalState.error)
                _buildErrorView(isDark)
              else if (_state == VoiceModalState.processing)
                _buildProcessingView(isDark)
              else
                _buildRecordingView(isDark),

              const SizedBox(height: AppSpacing.xxl),

              // Bottom Actions
              if (_state == VoiceModalState.recording)
                _buildRecordingControls(isDark)
              else if (_state == VoiceModalState.error)
                _buildErrorControls(isDark),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildRecordingView(bool isDark) {
    return Column(
      children: [
        // 1. Live Streaming Transcript Card
        _buildLiveTranscriptCard(isDark),
        const SizedBox(height: AppSpacing.xxl),

        // 2. Mic toggle with live level meter
        _buildWaveformView(isDark),
        const SizedBox(height: AppSpacing.lg),

        // 3. Spoken Example Helper (Indian Context)
        Text(
          'e.g., "Lunch 250 rupees on HDFC, 1200 rupees groceries yesterday"',
          style: AppTypography.bodySmall.copyWith(
            color: isDark ? AppColors.darkTextSecondary : AppColors.gray500,
          ),
          textAlign: TextAlign.center,
        ),
      ],
    );
  }

  Widget _buildLiveTranscriptCard(bool isDark) {
    final mutedText = isDark ? AppColors.darkTextSecondary : AppColors.gray500;
    final liveColor = isDark ? AppColors.emerald400 : AppColors.emerald700;

    return ValueListenableBuilder<String>(
      valueListenable: _coordinator.liveTranscriptListenable,
      builder: (context, transcript, _) {
        final hasText = transcript.trim().isNotEmpty;
        final isHearingVoice = _isMicActive && _currentAmplitude > 0.06;

        return Container(
          key: const Key('voice_recording_live_transcript_card'),
          width: double.infinity,
          constraints: const BoxConstraints(minHeight: 88, maxHeight: 140),
          padding: const EdgeInsets.all(AppSpacing.lg),
          decoration: BoxDecoration(
            color: isDark ? AppColors.darkSurfaceElevated : AppColors.gray50,
            borderRadius: AppBorderRadius.largeBorder,
            border: Border.all(
              color: isDark ? AppColors.darkBorder : AppColors.gray200,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              // Header Row: engine label & Hearing voice / Listening / Mic off indicator
              Row(
                children: [
                  Expanded(
                    child: Text(
                      _effectiveIsWeb
                          ? 'Web speech voice engine (zero download)'
                          : 'Offline AI voice engine',
                      key: const Key('voice_recording_engine_badge'),
                      overflow: TextOverflow.ellipsis,
                      style: AppTypography.labelSmall.copyWith(
                        color: mutedText,
                      ),
                    ),
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  Container(
                    width: 8,
                    height: 8,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: isHearingVoice
                          ? liveColor
                          : (isDark ? AppColors.darkBorder : AppColors.gray300),
                    ),
                  ),
                  const SizedBox(width: AppSpacing.xs),
                  Text(
                    !_isMicActive
                        ? 'Mic off'
                        : (isHearingVoice ? 'Hearing voice' : 'Listening'),
                    key: const Key('voice_recording_header_status_badge'),
                    style: AppTypography.labelSmall.copyWith(
                      color: isHearingVoice ? liveColor : mutedText,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.sm),

              // Transcript Body with Semantics liveRegion
              Expanded(
                child: SingleChildScrollView(
                  physics: const BouncingScrollPhysics(),
                  child: Semantics(
                    liveRegion: true,
                    label: hasText
                        ? 'Live transcript: $transcript'
                        : 'Listening for speech in rupees',
                    child: !_isMicActive
                        ? Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              TextFormField(
                                controller: _transcriptTextController,
                                key: const Key(
                                  'voice_recording_live_transcript_edit_field',
                                ),
                                maxLines: null,
                                keyboardType: TextInputType.multiline,
                                style: AppTypography.bodyMedium.copyWith(
                                  color: isDark
                                      ? AppColors.darkText
                                      : AppColors.gray900,
                                  height: 1.4,
                                ),
                                decoration: InputDecoration(
                                  hintText: 'e.g., "Chai 20 rupees on UPI, 450 rupees groceries yesterday"',
                                  hintStyle: AppTypography.bodyMedium.copyWith(
                                    color: mutedText,
                                  ),
                                  isDense: true,
                                  filled: false,
                                  contentPadding: EdgeInsets.zero,
                                  border: InputBorder.none,
                                  enabledBorder: InputBorder.none,
                                  focusedBorder: InputBorder.none,
                                ),
                                onChanged: (value) {
                                  _coordinator.updateTranscript(value);
                                },
                              ),
                              const SizedBox(height: AppSpacing.sm),
                              Row(
                                children: [
                                  Icon(
                                    Icons.edit_note_rounded,
                                    size: 16,
                                    color: mutedText,
                                  ),
                                  const SizedBox(width: AppSpacing.xs),
                                  Expanded(
                                    child: Text(
                                      'Mic off: tap above to edit before submitting or tap mic to resume',
                                      style: AppTypography.labelSmall.copyWith(
                                        color: mutedText,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          )
                        : Text(
                            hasText ? transcript : 'e.g., "Chai 20 rupees on UPI, 450 rupees groceries yesterday"',
                            key: const Key(
                              'voice_recording_live_transcript_text',
                            ),
                            style: AppTypography.bodyMedium.copyWith(
                              color: hasText
                                  ? (isDark
                                        ? AppColors.darkText
                                        : AppColors.gray900)
                                  : mutedText,
                              height: 1.4,
                            ),
                          ),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildWaveformView(bool isDark) {
    final liveColor = isDark ? AppColors.emerald400 : AppColors.emerald700;
    final raised = isDark ? AppColors.darkSurfaceElevated : AppColors.gray100;
    final secondaryText = isDark
        ? AppColors.darkTextSecondary
        : AppColors.gray600;
    final mutedText = isDark ? AppColors.darkTextSecondary : AppColors.gray500;
    final amp = _isMicActive ? _currentAmplitude.clamp(0.0, 1.0) : 0.0;

    return Column(
      children: [
        SizedBox(
          width: 96,
          height: 96,
          child: Stack(
            alignment: Alignment.center,
            children: [
              // Live level ring: grows with the voice, only while the mic is on.
              if (_isMicActive)
                ExcludeSemantics(
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 120),
                    curve: Curves.easeOutCubic,
                    width: 64 + amp * 32,
                    height: 64 + amp * 32,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: liveColor.withValues(alpha: 0.35),
                        width: 2,
                      ),
                    ),
                  ),
                ),

              // Microphone toggle
              Semantics(
                button: true,
                label: _isMicActive ? 'Mute microphone' : 'Turn on microphone',
                child: Material(
                  color: _isMicActive ? liveColor : raised,
                  shape: const CircleBorder(),
                  child: InkWell(
                    key: const Key('voice_recording_mic_button'),
                    customBorder: const CircleBorder(),
                    onTap: _toggleMic,
                    child: SizedBox(
                      width: 64,
                      height: 64,
                      child: Icon(
                        _isMicActive
                            ? Icons.mic_rounded
                            : Icons.mic_off_rounded,
                        size: 24,
                        color: _isMicActive
                            ? (isDark ? AppColors.darkBg : AppColors.white)
                            : secondaryText,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.md),

        // Level meter (decorative): neutral history, live bar in emerald
        ExcludeSemantics(
          child: SizedBox(
            height: 24,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                for (var i = 0; i < _levels.length; i++)
                  Container(
                    width: 3,
                    height:
                        4 +
                        20 * (_isMicActive ? _levels[i].clamp(0.0, 1.0) : 0.0),
                    margin: const EdgeInsets.symmetric(horizontal: 1.5),
                    decoration: BoxDecoration(
                      color: _isMicActive && i == _levels.length - 1
                          ? liveColor
                          : (isDark ? AppColors.darkBorder : AppColors.gray300),
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
              ],
            ),
          ),
        ),
        const SizedBox(height: AppSpacing.sm),

        // Mic on / off status
        Text(
          _isMicActive ? 'Mic on' : 'Mic off',
          key: const Key('voice_recording_mic_badge'),
          style: AppTypography.labelSmall.copyWith(
            color: _isMicActive ? liveColor : mutedText,
          ),
        ),
      ],
    );
  }

  Widget _buildProcessingView(bool isDark) {
    return Column(
      children: [
        SizedBox(
          width: 32,
          height: 32,
          child: CircularProgressIndicator(
            strokeWidth: 3,
            valueColor: AlwaysStoppedAnimation<Color>(
              isDark ? AppColors.emerald400 : AppColors.emerald700,
            ),
            backgroundColor: isDark ? AppColors.darkBorder : AppColors.gray200,
          ),
        ),
        const SizedBox(height: AppSpacing.lg),
        Text(
          'Extracting financial entities locally…',
          style: AppTypography.bodyMedium.copyWith(
            color: isDark ? AppColors.darkTextSecondary : AppColors.gray600,
          ),
        ),
      ],
    );
  }

  Widget _buildErrorView(bool isDark) {
    return Column(
      children: [
        const Icon(
          Icons.error_outline_rounded,
          size: 32,
          color: AppColors.danger,
        ),
        const SizedBox(height: AppSpacing.md),
        Text(
          _errorMessage ?? 'An unexpected error occurred.',
          key: const Key('voice_recording_error_text'),
          style: AppTypography.bodyMedium.copyWith(
            color: isDark ? AppColors.darkText : AppColors.gray900,
            height: 1.4,
          ),
          textAlign: TextAlign.center,
        ),
      ],
    );
  }

  Widget _buildRecordingControls(bool isDark) {
    return Row(
      children: [
        // Cancel Button (>= 48x48)
        Expanded(
          child: Semantics(
            button: true,
            label: 'Cancel voice recording',
            child: SizedBox(
              height: 48,
              child: OutlinedButton.icon(
                key: const Key('voice_recording_cancel_button'),
                onPressed: _cancel,
                icon: const Icon(Icons.close_rounded, size: 18),
                label: const Text('Cancel'),
              ),
            ),
          ),
        ),
        const SizedBox(width: AppSpacing.md),

        // Done / Stop Button (>= 48x48)
        Expanded(
          child: Semantics(
            button: true,
            label: 'Finish recording and transcribe',
            child: SizedBox(
              height: 48,
              child: ElevatedButton.icon(
                key: const Key('voice_recording_done_button'),
                onPressed: _stopAndProcess,
                icon: const Icon(Icons.check_rounded, size: 18),
                label: const Text('Done'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: isDark
                      ? AppColors.emerald400
                      : AppColors.emerald700,
                  foregroundColor: isDark ? AppColors.darkBg : AppColors.white,
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildErrorControls(bool isDark) {
    return Semantics(
      button: true,
      label: 'Close voice recording modal',
      child: SizedBox(
        height: 48,
        child: ElevatedButton(
          key: const Key('voice_recording_error_close_button'),
          onPressed: _cancel,
          style: ElevatedButton.styleFrom(
            backgroundColor: isDark
                ? AppColors.darkSurfaceElevated
                : AppColors.gray100,
            foregroundColor: isDark ? AppColors.darkText : AppColors.gray900,
          ),
          child: const Text('Close'),
        ),
      ),
    );
  }
}
