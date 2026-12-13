import 'package:flutter/material.dart';
import '../../../../core/theme/design_system.dart';
import '../../../../shared/widgets/shared_widgets.dart';
import '../../domain/companion_state.dart';
import '../../domain/experience_orchestrator_state.dart';
import '../controllers/companion_controller.dart';

class VoiceLinkCard extends StatelessWidget {
  final CompanionState state;
  final CompanionController controller;
  final ExperienceState? experienceState;

  const VoiceLinkCard({
    super.key,
    required this.state,
    required this.controller,
    this.experienceState,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final vl = state.voiceLink;

    final expLabel = experienceState?.userFacingReadinessLabel;
    final audioStatusBadge = vl.audioAuthenticated
        ? (expLabel ?? 'Voice Ready', StatusType.success)
        : vl.audioWifiConnected
        ? (expLabel ?? 'Authenticating Audio', StatusType.info)
        : vl.netState == 1
        ? (expLabel ?? 'Connecting Audio', StatusType.warning)
        : (expLabel ?? 'Audio Offline', StatusType.offline);

    return AppCard(
      key: const Key('voicelink_card'),
      variant: AppCardVariant.outlined,
      padding: const EdgeInsets.all(AriaSpacing.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'VoiceLink Hardware Audio',
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'INMP441 mic + MAX98357A speaker over authenticated Wi-Fi',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              AppStatusBadge(
                key: const Key('voicelink_status_badge'),
                label: audioStatusBadge.$1,
                type: audioStatusBadge.$2,
              ),
            ],
          ),
          const SizedBox(height: AriaSpacing.md),

          SwitchListTile.adaptive(
            contentPadding: EdgeInsets.zero,
            title: const Text('Enable VoiceLink Audio'),
            subtitle: const Text(
              'Route voice input/output through ARIA-Orbit hardware',
            ),
            value: vl.enabled,
            onChanged: controller.setVoiceLinkEnabled,
          ),

          // Capability & Transport Matrix
          Wrap(
            spacing: AriaSpacing.sm,
            runSpacing: AriaSpacing.xs,
            children: [
              _capChip(
                context,
                'BLE: ${state.isConnected ? "Connected" : "Offline"}',
                state.isConnected,
              ),
              _capChip(
                context,
                'Wi-Fi: ${vl.netStateLabel}${vl.robotIp.isNotEmpty && vl.robotIp != "0.0.0.0" ? " (${vl.robotIp})" : ""}',
                vl.audioWifiConnected,
              ),
              _capChip(
                context,
                'Mic: ${vl.micInitialized ? "Initialized" : vl.micPinReserved ? "Reserved" : "Unavailable"}',
                vl.micInitialized || vl.micPinReserved,
              ),
              _capChip(
                context,
                'Speaker: ${vl.spkInitialized ? "Initialized" : vl.spkPinReserved ? "Reserved" : "Unavailable"}',
                vl.spkInitialized || vl.spkPinReserved,
              ),
              if (vl.audioLatencyMs > 0)
                _capChip(context, 'RTT: ${vl.audioLatencyMs} ms', true),
            ],
          ),

          if (vl.audioWifiError != null && vl.audioWifiError!.isNotEmpty) ...[
            const SizedBox(height: AriaSpacing.sm),
            Text(
              vl.audioWifiError!,
              style: theme.textTheme.bodySmall?.copyWith(color: colors.error),
            ),
          ],

          const SizedBox(height: AriaSpacing.md),
          Text(
            'Microphone Input Source',
            style: theme.textTheme.labelMedium?.copyWith(
              color: colors.onSurfaceVariant,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: AriaSpacing.xs),
          SegmentedButton<AudioRoutePreference>(
            key: const Key('voicelink_mic_source_seg'),
            segments: AudioRoutePreference.values
                .map(
                  (m) => ButtonSegment(value: m, label: Text(m.label)),
                )
                .toList(),
            selected: {vl.micSource},
            onSelectionChanged: (s) => controller.setMicSource(s.first),
          ),

          const SizedBox(height: AriaSpacing.md),
          Text(
            'Speaker Output Source',
            style: theme.textTheme.labelMedium?.copyWith(
              color: colors.onSurfaceVariant,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: AriaSpacing.xs),
          SegmentedButton<AudioRoutePreference>(
            key: const Key('voicelink_spk_source_seg'),
            segments: AudioRoutePreference.values
                .map(
                  (m) => ButtonSegment(value: m, label: Text(m.label)),
                )
                .toList(),
            selected: {vl.speakerSource},
            onSelectionChanged: (s) => controller.setSpeakerSource(s.first),
          ),

          const SizedBox(height: AriaSpacing.sm),
          SwitchListTile.adaptive(
            contentPadding: EdgeInsets.zero,
            title: const Text('Auto Fallback to Phone Speaker'),
            subtitle: const Text(
              'Use phone speaker when robot speaker is disconnected',
            ),
            value: vl.autoFallback,
            onChanged: controller.setAutoFallback,
          ),

          // Volume & Mutes
          Row(
            children: [
              const Icon(Icons.volume_up_rounded, size: 18),
              const SizedBox(width: AriaSpacing.sm),
              Expanded(
                child: Text(
                  'Robot Speaker Volume (${vl.robotVolumePct}% • Firmware-limited volume)',
                  style: theme.textTheme.bodySmall,
                ),
              ),
            ],
          ),
          Slider(
            value: vl.robotVolumePct.toDouble(),
            min: 0,
            max: 100,
            divisions: 20,
            label: '${vl.robotVolumePct}%',
            onChanged: (v) => controller.setRobotVolume(v.round()),
          ),

          Row(
            children: [
              Expanded(
                child: FilterChip(
                  label: Text(vl.micMuted ? 'Mic Muted' : 'Mic Unmuted'),
                  selected: vl.micMuted,
                  avatar: Icon(
                    vl.micMuted ? Icons.mic_off_rounded : Icons.mic_rounded,
                    size: 16,
                  ),
                  onSelected: (v) => controller.setRobotMicMuted(v),
                ),
              ),
              const SizedBox(width: AriaSpacing.sm),
              Expanded(
                child: FilterChip(
                  label: Text(vl.spkMuted ? 'Spk Muted' : 'Spk Unmuted'),
                  selected: vl.spkMuted,
                  avatar: Icon(
                    vl.spkMuted
                        ? Icons.volume_off_rounded
                        : Icons.volume_up_rounded,
                    size: 16,
                  ),
                  onSelected: (v) => controller.setRobotSpkMuted(v),
                ),
              ),
            ],
          ),

          const SizedBox(height: AriaSpacing.md),
          // Live Mic RMS Meter
          Row(
            children: [
              Text('Mic Level:', style: theme.textTheme.labelSmall),
              const SizedBox(width: AriaSpacing.sm),
              Expanded(
                child: LinearProgressIndicator(
                  value: (vl.lastMicRms * 4.0).clamp(0.0, 1.0),
                  minHeight: 6,
                ),
              ),
            ],
          ),
          const SizedBox(height: AriaSpacing.md),

          // Wi-Fi Provisioning & Hardware Tests
          Wrap(
            spacing: AriaSpacing.sm,
            runSpacing: AriaSpacing.sm,
            children: [
              OutlinedButton.icon(
                onPressed: state.isConnected
                    ? () => _showWifiDialog(context, controller, vl.wifiSsid)
                    : null,
                icon: const Icon(Icons.wifi_rounded, size: 16),
                label: const Text('Setup Wi-Fi'),
              ),
              OutlinedButton.icon(
                onPressed: state.isConnected ? controller.startRobotSoftAp : null,
                icon: const Icon(Icons.wifi_tethering_rounded, size: 16),
                label: const Text('Robot SoftAP'),
              ),
              OutlinedButton.icon(
                onPressed: state.isConnected
                    ? () => controller.connectAudioWifi()
                    : null,
                icon: const Icon(Icons.link_rounded, size: 16),
                label: const Text('Connect Audio'),
              ),
              OutlinedButton.icon(
                onPressed: state.isConnected ? controller.testRobotMic : null,
                icon: const Icon(Icons.graphic_eq_rounded, size: 16),
                label: const Text('Mic Test'),
              ),
              OutlinedButton.icon(
                onPressed: state.isConnected ? controller.testRobotSpeaker : null,
                icon: const Icon(Icons.surround_sound_rounded, size: 16),
                label: const Text('Speaker Test'),
              ),
              OutlinedButton.icon(
                onPressed:
                    vl.audioWifiConnected ? controller.pingRobotAudio : null,
                icon: const Icon(Icons.speed_rounded, size: 16),
                label: const Text('Ping RTT'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _capChip(BuildContext context, String text, bool ok) {
    final colors = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: ok
            ? colors.primaryContainer.withValues(alpha: 0.45)
            : colors.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(AriaRadius.pill),
      ),
      child: Text(
        text,
        style: Theme.of(context).textTheme.labelSmall?.copyWith(
              color: ok ? colors.onPrimaryContainer : colors.onSurfaceVariant,
            ),
      ),
    );
  }

  Future<void> _showWifiDialog(
    BuildContext context,
    CompanionController controller,
    String currentSsid,
  ) async {
    final ssidCtrl = TextEditingController(text: currentSsid);
    final passCtrl = TextEditingController();
    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('VoiceLink Wi-Fi Setup'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text(
              'Enter the 2.4 GHz Wi-Fi or phone hotspot name and password for your ARIA-Orbit robot. Credentials are stored only on the robot.',
            ),
            const SizedBox(height: AriaSpacing.md),
            TextField(
              controller: ssidCtrl,
              decoration: const InputDecoration(
                labelText: 'Wi-Fi SSID',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: AriaSpacing.sm),
            TextField(
              controller: passCtrl,
              obscureText: true,
              decoration: const InputDecoration(
                labelText: 'Wi-Fi Password',
                border: OutlineInputBorder(),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Provision & Connect'),
          ),
        ],
      ),
    );
    if (saved == true && ssidCtrl.text.trim().isNotEmpty) {
      await controller.configureRobotWifi(
        ssidCtrl.text.trim(),
        passCtrl.text,
      );
      await controller.requestVoiceLinkStatus();
    }
    ssidCtrl.dispose();
    passCtrl.dispose();
  }
}
