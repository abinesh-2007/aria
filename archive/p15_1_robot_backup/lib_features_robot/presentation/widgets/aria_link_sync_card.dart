import 'package:flutter/material.dart';
import '../../../../core/theme/design_system.dart';
import '../../../../shared/widgets/shared_widgets.dart';
import '../../domain/aria_link_state.dart';
import '../../domain/companion_state.dart';
import '../controllers/aria_link_controller.dart';
import '../controllers/companion_controller.dart';

class AriaLinkSyncCard extends StatelessWidget {
  final CompanionState companionState;
  final AriaLinkState linkState;
  final CompanionController companionController;
  final AriaLinkController linkController;

  const AriaLinkSyncCard({
    super.key,
    required this.companionState,
    required this.linkState,
    required this.companionController,
    required this.linkController,
  });

  Widget _syncRow(
    BuildContext context, {
    required String title,
    required bool enabled,
    required bool available,
    required bool synced,
    required ValueChanged<bool> onChanged,
  }) {
    final (String label, StatusType type) = !available
        ? ('Unavailable', StatusType.offline)
        : !enabled
            ? ('Disabled', StatusType.offline)
            : synced
                ? ('Synchronized', StatusType.success)
                : ('Enabled', StatusType.info);

    return SwitchListTile(
      dense: true,
      contentPadding: EdgeInsets.zero,
      title: Text(title),
      subtitle: Align(
        alignment: Alignment.centerLeft,
        child: Padding(
          padding: const EdgeInsets.only(top: 2),
          child: AppStatusBadge(label: label, type: type),
        ),
      ),
      value: enabled,
      onChanged: onChanged,
    );
  }

  @override
  Widget build(BuildContext context) {
    final bleOk = companionState.isConnected;
    final hasSynced = bleOk && companionState.lastSyncTimestampMs > 0;

    return AppCard(
      key: const Key('aria_link_sync_card'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.sync, size: 20),
              const SizedBox(width: AriaSpacing.sm),
              Expanded(
                child: Text(
                  'App & Robot Synchronization',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ),
              FilledButton.tonalIcon(
                key: const Key('aria_link_sync_all_btn'),
                onPressed: bleOk ? linkController.syncAllNow : null,
                icon: const Icon(Icons.sync, size: 16),
                label: const Text('Sync All Now'),
              ),
            ],
          ),
          const SizedBox(height: AriaSpacing.sm),
          _syncRow(
            context,
            title: 'AI Facial Expression Sync',
            enabled: linkState.syncExpressionsEnabled,
            available: bleOk,
            synced: bleOk && linkState.syncExpressionsEnabled,
            onChanged: linkController.setSyncExpressionsEnabled,
          ),
          _syncRow(
            context,
            title: 'Conversation Activity Sync',
            enabled: linkState.syncActivityEnabled,
            available: bleOk,
            synced: bleOk && linkState.syncActivityEnabled,
            onChanged: linkController.setSyncActivityEnabled,
          ),
          _syncRow(
            context,
            title: 'Phone Battery Sync',
            enabled: companionState.batterySyncEnabled,
            available: bleOk,
            synced: hasSynced && companionState.battery != null,
            onChanged: companionController.setBatterySyncEnabled,
          ),
          _syncRow(
            context,
            title: 'Music Metadata Sync',
            enabled: companionState.musicSyncEnabled,
            available: bleOk && companionState.hasNotificationAccess,
            synced: hasSynced && companionState.hasNotificationAccess,
            onChanged: companionController.setMusicSyncEnabled,
          ),
          const SizedBox(height: AriaSpacing.xs),
          Text(
            'Display Mode',
            style: Theme.of(context).textTheme.labelMedium,
          ),
          const SizedBox(height: AriaSpacing.xs),
          Wrap(
            spacing: AriaSpacing.xs,
            runSpacing: AriaSpacing.xs,
            children: CompanionDisplayMode.values.map((m) {
              return ChoiceChip(
                label: Text(m.label),
                selected: companionState.displayMode == m,
                onSelected: bleOk
                    ? (_) => companionController.setDisplayMode(m)
                    : null,
              );
            }).toList(),
          ),
        ],
      ),
    );
  }
}
