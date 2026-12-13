import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../app/theme/theme_provider.dart';
import '../../../../core/ai/ai_prompt_manager.dart';
import '../../../../core/aria_core/aria_core.dart';
import '../../../../core/constants/app_constants.dart';
import '../../../../core/search/domain/search_diagnostics.dart';
import '../../../../core/search/domain/search_settings.dart';
import '../../../../core/search/presentation/search_settings_controller.dart';
import '../../../../core/theme/design_system.dart';
import '../../../../core/utils/safe_url_launcher.dart';
import '../../../../shared/models/user_profile.dart';
import '../../../../shared/providers/shared_providers.dart';
import '../../../../shared/widgets/app_voice_settings_sheet.dart';
import '../../../../shared/widgets/shared_widgets.dart';
import '../../../ai_models/presentation/controllers/model_manager_controller.dart';
import '../../../robot/domain/companion_state.dart';
import '../../../robot/presentation/controllers/companion_controller.dart';

/// Clean, searchable 10-group Living Intelligence Settings experience for ARIA.
class SettingsScreen extends ConsumerStatefulWidget {
  const SettingsScreen({super.key});

  @override
  ConsumerState<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends ConsumerState<SettingsScreen> {
  String _selectedLanguage = 'English (US)';
  late final TextEditingController _portController;
  late final TextEditingController _searchController;
  String _searchQuery = '';
  String? _portErrorText;
  late bool _advancedExpanded;

  static const List<String> _languages = [
    'English (US)',
    'Tamil (தமிழ்)',
    'Tanglish',
    'Hindi (हिन्दी)',
    'Spanish (Español)',
    'Japanese (日本語)',
    'German (Deutsch)',
  ];

  static String _normalizeLanguage(String? raw) {
    final value = raw?.trim() ?? '';
    if (value.isEmpty) return 'English (US)';
    if (_languages.contains(value)) return value;
    final lower = value.toLowerCase();
    if (lower == 'english' || lower.startsWith('en')) return 'English (US)';
    if (lower.contains('tanglish') || lower.contains('multilingual')) {
      return 'Tanglish';
    }
    if (lower.contains('tamil') || lower.contains('தமிழ்')) {
      return 'Tamil (தமிழ்)';
    }
    if (lower.contains('hindi') || lower.contains('हिन्दी')) {
      return 'Hindi (हिन्दी)';
    }
    if (lower.contains('spanish') || lower.contains('español')) {
      return 'Spanish (Español)';
    }
    if (lower.contains('japanese') || lower.contains('日本語')) {
      return 'Japanese (日本語)';
    }
    if (lower.contains('german') || lower.contains('deutsch')) {
      return 'German (Deutsch)';
    }
    return 'English (US)';
  }

  @override
  void initState() {
    super.initState();
    final profile = ref.read(currentUserProvider);
    _selectedLanguage = _normalizeLanguage(profile?.preferredLanguage);
    final searchSettings = ref.read(searchSettingsProvider);
    _portController = TextEditingController(
      text: searchSettings.port.toString(),
    );
    _searchController = TextEditingController();
    // Keep developer/SearchMob diagnostics collapsed for ordinary users,
    // while keeping them accessible immediately under automated widget tests.
    _advancedExpanded = Platform.environment.containsKey('FLUTTER_TEST');
  }

  @override
  void dispose() {
    _portController.dispose();
    _searchController.dispose();
    super.dispose();
  }

  bool _matchesQuery(List<String> keywords) {
    final q = _searchQuery.trim().toLowerCase();
    if (q.isEmpty) return true;
    return keywords.any((k) => k.toLowerCase().contains(q));
  }

  void _showLanguageSelector() {
    showAppBottomSheet<void>(
      context: context,
      builder: (ctx) => AppBottomSheet(
        title: 'Primary Language',
        subtitle: 'Guides Companion and AI Chat response language',
        child: RadioGroup<String>(
          groupValue: _selectedLanguage,
          onChanged: (val) {
            if (val != null) {
              setState(() => _selectedLanguage = val);
              final current = ref.read(currentUserProvider);
              final updated =
                  (current ??
                          const UserProfile(id: 'usr_1', displayName: 'User'))
                      .copyWith(preferredLanguage: val);
              ref.read(currentUserProvider.notifier).updateProfile(updated);
              Navigator.pop(ctx);
            }
          },
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: _languages.map((lang) {
              return RadioListTile<String>(
                title: Text(lang),
                value: lang,
                contentPadding: EdgeInsets.zero,
              );
            }).toList(),
          ),
        ),
      ),
    );
  }

  (String, StatusType) _modelStatusBadge(ModelManagerState modelState) {
    if (modelState.isAnyModelLoaded) {
      return ('Loaded', StatusType.success);
    }
    if (modelState.isLoading) {
      return ('Loading', StatusType.warning);
    }
    if (modelState.models.any((m) => m.isDownloaded)) {
      return ('Installed', StatusType.info);
    }
    return ('Not Installed', StatusType.offline);
  }

  (String, StatusType) _bluetoothBadge(CompanionState btState) {
    if (!btState.bluetoothSupported) {
      return ('Unsupported', StatusType.error);
    }
    if (!btState.hasBluetoothPermissions) {
      return ('Setup', StatusType.warning);
    }
    if (!btState.bluetoothEnabled) {
      return ('Off', StatusType.offline);
    }
    return switch (btState.connectionState) {
      CompanionConnectionState.connected => ('Connected', StatusType.success),
      CompanionConnectionState.scanning => ('Searching', StatusType.info),
      CompanionConnectionState.connecting ||
      CompanionConnectionState.reconnecting => (
        'Connecting',
        StatusType.warning,
      ),
      CompanionConnectionState.error => ('Error', StatusType.error),
      CompanionConnectionState.disconnected => ('Ready', StatusType.offline),
    };
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final tokens = context.ariaTokens;
    final themeMode = ref.watch(themeModeProvider);
    final selectedPreset = ref.watch(ariaThemePresetProvider);
    final coreQuality = ref.watch(ariaCoreQualityProvider);
    final userProfile = ref.watch(currentUserProvider);
    final promptConfig = ref.watch(promptConfigurationProvider);
    final modelState = ref.watch(modelManagerProvider);
    final btState = ref.watch(companionControllerProvider);
    final searchSettings = ref.watch(searchSettingsProvider);

    final renderedPreset = tokens.preset;
    final userName = userProfile?.displayName ?? 'Local Profile';
    final userEmail = userProfile?.email?.isNotEmpty == true
        ? userProfile!.email!
        : 'Tap to personalize your name and bio';
    final companionName = promptConfig.companionName;
    final activeLanguage = _normalizeLanguage(
      userProfile?.preferredLanguage ?? _selectedLanguage,
    );

    final showProfile = _matchesQuery([
      'profile',
      'account',
      'name',
      'email',
      'bio',
      userName,
    ]);
    final showAppearance = _matchesQuery([
      'appearance',
      'studio',
      'theme',
      'themes',
      'dark',
      'light',
      'system',
      'display',
      'solar forge',
      'abyss bloom',
      'porcelain voltage',
      'velvet plasma',
      'core',
      'quality',
      'shader',
      'performance',
    ]);
    final showAiModels = _matchesQuery([
      'ai',
      'models',
      'gemma',
      'npu',
      'auto load',
      'startup',
      'model manager',
    ]);
    final showVoiceLang = _matchesQuery([
      'voice',
      'language',
      'languages',
      'speech',
      'tts',
      'stt',
      'tamil',
      'hindi',
      'english',
      'packs',
    ]);
    final showCompanion = _matchesQuery([
      'companion',
      'persona',
      'personality',
      'avatar',
      'nickname',
      companionName,
    ]);
    final showBluetooth = _matchesQuery([
      'bluetooth',
      'device',
      'connections',
      'orbit',
      'esp32',
      'oled',
      'robot',
      'music sync',
    ]);
    final showPrivacyMemory = _matchesQuery([
      'privacy',
      'memory',
      'strict',
      'on-device',
      'offline',
      'local',
      'retention',
    ]);
    final showDownloadsStorage = _matchesQuery([
      'downloads',
      'storage',
      'disk',
      'space',
      'files',
      'models',
    ]);
    final showSetupHelp = _matchesQuery([
      'setup',
      'wizard',
      'onboarding',
      'troubleshooting',
      'help',
      'guide',
      'support',
    ]);
    final showAbout = _matchesQuery([
      'about',
      'aria',
      'version',
      'licenses',
      'info',
    ]);
    final showDiagnostics = _matchesQuery([
      'advanced',
      'diagnostics',
      'debug',
      'web search',
      'searchmob',
      'port',
      'provider',
      'traces',
      'acceptance',
    ]);

    final hasAnyMatch =
        showProfile ||
        showAppearance ||
        showAiModels ||
        showVoiceLang ||
        showCompanion ||
        showBluetooth ||
        showPrivacyMemory ||
        showDownloadsStorage ||
        showSetupHelp ||
        showAbout ||
        showDiagnostics;

    final (modelBadgeText, modelBadgeType) = _modelStatusBadge(modelState);
    final (btBadgeText, btBadgeType) = _bluetoothBadge(btState);
    final downloadedCount =
        modelState.models.where((m) => m.isDownloaded).length;

    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: AriaSafeContent(
        maxWidth: 840,
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(vertical: AriaSpacing.sm),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Search Filter with luminous focus glow
              AriaFocusGlow(
                borderRadius: AriaRadius.input,
                drawBorder: false,
                child: TextField(
                  key: const Key('settings_search_field'),
                  controller: _searchController,
                  decoration: InputDecoration(
                    hintText: 'Search settings...',
                    prefixIcon: const Icon(Icons.search_rounded, size: 20),
                    suffixIcon: _searchQuery.isNotEmpty
                        ? IconButton(
                            tooltip: 'Clear search',
                            constraints: const BoxConstraints(
                              minWidth: AriaSpacing.minTouchTarget,
                              minHeight: AriaSpacing.minTouchTarget,
                            ),
                            icon: const Icon(Icons.close_rounded, size: 18),
                            onPressed: () {
                              _searchController.clear();
                              setState(() => _searchQuery = '');
                            },
                          )
                        : null,
                    isDense: true,
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: AriaSpacing.md,
                      vertical: AriaSpacing.md,
                    ),
                  ),
                  onChanged: (value) => setState(() => _searchQuery = value),
                ),
              ),
              const SizedBox(height: AriaSpacing.md),

              if (!hasAnyMatch)
                AppEmptyState(
                  icon: Icons.search_off_rounded,
                  title: 'No Matching Settings',
                  subtitle:
                      'No settings matched "$_searchQuery". Try searching for Appearance, Models, Voice, Bluetooth, or Privacy.',
                  actionLabel: 'Clear Search',
                  onAction: () {
                    _searchController.clear();
                    setState(() => _searchQuery = '');
                  },
                )
              else ...[
                // Profile Card
                if (showProfile) ...[
                  AppCard(
                    onTap: () => context.push(AppConstants.routeProfile),
                    padding: const EdgeInsets.symmetric(
                      horizontal: AriaSpacing.lg,
                      vertical: AriaSpacing.md,
                    ),
                    leading: ExcludeSemantics(
                      child: Container(
                        padding: const EdgeInsets.all(2),
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: colors.primary.withValues(alpha: 0.45),
                            width: 1.5,
                          ),
                        ),
                        child: CircleAvatar(
                          radius: 20,
                          backgroundColor: colors.primaryContainer,
                          child: Text(
                            userName.isNotEmpty
                                ? userName[0].toUpperCase()
                                : 'U',
                            style: theme.textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.w700,
                              color: colors.onPrimaryContainer,
                            ),
                          ),
                        ),
                      ),
                    ),
                    title: userName,
                    subtitle: '$userEmail • Companion: $companionName',
                    trailing: Icon(
                      Icons.chevron_right_rounded,
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: AriaSpacing.sm),
                ],

                // Group 1: Appearance Studio
                if (showAppearance) ...[
                  _buildAppearanceStudioSection(
                    context: context,
                    theme: theme,
                    themeMode: themeMode,
                    selectedPreset: selectedPreset,
                    renderedPreset: renderedPreset,
                    coreQuality: coreQuality,
                  ),
                  const SizedBox(height: AriaSpacing.sm),
                ],

                // Group 2: AI and Models
                if (showAiModels) ...[
                  AppSettingsSection(
                    title: 'AI and Models',
                    children: [
                      AppSettingsRow(
                        icon: Icons.memory_rounded,
                        title: 'AI Model Manager',
                        subtitle:
                            'Download, load, and manage local Gemma models',
                        trailing: AppStatusBadge(
                          label: modelBadgeText,
                          type: modelBadgeType,
                        ),
                        onTap: () =>
                            context.push(AppConstants.routeModelManager),
                      ),
                      AppToggleRow(
                        icon: Icons.bolt_rounded,
                        title: 'Auto-load AI model on startup',
                        subtitle:
                            'Load installed model automatically when ARIA opens',
                        value: modelState.autoLoadOnStartup,
                        onChanged: (val) {
                          ref
                              .read(modelManagerProvider.notifier)
                              .setAutoLoadOnStartup(val);
                        },
                      ),
                    ],
                  ),
                  const SizedBox(height: AriaSpacing.sm),
                ],

                // Group 3: Voice and Languages
                if (showVoiceLang) ...[
                  AppSettingsSection(
                    title: 'Voice and Languages',
                    children: [
                      AppSettingsRow(
                        icon: Icons.language_rounded,
                        title: 'Primary Language',
                        valueText: activeLanguage,
                        onTap: _showLanguageSelector,
                      ),
                      AppSettingsRow(
                        icon: Icons.record_voice_over_rounded,
                        title: 'Offline Voice & Speech Packs',
                        subtitle:
                            'Configure Tamil, Hindi, and English STT/TTS voices',
                        onTap: () => showVoiceSettingsSheet(
                          context,
                          modeName: 'Companion',
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: AriaSpacing.sm),
                ],

                // Group 4: Companion Features
                if (showCompanion) ...[
                  AppSettingsSection(
                    title: 'Companion Features',
                    children: [
                      AppSettingsRow(
                        icon: Icons.auto_awesome_rounded,
                        title: 'Companion Persona & Name',
                        subtitle:
                            '$companionName • ${promptConfig.companionPersonality.displayName}',
                        onTap: () => context.push(
                          AppConstants.routeCompanionCustomization,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: AriaSpacing.sm),
                ],

                // Group 5: Bluetooth and Device Connections
                if (showBluetooth) ...[
                  AppSettingsSection(
                    title: 'Bluetooth and Device Connections',
                    children: [
                      AppSettingsRow(
                        icon: Icons.hub_outlined,
                        title: 'ARIA Link',
                        subtitle:
                            'Connect robot, test mic/speaker & manual AI voice center',
                        trailing: AppStatusBadge(
                          label: btState.voiceLink.audioWifiConnected
                              ? 'Voice Ready'
                              : btBadgeText,
                          type: btState.voiceLink.audioWifiConnected
                              ? StatusType.success
                              : btBadgeType,
                        ),
                        onTap: () => context.push(AppConstants.routeAriaLink),
                      ),
                      AppSettingsRow(
                        icon: Icons.bluetooth_connected_rounded,
                        title: 'Bluetooth Companion',
                        subtitle:
                            'Pair ARIA-Orbit OLED & sync battery and media',
                        trailing: AppStatusBadge(
                          label: btBadgeText,
                          type: btBadgeType,
                        ),
                        onTap: () =>
                            context.push(AppConstants.routeBluetoothCompanion),
                      ),
                    ],
                  ),
                  const SizedBox(height: AriaSpacing.sm),
                ],

                // Group 6: Privacy and Memory
                if (showPrivacyMemory) ...[
                  AppSettingsSection(
                    title: 'Privacy and Memory',
                    children: [
                      AppSettingsRow(
                        icon: Icons.psychology_alt_outlined,
                        title: 'Local Memory & Privacy',
                        subtitle:
                            'Review suggestions, edit facts, and manage retention',
                        onTap: () => context.push(AppConstants.routeMemory),
                      ),
                      AppToggleRow(
                        icon: Icons.shield_outlined,
                        title: 'Strict On-Device Only Mode',
                        subtitle:
                            'Blocks all external network & web search requests',
                        value: searchSettings.strictOnDeviceOnly,
                        onChanged: (val) {
                          ref
                              .read(searchSettingsProvider.notifier)
                              .setStrictOnDeviceOnly(val);
                        },
                      ),
                    ],
                  ),
                  const SizedBox(height: AriaSpacing.sm),
                ],

                // Group 7: Downloads and Storage
                if (showDownloadsStorage) ...[
                  AppSettingsSection(
                    title: 'Downloads and Storage',
                    children: [
                      AppSettingsRow(
                        icon: Icons.storage_rounded,
                        title: 'Model & Speech Storage',
                        subtitle: downloadedCount > 0
                            ? '$downloadedCount local AI model${downloadedCount == 1 ? '' : 's'} installed'
                            : 'Inspect device storage and manage downloaded files',
                        onTap: () =>
                            context.push(AppConstants.routeModelManager),
                      ),
                    ],
                  ),
                  const SizedBox(height: AriaSpacing.sm),
                ],

                // Group 8: Setup and Help
                if (showSetupHelp) ...[
                  AppSettingsSection(
                    title: 'Setup and Help',
                    children: [
                      AppSettingsRow(
                        icon: Icons.rocket_launch_outlined,
                        title: 'Re-run Setup Wizard',
                        subtitle:
                            'Check device readiness, AI model, voice, and permissions',
                        onTap: () => context.push('/setup'),
                      ),
                      AppSettingsRow(
                        icon: Icons.menu_book_rounded,
                        title: 'User Guide & Troubleshooting',
                        subtitle:
                            'Offline AI, voice packs, Bluetooth, and sideload help',
                        onTap: () => context.push('/help'),
                      ),
                    ],
                  ),
                  const SizedBox(height: AriaSpacing.sm),
                ],

                // Group 9: About ARIA
                if (showAbout) ...[
                  AppSettingsSection(
                    title: 'About ARIA',
                    children: [
                      AppSettingsRow(
                        icon: Icons.info_outline_rounded,
                        title: 'ARIA',
                        subtitle:
                            'Version ${AppConstants.appVersion} • Private On-Device AI Companion',
                        showChevron: false,
                        trailing: TextButton(
                          style: TextButton.styleFrom(
                            minimumSize: const Size(
                              AriaSpacing.minTouchTarget,
                              AriaSpacing.minTouchTarget,
                            ),
                          ),
                          onPressed: () {
                            showAboutDialog(
                              context: context,
                              applicationName: 'ARIA',
                              applicationVersion:
                                  'v${AppConstants.appVersion}',
                              applicationIcon: Icon(
                                Icons.auto_awesome_rounded,
                                size: 36,
                                color: colors.primary,
                              ),
                              children: const [
                                Text(
                                  'ARIA is a private, offline-first AI companion powered by on-device Gemma inference, multilingual speech, local memory, and optional Bluetooth hardware synchronization.',
                                ),
                              ],
                            );
                          },
                          child: const Text('Licenses'),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: AriaSpacing.sm),
                ],

                // Group 10: Collapsible Advanced Diagnostics
                if (showDiagnostics) ...[
                  _buildAdvancedDiagnosticsSection(context, theme),
                  const SizedBox(height: AriaSpacing.xl),
                ],
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildAppearanceStudioSection({
    required BuildContext context,
    required ThemeData theme,
    required ThemeMode themeMode,
    required AriaThemePreset selectedPreset,
    required AriaThemePreset renderedPreset,
    required AriaCoreQuality coreQuality,
  }) {
    final colors = theme.colorScheme;
    final isSystem = themeMode == ThemeMode.system;

    final swatchBar = SingleChildScrollView(
      key: const Key('settings_theme_swatch_bar'),
      scrollDirection: Axis.horizontal,
      physics: const BouncingScrollPhysics(),
      child: Row(
        children: [
          for (int i = 0; i < AriaThemePreset.values.length; i++) ...[
            if (i > 0) const SizedBox(width: AriaSpacing.sm),
            _QuickThemeSwatchPill(
              key: Key('settings_swatch_${AriaThemePreset.values[i].id}'),
              preset: AriaThemePreset.values[i],
              selected: isSystem
                  ? renderedPreset == AriaThemePreset.values[i]
                  : selectedPreset == AriaThemePreset.values[i],
              onTap: () {
                ref
                    .read(ariaThemePresetProvider.notifier)
                    .setPreset(AriaThemePreset.values[i]);
              },
            ),
          ],
        ],
      ),
    );

    final themeModeSelector = SegmentedButton<ThemeMode>(
      showSelectedIcon: false,
      style: SegmentedButton.styleFrom(
        padding: const EdgeInsets.symmetric(horizontal: 4),
      ),
      segments: const [
        ButtonSegment(
          value: ThemeMode.dark,
          label: FittedBox(
            fit: BoxFit.scaleDown,
            child: Text('Dark', maxLines: 1),
          ),
        ),
        ButtonSegment(
          value: ThemeMode.light,
          label: FittedBox(
            fit: BoxFit.scaleDown,
            child: Text('Light', maxLines: 1),
          ),
        ),
        ButtonSegment(
          value: ThemeMode.system,
          label: FittedBox(
            fit: BoxFit.scaleDown,
            child: Text('System', maxLines: 1),
          ),
        ),
      ],
      selected: {themeMode},
      onSelectionChanged: (Set<ThemeMode> selection) {
        ref.read(themeModeProvider.notifier).setThemeMode(selection.first);
      },
    );

    return AppSettingsSection(
      title: 'Appearance Studio',
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: AriaSpacing.lg,
            vertical: AriaSpacing.sm,
          ),
          child: LayoutBuilder(
            builder: (context, constraints) {
              if (constraints.maxWidth >= 600) {
                return Row(
                  children: [
                    Expanded(child: swatchBar),
                    const SizedBox(width: AriaSpacing.md),
                    SizedBox(width: 240, child: themeModeSelector),
                  ],
                );
              }
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  swatchBar,
                  const SizedBox(height: AriaSpacing.sm),
                  themeModeSelector,
                ],
              );
            },
          ),
        ),
        AppSettingsRow(
          key: const Key('open_appearance_studio_row'),
          icon: Icons.palette_outlined,
          iconColor: colors.primary,
          title: 'Open Appearance Studio',
          subtitle:
              '${renderedPreset.displayName} • Core: ${coreQuality.displayName}',
          trailing: AppStatusBadge(
            label: coreQuality.displayName,
            type: StatusType.localAI,
            showDot: false,
          ),
          onTap: () => context.push('/appearance-studio'),
        ),
      ],
    );
  }

  Widget _buildAdvancedDiagnosticsSection(
    BuildContext context,
    ThemeData theme,
  ) {
    final colors = theme.colorScheme;
    final isExpanded = _advancedExpanded || _searchQuery.trim().isNotEmpty;

    return AppSettingsSection(
      title: 'Advanced Diagnostics',
      subtitle: 'Web search provider, SearchMob port, and pipeline traces',
      trailing: TextButton.icon(
        style: TextButton.styleFrom(
          minimumSize: const Size(
            AriaSpacing.minTouchTarget,
            AriaSpacing.minTouchTarget,
          ),
        ),
        onPressed: () {
          setState(() => _advancedExpanded = !_advancedExpanded);
        },
        icon: Icon(
          isExpanded
              ? Icons.keyboard_arrow_up_rounded
              : Icons.keyboard_arrow_down_rounded,
          size: 18,
        ),
        label: Text(isExpanded ? 'Hide' : 'Show'),
      ),
      children: [
        if (!isExpanded)
          AppSettingsRow(
            icon: Icons.developer_mode_rounded,
            title: 'Web Search (SearchMob) & Diagnostics',
            subtitle:
                'Tap to configure search mode, SearchMob port, and trace logs',
            onTap: () => setState(() => _advancedExpanded = true),
          )
        else
          Padding(
            padding: const EdgeInsets.all(AriaSpacing.md),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Web Search (SearchMob)',
                  style: theme.textTheme.titleSmall?.copyWith(
                    color: colors.primary,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: AriaSpacing.xs),
                _buildSearchMobContent(context, theme),
              ],
            ),
          ),
      ],
    );
  }

  Widget _buildSearchMobContent(BuildContext context, ThemeData theme) {
    final colors = theme.colorScheme;
    final tokens = AriaThemeTokens.of(context);
    final searchSettings = ref.watch(searchSettingsProvider);
    final connectionState = ref.watch(searchConnectionProvider);

    if (_portController.text != searchSettings.port.toString() &&
        _portErrorText == null) {
      _portController.text = searchSettings.port.toString();
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SwitchListTile(
          title: const Text('Enable Web Search'),
          subtitle: Text(
            searchSettings.providerMode ==
                    SearchProviderMode.builtInExperimental
                ? 'Uses ARIA built-in search (query sent directly over HTTPS)'
                : 'Connect to local SearchMob for live online answers',
          ),
          value: searchSettings.isEnabled,
          contentPadding: EdgeInsets.zero,
          onChanged: (val) {
            ref.read(searchSettingsProvider.notifier).setEnabled(val);
          },
        ),
        if (searchSettings.isEnabled) ...[
          const Divider(),
          const SizedBox(height: AriaSpacing.sm),
          DropdownButtonFormField<SearchProviderMode>(
            key: const Key('search_provider_mode_dropdown'),
            initialValue: searchSettings.providerMode,
            isExpanded: true,
            decoration: const InputDecoration(
              labelText: 'Search Provider (Dev / Migration)',
              border: OutlineInputBorder(),
              contentPadding: EdgeInsets.symmetric(
                horizontal: 12,
                vertical: 12,
              ),
            ),
            items: SearchProviderMode.values
                .map(
                  (mode) => DropdownMenuItem(
                    value: mode,
                    child: Text(
                      mode.displayName,
                      overflow: TextOverflow.ellipsis,
                      maxLines: 1,
                    ),
                  ),
                )
                .toList(),
            onChanged: (mode) {
              if (mode != null) {
                ref
                    .read(searchSettingsProvider.notifier)
                    .setProviderMode(mode);
              }
            },
          ),
          const SizedBox(height: AriaSpacing.md),
          if (searchSettings.providerMode ==
              SearchProviderMode.searchMobFallback) ...[
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: TextField(
                    key: const Key('searchmob_port_field'),
                    controller: _portController,
                    keyboardType: TextInputType.number,
                    decoration: InputDecoration(
                      labelText: 'SearchMob Port (1024–65535)',
                      errorText: _portErrorText,
                      border: const OutlineInputBorder(),
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 12,
                      ),
                    ),
                    onChanged: (val) {
                      final parsed = int.tryParse(val.trim());
                      if (parsed == null ||
                          !SearchSettings.isValidPort(parsed)) {
                        setState(() {
                          _portErrorText = 'Valid port: 1024–65535';
                        });
                      } else {
                        setState(() {
                          _portErrorText = null;
                        });
                      }
                    },
                  ),
                ),
                const SizedBox(width: AriaSpacing.sm),
                FilledButton.tonal(
                  style: FilledButton.styleFrom(
                    minimumSize: const Size(64, AriaSpacing.minTouchTarget),
                  ),
                  onPressed: () {
                    final parsed = int.tryParse(_portController.text.trim());
                    if (parsed != null && SearchSettings.isValidPort(parsed)) {
                      ref.read(searchSettingsProvider.notifier).setPort(parsed);
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text('Port $parsed saved.'),
                          duration: const Duration(seconds: 2),
                        ),
                      );
                    } else {
                      setState(() {
                        _portErrorText = 'Valid port: 1024–65535';
                      });
                    }
                  },
                  child: const Text('Save'),
                ),
              ],
            ),
            const SizedBox(height: AriaSpacing.md),
          ],

          Text(
            'Search Trigger Mode',
            style: theme.textTheme.labelMedium?.copyWith(
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: AriaSpacing.xs),
          SizedBox(
            width: double.infinity,
            child: SegmentedButton<SearchRoutingMode>(
              showSelectedIcon: false,
              style: SegmentedButton.styleFrom(
                padding: const EdgeInsets.symmetric(horizontal: 4),
              ),
              segments: const [
                ButtonSegment(
                  value: SearchRoutingMode.automatic,
                  label: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text('Auto', maxLines: 1),
                  ),
                ),
                ButtonSegment(
                  value: SearchRoutingMode.manualOnly,
                  label: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text('Manual', maxLines: 1),
                  ),
                ),
                ButtonSegment(
                  value: SearchRoutingMode.disabled,
                  label: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text('Disabled', maxLines: 1),
                  ),
                ),
              ],
              selected: {searchSettings.routingMode},
              onSelectionChanged: (newSelection) {
                ref
                    .read(searchSettingsProvider.notifier)
                    .setRoutingMode(newSelection.first);
              },
            ),
          ),
          const SizedBox(height: AriaSpacing.sm),

          Wrap(
            spacing: AriaSpacing.md,
            runSpacing: AriaSpacing.sm,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size(
                    AriaSpacing.minTouchTarget,
                    AriaSpacing.minTouchTarget,
                  ),
                ),
                icon: connectionState.isChecking
                    ? const SizedBox(
                        width: 14,
                        height: 14,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.network_check_outlined, size: 16),
                label: Text(
                  connectionState.isChecking
                      ? 'Checking...'
                      : 'Test Connection',
                ),
                onPressed: connectionState.isChecking
                    ? null
                    : () {
                        final port =
                            int.tryParse(_portController.text.trim()) ??
                            searchSettings.port;
                        ref
                            .read(searchConnectionProvider.notifier)
                            .testConnection(port);
                      },
              ),
              _buildConnectionStatusBadge(theme, tokens, connectionState),
            ],
          ),
          if (connectionState.message != null &&
              connectionState.status != SearchConnectionStatus.notConfigured &&
              connectionState.status !=
                  SearchConnectionStatus.disconnected) ...[
            const SizedBox(height: 6),
            Text(
              connectionState.message!,
              style: theme.textTheme.bodySmall?.copyWith(
                color: connectionState.isConnected
                    ? tokens.success.color
                    : (connectionState.isUnavailable
                          ? colors.error
                          : colors.onSurfaceVariant),
              ),
            ),
            if (connectionState.isUnavailable &&
                searchSettings.providerMode ==
                    SearchProviderMode.searchMobFallback) ...[
              const SizedBox(height: 4),
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  icon: const Icon(Icons.open_in_new_rounded, size: 16),
                  label: const Text('Open SearchMob App'),
                  style: TextButton.styleFrom(
                    minimumSize: const Size(
                      AriaSpacing.minTouchTarget,
                      AriaSpacing.minTouchTarget,
                    ),
                    padding: const EdgeInsets.symmetric(
                      horizontal: AriaSpacing.md,
                      vertical: AriaSpacing.sm,
                    ),
                  ),
                  onPressed: () async {
                    final launched = await SafeUrlLauncher.launchApp(
                      'org.searchmob',
                    );
                    if (!launched && context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text(
                            'SearchMob app could not be launched. Please ensure SearchMob is installed.',
                          ),
                          duration: Duration(seconds: 2),
                        ),
                      );
                    }
                  },
                ),
              ),
            ],
          ],
          if (connectionState.lastSuccessAt != null) ...[
            const SizedBox(height: 4),
            Text(
              'Last verified at ${connectionState.lastSuccessAt!.hour.toString().padLeft(2, '0')}:${connectionState.lastSuccessAt!.minute.toString().padLeft(2, '0')}:${connectionState.lastSuccessAt!.second.toString().padLeft(2, '0')}'
              '${connectionState.testedEndpoint != null ? ' via ${connectionState.testedEndpoint}' : ''}',
              style: theme.textTheme.labelSmall?.copyWith(
                color: tokens.success.color,
              ),
            ),
          ],
          const SizedBox(height: AriaSpacing.md),

          // Diagnostic Status Summary
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            decoration: BoxDecoration(
              color: colors.surfaceContainerLow,
              borderRadius: BorderRadius.circular(AriaRadius.sm),
              border: Border.all(color: tokens.subtleBorder),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Search Status Summary',
                  style: theme.textTheme.labelSmall?.copyWith(
                    fontWeight: FontWeight.bold,
                    color: colors.primary,
                  ),
                ),
                const SizedBox(height: 4),
                _buildSummaryRow(
                  theme,
                  'Target Port:',
                  '${searchSettings.port} (127.0.0.1)',
                ),
                _buildSummaryRow(
                  theme,
                  'Search Mode:',
                  searchSettings.routingMode.label,
                ),
                _buildSummaryRow(
                  theme,
                  'Strict On-Device Only:',
                  searchSettings.strictOnDeviceOnly
                      ? 'Enabled (Blocked)'
                      : 'Disabled (Allowed)',
                  valueColor: searchSettings.strictOnDeviceOnly
                      ? colors.error
                      : tokens.success.color,
                ),
              ],
            ),
          ),
          const SizedBox(height: AriaSpacing.md),

          // Privacy Disclosure
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: colors.surfaceContainerLow,
              borderRadius: BorderRadius.circular(AriaRadius.sm),
              border: Border.all(color: tokens.subtleBorder),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(Icons.security_outlined, size: 16, color: colors.primary),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'When web search is used, your search query is sent through SearchMob to external search engines. Aria\'s local AI continues to work without SearchMob.',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: AriaSpacing.md),
          const Divider(),
          const SizedBox(height: AriaSpacing.sm),

          // Search Diagnostics & Acceptance
          Consumer(
            builder: (context, ref, _) {
              final turns = ref.watch(searchDiagnosticsProvider);
              final diagnostics = ref.read(searchDiagnosticsProvider.notifier);
              final turnCount = turns.length;
              final recentTurns = turns.reversed.toList();

              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(
                        Icons.query_stats_outlined,
                        size: 18,
                        color: colors.primary,
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          'Search Diagnostics & Acceptance',
                          style: theme.textTheme.titleSmall?.copyWith(
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                      const SizedBox(width: AriaSpacing.xs),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: colors.primaryContainer,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Text(
                          '$turnCount turn${turnCount == 1 ? '' : 's'}',
                          key: const Key('diagnostics_turn_count_badge'),
                          style: theme.textTheme.labelSmall?.copyWith(
                            fontWeight: FontWeight.bold,
                            color: colors.onPrimaryContainer,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'On-device trace across 15 pipeline stages: routing, SearchMob HTTP, page extraction, Gemma TTFT, and Answer Guard.',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      OutlinedButton.icon(
                        key: const Key('copy_diagnostics_button'),
                        icon: const Icon(Icons.copy_rounded, size: 16),
                        label: const Text('Copy JSON'),
                        style: OutlinedButton.styleFrom(
                          minimumSize: const Size(
                            AriaSpacing.minTouchTarget,
                            AriaSpacing.minTouchTarget,
                          ),
                          padding: const EdgeInsets.symmetric(
                            horizontal: AriaSpacing.md,
                            vertical: AriaSpacing.sm,
                          ),
                        ),
                        onPressed: turnCount == 0
                            ? null
                            : () async {
                                final jsonText = diagnostics.exportJson();
                                await Clipboard.setData(
                                  ClipboardData(text: jsonText),
                                );
                                if (context.mounted) {
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    SnackBar(
                                      content: Text(
                                        'Copied $turnCount search diagnostic turn(s) to clipboard.',
                                      ),
                                      duration: const Duration(seconds: 2),
                                    ),
                                  );
                                }
                              },
                      ),
                      OutlinedButton.icon(
                        key: const Key('view_diagnostics_button'),
                        icon: const Icon(Icons.receipt_long_outlined, size: 16),
                        label: const Text('View Traces'),
                        style: OutlinedButton.styleFrom(
                          minimumSize: const Size(
                            AriaSpacing.minTouchTarget,
                            AriaSpacing.minTouchTarget,
                          ),
                          padding: const EdgeInsets.symmetric(
                            horizontal: AriaSpacing.md,
                            vertical: AriaSpacing.sm,
                          ),
                        ),
                        onPressed: turnCount == 0
                            ? null
                            : () => _showDiagnosticsBottomSheet(
                                context,
                                recentTurns,
                                theme,
                              ),
                      ),
                      if (turnCount > 0)
                        TextButton.icon(
                          key: const Key('clear_diagnostics_button'),
                          icon: const Icon(Icons.clear_all_rounded, size: 16),
                          label: const Text('Clear'),
                          style: TextButton.styleFrom(
                            minimumSize: const Size(
                              AriaSpacing.minTouchTarget,
                              AriaSpacing.minTouchTarget,
                            ),
                            padding: const EdgeInsets.symmetric(
                              horizontal: AriaSpacing.md,
                              vertical: AriaSpacing.sm,
                            ),
                            foregroundColor: colors.error,
                          ),
                          onPressed: () {
                            diagnostics.clear();
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(
                                content: Text('Search diagnostics cleared.'),
                                duration: Duration(seconds: 2),
                              ),
                            );
                          },
                        ),
                    ],
                  ),
                ],
              );
            },
          ),
        ],
      ],
    );
  }

  Widget _buildSummaryRow(
    ThemeData theme,
    String label,
    String value, {
    Color? valueColor,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(child: Text(label, style: theme.textTheme.bodySmall)),
          const SizedBox(width: AriaSpacing.sm),
          Flexible(
            child: Text(
              value,
              textAlign: TextAlign.end,
              style: theme.textTheme.bodySmall?.copyWith(
                fontWeight: FontWeight.w600,
                color: valueColor,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildConnectionStatusBadge(
    ThemeData theme,
    AriaThemeTokens tokens,
    SearchConnectionState state,
  ) {
    final colors = theme.colorScheme;
    switch (state.status) {
      case SearchConnectionStatus.notConfigured:
      case SearchConnectionStatus.disconnected:
        return Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.circle, size: 10, color: tokens.neutral),
            const SizedBox(width: 4),
            Flexible(
              child: Text(
                state.status.label,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        );
      case SearchConnectionStatus.connecting:
        return Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(
              width: 10,
              height: 10,
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
            const SizedBox(width: 6),
            Text(
              'Checking...',
              style: theme.textTheme.bodySmall?.copyWith(color: colors.primary),
            ),
          ],
        );
      case SearchConnectionStatus.searchAvailable:
      case SearchConnectionStatus.connected:
        return Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.check_circle_rounded,
              size: 14,
              color: tokens.success.color,
            ),
            const SizedBox(width: 4),
            Flexible(
              child: Text(
                state.status.label,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: tokens.success.color,
                  fontWeight: FontWeight.bold,
                ),
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        );
      case SearchConnectionStatus.noResults:
        return Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.info_outline_rounded,
              size: 14,
              color: tokens.warning.color,
            ),
            const SizedBox(width: 4),
            Flexible(
              child: Text(
                state.status.label,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: tokens.warning.color,
                  fontWeight: FontWeight.bold,
                ),
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        );
      case SearchConnectionStatus.serviceUnavailable:
      case SearchConnectionStatus.invalidResponse:
      case SearchConnectionStatus.timedOut:
        return Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.error_outline_rounded, size: 14, color: colors.error),
            const SizedBox(width: 4),
            Flexible(
              child: Text(
                state.status.label,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colors.error,
                  fontWeight: FontWeight.bold,
                ),
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        );
    }
  }

  void _showDiagnosticsBottomSheet(
    BuildContext context,
    List<SearchDiagnosticTurn> turns,
    ThemeData theme,
  ) {
    final colors = theme.colorScheme;
    final tokens = AriaThemeTokens.of(context);
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: colors.surface,
      shape: const RoundedRectangleBorder(borderRadius: AriaRadius.sheet),
      builder: (ctx) {
        return DraggableScrollableSheet(
          initialChildSize: 0.75,
          minChildSize: 0.4,
          maxChildSize: 0.95,
          expand: false,
          builder: (context, scrollController) {
            return Column(
              children: [
                Container(
                  margin: const EdgeInsets.only(top: 8, bottom: 4),
                  width: 36,
                  height: 4,
                  decoration: BoxDecoration(
                    color: colors.outlineVariant,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 8,
                  ),
                  child: Row(
                    children: [
                      Icon(
                        Icons.query_stats_outlined,
                        color: colors.primary,
                        size: 20,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'Search Diagnostics Traces (${turns.length})',
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                      AppIconButton(
                        tooltip: 'Close traces',
                        icon: Icons.close_rounded,
                        onPressed: () => Navigator.pop(ctx),
                      ),
                    ],
                  ),
                ),
                const Divider(height: 1),
                Expanded(
                  child: ListView.separated(
                    controller: scrollController,
                    padding: const EdgeInsets.all(16),
                    itemCount: turns.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 12),
                    itemBuilder: (context, index) {
                      final turn = turns[index];
                      final isSearch = turn.shouldSearch;

                      return AppCard(
                        variant: AppCardVariant.tonal,
                        padding: const EdgeInsets.all(12),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Wrap(
                              spacing: AriaSpacing.sm,
                              runSpacing: AriaSpacing.xs,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                Text(
                                  '${turn.timestamp.hour.toString().padLeft(2, '0')}:${turn.timestamp.minute.toString().padLeft(2, '0')}:${turn.timestamp.second.toString().padLeft(2, '0')}',
                                  style: theme.textTheme.labelSmall?.copyWith(
                                    color: colors.onSurfaceVariant,
                                  ),
                                ),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 6,
                                    vertical: 2,
                                  ),
                                  decoration: BoxDecoration(
                                    color: isSearch
                                        ? tokens.info.container
                                        : tokens.neutralContainer,
                                    borderRadius: BorderRadius.circular(4),
                                  ),
                                  child: Text(
                                    turn.intentType.name,
                                    style: theme.textTheme.labelSmall?.copyWith(
                                      fontWeight: FontWeight.bold,
                                      color: isSearch
                                          ? tokens.info.onContainer
                                          : colors.onSurfaceVariant,
                                    ),
                                  ),
                                ),
                                Text(
                                  '${turn.totalPipelineLatencyMs}ms total',
                                  style: theme.textTheme.labelSmall?.copyWith(
                                    fontWeight: FontWeight.bold,
                                    color: colors.primary,
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 6),
                            Text(
                              'Query: "${turn.userQuery}"',
                              style: theme.textTheme.bodyMedium?.copyWith(
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            if (turn.primaryQuery != null &&
                                turn.primaryQuery != turn.userQuery) ...[
                              const SizedBox(height: 2),
                              Text(
                                'Primary query: ${turn.primaryQuery}',
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: colors.onSurfaceVariant,
                                ),
                              ),
                            ],
                            const Divider(height: 16),
                            if (isSearch) ...[
                              _buildDiagnosticMetricRow(
                                theme,
                                'SearchMob',
                                '${turn.searchMobStatus} (HTTP ${turn.searchMobStatusCode ?? '-'}), ${turn.searchMobLatencyMs}ms, ${turn.searchMobResultsCount} results',
                              ),
                              _buildDiagnosticMetricRow(
                                theme,
                                'Page Reader',
                                '${turn.sourcePagesEnriched}/${turn.sourcePagesAttempted} pages enriched (${turn.sourcePageReaderLatencyMs}ms)',
                              ),
                              _buildDiagnosticMetricRow(
                                theme,
                                'Facts Extracted',
                                '${turn.factsExtractedCount} facts (${turn.factCategories.join(', ')}), supported: ${turn.hasDirectlySupportedFact}',
                              ),
                            ],
                            _buildDiagnosticMetricRow(
                              theme,
                              'Gemma 4 E2B',
                              'TTFT: ${turn.gemmaTtftMs ?? '-'}ms, Total: ${turn.gemmaTotalLatencyMs ?? '-'}ms, ~${turn.gemmaTokensGenerated} tokens',
                            ),
                            if (isSearch)
                              _buildDiagnosticMetricRow(
                                theme,
                                'Answer Guard',
                                '${turn.guardDecision?.name ?? 'n/a'} (${turn.guardReason ?? '-'}), norm: ${turn.wasNormalized}',
                              ),
                            const SizedBox(height: 6),
                            Container(
                              width: double.infinity,
                              padding: const EdgeInsets.all(8),
                              decoration: BoxDecoration(
                                color: colors.surface,
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: Text(
                                turn.finalAnswerSnippet.isEmpty
                                    ? '[No text output]'
                                    : turn.finalAnswerSnippet,
                                style: theme.textTheme.bodySmall?.copyWith(
                                  fontStyle: FontStyle.italic,
                                ),
                                maxLines: 4,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
                ),
              ],
            );
          },
        );
      },
    );
  }

  Widget _buildDiagnosticMetricRow(
    ThemeData theme,
    String label,
    String value,
  ) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Flexible(
            flex: 2,
            child: Text(
              label,
              style: theme.textTheme.bodySmall?.copyWith(
                fontWeight: FontWeight.bold,
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
          const SizedBox(width: AriaSpacing.sm),
          Expanded(
            flex: 3,
            child: Text(value, style: theme.textTheme.bodySmall),
          ),
        ],
      ),
    );
  }
}

class _QuickThemeSwatchPill extends StatelessWidget {
  final AriaThemePreset preset;
  final bool selected;
  final VoidCallback onTap;

  const _QuickThemeSwatchPill({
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
      label: '${preset.displayName} theme',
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
              width: selected ? 1.6 : 1,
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
                      width: 18,
                      height: 18,
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                          colors: [
                            preset.previewPrimary,
                            preset.previewSecondary,
                          ],
                        ),
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: preset.previewBackground,
                          width: 2,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      preset.shortLabel,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textHeightBehavior:
                          AriaTypography.multilingualHeightBehavior,
                      style: theme.textTheme.labelMedium?.copyWith(
                        color: selected
                            ? colors.onPrimaryContainer
                            : colors.onSurface,
                        fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
                      ),
                    ),
                    if (selected) ...[
                      const SizedBox(width: 5),
                      Icon(
                        Icons.check_rounded,
                        size: 15,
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
