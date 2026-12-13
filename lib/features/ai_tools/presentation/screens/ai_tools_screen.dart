import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../../core/constants/app_constants.dart';
import '../../../../core/memory/memory_manager.dart';
import '../../../../core/search/presentation/search_settings_controller.dart';
import '../../../../core/theme/design_system.dart';
import '../../../../core/voice/voice_pack_manager_controller.dart';
import '../../../../shared/widgets/shared_widgets.dart';
import '../../../ai_models/presentation/controllers/model_manager_controller.dart';

/// Real Capabilities & Quick Launch Hub for ARIA's multimodal and intelligence tools.
class AIToolsScreen extends ConsumerWidget {
  const AIToolsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    final modelState = ref.watch(modelManagerProvider);
    final searchSettings = ref.watch(searchSettingsProvider);
    final memoryCount = ref.watch(
      memoryManagerProvider.select((s) => s.approvedMemories.length),
    );
    final voicePacks = ref.watch(voicePackManagerProvider);
    final hasOfflineStt = voicePacks.sttPacks.any((p) => p.isInstalled);

    final modelReady =
        modelState.isAnyModelLoaded || modelState.selectedModel.isDownloaded;

    final tools = <_ToolItem>[
      _ToolItem(
        title: 'Live MiniMap Navigation',
        description:
            'OpenStreetMap turn-by-turn navigation & heading-up 128×64 OLED MiniMap for ARIA-Orbit.',
        icon: Icons.navigation_rounded,
        statusLabel: 'OSM + BLE',
        statusType: StatusType.localAI,
        actionLabel: 'Open Navigation',
        route: AppConstants.routeNavigation,
      ),
      _ToolItem(
        title: 'Web Search (SearchMob)',
        description:
            'Optional live web retrieval with grounded citations, or keep ARIA strictly offline.',
        icon: Icons.travel_explore_rounded,
        statusLabel: searchSettings.isEnabled ? 'Enabled' : 'Offline Only',
        statusType: searchSettings.isEnabled
            ? StatusType.online
            : StatusType.standby,
        actionLabel: 'Open AI Chat',
        route: AppConstants.routeChat,
      ),
      _ToolItem(
        title: 'Image Understanding',
        description:
            'Attach photos in Companion or AI Chat for on-device multimodal visual reasoning.',
        icon: Icons.image_search_rounded,
        statusLabel: modelReady ? 'Ready' : 'Needs Model',
        statusType: modelReady ? StatusType.localAI : StatusType.warning,
        actionLabel: 'Open AI Chat',
        route: AppConstants.routeChat,
      ),
      _ToolItem(
        title: 'Video Understanding',
        description:
            'Extract keyframes from local videos and ask ARIA questions offline.',
        icon: Icons.video_camera_back_outlined,
        statusLabel: modelReady ? 'Ready' : 'Needs Model',
        statusType: modelReady ? StatusType.localAI : StatusType.warning,
        actionLabel: 'Open AI Chat',
        route: AppConstants.routeChat,
      ),
      _ToolItem(
        title: 'Document Analysis',
        description:
            'Offline PDF, TXT, and Markdown reading with local question answering.',
        icon: Icons.description_outlined,
        statusLabel: modelReady ? 'Ready' : 'Needs Model',
        statusType: modelReady ? StatusType.localAI : StatusType.warning,
        actionLabel: 'Open AI Chat',
        route: AppConstants.routeChat,
      ),
      _ToolItem(
        title: 'Offline Voice & Multilingual Speech',
        description:
            'On-device Whisper speech recognition and expressive English, Tamil, and Hindi TTS.',
        icon: Icons.graphic_eq_rounded,
        statusLabel: hasOfflineStt ? 'Installed' : 'Setup Needed',
        statusType: hasOfflineStt ? StatusType.success : StatusType.warning,
        actionLabel: 'Open Models & Voice',
        route: AppConstants.routeModelManager,
      ),
      _ToolItem(
        title: 'Local Memory Engine',
        description:
            'Review, edit, and control what ARIA remembers privately on your device.',
        icon: Icons.psychology_alt_rounded,
        statusLabel: '$memoryCount Saved',
        statusType: StatusType.localAI,
        actionLabel: 'Open Memory',
        route: AppConstants.routeMemory,
      ),
      _ToolItem(
        title: 'Scientific Calculator & Logic',
        description:
            'Ask AI Chat for step-by-step math, code, formulas, and engineering analysis offline.',
        icon: Icons.calculate_outlined,
        statusLabel: modelReady ? 'Ready' : 'Needs Model',
        statusType: modelReady ? StatusType.localAI : StatusType.warning,
        actionLabel: 'Open AI Chat',
        route: AppConstants.routeChat,
      ),
    ];

    return Scaffold(
      appBar: AppBar(
        title: const Text(
          'AI Tools Suite',
          style: TextStyle(fontWeight: FontWeight.bold),
        ),
      ),
      body: SafeArea(
        child: ListView(
          padding: EdgeInsets.symmetric(
            horizontal: AriaLayout.horizontalGutter(context),
            vertical: AriaSpacing.md,
          ),
          children: [
            AppCard(
              variant: AppCardVariant.tonal,
              leading: Icon(
                Icons.hub_outlined,
                color: colors.primary,
                size: 28,
              ),
              title: 'On-Device Capabilities',
              subtitle:
                  'Launch ARIA\'s built-in multimodal, voice, memory, and optional web-search tools directly.',
            ),
            const SizedBox(height: AriaSpacing.lg),
            ...tools.map((tool) {
              return Padding(
                padding: const EdgeInsets.only(bottom: AriaSpacing.md),
                child: AppCard(
                  onTap: () => _launchRoute(context, tool.route),
                  leading: CircleAvatar(
                    radius: 22,
                    backgroundColor: colors.primaryContainer,
                    child: Icon(
                      tool.icon,
                      size: 22,
                      color: colors.onPrimaryContainer,
                    ),
                  ),
                  title: tool.title,
                  subtitle: tool.description,
                  trailing: AppStatusBadge(
                    label: tool.statusLabel,
                    type: tool.statusType,
                  ),
                  child: Align(
                    alignment: Alignment.centerRight,
                    child: AppButton(
                      label: tool.actionLabel,
                      icon: Icons.arrow_forward_rounded,
                      variant: AppButtonVariant.tonal,
                      compact: true,
                      onPressed: () => _launchRoute(context, tool.route),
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

  void _launchRoute(BuildContext context, String route) {
    final router = GoRouter.maybeOf(context);
    if (router == null) return;
    if (route == AppConstants.routeModelManager ||
        route == AppConstants.routeHelp ||
        route == AppConstants.routeAppearanceStudio ||
        route == AppConstants.routeBluetoothCompanion ||
        route == AppConstants.routeNavigation) {
      router.push(route);
    } else {
      router.go(route);
    }
  }
}

class _ToolItem {
  final String title;
  final String description;
  final IconData icon;
  final String statusLabel;
  final StatusType statusType;
  final String actionLabel;
  final String route;

  const _ToolItem({
    required this.title,
    required this.description,
    required this.icon,
    required this.statusLabel,
    required this.statusType,
    required this.actionLabel,
    required this.route,
  });
}
