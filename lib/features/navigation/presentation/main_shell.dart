import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../core/constants/app_constants.dart';
import '../../../core/memory/memory_manager.dart';
import '../../../core/theme/design_system.dart';
import '../../../core/voice/voice_state_manager.dart';
import '../../ai_models/presentation/controllers/model_manager_controller.dart';

/// Adaptive Material 3 navigation shell hosting ARIA's stateful branch views
/// (`IndexedStack`) without resetting active AI or voice sessions.
///
/// - Compact screens (`width < 600dp`): Polished M3 bottom [NavigationBar]
///   with smooth animated selection feedback.
/// - Medium / Expanded screens (`width >= 600dp`): Adaptive [NavigationRail]
///   (extended with labels on `width >= 840dp`) alongside the preserved branch
///   viewport.
class MainShell extends ConsumerWidget {
  final StatefulNavigationShell navigationShell;

  const MainShell({super.key, required this.navigationShell});

  void _onDestinationSelected(BuildContext context, int index) {
    if (index != navigationShell.currentIndex &&
        !AriaMotion.isReducedMotion(context)) {
      unawaited(HapticFeedback.selectionClick());
    }
    navigationShell.goBranch(
      index,
      initialLocation: index == navigationShell.currentIndex,
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final tokens = AriaThemeTokens.of(context);
    final sizeClass = AriaLayout.sizeClassOf(context);
    final useRail = sizeClass != AriaWindowSizeClass.compact;
    final isExtendedRail = sizeClass == AriaWindowSizeClass.expanded;

    final modelBadge = ref.watch(
      modelManagerProvider.select(
        (m) => (
          isDownloading: m.isDownloading,
          loadFailed: m.readinessStatus == ModelReadinessStatus.loadFailed,
        ),
      ),
    );
    final pendingMemoryCount = ref.watch(
      memoryManagerProvider.select((state) => state.pendingSuggestions.length),
    );
    final companionVoiceActive = ref.watch(
      companionVoiceProvider.select(
        (v) =>
            v.isRecording ||
            v.isTranscribing ||
            v.isTtsSpeaking ||
            v.isSpeaking,
      ),
    );
    final aiChatVoiceActive = ref.watch(
      aiChatVoiceProvider.select(
        (v) =>
            v.isRecording ||
            v.isTranscribing ||
            v.isTtsSpeaking ||
            v.isSpeaking,
      ),
    );
    final voiceActive = companionVoiceActive || aiChatVoiceActive;

    final showSettingsModelBadge =
        modelBadge.isDownloading || modelBadge.loadFailed;
    final settingsBadgeColor = modelBadge.isDownloading
        ? colors.primary
        : tokens.error.color;

    final selectedIndex = navigationShell.currentIndex;

    return Scaffold(
      body: Row(
        children: [
          if (useRail) ...[
            _buildNavigationRail(
              context: context,
              theme: theme,
              colors: colors,
              tokens: tokens,
              selectedIndex: selectedIndex,
              extended: isExtendedRail,
              voiceActive: voiceActive,
              pendingMemoryCount: pendingMemoryCount,
              showSettingsModelBadge: showSettingsModelBadge,
              settingsBadgeColor: settingsBadgeColor,
            ),
            VerticalDivider(
              width: 1,
              thickness: 1,
              color: tokens.subtleBorder,
            ),
          ],
          Expanded(child: navigationShell),
        ],
      ),
      bottomNavigationBar: useRail
          ? null
          : _buildNavigationBar(
              context: context,
              colors: colors,
              tokens: tokens,
              selectedIndex: selectedIndex,
              voiceActive: voiceActive,
              pendingMemoryCount: pendingMemoryCount,
              showSettingsModelBadge: showSettingsModelBadge,
              settingsBadgeColor: settingsBadgeColor,
            ),
    );
  }

  Widget _buildNavigationBar({
    required BuildContext context,
    required ColorScheme colors,
    required AriaThemeTokens tokens,
    required int selectedIndex,
    required bool voiceActive,
    required int pendingMemoryCount,
    required bool showSettingsModelBadge,
    required Color settingsBadgeColor,
  }) {
    final animationDuration = AriaMotion.duration(context, AriaMotion.standard);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.surfaceContainerLow,
        border: Border(
          top: BorderSide(color: tokens.subtleBorder, width: 1),
        ),
        boxShadow: [
          BoxShadow(
            color: tokens.coreShadow.withValues(
              alpha: tokens.cardElevationShadowOpacity * 0.45,
            ),
            blurRadius: 16,
            offset: const Offset(0, -4),
          ),
        ],
      ),
      child: NavigationBar(
        selectedIndex: selectedIndex,
        onDestinationSelected: (index) =>
            _onDestinationSelected(context, index),
        animationDuration: animationDuration,
        labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
        destinations: [
          NavigationDestination(
            icon: const _AnimatedNavIcon(
              icon: Icons.auto_awesome_outlined,
              selected: false,
            ),
            selectedIcon: const _AnimatedNavIcon(
              icon: Icons.auto_awesome_rounded,
              selected: true,
            ),
            label: 'Companion',
            tooltip: 'ARIA Companion',
          ),
          NavigationDestination(
            icon: const _AnimatedNavIcon(
              icon: Icons.forum_outlined,
              selected: false,
            ),
            selectedIcon: const _AnimatedNavIcon(
              icon: Icons.forum_rounded,
              selected: true,
            ),
            label: 'AI Chat',
            tooltip: 'AI Chat Assistant',
          ),
          NavigationDestination(
            icon: _buildDotBadge(
              show: voiceActive,
              color: colors.primary,
              child: const _AnimatedNavIcon(
                icon: Icons.graphic_eq_outlined,
                selected: false,
              ),
            ),
            selectedIcon: _buildDotBadge(
              show: voiceActive,
              color: colors.primary,
              child: const _AnimatedNavIcon(
                icon: Icons.graphic_eq_rounded,
                selected: true,
              ),
            ),
            label: 'Voice',
            tooltip: 'Voice Studio',
          ),
          NavigationDestination(
            icon: _buildCountBadge(
              count: pendingMemoryCount,
              child: const _AnimatedNavIcon(
                icon: Icons.psychology_alt_outlined,
                selected: false,
              ),
            ),
            selectedIcon: _buildCountBadge(
              count: pendingMemoryCount,
              child: const _AnimatedNavIcon(
                icon: Icons.psychology_alt_rounded,
                selected: true,
              ),
            ),
            label: 'Memory',
            tooltip: 'Local Memory & History',
          ),
          NavigationDestination(
            icon: _buildDotBadge(
              show: showSettingsModelBadge,
              color: settingsBadgeColor,
              child: const _AnimatedNavIcon(
                icon: Icons.tune_outlined,
                selected: false,
              ),
            ),
            selectedIcon: _buildDotBadge(
              show: showSettingsModelBadge,
              color: settingsBadgeColor,
              child: const _AnimatedNavIcon(
                icon: Icons.tune_rounded,
                selected: true,
              ),
            ),
            label: 'Settings',
            tooltip: 'Settings, Models & Setup',
          ),
        ],
      ),
    );
  }

  Widget _buildNavigationRail({
    required BuildContext context,
    required ThemeData theme,
    required ColorScheme colors,
    required AriaThemeTokens tokens,
    required int selectedIndex,
    required bool extended,
    required bool voiceActive,
    required int pendingMemoryCount,
    required bool showSettingsModelBadge,
    required Color settingsBadgeColor,
  }) {
    return SafeArea(
      right: false,
      child: NavigationRail(
        selectedIndex: selectedIndex,
        onDestinationSelected: (index) =>
            _onDestinationSelected(context, index),
        extended: extended,
        backgroundColor: colors.surfaceContainerLow,
        indicatorColor: colors.primaryContainer,
        indicatorShape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AriaRadius.pill),
        ),
        labelType: extended
            ? NavigationRailLabelType.none
            : NavigationRailLabelType.all,
        selectedIconTheme: IconThemeData(color: colors.onPrimaryContainer),
        unselectedIconTheme: IconThemeData(color: colors.onSurfaceVariant),
        selectedLabelTextStyle: theme.textTheme.labelMedium?.copyWith(
          color: colors.onSurface,
          fontWeight: FontWeight.w700,
        ),
        unselectedLabelTextStyle: theme.textTheme.labelMedium?.copyWith(
          color: colors.onSurfaceVariant,
          fontWeight: FontWeight.w500,
        ),
        leading: Padding(
          padding: EdgeInsets.fromLTRB(
            extended ? AriaSpacing.lg : AriaSpacing.sm,
            AriaSpacing.md,
            extended ? AriaSpacing.lg : AriaSpacing.sm,
            AriaSpacing.md,
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  gradient: tokens.voiceActiveGradient,
                  shape: BoxShape.circle,
                  border: Border.all(color: tokens.luminousBorder, width: 1),
                ),
                child: Icon(
                  Icons.auto_awesome_rounded,
                  size: 18,
                  color: colors.onPrimary,
                ),
              ),
              if (extended) ...[
                const SizedBox(width: AriaSpacing.sm),
                Text(
                  AppConstants.appName,
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.6,
                  ),
                ),
              ],
            ],
          ),
        ),
        destinations: [
          const NavigationRailDestination(
            icon: _AnimatedNavIcon(
              icon: Icons.auto_awesome_outlined,
              selected: false,
            ),
            selectedIcon: _AnimatedNavIcon(
              icon: Icons.auto_awesome_rounded,
              selected: true,
            ),
            label: Text('Companion'),
          ),
          const NavigationRailDestination(
            icon: _AnimatedNavIcon(
              icon: Icons.forum_outlined,
              selected: false,
            ),
            selectedIcon: _AnimatedNavIcon(
              icon: Icons.forum_rounded,
              selected: true,
            ),
            label: Text('AI Chat'),
          ),
          NavigationRailDestination(
            icon: _buildDotBadge(
              show: voiceActive,
              color: colors.primary,
              child: const _AnimatedNavIcon(
                icon: Icons.graphic_eq_outlined,
                selected: false,
              ),
            ),
            selectedIcon: _buildDotBadge(
              show: voiceActive,
              color: colors.primary,
              child: const _AnimatedNavIcon(
                icon: Icons.graphic_eq_rounded,
                selected: true,
              ),
            ),
            label: const Text('Voice'),
          ),
          NavigationRailDestination(
            icon: _buildCountBadge(
              count: pendingMemoryCount,
              child: const _AnimatedNavIcon(
                icon: Icons.psychology_alt_outlined,
                selected: false,
              ),
            ),
            selectedIcon: _buildCountBadge(
              count: pendingMemoryCount,
              child: const _AnimatedNavIcon(
                icon: Icons.psychology_alt_rounded,
                selected: true,
              ),
            ),
            label: const Text('Memory'),
          ),
          NavigationRailDestination(
            icon: _buildDotBadge(
              show: showSettingsModelBadge,
              color: settingsBadgeColor,
              child: const _AnimatedNavIcon(
                icon: Icons.tune_outlined,
                selected: false,
              ),
            ),
            selectedIcon: _buildDotBadge(
              show: showSettingsModelBadge,
              color: settingsBadgeColor,
              child: const _AnimatedNavIcon(
                icon: Icons.tune_rounded,
                selected: true,
              ),
            ),
            label: const Text('Settings'),
          ),
        ],
      ),
    );
  }

  Widget _buildDotBadge({
    required bool show,
    required Color color,
    required Widget child,
  }) {
    if (!show) return child;
    return Badge(
      backgroundColor: color,
      smallSize: 8,
      child: child,
    );
  }

  Widget _buildCountBadge({
    required int count,
    required Widget child,
  }) {
    if (count <= 0) return child;
    return Badge(
      label: Text(count > 9 ? '9+' : '$count'),
      child: child,
    );
  }
}

/// Smooth reduced-motion-safe selection feedback for navigation icons.
class _AnimatedNavIcon extends StatelessWidget {
  final IconData icon;
  final bool selected;

  const _AnimatedNavIcon({
    required this.icon,
    required this.selected,
  });

  @override
  Widget build(BuildContext context) {
    final duration = AriaMotion.duration(context, AriaMotion.fast);
    if (duration == Duration.zero) {
      return Icon(icon);
    }
    return AnimatedScale(
      scale: selected ? 1.08 : 1.0,
      duration: duration,
      curve: AriaMotion.standardCurve,
      child: Icon(icon),
    );
  }
}
