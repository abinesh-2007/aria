import 'package:flutter/material.dart';
import '../../../../core/theme/design_system.dart';
import '../../../../shared/widgets/shared_widgets.dart';
import '../../domain/aria_link_state.dart';
import '../../domain/companion_state.dart';
import '../controllers/aria_link_controller.dart';
import '../controllers/companion_controller.dart';

class AriaLinkVoiceTestCard extends StatelessWidget {
  final CompanionState companionState;
  final AriaLinkState linkState;
  final CompanionController companionController;
  final AriaLinkController linkController;

  const AriaLinkVoiceTestCard({
    super.key,
    required this.companionState,
    required this.linkState,
    required this.companionController,
    required this.linkController,
  });

  String _formatDuration(int ms) {
    final totalSec = ms ~/ 1000;
    final mins = (totalSec ~/ 60).toString().padLeft(2, '0');
    final secs = (totalSec % 60).toString().padLeft(2, '0');
    return '$mins:$secs';
  }

  StatusType _stageBadgeType(AriaLinkVoiceStage stage) {
    return switch (stage) {
      AriaLinkVoiceStage.ready => StatusType.offline,
      AriaLinkVoiceStage.completed => StatusType.success,
      AriaLinkVoiceStage.failed => StatusType.error,
      AriaLinkVoiceStage.cancelled => StatusType.warning,
      _ => StatusType.info,
    };
  }

  @override
  Widget build(BuildContext context) {
    final vl = companionState.voiceLink;
    final selectorsLocked = linkState.isBusy;
    final remainingSec = 60 - (linkState.recordingDurationMs ~/ 1000);

    return AppCard(
      key: const Key('aria_link_voice_card'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.graphic_eq, size: 20),
              const SizedBox(width: AriaSpacing.sm),
              Expanded(
                child: Text(
                  'Manual AI Voice Center',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ),
              AppStatusBadge(
                key: const Key('aria_link_voice_stage_badge'),
                label: linkState.voiceStage.label,
                type: _stageBadgeType(linkState.voiceStage),
              ),
            ],
          ),
          const SizedBox(height: AriaSpacing.md),

          // Microphone Selector
          Text(
            'Microphone Input',
            style: Theme.of(context).textTheme.labelLarge,
          ),
          const SizedBox(height: AriaSpacing.xs),
          SegmentedButton<AudioRoutePreference>(
            key: const Key('aria_link_mic_selector'),
            segments: const [
              ButtonSegment(
                value: AudioRoutePreference.phone,
                label: Text('Phone Mic'),
                icon: Icon(Icons.phone_android, size: 16),
              ),
              ButtonSegment(
                value: AudioRoutePreference.robot,
                label: Text('Robot Mic'),
                icon: Icon(Icons.mic, size: 16),
              ),
            ],
            selected: {linkState.micSource},
            onSelectionChanged: selectorsLocked
                ? null
                : (sel) {
                    if (sel.isNotEmpty) {
                      linkController.setMicSource(sel.first);
                    }
                  },
          ),
          const SizedBox(height: AriaSpacing.sm),

          // Speaker Selector
          Text(
            'Speaker Output',
            style: Theme.of(context).textTheme.labelLarge,
          ),
          const SizedBox(height: AriaSpacing.xs),
          SegmentedButton<AudioRoutePreference>(
            key: const Key('aria_link_spk_selector'),
            segments: const [
              ButtonSegment(
                value: AudioRoutePreference.phone,
                label: Text('Phone Speaker'),
                icon: Icon(Icons.volume_up, size: 16),
              ),
              ButtonSegment(
                value: AudioRoutePreference.robot,
                label: Text('Robot Speaker'),
                icon: Icon(Icons.speaker, size: 16),
              ),
            ],
            selected: {linkState.speakerSource},
            onSelectionChanged: selectorsLocked
                ? null
                : (sel) {
                    if (sel.isNotEmpty) {
                      linkController.setSpeakerSource(sel.first);
                    }
                  },
          ),
          const SizedBox(height: AriaSpacing.md),

          // Primary Start / Stop & Send / Cancel / Stop Speaking Controls
          Wrap(
            spacing: AriaSpacing.sm,
            runSpacing: AriaSpacing.xs,
            children: [
              if (!linkState.isRecording)
                FilledButton.icon(
                  key: const Key('aria_link_start_listening_btn'),
                  onPressed: linkState.isBusy
                      ? null
                      : linkController.startListening,
                  icon: const Icon(Icons.mic_none),
                  label: const Text('Start Listening'),
                ),
              if (linkState.isRecording) ...[
                FilledButton.icon(
                  key: const Key('aria_link_stop_send_btn'),
                  onPressed: linkState.isSubmitting
                      ? null
                      : linkController.stopAndSendToAi,
                  icon: const Icon(Icons.send),
                  label: const Text('Stop & Send to AI'),
                ),
                OutlinedButton.icon(
                  key: const Key('aria_link_cancel_btn'),
                  onPressed: linkController.cancelRecording,
                  icon: const Icon(Icons.close),
                  label: const Text('Cancel'),
                ),
              ],
              if (linkState.isSpeaking)
                FilledButton.tonalIcon(
                  key: const Key('aria_link_stop_speaking_btn'),
                  onPressed: linkController.stopSpeaking,
                  icon: const Icon(Icons.stop_circle_outlined),
                  label: const Text('Stop Speaking'),
                ),
            ],
          ),

          // Live Recording Waveform & Timer
          if (linkState.isRecording || linkState.waveformSamples.isNotEmpty) ...[
            const SizedBox(height: AriaSpacing.md),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  'Duration: ${_formatDuration(linkState.recordingDurationMs)}',
                  key: const Key('aria_link_rec_duration'),
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                if (linkState.isRecording && remainingSec <= 15)
                  Text(
                    '${remainingSec}s remaining (65s limit)',
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: Theme.of(context).colorScheme.error,
                        ),
                  ),
              ],
            ),
            const SizedBox(height: AriaSpacing.xs),
            SizedBox(
              height: 36,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: List.generate(36, (i) {
                  final samples = linkState.waveformSamples;
                  final val = i < samples.length ? samples[i] : 0.05;
                  return Expanded(
                    child: Container(
                      margin: const EdgeInsets.symmetric(horizontal: 1),
                      height: 4 + (val.clamp(0.0, 1.0) * 30),
                      decoration: BoxDecoration(
                        color: Theme.of(context).colorScheme.primary.withValues(
                              alpha: i < samples.length ? 0.9 : 0.2,
                            ),
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  );
                }),
              ),
            ),
          ],

          const SizedBox(height: AriaSpacing.md),

          // Recognized Speech & AI Response
          if (linkState.recognizedText.isNotEmpty) ...[
            Text('Recognized Speech', style: Theme.of(context).textTheme.labelMedium),
            const SizedBox(height: 2),
            Text(
              linkState.recognizedText,
              key: const Key('aria_link_recognized_text'),
              style: Theme.of(context).textTheme.bodyMedium,
            ),
            const SizedBox(height: AriaSpacing.sm),
          ],
          if (linkState.aiResponseText.isNotEmpty) ...[
            Text('ARIA Response', style: Theme.of(context).textTheme.labelMedium),
            const SizedBox(height: 2),
            Text(
              linkState.aiResponseText,
              key: const Key('aria_link_ai_response_text'),
              style: Theme.of(context).textTheme.bodyMedium,
            ),
            const SizedBox(height: AriaSpacing.sm),
          ],

          // 9-Stage Workflow Timeline
          Wrap(
            spacing: 4,
            runSpacing: 4,
            children: [
              AriaLinkVoiceStage.ready,
              AriaLinkVoiceStage.recording,
              AriaLinkVoiceStage.audioReceived,
              AriaLinkVoiceStage.recognizing,
              AriaLinkVoiceStage.thinking,
              AriaLinkVoiceStage.ttsGenerating,
              AriaLinkVoiceStage.buffering,
              AriaLinkVoiceStage.speaking,
              AriaLinkVoiceStage.completed,
            ].map((st) {
              final active = linkState.voiceStage == st;
              return Chip(
                visualDensity: VisualDensity.compact,
                label: Text(st.label, style: const TextStyle(fontSize: 11)),
                backgroundColor: active
                    ? Theme.of(context).colorScheme.primaryContainer
                    : null,
              );
            }).toList(),
          ),

          // Latency Trace
          if (linkState.latency.sttMs != null ||
              linkState.latency.totalResponseMs != null) ...[
            const SizedBox(height: AriaSpacing.xs),
            Wrap(
              spacing: AriaSpacing.sm,
              children: [
                if (linkState.latency.micActivationMs != null)
                  Text('Mic: ${linkState.latency.micActivationMs}ms',
                      style: Theme.of(context).textTheme.labelSmall),
                if (linkState.latency.sttMs != null)
                  Text('STT: ${linkState.latency.sttMs}ms',
                      style: Theme.of(context).textTheme.labelSmall),
                if (linkState.latency.gemmaFirstTokenMs != null)
                  Text('1st Token: ${linkState.latency.gemmaFirstTokenMs}ms',
                      style: Theme.of(context).textTheme.labelSmall),
                if (linkState.latency.totalResponseMs != null)
                  Text('Total: ${linkState.latency.totalResponseMs}ms',
                      style: Theme.of(context).textTheme.labelSmall),
              ],
            ),
          ],

          const Divider(height: AriaSpacing.lg),

          // Firmware-limited volume control
          Text(
            'Robot Speaker Volume (${vl.robotVolumePct}% • Firmware-limited volume)',
            key: const Key('aria_link_volume_label'),
            style: Theme.of(context).textTheme.bodySmall,
          ),
          Slider(
            value: vl.robotVolumePct.toDouble().clamp(0, 100),
            min: 0,
            max: 100,
            divisions: 20,
            onChanged: companionState.isConnected
                ? (v) => companionController.setRobotVolume(v.round())
                : null,
          ),
        ],
      ),
    );
  }
}
