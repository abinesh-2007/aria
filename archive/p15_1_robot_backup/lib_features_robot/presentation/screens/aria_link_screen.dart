import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../../core/constants/app_constants.dart';
import '../../../../core/theme/design_system.dart';
import '../../../../shared/widgets/shared_widgets.dart';
import '../../application/aria_experience_orchestrator.dart';
import '../controllers/aria_link_controller.dart';
import '../controllers/companion_controller.dart';
import '../widgets/aria_link_connection_card.dart';
import '../widgets/aria_link_sync_card.dart';
import '../widgets/aria_link_voice_test_card.dart';
import '../widgets/sentient_circular_preview.dart';
import 'aria_link_diagnostics_screen.dart';

class AriaLinkScreen extends ConsumerWidget {
  const AriaLinkScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final compState = ref.watch(companionControllerProvider);
    final compCtrl = ref.read(companionControllerProvider.notifier);
    final linkState = ref.watch(ariaLinkControllerProvider);
    final linkCtrl = ref.read(ariaLinkControllerProvider.notifier);
    // Keep P15 Experience Orchestrator active while ARIA Link is open
    ref.watch(ariaExperienceOrchestratorProvider);

    final robotTitle = compState.connectedDeviceName ??
        compState.lastDeviceName ??
        'ARIA-Orbit';
    final robotAddr = compState.connectedDeviceAddress ??
        compState.lastDeviceAddress ??
        'Not paired yet';

    return Scaffold(
      appBar: AppBar(
        title: const Text('ARIA Link'),
        actions: [
          IconButton(
            tooltip: 'Hardware Test Lab & Diagnostics',
            onPressed: () {
              Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => const AriaLinkDiagnosticsScreen(),
                ),
              );
            },
            icon: const Icon(Icons.biotech_outlined),
          ),
          IconButton(
            tooltip: 'Advanced Bluetooth Companion',
            onPressed: () => context.push(AppConstants.routeBluetoothCompanion),
            icon: const Icon(Icons.bluetooth_outlined),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(AriaSpacing.md),
        children: [
          // Header: Simulated Circular Preview + Robot Identity
          AppCard(
            child: Column(
              children: [
                SentientCircularPreview(state: compState, size: 152),
                const SizedBox(height: AriaSpacing.xs),
                Text(
                  'Simulated Preview (Not physical TFT output)',
                  key: const Key('aria_link_simulated_preview_label'),
                  style: Theme.of(context).textTheme.labelSmall?.copyWith(
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                ),
                const SizedBox(height: AriaSpacing.sm),
                Text(
                  robotTitle,
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                Text(
                  robotAddr,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                ),
              ],
            ),
          ),
          const SizedBox(height: AriaSpacing.md),

          AriaLinkConnectionCard(
            companionState: compState,
            linkState: linkState,
            companionController: compCtrl,
            linkController: linkCtrl,
          ),
          const SizedBox(height: AriaSpacing.md),

          AriaLinkVoiceTestCard(
            companionState: compState,
            linkState: linkState,
            companionController: compCtrl,
            linkController: linkCtrl,
          ),
          const SizedBox(height: AriaSpacing.md),

          AriaLinkSyncCard(
            companionState: compState,
            linkState: linkState,
            companionController: compCtrl,
            linkController: linkCtrl,
          ),
          const SizedBox(height: AriaSpacing.md),

          AppCard(
            child: ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.biotech_outlined),
              title: const Text('Hardware Test Lab & Diagnostics'),
              subtitle: const Text(
                'Independent display, mic, speaker, STT, AI+TTS tests & ESP32 telemetry',
              ),
              trailing: const Icon(Icons.chevron_right),
              onTap: () {
                Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => const AriaLinkDiagnosticsScreen(),
                  ),
                );
              },
            ),
          ),
          const SizedBox(height: AriaSpacing.sm),
          AppCard(
            child: ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.settings_bluetooth),
              title: const Text('Bluetooth Companion & Permissions'),
              subtitle: const Text(
                'Notification access, media sync, and advanced BLE settings',
              ),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => context.push(AppConstants.routeBluetoothCompanion),
            ),
          ),
        ],
      ),
    );
  }
}
