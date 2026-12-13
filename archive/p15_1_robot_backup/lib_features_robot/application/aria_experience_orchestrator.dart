import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/ai/mode_chat_state.dart';
import '../../../core/search/domain/search_state.dart';
import '../../../core/voice/voice_state_manager.dart';
import '../../../core/voice/voice_state_models.dart';
import '../../ai_chat/presentation/controllers/ai_chat_controller.dart';
import '../../companion/presentation/controllers/companion_chat_controller.dart';
import '../../navigation_map/presentation/controllers/navigation_controller.dart';
import '../domain/companion_state.dart';
import '../domain/experience_orchestrator_state.dart';
import '../presentation/controllers/companion_controller.dart';

final ariaExperienceOrchestratorProvider =
    NotifierProvider<AriaExperienceOrchestrator, ExperienceState>(() {
  return AriaExperienceOrchestrator();
});

/// Single authoritative orchestrator coordinating Connection, AI Readiness,
/// Conversation, Emotion, Display, and Audio dimensions with monotonic
/// revisions so multiple controllers never issue contradictory BLE commands.
class AriaExperienceOrchestrator extends Notifier<ExperienceState> {
  String _lastSentActivity = '';
  int _rev = 0;

  @override
  ExperienceState build() {
    ref.listen<CompanionState>(companionControllerProvider, (_, _) => _reconcile());
    ref.listen<VoiceState>(companionVoiceProvider, (_, _) => _reconcile());
    ref.listen<VoiceState>(aiChatVoiceProvider, (_, _) => _reconcile());
    ref.listen<ModeChatState>(companionChatProvider, (_, _) => _reconcile());
    ref.listen<ModeChatState>(aiChatProvider, (_, _) => _reconcile());
    return const ExperienceState();
  }

  void _reconcile() {
    final comp = ref.read(companionControllerProvider);
    final compVoice = ref.read(companionVoiceProvider);
    final chatVoice = ref.read(aiChatVoiceProvider);
    final compChat = ref.read(companionChatProvider);
    final aiChat = ref.read(aiChatProvider);
    final nav = ref.read(navigationControllerProvider);

    final connStage = _resolveConnectionStage(comp);
    final convStage = _resolveConversationStage(compVoice, chatVoice, compChat, aiChat);
    final audioStage = _resolveAudioStage(comp, compVoice, chatVoice);
    final displayStage = _resolveDisplayStage(comp, convStage, nav.isNavigating);

    final activity = _mapConversationToRobotActivity(convStage);
    if (comp.isConnected && activity != _lastSentActivity) {
      _lastSentActivity = activity;
      ref.read(companionControllerProvider.notifier).setActivity(activity);
    } else if (!comp.isConnected) {
      _lastSentActivity = '';
    }

    state = state.copyWith(
      revision: ++_rev,
      connection: connStage,
      conversation: convStage,
      audio: audioStage,
      display: displayStage,
      emotion: state.emotion.copyWith(currentEmotion: comp.currentExpression),
    );
  }

  ExperienceConnectionStage _resolveConnectionStage(CompanionState c) {
    switch (c.connectionState) {
      case CompanionConnectionState.scanning:
        return ExperienceConnectionStage.scanning;
      case CompanionConnectionState.connecting:
        return ExperienceConnectionStage.connecting;
      case CompanionConnectionState.reconnecting:
        return ExperienceConnectionStage.reconnecting;
      case CompanionConnectionState.error:
        return ExperienceConnectionStage.failed;
      case CompanionConnectionState.disconnected:
        return ExperienceConnectionStage.disconnected;
      case CompanionConnectionState.connected:
        if (!c.voiceLink.enabled) {
          return ExperienceConnectionStage.bleReady;
        }
        if (c.voiceLink.audioAuthenticated && c.voiceLink.audioWifiConnected) {
          return ExperienceConnectionStage.audioReady;
        }
        if (c.voiceLink.audioWifiConnected) {
          return ExperienceConnectionStage.authenticating;
        }
        if (c.voiceLink.netState == 1) {
          return ExperienceConnectionStage.audioConnecting;
        }
        if (c.voiceLink.netState == 4 || c.voiceLink.audioWifiError != null) {
          return ExperienceConnectionStage.degraded;
        }
        return ExperienceConnectionStage.bleReady;
    }
  }

  ExperienceConversationStage _resolveConversationStage(
    VoiceState compVoice,
    VoiceState chatVoice,
    ModeChatState compChat,
    ModeChatState aiChat,
  ) {
    if (compVoice.isRecording || chatVoice.isRecording) {
      return (compVoice.recordingAmplitude > 0.08 || chatVoice.recordingAmplitude > 0.08)
          ? ExperienceConversationStage.speechDetected
          : ExperienceConversationStage.listening;
    }
    if (compVoice.isTranscribing || chatVoice.isTranscribing) {
      return ExperienceConversationStage.recognizing;
    }
    if (compVoice.isSpeaking || chatVoice.isSpeaking) {
      return ExperienceConversationStage.speaking;
    }
    if (compVoice.isTtsSpeaking || chatVoice.isTtsSpeaking) {
      return ExperienceConversationStage.synthesizing;
    }
    if (compChat.searchState != SearchExecutionState.idle ||
        aiChat.searchState != SearchExecutionState.idle) {
      return ExperienceConversationStage.searching;
    }
    if (compChat.isGenerating || aiChat.isGenerating) {
      return ExperienceConversationStage.thinking;
    }
    return ExperienceConversationStage.idle;
  }

  ExperienceAudioStage _resolveAudioStage(
    CompanionState comp,
    VoiceState compVoice,
    VoiceState chatVoice,
  ) {
    if (comp.voiceLink.micMuted && comp.voiceLink.spkMuted) {
      return ExperienceAudioStage.muted;
    }
    if (compVoice.isRecording || chatVoice.isRecording) {
      return ExperienceAudioStage.recording;
    }
    if (compVoice.isSpeaking || chatVoice.isSpeaking) {
      return ExperienceAudioStage.playing;
    }
    if (compVoice.isTtsSpeaking || chatVoice.isTtsSpeaking) {
      return ExperienceAudioStage.prebuffering;
    }
    return ExperienceAudioStage.inactive;
  }

  ExperienceDisplayStage _resolveDisplayStage(
    CompanionState comp,
    ExperienceConversationStage conv,
    bool navActive,
  ) {
    if (navActive || comp.displayMode == CompanionDisplayMode.navigation) {
      return ExperienceDisplayStage.navigation;
    }
    if (comp.displayMode == CompanionDisplayMode.clock) {
      return ExperienceDisplayStage.clock;
    }
    if (comp.displayMode == CompanionDisplayMode.battery) {
      return ExperienceDisplayStage.charging;
    }
    if (conv != ExperienceConversationStage.idle &&
        comp.displayMode == CompanionDisplayMode.auto) {
      return ExperienceDisplayStage.face;
    }
    if (comp.media.isPlaying ||
        comp.displayMode == CompanionDisplayMode.musicDashboard ||
        comp.displayMode == CompanionDisplayMode.musicCompanion) {
      return ExperienceDisplayStage.music;
    }
    return ExperienceDisplayStage.face;
  }

  String _mapConversationToRobotActivity(ExperienceConversationStage stage) {
    return switch (stage) {
      ExperienceConversationStage.activatingMicrophone ||
      ExperienceConversationStage.listening => 'listening',
      ExperienceConversationStage.speechDetected => 'attentive_listening',
      ExperienceConversationStage.recognizing ||
      ExperienceConversationStage.synthesizing ||
      ExperienceConversationStage.buffering => 'processing',
      ExperienceConversationStage.thinking => 'thinking',
      ExperienceConversationStage.searching => 'searching',
      ExperienceConversationStage.speaking => 'talking',
      ExperienceConversationStage.cancelled => 'interrupted',
      ExperienceConversationStage.idle ||
      ExperienceConversationStage.completed ||
      ExperienceConversationStage.failed => 'idle',
    };
  }

  void recordLatencyTrace(ExperienceLatencyTrace trace) {
    state = state.copyWith(revision: ++_rev, lastTrace: trace);
  }

  /// Coordinated cancellation across robot audio, TTS, and expression state.
  Future<void> cancelAllActiveWork() async {
    await ref.read(companionVoiceProvider.notifier).cancelVoiceRecording();
    await ref.read(companionVoiceProvider.notifier).stopSpeaking();
    await ref.read(aiChatVoiceProvider.notifier).cancelVoiceRecording();
    await ref.read(aiChatVoiceProvider.notifier).stopSpeaking();

    _lastSentActivity = 'interrupted';
    final compCtrl = ref.read(companionControllerProvider.notifier);
    if (ref.read(companionControllerProvider).isConnected) {
      await compCtrl.cancelRobotAudio();
      await compCtrl.setActivity('interrupted');
    }
    state = state.copyWith(
      revision: ++_rev,
      conversation: ExperienceConversationStage.cancelled,
      audio: ExperienceAudioStage.stopped,
    );
  }
}
