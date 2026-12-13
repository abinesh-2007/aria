import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../../core/constants/app_constants.dart';
import '../../../../core/theme/design_system.dart';
import '../../../../shared/widgets/shared_widgets.dart';
import '../../../robot/presentation/controllers/companion_controller.dart';

/// Built-in ARIA User Guide & Troubleshooting screen (`/help`) with
/// English and Tamil language switching.
class SetupHelpScreen extends ConsumerStatefulWidget {
  const SetupHelpScreen({super.key});

  @override
  ConsumerState<SetupHelpScreen> createState() => _SetupHelpScreenState();
}

class _SetupHelpScreenState extends ConsumerState<SetupHelpScreen> {
  bool _isTamil = false;
  String _query = '';
  final TextEditingController _searchController = TextEditingController();

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final companionCtrl = ref.read(companionControllerProvider.notifier);

    final sections = _isTamil ? _tamilSections : _englishSections;
    final q = _query.trim().toLowerCase();
    final filtered = q.isEmpty
        ? sections
        : sections
              .where(
                (s) =>
                    s.title.toLowerCase().contains(q) ||
                    s.summary.toLowerCase().contains(q) ||
                    s.steps.any((step) => step.toLowerCase().contains(q)),
              )
              .toList();

    return Scaffold(
      appBar: AppBar(
        title: Text(
          _isTamil ? 'வழிகாட்டி & உதவி' : 'Setup Guide & Help',
          style: const TextStyle(fontWeight: FontWeight.bold),
        ),
      ),
      body: SafeArea(
        child: ListView(
          padding: EdgeInsets.symmetric(
            horizontal: AriaLayout.horizontalGutter(context),
            vertical: AriaSpacing.md,
          ),
          children: [
            // Language Toggle (English / Tamil)
            SegmentedButton<bool>(
              segments: const [
                ButtonSegment<bool>(
                  value: false,
                  label: Text('English'),
                  icon: Icon(Icons.language_rounded),
                ),
                ButtonSegment<bool>(
                  value: true,
                  label: Text('தமிழ் (Tamil)'),
                  icon: Icon(Icons.translate_rounded),
                ),
              ],
              selected: {_isTamil},
              onSelectionChanged: (selection) {
                setState(() => _isTamil = selection.first);
              },
            ),
            const SizedBox(height: AriaSpacing.md),

            // Quick Search Filter
            AppTextField(
              controller: _searchController,
              hintText: _isTamil
                  ? 'தலைப்பைத் தேடுங்கள் (மாடல், தீம், குரல், ப்ளூடூத்...)'
                  : 'Search guide (model, theme, core, voice, Bluetooth...)',
              prefixIcon: const Icon(Icons.search_rounded),
              suffixIcon: _query.isNotEmpty
                  ? IconButton(
                      tooltip: 'Clear search',
                      icon: const Icon(Icons.clear_rounded),
                      onPressed: () {
                        _searchController.clear();
                        setState(() => _query = '');
                      },
                    )
                  : null,
              onChanged: (value) => setState(() => _query = value),
            ),
            const SizedBox(height: AriaSpacing.md),

            // Quick Actions Card
            AppCard(
              variant: AppCardVariant.tonal,
              leading: Icon(Icons.rocket_launch_outlined, color: colors.primary),
              title: _isTamil ? 'விரைவு செயல்கள்' : 'Quick Actions',
              subtitle: _isTamil
                  ? 'அமைவு வழிகாட்டி, தீம் ஸ்டுடியோ அல்லது மாடல் மேலாளரை நேரடியாகத் திறக்கவும்.'
                  : 'Jump directly to setup, themes, models, or Android permissions.',
              child: Wrap(
                spacing: AriaSpacing.sm,
                runSpacing: AriaSpacing.sm,
                children: [
                  AppButton(
                    label: _isTamil ? 'அமைவு வழிகாட்டி' : 'Re-run Setup Wizard',
                    icon: Icons.auto_fix_high_rounded,
                    variant: AppButtonVariant.primary,
                    compact: true,
                    onPressed: () =>
                        GoRouter.maybeOf(context)?.push(AppConstants.routeSetup),
                  ),
                  AppButton(
                    label: _isTamil ? 'மாடல் மேலாளர்' : 'Model Manager',
                    icon: Icons.memory_rounded,
                    variant: AppButtonVariant.secondary,
                    compact: true,
                    onPressed: () => GoRouter.maybeOf(
                      context,
                    )?.push(AppConstants.routeModelManager),
                  ),
                  AppButton(
                    label: _isTamil ? 'தீம் ஸ்டுடியோ' : 'Appearance Studio',
                    icon: Icons.palette_outlined,
                    variant: AppButtonVariant.tonal,
                    compact: true,
                    onPressed: () => GoRouter.maybeOf(
                      context,
                    )?.push(AppConstants.routeAppearanceStudio),
                  ),
                  AppButton(
                    label: _isTamil ? 'ஆப் தகவல்' : 'Android App Info',
                    icon: Icons.settings_applications_outlined,
                    variant: AppButtonVariant.ghost,
                    compact: true,
                    onPressed: companionCtrl.openAppInfoSettings,
                  ),
                ],
              ),
            ),
            const SizedBox(height: AriaSpacing.lg),

            if (filtered.isEmpty)
              AppEmptyState(
                icon: Icons.search_off_rounded,
                title: _isTamil ? 'முடிவுகள் இல்லை' : 'No Matching Topics',
                subtitle: _isTamil
                    ? 'வேறு சொல்லைத் தேடிப் பாருங்கள்.'
                    : 'Try searching for model, theme, core, voice, Bluetooth, or storage.',
              )
            else
              for (final section in filtered) ...[
                _HelpTopicCard(
                  section: section,
                  onAction: section.actionRoute != null
                      ? () {
                          final router = GoRouter.maybeOf(context);
                          if (router == null) return;
                          if (section.actionRoute == AppConstants.routeMemory ||
                              section.actionRoute == AppConstants.routeChat ||
                              section.actionRoute ==
                                  AppConstants.routeVoiceStudio) {
                            router.go(section.actionRoute!);
                          } else {
                            router.push(section.actionRoute!);
                          }
                        }
                      : section.isNotificationAccessAction
                      ? companionCtrl.openNotificationAccessSettings
                      : null,
                ),
                const SizedBox(height: AriaSpacing.md),
              ],
          ],
        ),
      ),
    );
  }
}

class _HelpTopicCard extends StatelessWidget {
  final _HelpSection section;
  final VoidCallback? onAction;

  const _HelpTopicCard({required this.section, this.onAction});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final tokens = AriaThemeTokens.of(context);

    return Card(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: AriaRadius.card,
        side: BorderSide(color: tokens.subtleBorder, width: 1),
      ),
      child: ExpansionTile(
        leading: CircleAvatar(
          radius: 20,
          backgroundColor: colors.primaryContainer,
          child: Icon(
            section.icon,
            size: 20,
            color: colors.onPrimaryContainer,
          ),
        ),
        title: Text(
          section.title,
          textHeightBehavior: AriaTypography.multilingualHeightBehavior,
          style: theme.textTheme.titleSmall?.copyWith(
            fontWeight: FontWeight.w700,
          ),
        ),
        subtitle: Text(
          section.summary,
          textHeightBehavior: AriaTypography.multilingualHeightBehavior,
          style: theme.textTheme.bodySmall?.copyWith(
            color: colors.onSurfaceVariant,
          ),
        ),
        childrenPadding: const EdgeInsets.fromLTRB(
          AriaSpacing.lg,
          0,
          AriaSpacing.lg,
          AriaSpacing.lg,
        ),
        expandedCrossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Divider(height: AriaSpacing.lg),
          for (int i = 0; i < section.steps.length; i++)
            Padding(
              padding: const EdgeInsets.only(bottom: AriaSpacing.sm),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${i + 1}. ',
                    style: theme.textTheme.bodyMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                      color: colors.primary,
                    ),
                  ),
                  Expanded(
                    child: Text(
                      section.steps[i],
                      textHeightBehavior:
                          AriaTypography.multilingualHeightBehavior,
                      style: theme.textTheme.bodyMedium,
                    ),
                  ),
                ],
              ),
            ),
          if (section.actionLabel != null && onAction != null) ...[
            const SizedBox(height: AriaSpacing.sm),
            AppButton(
              label: section.actionLabel!,
              icon: Icons.arrow_forward_rounded,
              variant: AppButtonVariant.tonal,
              compact: true,
              onPressed: onAction,
            ),
          ],
        ],
      ),
    );
  }
}

class _HelpSection {
  final IconData icon;
  final String title;
  final String summary;
  final List<String> steps;
  final String? actionLabel;
  final String? actionRoute;
  final bool isNotificationAccessAction;

  const _HelpSection({
    required this.icon,
    required this.title,
    required this.summary,
    required this.steps,
    this.actionLabel,
    this.actionRoute,
    this.isNotificationAccessAction = false,
  });
}

const List<_HelpSection> _englishSections = [
  _HelpSection(
    icon: Icons.offline_bolt_rounded,
    title: 'How Offline AI Works',
    summary: 'What stays 100% private on your phone vs. optional internet.',
    steps: [
      'ARIA runs Gemma 4 E2B directly on your device using LiteRT-LM — no cloud account or API key required.',
      'Your chats, local memories, documents, images, and offline voice audio stay on your phone.',
      'Internet is only needed once to download the AI model (~2.4 GB) or optional voice packs, and optionally when you enable SearchMob live web search.',
    ],
  ),
  _HelpSection(
    icon: Icons.memory_rounded,
    title: 'Install, Import & Repair AI Models',
    summary: 'Download once, import local .litertlm files, or recover failed downloads.',
    steps: [
      'Open Settings → AI Models (or tap Open Model Manager below) and tap Download on Gemma 4 E2B Mobile (~2.4 GB). Keep Wi-Fi Only enabled to avoid mobile data charges.',
      'If a download pauses or fails, tap Resume or Retry — ARIA resumes cleanly without duplicating files.',
      'To import an existing .litertlm file from your phone, open Settings → AI Models, switch to Advanced, and tap Import Model.',
      'If a model file becomes corrupted or fails validation, delete and re-download or re-import it safely.',
    ],
    actionLabel: 'Open Model Manager',
    actionRoute: AppConstants.routeModelManager,
  ),
  _HelpSection(
    icon: Icons.palette_rounded,
    title: 'Changing Themes (Appearance Studio)',
    summary:
        'Solar Forge, Abyss Bloom, Porcelain Voltage & Velvet Plasma themes.',
    steps: [
      'Open Settings → Appearance Studio to preview all 4 ARIA Living Intelligence themes live alongside the interactive 3D ARIA Core.',
      'Choose Solar Forge (default obsidian & molten orange), Abyss Bloom (deep ocean & bioluminescent mint), Porcelain Voltage (editorial warm light), or Velvet Plasma (midnight velvet & rose plasma).',
      'Selecting System theme mode pairs Porcelain Voltage for daytime light mode with your preferred dark theme at night.',
    ],
    actionLabel: 'Open Appearance Studio',
    actionRoute: AppConstants.routeAppearanceStudio,
  ),
  _HelpSection(
    icon: Icons.blur_circular_rounded,
    title: 'ARIA Core Performance Modes',
    summary:
        'Tune 3D Core shader fidelity, battery impact, and Reduced Motion.',
    steps: [
      'Open Settings → Appearance Studio to switch ARIA Core Quality between High, Balanced, Reduced, and Static.',
      'High (34-step GLSL shader) and Balanced (18-step GLSL, default) render the full liquid-metal 3D sphere at 60 FPS with drag-to-rotate physics.',
      'Reduced switches to a lightweight ~30 FPS 3D geodesic mesh with zero shader GPU load; Static renders a zero-ticker sculptural emblem for maximum battery savings.',
      'If Android Reduce/Remove Animations is enabled, ARIA automatically locks to crisp Static mode.',
    ],
    actionLabel: 'Open Appearance Studio',
    actionRoute: AppConstants.routeAppearanceStudio,
  ),
  _HelpSection(
    icon: Icons.forum_rounded,
    title: 'Companion vs. AI Chat & Memory',
    summary: 'Two dedicated spaces for warm companionship and focused assistance.',
    steps: [
      'Use Companion for warm, expressive, multilingual daily conversation with personality and voice.',
      'Use AI Chat for technical questions, coding, PDF/TXT/Markdown documents, photos, and videos.',
      'Open the Memory tab anytime to approve, edit, or delete facts ARIA offers to remember.',
    ],
    actionLabel: 'Open Memory',
    actionRoute: AppConstants.routeMemory,
  ),
  _HelpSection(
    icon: Icons.graphic_eq_rounded,
    title: 'Voice & Multilingual Speech Packs',
    summary: 'Offline English, Tamil, Hindi & Android System TTS setup.',
    steps: [
      'Allow Microphone permission when prompted so ARIA can transcribe speech locally using Whisper.',
      'Download the Whisper offline STT pack (~181 MB) and optional neural Tamil/Hindi TTS packs via Settings → AI Models or Voice Studio.',
      'For offline Android System Voice (0 MB in ARIA), open Android Settings → Accessibility/System → Text-to-speech output → Install voice data for English, Tamil, or Hindi.',
    ],
    actionLabel: 'Manage Voice Packs',
    actionRoute: AppConstants.routeModelManager,
  ),
  _HelpSection(
    icon: Icons.travel_explore_rounded,
    title: 'SearchMob Live Search vs. Strict Offline',
    summary: 'Control when ARIA checks live web sources with citations.',
    steps: [
      'By default or when Strict On-Device mode is enabled in Settings, ARIA answers purely from local knowledge.',
      'Enable Web Search in Settings (or tap the Search toggle in chat) to fetch live web facts with collapsible source citations.',
      'If no internet is available, ARIA clearly tells you and continues offline without inventing citations.',
    ],
    actionLabel: 'Open AI Chat',
    actionRoute: AppConstants.routeChat,
  ),
  _HelpSection(
    icon: Icons.bluetooth_connected_rounded,
    title: 'Bluetooth Hardware Companion (ARIA-Orbit)',
    summary: 'Optional ESP32-C3 OLED desk companion pairing over BLE.',
    steps: [
      'Power on your ARIA-Orbit device and keep Bluetooth turned on in Android.',
      'Open Settings → Bluetooth Companion, grant Bluetooth permission, and tap Scan for Devices.',
      'Select ARIA-Orbit to sync phone battery and optional Now Playing media status.',
    ],
    actionLabel: 'Open Bluetooth Companion',
    actionRoute: AppConstants.routeBluetoothCompanion,
  ),
  _HelpSection(
    icon: Icons.notifications_active_outlined,
    title: 'Restricted Notification Access (Android 13+ Sideload)',
    summary: 'Manual steps when Android grays out Notification Access for sideloaded APKs.',
    steps: [
      'Open Android Settings → Apps → ARIA (or tap Android App Info above).',
      'Tap the ⋮ (three-dot) menu in the top-right corner of App Info.',
      'Tap "Allow restricted settings" and authenticate with your PIN or fingerprint.',
      'Now open Notification Access and toggle ARIA on (only needed for ARIA-Orbit music sync).',
    ],
    actionLabel: 'Open Notification Access',
    isNotificationAccessAction: true,
  ),
  _HelpSection(
    icon: Icons.storage_rounded,
    title: 'Storage & Safe Resets',
    summary: 'Keep space healthy without losing important memories.',
    steps: [
      'Keep at least 3.0 GB of free device storage for smooth Gemma 4 E2B download and loading.',
      'Unload the model from RAM in Settings → AI Models whenever you want to free memory for other heavy apps.',
      'To re-run onboarding without deleting models or chats, use Settings → Setup & Troubleshooting → Re-run Setup Wizard.',
    ],
  ),
  _HelpSection(
    icon: Icons.build_circle_outlined,
    title: 'Troubleshooting Model-Loading Errors',
    summary: 'Fixing OOM, thermal pause, or failed initialization.',
    steps: [
      'Close heavy background apps (games/video editors) to free RAM, then tap Retry Load.',
      'If your phone is warm or Battery Saver is on, ARIA may pause auto-loading to protect the device; cool down and tap Retry.',
      'In Settings → AI Models (Advanced), switch backend from GPU to CPU if GPU initialization fails on your chipset.',
      'If validation reports a corrupt file, remove the model and re-download over stable Wi-Fi.',
    ],
    actionLabel: 'Open Model Manager',
    actionRoute: AppConstants.routeModelManager,
  ),
];

const List<_HelpSection> _tamilSections = [
  _HelpSection(
    icon: Icons.offline_bolt_rounded,
    title: 'ஆஃப்லைன் AI எப்படி செயல்படுகிறது',
    summary: 'உங்கள் மொபைலிலேயே பாதுகாப்பாக இயங்கும் AI மற்றும் விருப்ப இணைய அம்சங்கள்.',
    steps: [
      'ARIA உங்கள் மொபைலிலேயே Gemma 4 E2B மாடலை இயக்குகிறது — கிளவுட் கணக்கு தேவையில்லை.',
      'உங்கள் உரையாடல்கள், நினைவுகள், ஆவணங்கள் மற்றும் குரல் பதிவுகள் உங்கள் சாதனத்திலேயே இருக்கும்.',
      'மாடல் (~2.4 GB) அல்லது குரல் தொகுப்புகளை ஒருமுறை பதிவிறக்கவும், விருப்பமான SearchMob இணையத் தேடலுக்கும் மட்டுமே இணையம் தேவை.',
    ],
  ),
  _HelpSection(
    icon: Icons.memory_rounded,
    title: 'AI மாடல் பதிவிறக்கம், இறக்குமதி & சரிசெய்தல்',
    summary: 'மாடல் நிறுவுதல், .litertlm கோப்பு இறக்குமதி மற்றும் பிழை மீட்பு.',
    steps: [
      'Settings → AI Models (அல்லது கீழுள்ள மாடல் மேலாளர் பொத்தான்) திறந்து Gemma 4 E2B Mobile (~2.4 GB) மாடலை Wi-Fi மூலம் பதிவிறக்கவும்.',
      'பதிவிறக்கம் இடைநிறுத்தப்பட்டால் Resume அல்லது Retry அழுத்தவும் — கோப்பு மீண்டும் இரட்டையாகப் பதிவிறக்கப்படாது.',
      'ஏற்கனவே உள்ள .litertlm கோப்பைச் சேர்க்க Settings → AI Models → Advanced → Import Model பயன்படுத்தவும்.',
    ],
    actionLabel: 'மாடல் மேலாளர்',
    actionRoute: AppConstants.routeModelManager,
  ),
  _HelpSection(
    icon: Icons.palette_rounded,
    title: 'தீம்களை மாற்றுதல் (Appearance Studio)',
    summary:
        'Solar Forge, Abyss Bloom, Porcelain Voltage & Velvet Plasma தீம்கள்.',
    steps: [
      'Settings → Appearance Studio திறந்து 4 Living Intelligence தீம்களையும் 3D ARIA Core உடன் நேரடியாகப் பார்க்கலாம்.',
      'Solar Forge (இயல்புநிலை இருண்ட தீம்), Abyss Bloom (ஆழ்கடல் மின்ட்), Porcelain Voltage (தெளிவான ஒளி தீம்), அல்லது Velvet Plasma (நள்ளிரவு வெல்வெட்) ஆகியவற்றைத் தேர்ந்தெடுக்கலாம்.',
      'System நிலை தேர்வு செய்தால் பகலில் Porcelain Voltage மற்றும் இரவில் நீங்கள் தேர்ந்தெடுத்த இருண்ட தீம் தானாக மாறும்.',
    ],
    actionLabel: 'Appearance Studio திறக்க',
    actionRoute: AppConstants.routeAppearanceStudio,
  ),
  _HelpSection(
    icon: Icons.blur_circular_rounded,
    title: 'ARIA Core 3D செயல்திறன் நிலைகள்',
    summary:
        '3D காட்சித் தரம், பேட்டரி சேமிப்பு மற்றும் Reduced Motion அமைப்புகள்.',
    steps: [
      'Settings → Appearance Studio-இல் ARIA Core Quality நிலையை High, Balanced, Reduced, அல்லது Static என மாற்றலாம்.',
      'High மற்றும் Balanced (இயல்புநிலை) நிலைகள் முழு 3D GLSL shader கோளத்தை மென்மையான 60 FPS-இல் காட்டும்.',
      'Reduced நிலை குறைந்த பேட்டரி பயன்பாட்டிற்கு இலகுவான 3D mesh (~30 FPS) பயன்படுத்தும்; Static நிலை அசைவின்றி அதிக பேட்டரி சேமிப்பைத் தரும்.',
      'Android-இல் Reduce/Remove Animations இயக்கத்தில் இருந்தால் ARIA தானாக Static நிலைக்கு மாறும்.',
    ],
    actionLabel: 'Appearance Studio திறக்க',
    actionRoute: AppConstants.routeAppearanceStudio,
  ),
  _HelpSection(
    icon: Icons.forum_rounded,
    title: 'Companion மற்றும் AI Chat பயன்பாடு',
    summary: 'நட்பான உரையாடல், ஆவண ஆய்வு மற்றும் உள்ளூர் நினைவகம்.',
    steps: [
      'இயல்பான தமிழ் / ஆங்கில உரையாடலுக்கும் குரல் பேச்சுக்கும் Companion தாவலைப் பயன்படுத்தவும்.',
      'கணிதம், கோடிங், PDF/TXT ஆவணங்கள் மற்றும் படங்களை ஆய்வு செய்ய AI Chat தாவலைப் பயன்படுத்தவும்.',
      'Memory தாவலில் ARIA சேமிக்க விரும்பும் தகவல்களை நீங்கள் அனுமதிக்கலாம் அல்லது நீக்கலாம்.',
    ],
    actionLabel: 'நினைவகம் திறக்க',
    actionRoute: AppConstants.routeMemory,
  ),
  _HelpSection(
    icon: Icons.graphic_eq_rounded,
    title: 'ஆஃப்லைன் குரல் & தமிழ்/இந்தி தொகுப்புகள்',
    summary: 'மைக்ரோஃபோன் அனுமதி, Whisper STT மற்றும் Android System TTS.',
    steps: [
      'குரலில் பேச மைக்ரோஃபோன் அனுமதியை வழங்கவும் — உங்கள் குரல் உள்ளூரிலேயே உரையாக மாற்றப்படும்.',
      'Settings → AI Models அல்லது Voice தாவலில் Whisper STT (~181 MB) மற்றும் தமிழ்/இந்தி குரல் தொகுப்புகளைப் பதிவிறக்கலாம்.',
      'Android System Voice ஆஃப்லைனில் தமிழ் பேச: Android Settings → Accessibility → Text-to-speech output → Install voice data சென்று Tamil பதிவிறக்கவும்.',
    ],
    actionLabel: 'குரல் தொகுப்புகள்',
    actionRoute: AppConstants.routeModelManager,
  ),
  _HelpSection(
    icon: Icons.travel_explore_rounded,
    title: 'SearchMob இணையத் தேடல் vs ஆஃப்லைன் நிலை',
    summary: 'இணையத் தேடலை எப்போது இயக்கலாம் அல்லது நிறுத்தலாம்.',
    steps: [
      'Strict On-Device நிலை இயக்கப்பட்டிருந்தால் ARIA இணையத்தைப் பயன்படுத்தாமல் முழுமையாக ஆஃப்லைனில் பதிலளிக்கும்.',
      'தற்போதைய தகவல்களுக்கு Settings அல்லது Chat-இல் Web Search-ஐ இயக்கினால் ஆதார இணைப்புகளுடன் (Sources) பதில் கிடைக்கும்.',
    ],
    actionLabel: 'AI Chat திறக்க',
    actionRoute: AppConstants.routeChat,
  ),
  _HelpSection(
    icon: Icons.bluetooth_connected_rounded,
    title: 'ப்ளூடூத் துணை சாதனம் (ARIA-Orbit)',
    summary: 'ESP32-C3 ARIA-Orbit OLED சாதனத்துடன் இணைத்தல்.',
    steps: [
      'உங்கள் ARIA-Orbit சாதனத்தை இயக்கி, மொபைலில் Bluetooth-ஐ ஆன் செய்யவும்.',
      'Settings → Bluetooth Companion சென்று Bluetooth அனுமதி வழங்கி Scan for Devices அழுத்தவும்.',
    ],
    actionLabel: 'ப்ளூடூத் அமைப்புகள்',
    actionRoute: AppConstants.routeBluetoothCompanion,
  ),
  _HelpSection(
    icon: Icons.notifications_active_outlined,
    title: 'கட்டுப்படுத்தப்பட்ட அறிவிப்பு அனுமதி (Android 13+)',
    summary: 'Sideload செய்த APK-க்கு Notification Access அனுமதி வழங்கும் முறை.',
    steps: [
      'Android Settings → Apps → ARIA (அல்லது மேலுள்ள "ஆப் தகவல்" பொத்தானை) திறக்கவும்.',
      'வலது மேல் மூலையில் உள்ள ⋮ மெனுவைத் தட்டி "Allow restricted settings" என்பதைத் தேர்ந்தெடுக்கவும்.',
      'பின்னர் Notification Access திறந்து ARIA-வை இயக்கவும் (ARIA-Orbit இசை ஒத்திசைவுக்கு மட்டுமே தேவை).',
    ],
    actionLabel: 'அறிவிப்பு அனுமதி திறக்க',
    isNotificationAccessAction: true,
  ),
  _HelpSection(
    icon: Icons.build_circle_outlined,
    title: 'மாடல் ஏற்றுதல் பிழைகள் & சேமிப்பு மீட்பு',
    summary: 'RAM பற்றாக்குறை அல்லது மாடல் ஏற்றப் பிழையைச் சரிசெய்தல்.',
    steps: [
      'குறைந்தது 3.0 GB சேமிப்பு இடம் காலியாக உள்ளதா என உறுதிசெய்து, பின்னணியில் உள்ள பெரிய ஆப்களை மூடவும்.',
      'மொபைல் சூடாக இருந்தால் அல்லது Battery Saver ஆன் இருந்தால் சிறிது நேரம் கழித்து Retry அழுத்தவும்.',
      'GPU ஏற்றம் தோல்வியடைந்தால் Settings → AI Models (Advanced) பகுதியில் CPU backend-ஐத் தேர்ந்தெடுக்கவும்.',
    ],
    actionLabel: 'மாடல் மேலாளர்',
    actionRoute: AppConstants.routeModelManager,
  ),
];
