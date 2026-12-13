import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../../app/theme/theme_provider.dart';
import '../../../../core/ai/conversation_session.dart';
import '../../../../core/constants/app_constants.dart';
import '../../../../core/theme/design_system.dart';
import '../../../../shared/providers/shared_providers.dart';
import '../../../../shared/widgets/shared_widgets.dart';
import '../../../ai_chat/presentation/controllers/ai_chat_controller.dart';
import '../../../ai_models/presentation/controllers/model_manager_controller.dart';
import '../../../companion/presentation/controllers/companion_chat_controller.dart';
import '../../../robot/domain/companion_state.dart';
import '../../../robot/presentation/controllers/companion_controller.dart';

/// Clean, real-data ARIA Home overview screen.
///
/// Kept accessible via [AppConstants.routeHome] while primary bottom
/// navigation centers on Companion, AI Chat, Voice, Memory, and Settings.
class HomeScreen extends ConsumerWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final themeMode = ref.watch(themeModeProvider);
    final userProfile = ref.watch(currentUserProvider);
    final modelState = ref.watch(modelManagerProvider);
    final selectedModel = modelState.selectedModel;
    final bleState = ref.watch(companionControllerProvider);
    final companionChat = ref.watch(companionChatProvider);
    final aiChat = ref.watch(aiChatProvider);

    final userName = userProfile?.displayName.trim().isNotEmpty == true
        ? userProfile!.displayName
        : 'there';
    final companionName =
        userProfile?.companionNickname?.trim().isNotEmpty == true
        ? userProfile!.companionNickname!
        : 'Aria';

    final recentSessions = _buildRecentConversations(
      companionSessions: companionChat.conversations,
      aiSessions: aiChat.conversations,
    );

    final (bleLabel, bleStatusType, bleSubtitle) = _bleSummary(
      bleState,
      userProfile?.companionPersonality ?? 'Warm & Friendly',
    );

    final (modelBadgeLabel, modelBadgeType, modelSubtitle) = _modelSummary(
      modelState,
    );

    return Scaffold(
      appBar: AppBar(
        title: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(6),
              decoration: BoxDecoration(
                color: colors.primaryContainer,
                shape: BoxShape.circle,
              ),
              child: Icon(
                Icons.auto_awesome_rounded,
                size: 20,
                color: colors.primary,
              ),
            ),
            const SizedBox(width: 10),
            const Text(
              AppConstants.appName,
              style: TextStyle(fontWeight: FontWeight.bold),
            ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: 'Setup Guide & Help',
            icon: const Icon(Icons.help_outline_rounded),
            onPressed: () => context.push(AppConstants.routeHelp),
          ),
          IconButton(
            tooltip: 'Toggle Theme',
            icon: Icon(
              themeMode == ThemeMode.dark
                  ? Icons.light_mode_outlined
                  : Icons.dark_mode_outlined,
            ),
            onPressed: () {
              ref.read(themeModeProvider.notifier).toggleTheme();
            },
          ),
          IconButton(
            tooltip: 'Settings',
            icon: const Icon(Icons.settings_outlined),
            onPressed: () => context.go(AppConstants.routeSettings),
          ),
        ],
      ),
      body: SafeArea(
        child: ListView(
          padding: EdgeInsets.symmetric(
            horizontal: AriaLayout.horizontalGutter(context),
            vertical: AriaSpacing.md,
          ),
          children: [
            // Greeting Header
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Hello, $userName',
                        style: theme.textTheme.headlineSmall?.copyWith(
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '$companionName is ready on your device.',
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                Semantics(
                  button: true,
                  label: 'Edit profile',
                  child: Material(
                    color: colors.primaryContainer,
                    shape: const CircleBorder(),
                    child: InkWell(
                      customBorder: const CircleBorder(),
                      onTap: () => context.push(AppConstants.routeProfile),
                      child: SizedBox(
                        width: 48,
                        height: 48,
                        child: Center(
                          child: Text(
                            userName.substring(0, 1).toUpperCase(),
                            style: theme.textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.bold,
                              color: colors.onPrimaryContainer,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: AriaSpacing.lg),

            // Real Companion & Hardware Status Card
            AppCard(
              variant: AppCardVariant.hero,
              leading: Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(
                  gradient: AriaThemeTokens.of(context).voiceActiveGradient,
                  shape: BoxShape.circle,
                ),
                child: const Icon(
                  Icons.auto_awesome_rounded,
                  color: Colors.white,
                  size: 24,
                ),
              ),
              title: '$companionName (Companion)',
              subtitle: bleSubtitle,
              trailing: AppStatusBadge(
                label: bleLabel,
                type: bleStatusType,
              ),
              child: Column(
                children: [
                  const SizedBox(height: AriaSpacing.sm),
                  Row(
                    children: [
                      Expanded(
                        child: AppButton(
                          label: 'Companion',
                          icon: Icons.auto_awesome_rounded,
                          onPressed: () =>
                              context.go(AppConstants.routeCompanion),
                        ),
                      ),
                      const SizedBox(width: AriaSpacing.sm),
                      Expanded(
                        child: AppButton(
                          label: 'AI Chat',
                          variant: AppButtonVariant.secondary,
                          icon: Icons.forum_rounded,
                          onPressed: () => context.go(AppConstants.routeChat),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: AriaSpacing.lg),

            // Real AI Model Status Panel
            AppModelStatusPanel(
              modelName: selectedModel.name,
              statusLabel: modelBadgeLabel,
              statusType: modelBadgeType,
              subtitle: modelSubtitle,
              metadataChips: [
                selectedModel.formattedSize,
                if (modelState.isDownloading)
                  'Downloading ${modelState.downloadState.formattedProgressPercentage}',
                if (modelState.isAnyModelLoaded) 'On-device RAM',
              ],
              actionLabel:
                  modelState.readinessStatus ==
                          ModelReadinessStatus.loadFailed ||
                      modelState.readinessStatus ==
                          ModelReadinessStatus.unloadedByPolicy
                  ? 'Retry Load'
                  : 'Manage Models',
              onAction: () {
                if (modelState.readinessStatus ==
                        ModelReadinessStatus.loadFailed ||
                    modelState.readinessStatus ==
                        ModelReadinessStatus.unloadedByPolicy) {
                  ref
                      .read(modelManagerProvider.notifier)
                      .ensureModelLoadedForConversation(
                        allowRetryAfterFailure: true,
                      );
                } else {
                  context.push(AppConstants.routeModelManager);
                }
              },
              onTap: () => context.push(AppConstants.routeModelManager),
            ),
            const SizedBox(height: AriaSpacing.xl),

            // Real Quick Actions (AI Tools)
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  'AI Tools',
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
                ),
                TextButton(
                  onPressed: () => context.push(AppConstants.routeTools),
                  child: const Text('All Tools'),
                ),
              ],
            ),
            const SizedBox(height: AriaSpacing.sm),
            Wrap(
              spacing: AriaSpacing.sm,
              runSpacing: AriaSpacing.sm,
              children: [
                _QuickLaunchChip(
                  icon: Icons.forum_rounded,
                  label: 'AI Assistant',
                  onTap: () => context.go(AppConstants.routeChat),
                ),
                _QuickLaunchChip(
                  icon: Icons.memory_rounded,
                  label: 'Models & Voice',
                  onTap: () => context.push(AppConstants.routeModelManager),
                ),
                _QuickLaunchChip(
                  icon: Icons.palette_outlined,
                  label: 'Appearance Studio',
                  onTap: () => context.push(AppConstants.routeAppearanceStudio),
                ),
                _QuickLaunchChip(
                  icon: Icons.psychology_alt_rounded,
                  label: 'Local Memory',
                  onTap: () => context.go(AppConstants.routeMemory),
                ),
                _QuickLaunchChip(
                  icon: Icons.bluetooth_connected_rounded,
                  label: 'Companion BLE',
                  onTap: () =>
                      context.push(AppConstants.routeBluetoothCompanion),
                ),
                _QuickLaunchChip(
                  icon: Icons.navigation_rounded,
                  label: 'MiniMap Nav',
                  onTap: () => context.push(AppConstants.routeNavigation),
                ),
                _QuickLaunchChip(
                  icon: Icons.help_outline_rounded,
                  label: 'Setup Guide',
                  onTap: () => context.push(AppConstants.routeHelp),
                ),
              ],
            ),
            const SizedBox(height: AriaSpacing.xl),

            // Real Recent Conversations
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  'Recent Conversations',
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
                ),
                TextButton(
                  onPressed: () => context.go(AppConstants.routeChat),
                  child: const Text('Open Chat'),
                ),
              ],
            ),
            const SizedBox(height: AriaSpacing.sm),
            if (recentSessions.isEmpty)
              AppCard(
                variant: AppCardVariant.tonal,
                leading: Icon(
                  Icons.chat_bubble_outline_rounded,
                  color: colors.primary,
                ),
                title: 'No conversations yet',
                subtitle:
                    'Start chatting with $companionName or open AI Chat to see your recent threads here.',
                child: AppButton(
                  label: 'Start Conversation',
                  icon: Icons.auto_awesome_rounded,
                  compact: true,
                  onPressed: () => context.go(AppConstants.routeCompanion),
                ),
              )
            else
              ...recentSessions.map((entry) {
                return Padding(
                  padding: const EdgeInsets.only(bottom: AriaSpacing.sm),
                  child: AppCard(
                    onTap: () {
                      if (entry.isCompanion) {
                        ref
                            .read(companionChatProvider.notifier)
                            .selectConversation(entry.session.id);
                        context.go(AppConstants.routeCompanion);
                      } else {
                        ref
                            .read(aiChatProvider.notifier)
                            .selectConversation(entry.session.id);
                        context.go(AppConstants.routeChat);
                      }
                    },
                    padding: const EdgeInsets.symmetric(
                      horizontal: AriaSpacing.md,
                      vertical: AriaSpacing.md,
                    ),
                    leading: CircleAvatar(
                      radius: 20,
                      backgroundColor: entry.isCompanion
                          ? colors.primaryContainer
                          : colors.secondaryContainer,
                      child: Icon(
                        entry.isCompanion
                            ? Icons.auto_awesome_rounded
                            : Icons.forum_outlined,
                        size: 18,
                        color: entry.isCompanion
                            ? colors.onPrimaryContainer
                            : colors.onSecondaryContainer,
                      ),
                    ),
                    title: entry.session.title,
                    subtitle: entry.previewText,
                    trailing: Text(
                      _formatRelativeTime(entry.session.updatedAt),
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  ),
                );
              }),
          ],
        ),
      ),
    );
  }

  (String, StatusType, String) _bleSummary(
    CompanionState bleState,
    String persona,
  ) {
    if (bleState.isConnected) {
      final device = bleState.connectedDeviceName ?? 'ARIA-Orbit';
      final batteryPart = bleState.battery != null
          ? ' • Battery: ${bleState.battery!.percentage}%'
          : '';
      return (
        'BLE Connected',
        StatusType.success,
        '$device$batteryPart • Persona: $persona',
      );
    }
    if (bleState.isBusy) {
      return (
        'Connecting',
        StatusType.info,
        'Searching for companion device • Persona: $persona',
      );
    }
    return (
      'On-Device',
      StatusType.localAI,
      'Persona: $persona • Offline-ready companion',
    );
  }

  (String, StatusType, String) _modelSummary(ModelManagerState state) {
    final selected = state.selectedModel;
    return switch (state.readinessStatus) {
      ModelReadinessStatus.ready => (
        'Ready',
        StatusType.localAI,
        'Loaded in device memory and ready for offline conversation.',
      ),
      ModelReadinessStatus.loading => (
        'Loading',
        StatusType.info,
        'Loading local AI model into memory...',
      ),
      ModelReadinessStatus.loadFailed => (
        'Needs Retry',
        StatusType.error,
        'ARIA could not load the model. Tap to retry or inspect storage.',
      ),
      ModelReadinessStatus.unloadedByPolicy => (
        'Paused',
        StatusType.warning,
        'Paused to save device memory or battery. Tap to reload.',
      ),
      ModelReadinessStatus.unavailable =>
        selected.isDownloaded
            ? (
                'Installed',
                StatusType.success,
                'Installed on device • Ready to load when you chat.',
              )
            : (
                'Not Installed',
                StatusType.standby,
                'Download ${selected.formattedSize} to chat completely offline.',
              ),
    };
  }

  List<_RecentEntry> _buildRecentConversations({
    required List<ConversationSession> companionSessions,
    required List<ConversationSession> aiSessions,
  }) {
    final entries = <_RecentEntry>[
      for (final session in companionSessions)
        if (session.messages.any((m) => !m.isSimulated))
          _RecentEntry(session: session, isCompanion: true),
      for (final session in aiSessions)
        if (session.messages.length > 1)
          _RecentEntry(session: session, isCompanion: false),
    ];
    entries.sort(
      (a, b) => b.session.updatedAt.compareTo(a.session.updatedAt),
    );
    return entries.take(4).toList();
  }

  String _formatRelativeTime(DateTime timestamp) {
    final diff = DateTime.now().difference(timestamp);
    if (diff.inMinutes < 1) return 'Just now';
    if (diff.inHours < 1) return '${diff.inMinutes}m ago';
    if (diff.inDays < 1) return '${diff.inHours}h ago';
    if (diff.inDays == 1) return 'Yesterday';
    return '${timestamp.month}/${timestamp.day}';
  }
}

class _RecentEntry {
  final ConversationSession session;
  final bool isCompanion;

  const _RecentEntry({required this.session, required this.isCompanion});

  String get previewText {
    if (session.messages.isEmpty) {
      return isCompanion ? 'Companion thread' : 'AI Chat thread';
    }
    final last = session.messages.last.text.trim().replaceAll('\n', ' ');
    return last.length > 90 ? '${last.substring(0, 90)}...' : last;
  }
}

class _QuickLaunchChip extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  const _QuickLaunchChip({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final tokens = AriaThemeTokens.of(context);

    return AriaTactileScale(
      child: Material(
        color: colors.surfaceContainerLow,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AriaRadius.md),
          side: BorderSide(color: tokens.subtleBorder),
        ),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(AriaRadius.md),
          child: ConstrainedBox(
            constraints: const BoxConstraints(
              minWidth: AriaSpacing.minTouchTarget,
              minHeight: AriaSpacing.minTouchTarget,
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: AriaSpacing.md,
                vertical: AriaSpacing.sm,
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(icon, size: 18, color: colors.primary),
                  const SizedBox(width: AriaSpacing.sm),
                  Flexible(
                    child: Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.labelLarge,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
