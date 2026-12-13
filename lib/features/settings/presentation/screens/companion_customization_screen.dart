import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/ai/ai_prompt_manager.dart';
import '../../../../core/ai/companion_personality.dart';
import '../../../../core/aria_core/aria_core.dart';
import '../../../../core/theme/design_system.dart';
import '../../../../shared/models/user_profile.dart';
import '../../../../shared/providers/shared_providers.dart';
import '../../../../shared/widgets/shared_widgets.dart';

/// Screen allowing customization of companion name, personality tone, and visual style.
class CompanionCustomizationScreen extends ConsumerStatefulWidget {
  const CompanionCustomizationScreen({super.key});

  @override
  ConsumerState<CompanionCustomizationScreen> createState() =>
      _CompanionCustomizationScreenState();
}

class _CompanionCustomizationScreenState
    extends ConsumerState<CompanionCustomizationScreen> {
  late TextEditingController _nicknameController;
  CompanionPersonality _selectedPersonality = CompanionPersonality.cheerful;
  String _selectedAvatar = _defaultAvatar;

  static const String _defaultAvatar = 'Fox / Pet Avatar';
  static const String _energyOrbAvatar = 'Abstract Energy Orb';

  /// Aligned with `CompanionScreen._resolveCompanionAvatarIcon` so every choice
  /// resolves cleanly (`fox`/`pet`, `bot`/`android`, `orb`, `minimal`).
  static const List<String> _avatars = [
    'Fox / Pet Avatar',
    'Futuristic Android Bot',
    _energyOrbAvatar,
    'Minimalist Companion Mask',
  ];

  static String _normalizeAvatar(String? raw) {
    final value = raw?.trim() ?? '';
    if (value == 'Abstract Energy Sphere') {
      return _energyOrbAvatar;
    }
    if (_avatars.contains(value)) {
      return value;
    }
    final lower = value.toLowerCase();
    if (lower.contains('orb') || lower.contains('sphere')) {
      return _energyOrbAvatar;
    }
    if (lower.contains('bot') || lower.contains('android')) {
      return 'Futuristic Android Bot';
    }
    if (lower.contains('minimal') || lower.contains('mask')) {
      return 'Minimalist Companion Mask';
    }
    return _defaultAvatar;
  }

  @override
  void initState() {
    super.initState();
    final promptConfig = ref.read(promptConfigurationProvider);
    final profile = ref.read(currentUserProvider);

    _nicknameController = TextEditingController(
      text: profile?.companionNickname ?? promptConfig.companionName,
    );
    _selectedPersonality = promptConfig.companionPersonality;
    _selectedAvatar = _normalizeAvatar(profile?.companionAvatar);
  }

  @override
  void dispose() {
    _nicknameController.dispose();
    super.dispose();
  }

  IconData _avatarIcon(String avatar) {
    return switch (avatar) {
      'Futuristic Android Bot' => Icons.smart_toy_rounded,
      _energyOrbAvatar => Icons.blur_on_rounded,
      'Minimalist Companion Mask' => Icons.face_retouching_natural_rounded,
      _ => Icons.pets_rounded,
    };
  }

  String _avatarSubtitle(String avatar) {
    return switch (avatar) {
      'Futuristic Android Bot' => 'Crisp robotic emblem with geometric clarity',
      _energyOrbAvatar => '3D living energy orb synced with your active theme',
      'Minimalist Companion Mask' => 'Clean editorial portrait silhouette',
      _ => 'Warm, approachable companion emblem',
    };
  }

  String _personalitySummary(CompanionPersonality personality) {
    return switch (personality) {
      CompanionPersonality.cheerful =>
        'Warm, upbeat, encouraging, and emotionally perceptive.',
      CompanionPersonality.calm =>
        'Soothing, grounded, patient, and thoughtful.',
      CompanionPersonality.analytical =>
        'Curious, observant, structured, and gently logical.',
      CompanionPersonality.playful =>
        'Lighthearted, witty, and playfully curious.',
    };
  }

  String _sampleGreeting(CompanionPersonality personality, String name) {
    return switch (personality) {
      CompanionPersonality.cheerful =>
        '"Hey! I\'m $name — ready to brighten your day together?"',
      CompanionPersonality.calm =>
        '"Take a steady breath. I\'m $name, here whenever you\'re ready."',
      CompanionPersonality.analytical =>
        '"Hi, I\'m $name. Let\'s map things out clearly, one step at a time."',
      CompanionPersonality.playful =>
        '"$name reporting in! Got a fun idea or a wild question today?"',
    };
  }

  AriaCoreVisualState _previewCoreState(CompanionPersonality personality) {
    return switch (personality) {
      CompanionPersonality.cheerful => AriaCoreVisualState.idle,
      CompanionPersonality.calm => AriaCoreVisualState.idle,
      CompanionPersonality.analytical => AriaCoreVisualState.thinking,
      CompanionPersonality.playful => AriaCoreVisualState.speaking,
    };
  }

  void _saveSettings() {
    FocusScope.of(context).unfocus();
    final current = ref.read(currentUserProvider);
    final nickname = _nicknameController.text.trim().isEmpty
        ? 'Aria'
        : _nicknameController.text.trim();

    final updated =
        (current ?? const UserProfile(id: 'usr_1', displayName: 'User'))
            .copyWith(
              companionNickname: nickname,
              companionPersonality: _selectedPersonality.id,
              companionAvatar: _selectedAvatar,
            );

    // Updating currentUserProvider automatically refreshes promptConfigurationProvider.
    ref.read(currentUserProvider.notifier).updateProfile(updated);

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          'Companion persona updated to ${_selectedPersonality.displayName}.',
        ),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final tokens = context.ariaTokens;
    final coreQuality = ref.watch(ariaCoreQualityProvider);
    final previewName = _nicknameController.text.trim().isEmpty
        ? 'Aria'
        : _nicknameController.text.trim();

    return Scaffold(
      appBar: AppBar(title: const Text('Companion Persona')),
      body: AriaSafeContent(
        maxWidth: 720,
        child: ListView(
          padding: const EdgeInsets.symmetric(vertical: AriaSpacing.lg),
          children: [
            // Live Living Intelligence Preview Card with compact 3D AriaCore
            AppCard(
              variant: AppCardVariant.hero,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      AriaCore(
                        key: const Key('companion_customization_preview_core'),
                        state: _previewCoreState(_selectedPersonality),
                        sizePreset: AriaCoreSizePreset.compactChat,
                        size: 64,
                        quality: coreQuality,
                        interactive: true,
                        excludeSemantics: true,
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
                                  previewName,
                                  textHeightBehavior: AriaTypography
                                      .multilingualHeightBehavior,
                                  style: theme.textTheme.titleLarge?.copyWith(
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                ExcludeSemantics(
                                  child: AppStatusBadge(
                                    label: _selectedPersonality.shortLabel,
                                    type: StatusType.localAI,
                                    showDot: false,
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: AriaSpacing.xs),
                            Row(
                              children: [
                                Icon(
                                  _avatarIcon(_selectedAvatar),
                                  size: 15,
                                  color: colors.primary,
                                ),
                                const SizedBox(width: 6),
                                Expanded(
                                  child: Text(
                                    '${_selectedPersonality.displayName} • $_selectedAvatar',
                                    textHeightBehavior: AriaTypography
                                        .multilingualHeightBehavior,
                                    style: theme.textTheme.bodySmall,
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: AriaSpacing.md),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(
                      horizontal: AriaSpacing.md,
                      vertical: AriaSpacing.sm,
                    ),
                    decoration: BoxDecoration(
                      color: colors.surface.withValues(alpha: 0.72),
                      borderRadius: BorderRadius.circular(AriaRadius.md),
                      border: Border.all(color: tokens.luminousBorder),
                    ),
                    child: Text(
                      _sampleGreeting(_selectedPersonality, previewName),
                      textHeightBehavior:
                          AriaTypography.multilingualHeightBehavior,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: colors.onSurface,
                        fontStyle: FontStyle.italic,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: AriaSpacing.lg),

            // Nickname Input
            AppCard(
              title: 'Companion Name',
              subtitle: 'Used in Companion Mode greetings and system prompts',
              child: AppTextField(
                controller: _nicknameController,
                labelText: 'Companion Call Name',
                hintText: 'Aria',
                prefixIcon: const Icon(Icons.badge_outlined),
                onChanged: (_) => setState(() {}),
              ),
            ),
            const SizedBox(height: AriaSpacing.lg),

            // Personality Tone Selector
            AppCard(
              title: 'Personality & Tone',
              subtitle:
                  'Applies to Companion Mode replies without affecting AI Chat',
              child: RadioGroup<CompanionPersonality>(
                groupValue: _selectedPersonality,
                onChanged: (val) {
                  if (val != null) {
                    setState(() => _selectedPersonality = val);
                  }
                },
                child: Column(
                  children: CompanionPersonality.values.map((personality) {
                    return RadioListTile<CompanionPersonality>(
                      title: Text(
                        personality.displayName,
                        textHeightBehavior:
                            AriaTypography.multilingualHeightBehavior,
                      ),
                      subtitle: Text(
                        _personalitySummary(personality),
                        textHeightBehavior:
                            AriaTypography.multilingualHeightBehavior,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                      value: personality,
                      contentPadding: EdgeInsets.zero,
                    );
                  }).toList(),
                ),
              ),
            ),
            const SizedBox(height: AriaSpacing.lg),

            // Visual Style Selector
            AppCard(
              title: 'Visual Representation',
              subtitle: 'Avatar emblem shown for your companion in chat',
              child: RadioGroup<String>(
                groupValue: _selectedAvatar,
                onChanged: (val) {
                  if (val != null) setState(() => _selectedAvatar = val);
                },
                child: Column(
                  children: _avatars.map((avatar) {
                    final isSelected = _selectedAvatar == avatar;
                    return RadioListTile<String>(
                      title: Text(
                        avatar,
                        textHeightBehavior:
                            AriaTypography.multilingualHeightBehavior,
                      ),
                      subtitle: Text(
                        _avatarSubtitle(avatar),
                        textHeightBehavior:
                            AriaTypography.multilingualHeightBehavior,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                      secondary: Container(
                        width: 36,
                        height: 36,
                        decoration: BoxDecoration(
                          color: isSelected
                              ? colors.primaryContainer
                              : colors.surfaceContainerLow,
                          borderRadius: BorderRadius.circular(AriaRadius.sm),
                          border: Border.all(
                            color: isSelected
                                ? colors.primary.withValues(alpha: 0.45)
                                : tokens.subtleBorder,
                          ),
                        ),
                        child: Icon(
                          _avatarIcon(avatar),
                          size: 19,
                          color: isSelected
                              ? colors.onPrimaryContainer
                              : colors.primary,
                        ),
                      ),
                      value: avatar,
                      contentPadding: EdgeInsets.zero,
                    );
                  }).toList(),
                ),
              ),
            ),
            const SizedBox(height: AriaSpacing.xl),

            AppButton(
              label: 'Save Persona Settings',
              icon: Icons.check_rounded,
              onPressed: _saveSettings,
            ),
          ],
        ),
      ),
    );
  }
}
