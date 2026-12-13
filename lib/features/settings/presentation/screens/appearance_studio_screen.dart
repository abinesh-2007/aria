import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../app/theme/theme_provider.dart';
import '../../../../core/aria_core/aria_core.dart';
import '../../../../core/theme/design_system.dart';
import '../../../../shared/widgets/app_card.dart';
import '../../../../shared/widgets/app_settings_row.dart';
import '../../../../shared/widgets/app_status_badge.dart';

/// Interactive **Appearance Studio** for **ARIA — LIVING INTELLIGENCE**.
///
/// Allows users to preview and drag-rotate the 3D [AriaCore] across live states,
/// switch seamlessly between all 4 curated WCAG AA/AAA themes with zero restart,
/// configure system light/dark adaptation with a preferred dark theme, and tune
/// ARIA Core rendering quality for visual fidelity vs Gemma/battery headroom.
class AppearanceStudioScreen extends ConsumerWidget {
  const AppearanceStudioScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final tokens = context.ariaTokens;
    final selectedPreset = ref.watch(ariaThemePresetProvider);
    final preferredDarkPreset = ref.watch(ariaDarkThemePresetProvider);
    final themeMode = ref.watch(themeModeProvider);
    final coreQuality = ref.watch(ariaCoreQualityProvider);

    final isFollowingSystem = themeMode == ThemeMode.system;
    // Reflect the actual active rendered theme preset (including under system mode).
    final renderedPreset = tokens.preset;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Appearance Studio'),
      ),
      body: AriaSafeContent(
        maxWidth: 760,
        child: ListView(
          padding: const EdgeInsets.only(
            top: AriaSpacing.sm,
            bottom: AriaSpacing.xxxl,
          ),
          children: [
            _InteractiveCoreHeroStage(
              activePreset: renderedPreset,
              quality: coreQuality,
              isFollowingSystem: isFollowingSystem,
            ),
            const SizedBox(height: AriaSpacing.xl),
            _SectionHeading(
              title: 'Living Intelligence Themes',
              subtitle:
                  'Instant zero-restart themes with tuned contrast and 3D Core materials',
            ),
            const SizedBox(height: AriaSpacing.md),
            _ThemeGalleryGrid(
              selectedPreset: selectedPreset,
              renderedPreset: renderedPreset,
              isFollowingSystem: isFollowingSystem,
              onSelectPreset: (preset) {
                ref.read(ariaThemePresetProvider.notifier).setPreset(preset);
              },
            ),
            const SizedBox(height: AriaSpacing.xl),
            AppSettingsSection(
              title: 'System Appearance & Dark Preference',
              subtitle:
                  'Automatically pair Porcelain Voltage in daylight with your chosen dark studio at night',
              children: [
                AppToggleRow(
                  key: const Key('appearance_follow_system_toggle'),
                  icon: Icons.brightness_auto_rounded,
                  iconColor: colors.primary,
                  title: 'Follow System Light/Dark',
                  subtitle: isFollowingSystem
                      ? 'Light -> Porcelain Voltage • Dark -> ${preferredDarkPreset.displayName}'
                      : 'Manual theme active (${selectedPreset.displayName})',
                  value: isFollowingSystem,
                  onChanged: (followSystem) {
                    if (followSystem) {
                      ref
                          .read(themeModeProvider.notifier)
                          .setThemeMode(ThemeMode.system, syncPreset: false);
                    } else {
                      ref
                          .read(ariaThemePresetProvider.notifier)
                          .setPreset(renderedPreset);
                    }
                  },
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                    AriaSpacing.lg,
                    AriaSpacing.md,
                    AriaSpacing.lg,
                    AriaSpacing.lg,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Preferred Dark Theme',
                        textHeightBehavior:
                            AriaTypography.multilingualHeightBehavior,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          fontWeight: FontWeight.w600,
                          color: colors.onSurface,
                        ),
                      ),
                      const SizedBox(height: AriaSpacing.xs),
                      Text(
                        'Used whenever your device is in Dark mode or when switching back from Light mode.',
                        textHeightBehavior:
                            AriaTypography.multilingualHeightBehavior,
                        style: theme.textTheme.bodySmall,
                      ),
                      const SizedBox(height: AriaSpacing.md),
                      Wrap(
                        spacing: AriaSpacing.sm,
                        runSpacing: AriaSpacing.sm,
                        children: AriaThemePreset.darkPresets.map((preset) {
                          final isPreferred = preferredDarkPreset == preset;
                          return _DarkPreferenceChip(
                            key: Key('preferred_dark_chip_${preset.id}'),
                            preset: preset,
                            selected: isPreferred,
                            onTap: () {
                              ref
                                  .read(ariaThemePresetProvider.notifier)
                                  .setDarkPresetForSystem(preset);
                            },
                          );
                        }).toList(),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: AriaSpacing.xl),
            AppSettingsSection(
              title: 'ARIA Core Performance Quality',
              subtitle:
                  'Balance 3D visual fidelity against on-device Gemma inference and battery headroom',
              children: AriaCoreQuality.values.map((tier) {
                return _CoreQualityOptionTile(
                  key: Key('core_quality_${tier.name}'),
                  quality: tier,
                  selected: coreQuality == tier,
                  onTap: () {
                    ref.read(ariaCoreQualityProvider.notifier).setQuality(tier);
                  },
                );
              }).toList(),
            ),
          ],
        ),
      ),
    );
  }
}

class _SectionHeading extends StatelessWidget {
  final String title;
  final String subtitle;

  const _SectionHeading({required this.title, required this.subtitle});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: AriaSpacing.xs),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            textHeightBehavior: AriaTypography.multilingualHeightBehavior,
            style: theme.textTheme.titleSmall?.copyWith(
              color: theme.colorScheme.primary,
              letterSpacing: 0.25,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            subtitle,
            textHeightBehavior: AriaTypography.multilingualHeightBehavior,
            style: theme.textTheme.bodySmall,
          ),
        ],
      ),
    );
  }
}

class _InteractiveCoreHeroStage extends StatefulWidget {
  final AriaThemePreset activePreset;
  final AriaCoreQuality quality;
  final bool isFollowingSystem;

  const _InteractiveCoreHeroStage({
    required this.activePreset,
    required this.quality,
    required this.isFollowingSystem,
  });

  @override
  State<_InteractiveCoreHeroStage> createState() =>
      _InteractiveCoreHeroStageState();
}

class _InteractiveCoreHeroStageState extends State<_InteractiveCoreHeroStage> {
  static const List<AriaCoreVisualState> _previewStates = [
    AriaCoreVisualState.idle,
    AriaCoreVisualState.listening,
    AriaCoreVisualState.thinking,
    AriaCoreVisualState.generating,
    AriaCoreVisualState.searching,
    AriaCoreVisualState.speaking,
    AriaCoreVisualState.error,
  ];

  AriaCoreVisualState _previewState = AriaCoreVisualState.idle;
  int _previewTokenPulse = 0;

  AriaCorePalette _paletteForPreset(AriaThemePreset preset) {
    return switch (preset) {
      AriaThemePreset.solarForge => AriaCorePalette.solarForge,
      AriaThemePreset.abyssBloom => AriaCorePalette.abyssBloom,
      AriaThemePreset.porcelainVoltage => AriaCorePalette.porcelainVoltage,
      AriaThemePreset.velvetPlasma => AriaCorePalette.velvetPlasma,
    };
  }

  String _chipLabel(AriaCoreVisualState state) {
    return switch (state) {
      AriaCoreVisualState.idle => 'Idle',
      AriaCoreVisualState.listening => 'Listening',
      AriaCoreVisualState.thinking => 'Thinking',
      AriaCoreVisualState.generating => 'Generating',
      AriaCoreVisualState.searching => 'Searching',
      AriaCoreVisualState.speaking => 'Speaking',
      AriaCoreVisualState.error => 'Error',
      _ => state.shortLabel,
    };
  }

  IconData _chipIcon(AriaCoreVisualState state) {
    return switch (state) {
      AriaCoreVisualState.idle => Icons.blur_circular_rounded,
      AriaCoreVisualState.listening => Icons.mic_rounded,
      AriaCoreVisualState.thinking => Icons.psychology_rounded,
      AriaCoreVisualState.generating => Icons.auto_awesome_rounded,
      AriaCoreVisualState.searching => Icons.travel_explore_rounded,
      AriaCoreVisualState.speaking => Icons.graphic_eq_rounded,
      AriaCoreVisualState.error => Icons.error_outline_rounded,
      _ => Icons.circle_outlined,
    };
  }

  void _selectPreviewState(AriaCoreVisualState next) {
    setState(() {
      _previewState = next;
      if (next == AriaCoreVisualState.generating) {
        _previewTokenPulse += 1;
      }
    });
  }

  void _handleCoreTap() {
    setState(() {
      if (_previewState == AriaCoreVisualState.generating) {
        _previewTokenPulse += 1;
      } else {
        final idx = _previewStates.indexOf(_previewState);
        final next = _previewStates[(idx + 1) % _previewStates.length];
        _previewState = next;
        if (next == AriaCoreVisualState.generating) {
          _previewTokenPulse += 1;
        }
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final tokens = context.ariaTokens;
    final isDark = theme.brightness == Brightness.dark;
    final palette = _paletteForPreset(widget.activePreset);

    return AppCard(
      variant: AppCardVariant.hero,
      padding: const EdgeInsets.fromLTRB(
        AriaSpacing.lg,
        AriaSpacing.lg,
        AriaSpacing.lg,
        AriaSpacing.lg,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: AriaSpacing.sm,
            runSpacing: AriaSpacing.xs,
            crossAxisAlignment: WrapCrossAlignment.center,
            alignment: WrapAlignment.spaceBetween,
            children: [
              AppStatusBadge(
                label: widget.activePreset.displayName,
                type: StatusType.localAI,
                icon: widget.activePreset.isLight
                    ? Icons.wb_sunny_rounded
                    : Icons.auto_awesome_rounded,
              ),
              AppStatusBadge(
                label: 'Core: ${widget.quality.displayName}',
                type: widget.isFollowingSystem
                    ? StatusType.info
                    : StatusType.preview,
                showDot: false,
                icon: Icons.tune_rounded,
              ),
            ],
          ),
          const SizedBox(height: AriaSpacing.md),
          Center(
            child: Semantics(
              label:
                  'Interactive 3D ARIA Core preview in ${_chipLabel(_previewState)} state. Drag to rotate or tap to pulse.',
              child: Container(
                padding: const EdgeInsets.all(AriaSpacing.xs),
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: RadialGradient(
                    colors: [
                      tokens.coreGlow.withValues(alpha: isDark ? 0.16 : 0.12),
                      Colors.transparent,
                    ],
                    stops: const [0.2, 1.0],
                  ),
                ),
                child: AriaCore(
                  key: const Key('appearance_studio_hero_core'),
                  state: _previewState,
                  sizePreset: AriaCoreSizePreset.heroLarge,
                  size: 196,
                  quality: widget.quality,
                  palette: palette,
                  amplitude: _previewState == AriaCoreVisualState.listening
                      ? 0.52
                      : 0.0,
                  tokenPulseCount: _previewTokenPulse,
                  interactive: true,
                  onTap: _handleCoreTap,
                ),
              ),
            ),
          ),
          const SizedBox(height: AriaSpacing.sm),
          Text(
            _previewState.semanticDescription,
            textAlign: TextAlign.center,
            textHeightBehavior: AriaTypography.multilingualHeightBehavior,
            style: theme.textTheme.titleSmall?.copyWith(
              color: colors.onSurface,
            ),
          ),
          const SizedBox(height: AriaSpacing.xs),
          Text(
            widget.quality == AriaCoreQuality.staticFallback
                ? 'Static emblem mode active — switch to Balanced or High to drag-rotate'
                : 'Drag the 3D Core to rotate • Tap to cycle or emit a photon pulse',
            textAlign: TextAlign.center,
            textHeightBehavior: AriaTypography.multilingualHeightBehavior,
            style: theme.textTheme.bodySmall,
          ),
          const SizedBox(height: AriaSpacing.md),
          SingleChildScrollView(
            key: const Key('appearance_state_preview_chips'),
            scrollDirection: Axis.horizontal,
            physics: const BouncingScrollPhysics(),
            child: Row(
              children: [
                for (int i = 0; i < _previewStates.length; i++) ...[
                  if (i > 0) const SizedBox(width: AriaSpacing.sm),
                  _PreviewStateChip(
                    key: Key('preview_state_chip_${_previewStates[i].name}'),
                    label: _chipLabel(_previewStates[i]),
                    icon: _chipIcon(_previewStates[i]),
                    selected: _previewState == _previewStates[i],
                    isError: _previewStates[i] == AriaCoreVisualState.error,
                    onTap: () => _selectPreviewState(_previewStates[i]),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _PreviewStateChip extends StatelessWidget {
  final String label;
  final IconData icon;
  final bool selected;
  final bool isError;
  final VoidCallback onTap;

  const _PreviewStateChip({
    super.key,
    required this.label,
    required this.icon,
    required this.selected,
    required this.isError,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final tokens = context.ariaTokens;

    final Color accent = isError ? colors.error : colors.primary;
    final Color bg = selected
        ? (isError ? tokens.error.container : colors.primaryContainer)
        : colors.surfaceContainerLow;
    final Color fg = selected
        ? (isError ? tokens.error.onContainer : colors.onPrimaryContainer)
        : colors.onSurfaceVariant;
    final Color border = selected
        ? accent.withValues(alpha: 0.55)
        : tokens.luminousBorder;

    return Semantics(
      button: true,
      selected: selected,
      label: 'Preview $label state',
      child: AriaTactileScale(
        pressedScale: 0.96,
        child: Material(
          color: bg,
          shape: RoundedRectangleBorder(
            borderRadius: AriaRadius.badge,
            side: BorderSide(color: border, width: selected ? 1.5 : 1),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            borderRadius: AriaRadius.badge,
            child: ConstrainedBox(
              constraints: const BoxConstraints(
                minHeight: AriaSpacing.minTouchTarget,
                minWidth: AriaSpacing.minTouchTarget,
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: AriaSpacing.md,
                  vertical: AriaSpacing.sm,
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(icon, size: 17, color: fg),
                    const SizedBox(width: 6),
                    Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textHeightBehavior:
                          AriaTypography.multilingualHeightBehavior,
                      style: theme.textTheme.labelMedium?.copyWith(
                        color: fg,
                        fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ThemeGalleryGrid extends StatelessWidget {
  final AriaThemePreset selectedPreset;
  final AriaThemePreset renderedPreset;
  final bool isFollowingSystem;
  final ValueChanged<AriaThemePreset> onSelectPreset;

  const _ThemeGalleryGrid({
    required this.selectedPreset,
    required this.renderedPreset,
    required this.isFollowingSystem,
    required this.onSelectPreset,
  });

  @override
  Widget build(BuildContext context) {
    final presets = AriaThemePreset.values;
    return LayoutBuilder(
      builder: (context, constraints) {
        final useTwoColumns = constraints.maxWidth >= 560;
        if (!useTwoColumns) {
          return Column(
            children: [
              for (int i = 0; i < presets.length; i++) ...[
                if (i > 0) const SizedBox(height: AriaSpacing.md),
                _ThemeGalleryCard(
                  key: Key('theme_preset_card_${presets[i].id}'),
                  preset: presets[i],
                  isActive: isFollowingSystem
                      ? renderedPreset == presets[i]
                      : selectedPreset == presets[i],
                  onTap: () => onSelectPreset(presets[i]),
                ),
              ],
            ],
          );
        }

        // Pair cards in two-column rows without fixed aspect ratios so 1.3x
        // text scaling never causes RenderFlex overflow.
        return Column(
          children: [
            for (int row = 0; row < presets.length; row += 2) ...[
              if (row > 0) const SizedBox(height: AriaSpacing.md),
              IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(
                      child: _ThemeGalleryCard(
                        key: Key('theme_preset_card_${presets[row].id}'),
                        preset: presets[row],
                        isActive: isFollowingSystem
                            ? renderedPreset == presets[row]
                            : selectedPreset == presets[row],
                        onTap: () => onSelectPreset(presets[row]),
                      ),
                    ),
                    const SizedBox(width: AriaSpacing.md),
                    if (row + 1 < presets.length)
                      Expanded(
                        child: _ThemeGalleryCard(
                          key: Key('theme_preset_card_${presets[row + 1].id}'),
                          preset: presets[row + 1],
                          isActive: isFollowingSystem
                              ? renderedPreset == presets[row + 1]
                              : selectedPreset == presets[row + 1],
                          onTap: () => onSelectPreset(presets[row + 1]),
                        ),
                      )
                    else
                      const Spacer(),
                  ],
                ),
              ),
            ],
          ],
        );
      },
    );
  }
}

class _ThemeGalleryCard extends StatelessWidget {
  final AriaThemePreset preset;
  final bool isActive;
  final VoidCallback onTap;

  const _ThemeGalleryCard({
    super.key,
    required this.preset,
    required this.isActive,
    required this.onTap,
  });

  String? _roleBadgeText() {
    if (preset == AriaThemePreset.solarForge) return 'Recommended';
    if (preset == AriaThemePreset.porcelainVoltage) return 'Light';
    return 'Dark';
  }

  StatusType _roleBadgeType() {
    if (preset == AriaThemePreset.solarForge) return StatusType.localAI;
    if (preset == AriaThemePreset.porcelainVoltage) return StatusType.info;
    return StatusType.offline;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final tokens = context.ariaTokens;
    final previewPalette = AriaColors.forPreset(preset);
    final isDarkUi = theme.brightness == Brightness.dark;
    final badgeText = _roleBadgeText();

    return Semantics(
      button: true,
      selected: isActive,
      label:
          '${preset.displayName} theme. ${preset.tagline}. ${isActive ? "Currently active." : "Tap to apply."}',
      child: AriaTactileScale(
        pressedScale: 0.985,
        child: AnimatedContainer(
          duration: AriaMotion.duration(context, AriaMotion.standard),
          curve: AriaMotion.curve(context, AriaMotion.standardCurve),
          decoration: BoxDecoration(
            borderRadius: AriaRadius.card,
            boxShadow: isActive
                ? [
                    BoxShadow(
                      color: colors.primary.withValues(
                        alpha: isDarkUi ? 0.24 : 0.16,
                      ),
                      blurRadius: 20,
                      spreadRadius: 0,
                    ),
                  ]
                : [
                    BoxShadow(
                      color: tokens.coreShadow.withValues(
                        alpha: tokens.cardElevationShadowOpacity * 0.4,
                      ),
                      blurRadius: 12,
                      offset: const Offset(0, 3),
                    ),
                  ],
          ),
          child: Material(
            color: colors.surface,
            shape: RoundedRectangleBorder(
              borderRadius: AriaRadius.card,
              side: BorderSide(
                color: isActive ? colors.primary : tokens.luminousBorder,
                width: isActive ? 2 : 1,
              ),
            ),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: onTap,
              borderRadius: AriaRadius.card,
              child: Padding(
                padding: const EdgeInsets.all(AriaSpacing.lg),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Wrap(
                                spacing: AriaSpacing.sm,
                                runSpacing: AriaSpacing.xs,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                children: [
                                  Text(
                                    preset.displayName,
                                    textHeightBehavior: AriaTypography
                                        .multilingualHeightBehavior,
                                    style: theme.textTheme.titleMedium
                                        ?.copyWith(fontWeight: FontWeight.w700),
                                  ),
                                  if (badgeText != null)
                                    AppStatusBadge(
                                      label: badgeText,
                                      type: _roleBadgeType(),
                                      showDot: false,
                                    ),
                                ],
                              ),
                              const SizedBox(height: AriaSpacing.xs),
                              Text(
                                preset.tagline,
                                textHeightBehavior:
                                    AriaTypography.multilingualHeightBehavior,
                                style: theme.textTheme.bodySmall,
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: AriaSpacing.sm),
                        _ActiveCheckHalo(
                          active: isActive,
                          accent: colors.primary,
                          onAccent: colors.onPrimary,
                          border: tokens.luminousBorder,
                        ),
                      ],
                    ),
                    const SizedBox(height: AriaSpacing.md),
                    // Palette Swatches Strip
                    Row(
                      children: [
                        for (int i = 0; i < preset.swatchColors.length; i++) ...[
                          if (i > 0) const SizedBox(width: 6),
                          Container(
                            width: 22,
                            height: 22,
                            decoration: BoxDecoration(
                              color: preset.swatchColors[i],
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: colors.onSurface.withValues(alpha: 0.22),
                                width: 1,
                              ),
                            ),
                          ),
                        ],
                        const SizedBox(width: AriaSpacing.sm),
                        Expanded(
                          child: Text(
                            preset.isLight ? 'Editorial Light' : 'Luminous Dark',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            textHeightBehavior:
                                AriaTypography.multilingualHeightBehavior,
                            style: theme.textTheme.labelSmall?.copyWith(
                              color: colors.onSurfaceVariant,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: AriaSpacing.md),
                    // Live themed mini chat-bubble preview using the preset's real palette
                    _MiniChatPreview(palette: previewPalette),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ActiveCheckHalo extends StatelessWidget {
  final bool active;
  final Color accent;
  final Color onAccent;
  final Color border;

  const _ActiveCheckHalo({
    required this.active,
    required this.accent,
    required this.onAccent,
    required this.border,
  });

  @override
  Widget build(BuildContext context) {
    return AnimatedContainer(
      duration: AriaMotion.duration(context, AriaMotion.fast),
      width: 28,
      height: 28,
      decoration: BoxDecoration(
        color: active ? accent : Colors.transparent,
        shape: BoxShape.circle,
        border: Border.all(
          color: active ? accent : border,
          width: active ? 2 : 1.5,
        ),
        boxShadow: active
            ? [
                BoxShadow(
                  color: accent.withValues(alpha: 0.45),
                  blurRadius: 10,
                  spreadRadius: 1,
                ),
              ]
            : const [],
      ),
      child: active
          ? Icon(Icons.check_rounded, size: 17, color: onAccent)
          : null,
    );
  }
}

class _MiniChatPreview extends StatelessWidget {
  final AriaColorPalette palette;

  const _MiniChatPreview({required this.palette});

  @override
  Widget build(BuildContext context) {
    final textStyle = Theme.of(context).textTheme.labelSmall;

    return Container(
      padding: const EdgeInsets.all(AriaSpacing.md),
      decoration: BoxDecoration(
        color: palette.background,
        borderRadius: BorderRadius.circular(AriaRadius.md),
        border: Border.all(color: palette.luminousBorder, width: 1),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Simulated user prompt bubble
          Align(
            alignment: Alignment.centerRight,
            child: Container(
              padding: const EdgeInsets.symmetric(
                horizontal: AriaSpacing.md,
                vertical: 6,
              ),
              decoration: BoxDecoration(
                color: palette.primary,
                borderRadius: const BorderRadius.only(
                  topLeft: Radius.circular(12),
                  topRight: Radius.circular(12),
                  bottomLeft: Radius.circular(12),
                  bottomRight: Radius.circular(4),
                ),
              ),
              child: Text(
                'Plan my evening focus',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textHeightBehavior: AriaTypography.multilingualHeightBehavior,
                style: textStyle?.copyWith(
                  color: palette.onPrimary,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ),
          const SizedBox(height: AriaSpacing.sm),
          // Simulated ARIA assistant bubble
          Align(
            alignment: Alignment.centerLeft,
            child: Container(
              padding: const EdgeInsets.symmetric(
                horizontal: AriaSpacing.md,
                vertical: 7,
              ),
              decoration: BoxDecoration(
                color: palette.surface,
                borderRadius: const BorderRadius.only(
                  topLeft: Radius.circular(12),
                  topRight: Radius.circular(12),
                  bottomLeft: Radius.circular(4),
                  bottomRight: Radius.circular(12),
                ),
                border: Border.all(color: palette.luminousBorder, width: 1),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 8,
                    height: 8,
                    decoration: BoxDecoration(
                      color: palette.secondary,
                      shape: BoxShape.circle,
                      boxShadow: [
                        BoxShadow(
                          color: palette.secondary.withValues(alpha: 0.55),
                          blurRadius: 6,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 7),
                  Flexible(
                    child: Text(
                      'Ready offline with local clarity.',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textHeightBehavior:
                          AriaTypography.multilingualHeightBehavior,
                      style: textStyle?.copyWith(
                        color: palette.onSurface,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _DarkPreferenceChip extends StatelessWidget {
  final AriaThemePreset preset;
  final bool selected;
  final VoidCallback onTap;

  const _DarkPreferenceChip({
    super.key,
    required this.preset,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final tokens = context.ariaTokens;

    return Semantics(
      button: true,
      selected: selected,
      label: 'Set ${preset.displayName} as preferred dark theme',
      child: AriaTactileScale(
        pressedScale: 0.96,
        child: Material(
          color: selected
              ? colors.primaryContainer
              : colors.surfaceContainerLow,
          shape: RoundedRectangleBorder(
            borderRadius: AriaRadius.badge,
            side: BorderSide(
              color: selected ? colors.primary : tokens.luminousBorder,
              width: selected ? 1.5 : 1,
            ),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            borderRadius: AriaRadius.badge,
            child: ConstrainedBox(
              constraints: const BoxConstraints(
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
                    Container(
                      width: 14,
                      height: 14,
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          colors: [
                            preset.previewPrimary,
                            preset.previewSecondary,
                          ],
                        ),
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: preset.previewBackground,
                          width: 1.5,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      preset.displayName,
                      textHeightBehavior:
                          AriaTypography.multilingualHeightBehavior,
                      style: theme.textTheme.labelMedium?.copyWith(
                        color: selected
                            ? colors.onPrimaryContainer
                            : colors.onSurface,
                        fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                      ),
                    ),
                    if (selected) ...[
                      const SizedBox(width: 6),
                      Icon(
                        Icons.check_rounded,
                        size: 16,
                        color: colors.onPrimaryContainer,
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _CoreQualityOptionTile extends StatelessWidget {
  final AriaCoreQuality quality;
  final bool selected;
  final VoidCallback onTap;

  const _CoreQualityOptionTile({
    super.key,
    required this.quality,
    required this.selected,
    required this.onTap,
  });

  String _detailCopy() {
    return switch (quality) {
      AriaCoreQuality.high =>
        'Full 3D raymarched GLSL shader & volumetric orbital rings (60 FPS). Maximum visual craft on flagship GPUs.',
      AriaCoreQuality.balanced =>
        'Tuned 3D GLSL shader for smooth 60 FPS with strong local Gemma and battery headroom.',
      AriaCoreQuality.reduced =>
        'Pure Flutter Canvas 3D geodesic mesh (~30 FPS) with zero fragment-shader GPU load to preserve Gemma speed & battery.',
      AriaCoreQuality.staticFallback =>
        'Crisp non-animated sculptural 3D emblem with zero frame ticker — ideal for battery saver or reduced motion.',
    };
  }

  String _badgeLabel() {
    return switch (quality) {
      AriaCoreQuality.high => 'Max Fidelity',
      AriaCoreQuality.balanced => 'Recommended',
      AriaCoreQuality.reduced => 'Zero GPU Shader',
      AriaCoreQuality.staticFallback => 'Zero Ticker',
    };
  }

  IconData _icon() {
    return switch (quality) {
      AriaCoreQuality.high => Icons.auto_awesome_rounded,
      AriaCoreQuality.balanced => Icons.speed_rounded,
      AriaCoreQuality.reduced => Icons.battery_saver_rounded,
      AriaCoreQuality.staticFallback => Icons.motion_photos_off_rounded,
    };
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final tokens = context.ariaTokens;
    final isDark = theme.brightness == Brightness.dark;

    return Semantics(
      button: true,
      selected: selected,
      label: '${quality.displayName} quality. ${_detailCopy()}',
      child: AriaTactileScale(
        pressedScale: 0.985,
        child: InkWell(
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 64),
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: AriaSpacing.lg,
                vertical: AriaSpacing.md,
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 36,
                    height: 36,
                    margin: const EdgeInsets.only(top: 2),
                    decoration: BoxDecoration(
                      color: (selected ? colors.primary : colors.onSurfaceVariant)
                          .withValues(alpha: isDark ? 0.16 : 0.11),
                      borderRadius: BorderRadius.circular(AriaRadius.sm),
                      border: Border.all(
                        color: selected
                            ? colors.primary.withValues(alpha: 0.45)
                            : tokens.subtleBorder,
                        width: 1,
                      ),
                    ),
                    child: Icon(
                      _icon(),
                      size: 19,
                      color: selected
                          ? colors.primary
                          : colors.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(width: AriaSpacing.md),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Wrap(
                          spacing: AriaSpacing.sm,
                          runSpacing: AriaSpacing.xs,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            Text(
                              quality.displayName,
                              textHeightBehavior:
                                  AriaTypography.multilingualHeightBehavior,
                              style: theme.textTheme.bodyLarge?.copyWith(
                                fontWeight: FontWeight.w600,
                                color: selected
                                    ? colors.primary
                                    : colors.onSurface,
                              ),
                            ),
                            AppStatusBadge(
                              label: _badgeLabel(),
                              type: quality == AriaCoreQuality.balanced
                                  ? StatusType.localAI
                                  : StatusType.offline,
                              showDot: false,
                            ),
                          ],
                        ),
                        const SizedBox(height: AriaSpacing.xs),
                        Text(
                          _detailCopy(),
                          textHeightBehavior:
                              AriaTypography.multilingualHeightBehavior,
                          style: theme.textTheme.bodySmall,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: AriaSpacing.sm),
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Icon(
                      selected
                          ? Icons.radio_button_checked_rounded
                          : Icons.radio_button_off_rounded,
                      size: 22,
                      color: selected
                          ? colors.primary
                          : colors.onSurfaceVariant,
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
