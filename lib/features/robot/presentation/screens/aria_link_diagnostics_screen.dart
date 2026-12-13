import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../core/theme/design_system.dart';
import '../../../../shared/widgets/shared_widgets.dart';
import '../../domain/companion_state.dart';
import '../controllers/aria_link_controller.dart';
import '../controllers/companion_controller.dart';

class AriaLinkDiagnosticsScreen extends ConsumerStatefulWidget {
  const AriaLinkDiagnosticsScreen({super.key});

  @override
  ConsumerState<AriaLinkDiagnosticsScreen> createState() =>
      _AriaLinkDiagnosticsScreenState();
}

class _AriaLinkDiagnosticsScreenState
    extends ConsumerState<AriaLinkDiagnosticsScreen> {
  final TextEditingController _ttsSampleCtrl = TextEditingController(
    text: 'Hello, I am ARIA. My physical speaker is working.',
  );
  final TextEditingController _aiTextCtrl = TextEditingController();

  @override
  void dispose() {
    _ttsSampleCtrl.dispose();
    _aiTextCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final comp = ref.watch(companionControllerProvider);
    final compCtrl = ref.read(companionControllerProvider.notifier);
    final linkState = ref.watch(ariaLinkControllerProvider);
    final linkCtrl = ref.read(ariaLinkControllerProvider.notifier);
    final vl = comp.voiceLink;
    final bleOk = comp.isConnected;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Hardware Test Lab & Diagnostics'),
        actions: [
          IconButton(
            tooltip: 'Refresh Firmware Stats',
            onPressed: bleOk ? compCtrl.requestDiagStats : null,
            icon: const Icon(Icons.refresh),
          ),
          IconButton(
            tooltip: 'Copy Diagnostics',
            onPressed: () {
              final report = linkCtrl.buildDiagnosticsReport(comp);
              Clipboard.setData(ClipboardData(text: report));
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(
                  content: Text('Diagnostics copied (secrets excluded).'),
                ),
              );
            },
            icon: const Icon(Icons.copy),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(AriaSpacing.md),
        children: [
          // 7.1 Display Tests
          AppCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '7.1 Display & Expression Tests',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: AriaSpacing.xs),
                Text(
                  'Physical TFT verification requires visual confirmation on the robot.',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                const SizedBox(height: AriaSpacing.sm),
                Wrap(
                  spacing: AriaSpacing.xs,
                  runSpacing: AriaSpacing.xs,
                  children: [
                    'neutral',
                    'happy',
                    'sad',
                    'angry',
                    'listening',
                    'thinking',
                    'talking',
                    'love',
                    'sleep',
                    'surprised',
                  ].map((e) {
                    return ActionChip(
                      label: Text(e),
                      onPressed: bleOk ? () => compCtrl.sendExpression(e) : null,
                    );
                  }).toList(),
                ),
                const SizedBox(height: AriaSpacing.sm),
                Wrap(
                  spacing: AriaSpacing.xs,
                  runSpacing: AriaSpacing.xs,
                  children: [
                    'red',
                    'green',
                    'blue',
                    'white',
                    'black',
                    'eyes',
                    'stripe',
                    'selftest',
                    'resume',
                  ].map((mode) {
                    return OutlinedButton(
                      onPressed: bleOk
                          ? () => compCtrl.runTftDiagnostic(mode)
                          : null,
                      child: Text('TFT: $mode'),
                    );
                  }).toList(),
                ),
                const SizedBox(height: AriaSpacing.xs),
                Wrap(
                  spacing: AriaSpacing.xs,
                  children: [
                    ActionChip(
                      label: const Text('Showcase'),
                      onPressed: bleOk ? () => compCtrl.runDemo('showcase') : null,
                    ),
                    ActionChip(
                      label: const Text('Birth Sequence'),
                      onPressed: bleOk
                          ? () => compCtrl.playSequence('birth_of_intelligence')
                          : null,
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: AriaSpacing.md),

          // 7.2 & 7.3 Independent Mic Tests
          AppCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '7.2 & 7.3 Microphone Tests (Phone & Robot)',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: AriaSpacing.xs),
                if (linkState.activeTestStatus != null)
                  Text(
                    linkState.activeTestStatus!,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                const SizedBox(height: AriaSpacing.sm),
                Wrap(
                  spacing: AriaSpacing.xs,
                  runSpacing: AriaSpacing.xs,
                  children: [
                    FilledButton.tonal(
                      onPressed: !linkState.isTestRecording && !linkState.isBusy
                          ? linkCtrl.startPhoneMicTest
                          : null,
                      child: const Text('Start Phone Mic'),
                    ),
                    OutlinedButton(
                      onPressed: linkState.isTestRecording
                          ? linkCtrl.stopPhoneMicTest
                          : null,
                      child: const Text('Stop Phone Mic'),
                    ),
                    FilledButton.tonal(
                      onPressed: !linkState.isTestRecording && !linkState.isBusy
                          ? linkCtrl.startRobotMicTest
                          : null,
                      child: const Text('Start Robot Mic'),
                    ),
                    OutlinedButton(
                      onPressed: linkState.isTestRecording
                          ? linkCtrl.stopRobotMicTest
                          : null,
                      child: const Text('Stop Robot Mic'),
                    ),
                  ],
                ),
                const SizedBox(height: AriaSpacing.xs),
                Text(
                  'Live Robot RMS: ${vl.lastMicRms.toStringAsFixed(4)} • Last Capture: ${linkState.lastRecordingSourceLabel ?? "None"} (${(linkState.lastRecordingDurationMs / 1000).toStringAsFixed(1)}s)',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                if (linkState.lastRecordingPath != null) ...[
                  const SizedBox(height: AriaSpacing.xs),
                  Wrap(
                    spacing: AriaSpacing.xs,
                    children: [
                      OutlinedButton(
                        onPressed: () => linkCtrl.replayLastRecording(
                          target: AudioRoutePreference.phone,
                        ),
                        child: const Text('Replay Phone'),
                      ),
                      OutlinedButton(
                        onPressed: () => linkCtrl.replayLastRecording(
                          target: AudioRoutePreference.robot,
                        ),
                        child: const Text('Replay Robot'),
                      ),
                      TextButton(
                        onPressed: linkCtrl.discardLastRecording,
                        child: const Text('Discard'),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: AriaSpacing.md),

          // 7.4 & 7.5 Speaker Tests + 7.6 STT + 7.7 AI+TTS
          AppCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '7.4–7.7 Speaker, STT & AI+TTS Pipeline Tests',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: AriaSpacing.sm),
                TextField(
                  controller: _ttsSampleCtrl,
                  decoration: const InputDecoration(
                    labelText: 'TTS Speaker Sample Text',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
                const SizedBox(height: AriaSpacing.xs),
                Wrap(
                  spacing: AriaSpacing.xs,
                  runSpacing: AriaSpacing.xs,
                  children: [
                    OutlinedButton(
                      onPressed: bleOk ? compCtrl.testRobotSpeaker : null,
                      child: const Text('Robot Local 440Hz Tone'),
                    ),
                    FilledButton.tonal(
                      onPressed: !linkState.isBusy
                          ? () => linkCtrl.playSampleToSelectedSpeaker(
                                _ttsSampleCtrl.text,
                              )
                          : null,
                      child: Text(
                        'Speak Sample (${linkState.speakerSource == AudioRoutePreference.robot ? "Robot" : "Phone"})',
                      ),
                    ),
                    OutlinedButton(
                      onPressed: linkState.lastRecordingPath != null &&
                              !linkState.isBusy
                          ? linkCtrl.transcribeLastRecordingOnly
                          : null,
                      child: const Text('STT Only (No AI)'),
                    ),
                  ],
                ),
                const SizedBox(height: AriaSpacing.sm),
                TextField(
                  controller: _aiTextCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Type Question → Gemma → TTS → Selected Speaker',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
                const SizedBox(height: AriaSpacing.xs),
                FilledButton(
                  onPressed: !linkState.isBusy
                      ? () => linkCtrl.sendTextToAiAndSpeak(_aiTextCtrl.text)
                      : null,
                  child: const Text('Run AI + TTS Test'),
                ),
              ],
            ),
          ),
          const SizedBox(height: AriaSpacing.md),

          // Phase 12 Technical Diagnostics
          AppCard(
            child: ExpansionTile(
              initiallyExpanded: true,
              tilePadding: EdgeInsets.zero,
              title: const Text('Connection & Firmware Diagnostics'),
              children: [
                Align(
                  alignment: Alignment.centerLeft,
                  child: SelectableText(
                    linkCtrl.buildDiagnosticsReport(comp),
                    key: const Key('aria_link_diagnostics_text'),
                    style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
