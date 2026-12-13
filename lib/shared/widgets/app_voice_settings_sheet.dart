/// Modal Bottom Sheet for Configuring Offline Voice Settings,
/// Previewing Voices, Testing Mic/Speaker, and Managing Downloadable Speech Packs.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/design_system.dart';
import '../../core/voice/stt_model_manager.dart';
import '../../core/voice/tts_interface.dart';
import '../../core/voice/tts_model_manager.dart';
import '../../core/voice/tts_service.dart';
import '../../core/voice/voice_pack_manager_controller.dart';
import '../../core/voice/voice_state_manager.dart';
import '../../core/voice/voice_state_models.dart';
import 'shared_widgets.dart';

enum _VoiceSheetSection { all, voice, packs }

/// Opens the Living Intelligence Voice & Language Settings bottom sheet with a
/// single crisp drag handle and theme-adaptive surface elevation.
void showVoiceSettingsSheet(BuildContext context, {required String modeName}) {
  final colors = Theme.of(context).colorScheme;
  showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: false,
    backgroundColor: colors.surface,
    clipBehavior: Clip.antiAlias,
    shape: const RoundedRectangleBorder(borderRadius: AriaRadius.sheet),
    builder: (ctx) => VoiceSettingsSheetContent(modeName: modeName),
  );
}

class VoiceSettingsSheetContent extends ConsumerStatefulWidget {
  final String modeName;

  const VoiceSettingsSheetContent({super.key, required this.modeName});

  @override
  ConsumerState<VoiceSettingsSheetContent> createState() =>
      _VoiceSettingsSheetContentState();
}

class _VoiceSettingsSheetContentState
    extends ConsumerState<VoiceSettingsSheetContent> {
  _VoiceSheetSection _section = _VoiceSheetSection.all;
  late String _selectedVoiceId;
  late double _speed;
  late double _pitch;
  late VoiceEmotion _emotion;
  late bool _autoSpeak;
  late bool _voiceEnabled;
  late String _sttLanguage;
  late String _sttModelId;
  late String _tamilSpeaker;
  late String _hindiSpeaker;

  bool get _isCompanion => widget.modeName.toLowerCase().contains('companion');

  @override
  void initState() {
    super.initState();
    final voiceConfig = _isCompanion
        ? ref.read(companionVoiceConfigProvider)
        : ref.read(aiChatVoiceConfigProvider);

    _selectedVoiceId = voiceConfig.voiceId;
    _speed = voiceConfig.speed.clamp(0.75, 1.35);
    _pitch = voiceConfig.pitch;
    _emotion = voiceConfig.defaultEmotion;
    _autoSpeak = voiceConfig.autoSpeakResponses;
    _voiceEnabled = voiceConfig.voiceConversationEnabled;
    _sttLanguage = voiceConfig.sttLanguage;
    _sttModelId = voiceConfig.sttModelId;
    _tamilSpeaker = voiceConfig.tamilSpeaker;
    _hindiSpeaker = voiceConfig.hindiSpeaker;
  }

  TtsVoiceInfo get _selectedVoiceInfo {
    return TtsVoiceCatalog.getById(_selectedVoiceId) ??
        (_isCompanion
            ? TtsVoiceCatalog.indicTinyTamil
            : TtsVoiceCatalog.systemDefault);
  }

  void _saveSettings() {
    final selectedVoice = _selectedVoiceInfo;
    final newConfig = TtsVoiceConfig(
      voiceId: selectedVoice.id,
      voiceName: selectedVoice.name,
      language: selectedVoice.language,
      speed: _speed,
      pitch: _pitch,
      defaultEmotion: _emotion,
      defaultStyle: _isCompanion
          ? SpeakingStyle.conversational
          : SpeakingStyle.informative,
      autoSpeakResponses: _autoSpeak,
      voiceConversationEnabled: _voiceEnabled,
      sttLanguage: _sttLanguage,
      sttModelId: _sttModelId,
      tamilSpeaker: _tamilSpeaker,
      hindiSpeaker: _hindiSpeaker,
    );

    if (_isCompanion) {
      ref.read(companionVoiceConfigProvider.notifier).updateConfig(newConfig);
      ref.read(companionVoiceProvider.notifier).setVoiceConfig(newConfig);
    } else {
      ref.read(aiChatVoiceConfigProvider.notifier).updateConfig(newConfig);
      ref.read(aiChatVoiceProvider.notifier).setVoiceConfig(newConfig);
    }
  }

  Future<void> _confirmAndDownload(SpeechPackItemState pack) async {
    final sizeMb = (pack.downloadSizeBytes / (1024 * 1024)).toStringAsFixed(1);
    final approved = await AppConfirmDialog.show(
      context: context,
      title: 'Download ${pack.name}?',
      content:
          'Language: ${pack.languageDisplayName}\n'
          'Estimated download: $sizeMb MB\n'
          'License: ${pack.license}\n'
          '${pack.releaseGateNote != null ? '\nNote: ${pack.releaseGateNote}\n' : ''}'
          '\nFiles are verified with SHA-256 / integrity checks and stored offline.',
      confirmLabel: 'Download',
    );
    if (approved == true && mounted) {
      await ref
          .read(voicePackManagerProvider.notifier)
          .downloadPack(pack.id, userConsented: true);
    }
  }

  Future<void> _confirmAndDeletePack(SpeechPackItemState pack) async {
    final approved = await AppConfirmDialog.show(
      context: context,
      title: 'Remove ${pack.name}?',
      content:
          'This removes the offline speech pack (${_formatBytes(pack.installedSizeBytes)}) '
          'from device storage. You can download it again later.',
      confirmLabel: 'Remove',
      isDestructive: true,
    );
    if (approved == true && mounted) {
      await ref.read(voicePackManagerProvider.notifier).deletePack(pack.id);
    }
  }

  String _formatBytes(int bytes) {
    if (bytes <= 0) return '0 MB';
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }

  String _emotionLabel(VoiceEmotion emotion) {
    final raw = emotion.name;
    if (raw.isEmpty) return raw;
    return '${raw[0].toUpperCase()}${raw.substring(1)}';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final tokens = context.ariaTokens;
    final isDark = theme.brightness == Brightness.dark;
    final packState = ref.watch(voicePackManagerProvider);
    final packCtrl = ref.read(voicePackManagerProvider.notifier);
    final voiceProvider = _isCompanion
        ? companionVoiceProvider
        : aiChatVoiceProvider;
    final voiceState = ref.watch(voiceProvider);
    final voiceCtrl = ref.read(voiceProvider.notifier);

    final showVoiceControls =
        _section == _VoiceSheetSection.all ||
        _section == _VoiceSheetSection.voice;
    final showPackControls =
        _section == _VoiceSheetSection.all ||
        _section == _VoiceSheetSection.packs;

    final totalInstalledBytes = packState.packs.values.fold<int>(
      0,
      (sum, p) => sum + p.installedSizeBytes,
    );

    return SafeArea(
      child: DraggableScrollableSheet(
        initialChildSize: 0.92,
        minChildSize: 0.52,
        maxChildSize: 0.96,
        expand: false,
        builder: (context, scrollController) {
          return DecoratedBox(
            decoration: BoxDecoration(
              color: colors.surface,
              borderRadius: AriaRadius.sheet,
            ),
            child: Padding(
              padding: EdgeInsets.only(
                left: AriaSpacing.lg,
                right: AriaSpacing.lg,
                top: AriaSpacing.sm,
                bottom: AriaLayout.bottomSafeInset(
                  context,
                  extra: AriaSpacing.md,
                ),
              ),
              child: ListView(
                controller: scrollController,
                children: [
                  // Crisp single drag handle
                  Center(
                    child: Container(
                      width: 36,
                      height: 4,
                      decoration: BoxDecoration(
                        color: colors.onSurfaceVariant.withValues(alpha: 0.36),
                        borderRadius: BorderRadius.circular(AriaRadius.pill),
                      ),
                    ),
                  ),
                  const SizedBox(height: AriaSpacing.sm + 2),

                  // Sheet header
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(AriaSpacing.sm + 2),
                        decoration: BoxDecoration(
                          color: colors.primaryContainer,
                          borderRadius: BorderRadius.circular(AriaRadius.md),
                          border: Border.all(
                            color: colors.primary.withValues(alpha: 0.28),
                            width: 1,
                          ),
                        ),
                        child: Icon(
                          Icons.record_voice_over_rounded,
                          size: 20,
                          color: colors.onPrimaryContainer,
                        ),
                      ),
                      const SizedBox(width: AriaSpacing.md),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '${widget.modeName} Voice Settings',
                              textHeightBehavior:
                                  AriaTypography.multilingualHeightBehavior,
                              style: theme.textTheme.titleMedium?.copyWith(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            Text(
                              'Offline speech recognition, voices & packs',
                              textHeightBehavior:
                                  AriaTypography.multilingualHeightBehavior,
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: colors.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      ),
                      AppIconButton(
                        tooltip: 'Close Voice Settings',
                        icon: Icons.close_rounded,
                        onPressed: () {
                          packCtrl.stopPreview();
                          Navigator.of(context).maybePop();
                        },
                      ),
                    ],
                  ),
                  const SizedBox(height: AriaSpacing.sm),

                  // Clean section filter (All / Voice / Packs)
                  AriaTactileScale(
                    pressedScale: 0.985,
                    child: SegmentedButton<_VoiceSheetSection>(
                      segments: const [
                        ButtonSegment(
                          value: _VoiceSheetSection.all,
                          label: Text('All'),
                        ),
                        ButtonSegment(
                          value: _VoiceSheetSection.voice,
                          label: Text('Voice'),
                          icon: Icon(Icons.graphic_eq_rounded, size: 16),
                        ),
                        ButtonSegment(
                          value: _VoiceSheetSection.packs,
                          label: Text('Packs'),
                          icon: Icon(
                            Icons.download_for_offline_outlined,
                            size: 16,
                          ),
                        ),
                      ],
                      selected: {_section},
                      onSelectionChanged: (sel) {
                        if (sel.isNotEmpty) {
                          setState(() => _section = sel.first);
                        }
                      },
                    ),
                  ),
                  const SizedBox(height: AriaSpacing.sm),

                  if (showVoiceControls) ...[
                    // 1. Voice Conversation & Auto-Speak
                    AppSettingsSection(
                      title: 'Voice Behavior',
                      children: [
                        AppToggleRow(
                          icon: Icons.mic_rounded,
                          title: 'Enable voice conversation',
                          subtitle: 'Offline mic input and voice turns.',
                          value: _voiceEnabled,
                          onChanged: (val) {
                            setState(() => _voiceEnabled = val);
                            _saveSettings();
                          },
                        ),
                        AppToggleRow(
                          icon: Icons.volume_up_rounded,
                          title: 'Auto-speak replies',
                          subtitle: 'Read completed answers aloud offline.',
                          value: _autoSpeak,
                          onChanged: (val) {
                            setState(() => _autoSpeak = val);
                            _saveSettings();
                          },
                        ),
                      ],
                    ),
                    const SizedBox(height: AriaSpacing.sm),

                    // 2. Speech Recognition (STT) Language & Model
                    AppCard(
                      variant: AppCardVariant.outlined,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Speech Recognition (STT) Language',
                            textHeightBehavior:
                                AriaTypography.multilingualHeightBehavior,
                            style: theme.textTheme.titleSmall,
                          ),
                          const SizedBox(height: AriaSpacing.sm),
                          Wrap(
                            spacing: AriaSpacing.sm,
                            runSpacing: AriaSpacing.xs,
                            children: [
                              for (final entry in const {
                                'auto': 'Auto',
                                'en': 'English',
                                'ta': 'Tamil / Tanglish',
                                'hi': 'Hindi / Hinglish',
                              }.entries)
                                AriaTactileScale(
                                  child: ChoiceChip(
                                    label: Text(entry.value),
                                    selected: _sttLanguage == entry.key,
                                    onSelected: (sel) {
                                      if (sel) {
                                        setState(
                                          () => _sttLanguage = entry.key,
                                        );
                                        _saveSettings();
                                      }
                                    },
                                  ),
                                ),
                            ],
                          ),
                          const SizedBox(height: AriaSpacing.md),
                          Text(
                            'Offline STT Model',
                            textHeightBehavior:
                                AriaTypography.multilingualHeightBehavior,
                            style: theme.textTheme.titleSmall,
                          ),
                          const SizedBox(height: AriaSpacing.sm),
                          Wrap(
                            spacing: AriaSpacing.sm,
                            runSpacing: AriaSpacing.xs,
                            children: [
                              AriaTactileScale(
                                child: ChoiceChip(
                                  label: const Text(
                                    'Whisper Small Q5 (~181 MB)',
                                  ),
                                  selected:
                                      _sttModelId ==
                                      SttModelCatalog.whisperSmallQ5.id,
                                  onSelected: (sel) {
                                    if (sel) {
                                      setState(
                                        () => _sttModelId =
                                            SttModelCatalog.whisperSmallQ5.id,
                                      );
                                      _saveSettings();
                                    }
                                  },
                                ),
                              ),
                              AriaTactileScale(
                                child: ChoiceChip(
                                  label: const Text('Whisper Base Q5 (~57 MB)'),
                                  selected:
                                      _sttModelId ==
                                      SttModelCatalog.whisperBaseQ5.id,
                                  onSelected: (sel) {
                                    if (sel) {
                                      setState(
                                        () => _sttModelId =
                                            SttModelCatalog.whisperBaseQ5.id,
                                      );
                                      _saveSettings();
                                    }
                                  },
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: AriaSpacing.lg),

                    // 3. Real Test Voice & Test Mic Card
                    _VoiceHardwareTestCard(
                      selectedVoice: _selectedVoiceInfo,
                      speed: _speed,
                      packState: packState,
                      voiceState: voiceState,
                      onTestVoice: () {
                        final key = 'test_${_selectedVoiceInfo.id}';
                        final active =
                            packState.previewingKey == key &&
                            (packState.isPreviewLoading ||
                                packState.isPreviewPlaying);
                        if (active) {
                          packCtrl.stopPreview();
                        } else {
                          packCtrl.previewVoice(
                            previewKey: key,
                            voice: _selectedVoiceInfo,
                            speed: _speed,
                          );
                        }
                      },
                      onToggleMicTest: () {
                        if (voiceState.isRecording) {
                          voiceCtrl.stopVoiceRecording();
                        } else {
                          voiceCtrl.startVoiceRecording(maxDurationSeconds: 10);
                        }
                      },
                      onPlayLastRecording:
                          voiceState.lastRecordingResult != null
                          ? () => voiceCtrl.playRecordedAudio()
                          : null,
                      onTestSpeaker: () => voiceCtrl.playSpeakerTestTone(),
                    ),
                    const SizedBox(height: AriaSpacing.lg),

                    // 4. Offline TTS Voice & Language
                    Text(
                      'Offline TTS Voice & Language',
                      textHeightBehavior:
                          AriaTypography.multilingualHeightBehavior,
                      style: theme.textTheme.titleSmall?.copyWith(
                        color: colors.primary,
                      ),
                    ),
                    const SizedBox(height: AriaSpacing.sm),
                    const AppTooltipHelpTile(
                      title: 'About Android System TTS & Offline Voices',
                      body:
                          'Android System voices use your phone\'s built-in '
                          'Text-to-Speech engine offline. If a language sounds '
                          'missing, install its offline voice data in Android '
                          'Settings → Accessibility / System → Text-to-speech. '
                          'Indic Tiny packs run directly inside ARIA without '
                          'system TTS.',
                      tone: HelpTileTone.info,
                      expandable: true,
                    ),
                    const SizedBox(height: AriaSpacing.md),

                    ...TtsVoiceCatalog.allVoices.map((voice) {
                      final isSelected = voice.id == _selectedVoiceId;
                      final pack = packState.packs[voice.id];
                      final isReady =
                          voice.providerType == TtsProviderType.androidNative ||
                          (pack?.isInstalled ?? false);
                      final previewKey = '${voice.id}_default';
                      final isThisLoading =
                          packState.previewingKey == previewKey &&
                          packState.isPreviewLoading;
                      final isThisPlaying =
                          packState.previewingKey == previewKey &&
                          packState.isPreviewPlaying;
                      final isThisPreviewing = isThisLoading || isThisPlaying;

                      return Padding(
                        padding: const EdgeInsets.only(bottom: AriaSpacing.sm),
                        child: Semantics(
                          selected: isSelected,
                          child: AriaTactileScale(
                            pressedScale: 0.985,
                            child: AnimatedContainer(
                              duration: AriaMotion.duration(
                                context,
                                AriaMotion.fast,
                              ),
                              curve: AriaMotion.curve(
                                context,
                                AriaMotion.standardCurve,
                              ),
                              decoration: BoxDecoration(
                                color: isSelected
                                    ? colors.primaryContainer.withValues(
                                        alpha: isDark ? 0.42 : 0.55,
                                      )
                                    : colors.surfaceContainerLow,
                                borderRadius: BorderRadius.circular(
                                  AriaRadius.md,
                                ),
                                border: Border.all(
                                  color: isSelected
                                      ? colors.primary
                                      : tokens.luminousBorder,
                                  width: 1,
                                ),
                              ),
                              child: Material(
                                color: Colors.transparent,
                                borderRadius: BorderRadius.circular(
                                  AriaRadius.md,
                                ),
                                clipBehavior: Clip.antiAlias,
                                child: ListTile(
                                  contentPadding: const EdgeInsets.symmetric(
                                    horizontal: AriaSpacing.md,
                                    vertical: AriaSpacing.xs,
                                  ),
                                  title: Text(
                                    voice.name,
                                    textHeightBehavior: AriaTypography
                                        .multilingualHeightBehavior,
                                    style: theme.textTheme.bodyMedium?.copyWith(
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                  subtitle: Text(
                                    '${voice.languageDisplayName} • '
                                    '${isReady ? 'Ready offline' : 'Download required (uses Android fallback)'}',
                                    textHeightBehavior: AriaTypography
                                        .multilingualHeightBehavior,
                                    style: theme.textTheme.bodySmall?.copyWith(
                                      color: colors.onSurfaceVariant,
                                    ),
                                  ),
                                  trailing: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Semantics(
                                        label: isThisPreviewing
                                            ? 'Stop ${voice.name} preview'
                                            : 'Preview ${voice.name}',
                                        button: true,
                                        child: AriaTactileScale(
                                          child: IconButton(
                                            constraints: const BoxConstraints(
                                              minWidth:
                                                  AriaSpacing.minTouchTarget,
                                              minHeight:
                                                  AriaSpacing.minTouchTarget,
                                            ),
                                            icon: isThisLoading
                                                ? SizedBox(
                                                    width: 18,
                                                    height: 18,
                                                    child:
                                                        CircularProgressIndicator(
                                                          strokeWidth: 2,
                                                          color: colors.primary,
                                                        ),
                                                  )
                                                : Icon(
                                                    isThisPlaying
                                                        ? Icons
                                                              .stop_circle_outlined
                                                        : Icons
                                                              .play_circle_outline,
                                                    color: isThisPlaying
                                                        ? colors.primary
                                                        : colors
                                                              .onSurfaceVariant,
                                                  ),
                                            tooltip: isThisPreviewing
                                                ? 'Stop Preview'
                                                : 'Preview Voice',
                                            onPressed: () {
                                              if (isThisPreviewing) {
                                                packCtrl.stopPreview();
                                              } else {
                                                packCtrl.previewVoice(
                                                  previewKey: previewKey,
                                                  voice: voice,
                                                  speed: _speed,
                                                );
                                              }
                                            },
                                          ),
                                        ),
                                      ),
                                      Icon(
                                        isSelected
                                            ? Icons.radio_button_checked
                                            : Icons.radio_button_off,
                                        color: isSelected
                                            ? colors.primary
                                            : colors.onSurfaceVariant,
                                      ),
                                    ],
                                  ),
                                  onTap: () {
                                    setState(() => _selectedVoiceId = voice.id);
                                    _saveSettings();
                                  },
                                ),
                              ),
                            ),
                          ),
                        ),
                      );
                    }),

                    const SizedBox(height: AriaSpacing.sm),

                    // Tamil & Hindi Speaker Pickers
                    AppCard(
                      variant: AppCardVariant.outlined,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          _SpeakerPreviewRow(
                            title: 'Tamil Speaker (Indic Tiny)',
                            selectedSpeaker: _tamilSpeaker,
                            previewingKey: packState.previewingKey,
                            isPreviewLoading: packState.isPreviewLoading,
                            isPreviewPlaying: packState.isPreviewPlaying,
                            keyPrefix: 'ta',
                            onSelect: (spk) {
                              setState(() => _tamilSpeaker = spk);
                              _saveSettings();
                            },
                            onPreview: (spk) => packCtrl.previewVoice(
                              previewKey: 'ta_$spk',
                              voice: TtsVoiceCatalog.indicTinyTamil,
                              speakerOverride: spk,
                              speed: _speed,
                            ),
                            onStopPreview: packCtrl.stopPreview,
                          ),
                          Divider(
                            height: AriaSpacing.xl,
                            color: tokens.subtleBorder,
                          ),
                          _SpeakerPreviewRow(
                            title: 'Hindi Speaker (Indic Tiny)',
                            selectedSpeaker: _hindiSpeaker,
                            previewingKey: packState.previewingKey,
                            isPreviewLoading: packState.isPreviewLoading,
                            isPreviewPlaying: packState.isPreviewPlaying,
                            keyPrefix: 'hi',
                            onSelect: (spk) {
                              setState(() => _hindiSpeaker = spk);
                              _saveSettings();
                            },
                            onPreview: (spk) => packCtrl.previewVoice(
                              previewKey: 'hi_$spk',
                              voice: TtsVoiceCatalog.indicTinyHindi,
                              speakerOverride: spk,
                              speed: _speed,
                            ),
                            onStopPreview: packCtrl.stopPreview,
                          ),
                        ],
                      ),
                    ),

                    if (packState.previewError != null) ...[
                      const SizedBox(height: AriaSpacing.sm),
                      Container(
                        padding: const EdgeInsets.all(AriaSpacing.md),
                        decoration: BoxDecoration(
                          color: tokens.error.container,
                          borderRadius: BorderRadius.circular(AriaRadius.md),
                          border: Border.all(
                            color: tokens.error.color.withValues(alpha: 0.35),
                            width: 1,
                          ),
                        ),
                        child: Text(
                          packState.previewError!,
                          textHeightBehavior:
                              AriaTypography.multilingualHeightBehavior,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: tokens.error.onContainer,
                          ),
                        ),
                      ),
                    ],
                    const SizedBox(height: AriaSpacing.lg),

                    // Speaking Speed & Emotional Tone
                    AppCard(
                      variant: AppCardVariant.outlined,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text(
                                'Speaking Speed',
                                style: theme.textTheme.titleSmall,
                              ),
                              AppStatusBadge(
                                label: '${_speed.toStringAsFixed(2)}x',
                                type: StatusType.info,
                                showDot: false,
                              ),
                            ],
                          ),
                          Slider(
                            value: _speed,
                            min: 0.75,
                            max: 1.35,
                            divisions: 6,
                            label: '${_speed.toStringAsFixed(2)}x',
                            onChanged: (val) {
                              setState(() => _speed = val);
                              _saveSettings();
                            },
                          ),
                          if (_isCompanion) ...[
                            const SizedBox(height: AriaSpacing.sm),
                            Text(
                              'Default Emotional Tone',
                              style: theme.textTheme.titleSmall,
                            ),
                            const SizedBox(height: AriaSpacing.sm),
                            Wrap(
                              spacing: AriaSpacing.sm,
                              runSpacing: AriaSpacing.xs,
                              children: VoiceEmotion.values.map((e) {
                                return AriaTactileScale(
                                  child: ChoiceChip(
                                    label: Text(_emotionLabel(e)),
                                    selected: e == _emotion,
                                    onSelected: (sel) {
                                      if (sel) {
                                        setState(() => _emotion = e);
                                        _saveSettings();
                                      }
                                    },
                                  ),
                                );
                              }).toList(),
                            ),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(height: AriaSpacing.xl),
                  ],

                  if (showPackControls) ...[
                    // Offline Speech Model Packs (STT & TTS)
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            'Offline Speech Model Packs (STT & TTS)',
                            textHeightBehavior:
                                AriaTypography.multilingualHeightBehavior,
                            style: theme.textTheme.titleSmall?.copyWith(
                              color: colors.primary,
                            ),
                          ),
                        ),
                        Text(
                          _formatBytes(totalInstalledBytes),
                          style: theme.textTheme.labelMedium?.copyWith(
                            color: colors.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: AriaSpacing.sm),
                    ...packState.packs.values.map((pack) {
                      return Padding(
                        padding: const EdgeInsets.only(bottom: AriaSpacing.md),
                        child: AppCard(
                          variant: AppCardVariant.outlined,
                          title: pack.name,
                          subtitle:
                              '${pack.kind == SpeechPackKind.stt ? 'Speech Recognition' : 'Voice Output'} • '
                              '${pack.languageDisplayName}',
                          trailing: AppStatusBadge(
                            label: pack.isBuiltInOffline
                                ? 'Built-in'
                                : pack.isVerifying
                                ? 'Verifying'
                                : pack.isInstalled
                                ? 'Installed'
                                : pack.isDownloading
                                ? '${(pack.progress * 100).round()}%'
                                : pack.errorMessage != null
                                ? 'Error'
                                : 'Not installed',
                            type: pack.isBuiltInOffline || pack.isInstalled
                                ? StatusType.success
                                : pack.isVerifying
                                ? StatusType.localAI
                                : pack.isDownloading
                                ? StatusType.info
                                : pack.errorMessage != null
                                ? StatusType.error
                                : StatusType.offline,
                            showDot: false,
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Download: ${_formatBytes(pack.downloadSizeBytes)}'
                                '${pack.installedSizeBytes > 0 ? ' • Installed: ${_formatBytes(pack.installedSizeBytes)}' : ''}'
                                ' • ${pack.license}',
                                textHeightBehavior:
                                    AriaTypography.multilingualHeightBehavior,
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: colors.onSurfaceVariant,
                                ),
                              ),
                              if (pack.integrityVerified != null) ...[
                                const SizedBox(height: AriaSpacing.xs),
                                Row(
                                  children: [
                                    Icon(
                                      pack.integrityVerified!
                                          ? Icons.verified_outlined
                                          : Icons.gpp_bad_outlined,
                                      size: 16,
                                      color: pack.integrityVerified!
                                          ? tokens.success.color
                                          : tokens.error.color,
                                    ),
                                    const SizedBox(width: AriaSpacing.xs),
                                    Text(
                                      pack.integrityVerified!
                                          ? 'Integrity verified'
                                          : 'Integrity check failed',
                                      style: theme.textTheme.labelSmall
                                          ?.copyWith(
                                            color: pack.integrityVerified!
                                                ? tokens.success.color
                                                : tokens.error.color,
                                          ),
                                    ),
                                  ],
                                ),
                              ],
                              if (pack.isDownloading) ...[
                                const SizedBox(height: AriaSpacing.sm),
                                ClipRRect(
                                  borderRadius: BorderRadius.circular(
                                    AriaRadius.pill,
                                  ),
                                  child: LinearProgressIndicator(
                                    value: pack.progress,
                                    minHeight: 7,
                                    color: colors.primary,
                                    backgroundColor:
                                        colors.surfaceContainerHighest,
                                  ),
                                ),
                                const SizedBox(height: AriaSpacing.xs),
                                Text(
                                  pack.statusMessage ?? 'Downloading...',
                                  style: theme.textTheme.labelSmall,
                                ),
                              ],
                              if (pack.errorMessage != null) ...[
                                const SizedBox(height: AriaSpacing.sm),
                                Container(
                                  width: double.infinity,
                                  padding: const EdgeInsets.all(AriaSpacing.sm),
                                  decoration: BoxDecoration(
                                    color: tokens.error.container,
                                    borderRadius: BorderRadius.circular(
                                      AriaRadius.sm,
                                    ),
                                    border: Border.all(
                                      color: tokens.error.color.withValues(
                                        alpha: 0.32,
                                      ),
                                    ),
                                  ),
                                  child: Text(
                                    pack.errorMessage!,
                                    textHeightBehavior: AriaTypography
                                        .multilingualHeightBehavior,
                                    style: theme.textTheme.bodySmall?.copyWith(
                                      color: tokens.error.onContainer,
                                    ),
                                  ),
                                ),
                              ],
                              if (!pack.isBuiltInOffline) ...[
                                const SizedBox(height: AriaSpacing.md),
                                Wrap(
                                  spacing: AriaSpacing.sm,
                                  runSpacing: AriaSpacing.xs,
                                  children: [
                                    if (!pack.isInstalled &&
                                        !pack.isDownloading)
                                      AppButton(
                                        label: pack.errorMessage != null
                                            ? 'Retry'
                                            : 'Download',
                                        icon: Icons.cloud_download_outlined,
                                        variant: AppButtonVariant.tonal,
                                        compact: true,
                                        onPressed: () =>
                                            _confirmAndDownload(pack),
                                      ),
                                    if (pack.isDownloading)
                                      AppButton(
                                        label: 'Cancel',
                                        variant: AppButtonVariant.outlined,
                                        compact: true,
                                        onPressed: () =>
                                            packCtrl.cancelDownload(pack.id),
                                      ),
                                    if (pack.isInstalled && !pack.isDownloading)
                                      AppButton(
                                        label: pack.isVerifying
                                            ? 'Verifying...'
                                            : 'Verify',
                                        icon: Icons.verified_user_outlined,
                                        variant: AppButtonVariant.outlined,
                                        compact: true,
                                        isLoading: pack.isVerifying,
                                        onPressed: pack.isVerifying
                                            ? null
                                            : () =>
                                                  packCtrl.verifyPack(pack.id),
                                      ),
                                    if (pack.isInstalled && !pack.isDownloading)
                                      AppButton(
                                        label: 'Remove',
                                        variant: AppButtonVariant.ghost,
                                        compact: true,
                                        onPressed: () =>
                                            _confirmAndDeletePack(pack),
                                      ),
                                  ],
                                ),
                              ],
                            ],
                          ),
                        ),
                      );
                    }),
                  ],
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

class _VoiceHardwareTestCard extends StatelessWidget {
  final TtsVoiceInfo selectedVoice;
  final double speed;
  final VoicePackManagerState packState;
  final VoiceState voiceState;
  final VoidCallback onTestVoice;
  final VoidCallback onToggleMicTest;
  final VoidCallback? onPlayLastRecording;
  final VoidCallback onTestSpeaker;

  const _VoiceHardwareTestCard({
    required this.selectedVoice,
    required this.speed,
    required this.packState,
    required this.voiceState,
    required this.onTestVoice,
    required this.onToggleMicTest,
    required this.onPlayLastRecording,
    required this.onTestSpeaker,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final tokens = context.ariaTokens;
    final previewKey = 'test_${selectedVoice.id}';
    final isTestingVoice =
        packState.previewingKey == previewKey &&
        (packState.isPreviewLoading || packState.isPreviewPlaying);

    return AppCard(
      variant: AppCardVariant.hero,
      title: 'Test Voice & Microphone',
      subtitle: 'Verify offline speech output and microphone capture',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (voiceState.isRecording) ...[
            Row(
              children: [
                AppVoiceActivityIndicator(
                  phase: VoiceActivityPhase.listening,
                  amplitude: voiceState.recordingAmplitude.clamp(0.05, 1.0),
                  label: 'Mic active',
                ),
                const SizedBox(width: AriaSpacing.md),
                Expanded(
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(AriaRadius.pill),
                    child: LinearProgressIndicator(
                      value: voiceState.recordingAmplitude.clamp(0.05, 1.0),
                      minHeight: 6,
                      color: colors.primary,
                      backgroundColor: colors.surfaceContainerHighest,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: AriaSpacing.md),
          ] else if (isTestingVoice) ...[
            AppVoiceActivityIndicator(
              phase: VoiceActivityPhase.speaking,
              label: packState.isPreviewLoading
                  ? 'Synthesizing sample...'
                  : 'Playing ${selectedVoice.name}...',
            ),
            const SizedBox(height: AriaSpacing.md),
          ],
          if (voiceState.errorMessage != null) ...[
            Text(
              voiceState.errorMessage!,
              textHeightBehavior: AriaTypography.multilingualHeightBehavior,
              style: theme.textTheme.bodySmall?.copyWith(
                color: tokens.error.color,
              ),
            ),
            const SizedBox(height: AriaSpacing.sm),
          ],
          Wrap(
            spacing: AriaSpacing.sm,
            runSpacing: AriaSpacing.sm,
            children: [
              AppButton(
                label: isTestingVoice ? 'Stop Voice' : 'Test Voice',
                icon: isTestingVoice
                    ? Icons.stop_rounded
                    : Icons.play_arrow_rounded,
                variant: AppButtonVariant.primary,
                compact: true,
                onPressed: onTestVoice,
              ),
              AppButton(
                label: voiceState.isRecording ? 'Stop Mic Test' : 'Test Mic',
                icon: voiceState.isRecording
                    ? Icons.stop_circle_outlined
                    : Icons.mic_none_rounded,
                variant: voiceState.isRecording
                    ? AppButtonVariant.danger
                    : AppButtonVariant.outlined,
                compact: true,
                onPressed: onToggleMicTest,
              ),
              if (onPlayLastRecording != null)
                AppButton(
                  label: 'Replay Mic',
                  icon: Icons.hearing_rounded,
                  variant: AppButtonVariant.ghost,
                  compact: true,
                  onPressed: onPlayLastRecording,
                ),
              AppButton(
                label: 'Tone Test',
                icon: Icons.volume_up_outlined,
                variant: AppButtonVariant.ghost,
                compact: true,
                onPressed: onTestSpeaker,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _SpeakerPreviewRow extends StatelessWidget {
  final String title;
  final String selectedSpeaker;
  final String? previewingKey;
  final bool isPreviewLoading;
  final bool isPreviewPlaying;
  final String keyPrefix;
  final ValueChanged<String> onSelect;
  final ValueChanged<String> onPreview;
  final VoidCallback onStopPreview;

  const _SpeakerPreviewRow({
    required this.title,
    required this.selectedSpeaker,
    required this.previewingKey,
    required this.isPreviewLoading,
    required this.isPreviewPlaying,
    required this.keyPrefix,
    required this.onSelect,
    required this.onPreview,
    required this.onStopPreview,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          textHeightBehavior: AriaTypography.multilingualHeightBehavior,
          style: theme.textTheme.labelLarge?.copyWith(
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: AriaSpacing.xs),
        Wrap(
          spacing: AriaSpacing.sm,
          runSpacing: AriaSpacing.xs,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            for (final spk in const ['female', 'male'])
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  AriaTactileScale(
                    child: ChoiceChip(
                      label: Text(spk == 'female' ? 'Female' : 'Male'),
                      selected: selectedSpeaker == spk,
                      onSelected: (sel) {
                        if (sel) onSelect(spk);
                      },
                    ),
                  ),
                  Semantics(
                    label: 'Preview $keyPrefix $spk voice',
                    button: true,
                    child: AriaTactileScale(
                      child: IconButton(
                        constraints: const BoxConstraints(
                          minWidth: AriaSpacing.minTouchTarget,
                          minHeight: AriaSpacing.minTouchTarget,
                        ),
                        iconSize: 20,
                        tooltip:
                            ((isPreviewLoading || isPreviewPlaying) &&
                                previewingKey == '${keyPrefix}_$spk')
                            ? 'Stop Preview'
                            : 'Preview ${spk == 'female' ? 'Female' : 'Male'}',
                        icon:
                            (isPreviewLoading &&
                                previewingKey == '${keyPrefix}_$spk')
                            ? SizedBox(
                                width: 18,
                                height: 18,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: colors.primary,
                                ),
                              )
                            : Icon(
                                (isPreviewPlaying &&
                                        previewingKey == '${keyPrefix}_$spk')
                                    ? Icons.stop_circle_outlined
                                    : Icons.volume_up_outlined,
                                color:
                                    (isPreviewPlaying &&
                                        previewingKey == '${keyPrefix}_$spk')
                                    ? colors.primary
                                    : colors.onSurfaceVariant,
                              ),
                        onPressed: () {
                          if ((isPreviewLoading || isPreviewPlaying) &&
                              previewingKey == '${keyPrefix}_$spk') {
                            onStopPreview();
                          } else {
                            onPreview(spk);
                          }
                        },
                      ),
                    ),
                  ),
                ],
              ),
          ],
        ),
      ],
    );
  }
}
