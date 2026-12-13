import 'dart:async';
import 'dart:io';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../core/ai/mode_chat_state.dart';
import '../../../../shared/models/chat_message.dart';
import '../../../../core/voice/audio_permission_service.dart';
import '../../../../core/voice/audio_playback_service.dart';
import '../../../../core/voice/audio_recording_service.dart';
import '../../../../core/voice/stt_service.dart';
import '../../../../core/voice/tts_service.dart';
import '../../../../core/voice/voice_state_manager.dart';
import '../../../../core/voice/voice_state_models.dart';
import '../../../companion/presentation/controllers/companion_chat_controller.dart';
import '../../application/voice_link_audio_router.dart';
import '../../domain/aria_link_state.dart';
import '../../domain/companion_state.dart';
import 'companion_controller.dart';

final ariaLinkControllerProvider =
    NotifierProvider<AriaLinkController, AriaLinkState>(() {
  return AriaLinkController();
});

class AriaLinkController extends Notifier<AriaLinkState> {
  static const int _maxWaveformBars = 36;
  static const int _minValidRecordingMs = 200;

  AudioRoutePreference? _sessionMicSnapshot;
  AudioRoutePreference? _sessionSpeakerSnapshot;
  Stopwatch? _totalWatch;
  Stopwatch? _stageWatch;
  bool _cancelled = false;
  Timer? _maxDurationTimer;
  StreamSubscription<AudioProgressEvent>? _phoneRecSub;

  @override
  AriaLinkState build() {
    ref.onDispose(() {
      _maxDurationTimer?.cancel();
      _phoneRecSub?.cancel();
    });

    final comp = ref.read(companionControllerProvider);
    final initialMic = comp.voiceLink.micSource == AudioRoutePreference.phone
        ? AudioRoutePreference.phone
        : AudioRoutePreference.robot;
    final initialSpk = comp.voiceLink.speakerSource == AudioRoutePreference.phone
        ? AudioRoutePreference.phone
        : AudioRoutePreference.robot;

    // React to Bluetooth or Wi-Fi loss during active recording/playback
    ref.listen<CompanionState>(companionControllerProvider, (prev, next) {
      if (state.isRecording && _sessionMicSnapshot == AudioRoutePreference.robot) {
        if (!next.isConnected || !next.voiceLink.audioWifiConnected) {
          unawaited(_abortOnConnectionLoss('Robot connection lost during recording.'));
        }
      }
      if (state.isSpeaking && _sessionSpeakerSnapshot == AudioRoutePreference.robot) {
        if (!next.isConnected || !next.voiceLink.audioWifiConnected) {
          unawaited(_abortOnConnectionLoss('Robot connection lost during playback.'));
        }
      }
    });

    return AriaLinkState(
      micSource: initialMic,
      speakerSource: initialSpk,
    );
  }

  CompanionController get _companionCtrl =>
      ref.read(companionControllerProvider.notifier);

  VoiceLinkAudioRouter get _router => ref.read(voiceLinkAudioRouterProvider);

  // --- Connection Controls ---

  Future<void> connectRobot() async {
    state = state.copyWith(clearError: true);
    final granted = await _companionCtrl.requestBluetoothPermissions();
    if (!granted) {
      state = state.copyWith(
        errorMessage: 'Bluetooth permission is required to connect to ARIA-Orbit.',
      );
      return;
    }
    final comp = ref.read(companionControllerProvider);
    if (comp.lastDeviceAddress != null && comp.lastDeviceAddress!.isNotEmpty) {
      await _companionCtrl.connect(
        comp.lastDeviceAddress!,
        name: comp.lastDeviceName ?? 'ARIA-Orbit',
      );
      return;
    }
    await _companionCtrl.startScan();
  }

  Future<void> setWifiMethod(AriaLinkWifiMethod method) async {
    state = state.copyWith(wifiMethod: method, clearError: true);
    await _companionCtrl.setWifiConnectionMethod(method.wire);
  }

  Future<bool> connectWifi({String? ssid, String? password}) async {
    state = state.copyWith(clearError: true);
    final comp = ref.read(companionControllerProvider);
    if (!comp.isConnected) {
      state = state.copyWith(
        errorMessage: 'Connect Bluetooth to ARIA-Orbit first.',
      );
      return false;
    }
    switch (state.wifiMethod) {
      case AriaLinkWifiMethod.robotDirect:
        if (comp.voiceLink.phoneHotspotActive) {
          state = state.copyWith(
            errorMessage:
                'Phone hotspot is enabled. Disable your hotspot manually to use Robot Direct Wi-Fi, or switch to Phone Hotspot mode.',
          );
          return false;
        }
        return _companionCtrl.connectRobotDirectWifi();
      case AriaLinkWifiMethod.phoneHotspot:
      case AriaLinkWifiMethod.sameWifi:
        final cleanSsid = (ssid ?? '').trim();
        if (cleanSsid.isEmpty) {
          state = state.copyWith(
            errorMessage: 'Enter a valid 2.4 GHz Wi-Fi / Hotspot SSID.',
          );
          return false;
        }
        if (comp.voiceLink.netState == 2 &&
            comp.voiceLink.robotIp.isNotEmpty &&
            comp.voiceLink.robotIp != '0.0.0.0' &&
            comp.voiceLink.wifiSsid == cleanSsid &&
            !comp.voiceLink.audioWifiConnected) {
          return _companionCtrl.connectAudioWifi(
            ip: comp.voiceLink.robotIp,
            port: comp.voiceLink.audioPort,
          );
        }
        return _companionCtrl.configureRobotWifi(cleanSsid, password ?? '');
    }
  }

  Future<void> disconnectWifi() async {
    await _companionCtrl.disconnectRobotDirectWifi();
  }

  // --- Explicit Source Selection (Locked During Active Session) ---

  Future<void> setMicSource(AudioRoutePreference source) async {
    if (state.isBusy || source == AudioRoutePreference.auto) return;
    state = state.copyWith(micSource: source, clearError: true);
    await _companionCtrl.setMicSource(source);
  }

  Future<void> setSpeakerSource(AudioRoutePreference source) async {
    if (state.isBusy || source == AudioRoutePreference.auto) return;
    state = state.copyWith(speakerSource: source, clearError: true);
    await _companionCtrl.setSpeakerSource(source);
  }

  // --- Manual Start / Stop / Cancel AI Conversation ---

  Future<bool> startListening() async {
    if (state.isBusy || state.isRecording || state.isSubmitting) {
      return false;
    }
    final compVoice = ref.read(companionVoiceProvider);
    if (compVoice.isRecording || compVoice.isTtsSpeaking) {
      state = state.copyWith(
        errorMessage: 'Another voice session is currently active. Stop it before starting ARIA Link.',
      );
      return false;
    }

    _cancelled = false;
    final comp = ref.read(companionControllerProvider);

    // Validate selected Microphone explicitly (no silent fallback)
    if (state.micSource == AudioRoutePreference.robot) {
      if (!comp.isConnected || !comp.voiceLink.audioWifiConnected) {
        state = state.copyWith(
          voiceStage: AriaLinkVoiceStage.failed,
          errorMessage:
              'Robot Microphone is selected, but VoiceLink audio is not ready. Connect Wi-Fi or switch to Phone Mic.',
        );
        return false;
      }
      if (comp.voiceLink.micMuted) {
        state = state.copyWith(
          voiceStage: AriaLinkVoiceStage.failed,
          errorMessage: 'Robot Microphone is muted. Unmute it first.',
        );
        return false;
      }
    } else {
      final permSvc = ref.read(audioPermissionServiceProvider);
      var perm = await permSvc.checkPermission();
      if (perm != AudioPermissionStatus.granted) {
        perm = await permSvc.requestPermission();
      }
      if (perm != AudioPermissionStatus.granted) {
        state = state.copyWith(
          voiceStage: AriaLinkVoiceStage.failed,
          errorMessage: 'Phone Microphone permission is required.',
        );
        return false;
      }
    }

    // Validate selected Speaker explicitly (no silent fallback)
    if (state.speakerSource == AudioRoutePreference.robot) {
      if (!comp.isConnected || !comp.voiceLink.audioWifiConnected) {
        state = state.copyWith(
          voiceStage: AriaLinkVoiceStage.failed,
          errorMessage:
              'Robot Speaker is selected, but VoiceLink audio is not ready. Connect Wi-Fi or switch to Phone Speaker.',
        );
        return false;
      }
      if (comp.voiceLink.spkMuted) {
        state = state.copyWith(
          voiceStage: AriaLinkVoiceStage.failed,
          errorMessage: 'Robot Speaker is muted. Unmute it first.',
        );
        return false;
      }
    }

    // Ensure preferences match explicit selection
    await _companionCtrl.setMicSource(state.micSource);
    await _companionCtrl.setSpeakerSource(state.speakerSource);

    final sessionId = DateTime.now().millisecondsSinceEpoch & 0x7FFFFFFF;
    _sessionMicSnapshot = state.micSource;
    _sessionSpeakerSnapshot = state.speakerSource;
    _totalWatch = Stopwatch()..start();
    _stageWatch = Stopwatch()..start();

    state = state.copyWith(
      voiceStage: AriaLinkVoiceStage.recording,
      activeSessionId: sessionId,
      isSubmitting: false,
      recordingDurationMs: 0,
      recordingAmplitude: 0.0,
      waveformSamples: const [],
      recognizedText: '',
      aiResponseText: '',
      clearError: true,
      latency: const AriaLinkLatencyMetrics(),
    );

    if (comp.isConnected && state.syncExpressionsEnabled) {
      unawaited(_companionCtrl.sendExpression('listening'));
    }

    bool started = false;
    if (_sessionMicSnapshot == AudioRoutePreference.robot) {
      _router.onRobotMicProgress = (durationMs, rms, _) {
        if (!state.isRecording || _cancelled) return;
        final amp = (rms * 3.5).clamp(0.0, 1.0);
        _appendWaveformSample(durationMs, amp);
      };
      started = await _router.startRobotMic();
    } else {
      try {
        final recSvc = ref.read(audioRecordingServiceProvider);
        _phoneRecSub?.cancel();
        _phoneRecSub = recSvc.progressStream.listen((ev) {
          if (!state.isRecording || _cancelled) return;
          _appendWaveformSample(ev.durationMs, ev.amplitude);
        });
        await recSvc.startRecording(maxDurationSeconds: 60);
        started = true;
      } catch (e) {
        started = false;
        state = state.copyWith(
          voiceStage: AriaLinkVoiceStage.failed,
          errorMessage: 'Failed to start Phone Microphone: $e',
        );
      }
    }

    if (!started) {
      _sessionMicSnapshot = null;
      _sessionSpeakerSnapshot = null;
      if (state.errorMessage == null) {
        state = state.copyWith(
          voiceStage: AriaLinkVoiceStage.failed,
          errorMessage: 'Failed to activate selected microphone.',
        );
      }
      return false;
    }

    final activationMs = _stageWatch?.elapsedMilliseconds ?? 0;
    state = state.copyWith(
      latency: state.latency.copyWith(micActivationMs: activationMs),
    );

    // Respect 65s firmware cap (60s safe app cap)
    _maxDurationTimer?.cancel();
    _maxDurationTimer = Timer(const Duration(seconds: 60), () {
      if (state.isRecording && !state.isSubmitting) {
        unawaited(stopAndSendToAi());
      }
    });

    return true;
  }

  void _appendWaveformSample(int durationMs, double amp) {
    final next = List<double>.from(state.waveformSamples)..add(amp);
    if (next.length > _maxWaveformBars) {
      next.removeAt(0);
    }
    state = state.copyWith(
      recordingDurationMs: durationMs,
      recordingAmplitude: amp,
      waveformSamples: next,
    );
  }

  Future<void> stopAndSendToAi() async {
    if (!state.isRecording || state.isSubmitting) return;
    _maxDurationTimer?.cancel();
    _maxDurationTimer = null;

    final micSource = _sessionMicSnapshot ?? state.micSource;
    final spkSource = _sessionSpeakerSnapshot ?? state.speakerSource;
    final finalizeWatch = Stopwatch()..start();

    state = state.copyWith(
      isSubmitting: true,
      voiceStage: AriaLinkVoiceStage.audioReceived,
      clearError: true,
    );

    AudioRecordingResult? recording;
    try {
      if (micSource == AudioRoutePreference.robot) {
        recording = await _router.stopRobotMic();
      } else {
        _phoneRecSub?.cancel();
        _phoneRecSub = null;
        recording = await ref.read(audioRecordingServiceProvider).stopRecording();
      }
    } catch (e) {
      state = state.copyWith(
        isSubmitting: false,
        voiceStage: AriaLinkVoiceStage.failed,
        errorMessage: 'Failed to finalize recording: $e',
      );
      return;
    }

    if (_cancelled) return;

    final finalMs = finalizeWatch.elapsedMilliseconds;
    final durationMs = recording?.durationMs ?? state.recordingDurationMs;
    if (recording == null ||
        recording.filePath.isEmpty ||
        durationMs < _minValidRecordingMs) {
      _deleteTempFile(recording?.filePath);
      state = state.copyWith(
        isSubmitting: false,
        voiceStage: AriaLinkVoiceStage.failed,
        errorMessage:
            'Recording was too short or empty. Hold Start Listening, speak clearly, then press Stop & Send to AI.',
        latency: state.latency.copyWith(audioFinalizationMs: finalMs),
      );
      _resetRobotExpression();
      return;
    }

    state = state.copyWith(
      lastRecordingPath: recording.filePath,
      lastRecordingDurationMs: durationMs,
      lastRecordingSourceLabel:
          micSource == AudioRoutePreference.robot ? 'Robot Mic' : 'Phone Mic',
      voiceStage: AriaLinkVoiceStage.recognizing,
      latency: state.latency.copyWith(audioFinalizationMs: finalMs),
    );
    _setRobotExpression('listening');

    // Step 1: Whisper STT on recorded file
    final sttWatch = Stopwatch()..start();
    final sttSvc = ref.read(sttServiceProvider);
    final voiceLang = ref.read(companionVoiceProvider).selectedLanguage;
    String transcript = '';
    try {
      final sttRes = await sttSvc.transcribeAudioFile(
        recording.filePath,
        language: voiceLang,
      );
      transcript = sttRes.text.trim();
    } catch (e) {
      state = state.copyWith(
        isSubmitting: false,
        voiceStage: AriaLinkVoiceStage.failed,
        errorMessage: 'Speech recognition failed: $e',
      );
      _resetRobotExpression();
      return;
    }

    if (_cancelled) return;
    final sttMs = sttWatch.elapsedMilliseconds;

    if (transcript.isEmpty) {
      state = state.copyWith(
        isSubmitting: false,
        voiceStage: AriaLinkVoiceStage.failed,
        errorMessage: 'No speech detected in the recording.',
        latency: state.latency.copyWith(sttMs: sttMs),
      );
      _resetRobotExpression();
      return;
    }

    // Step 2: Submit to existing Companion AI (Gemma + SearchMob + Chat History)
    state = state.copyWith(
      recognizedText: transcript,
      voiceStage: AriaLinkVoiceStage.thinking,
      latency: state.latency.copyWith(sttMs: sttMs),
    );
    _setRobotExpression('thinking');

    final gemmaWatch = Stopwatch()..start();
    final chatNotifier = ref.read(companionChatProvider.notifier);
    int? firstTokenMs;

    final sub = ref.listen<ModeChatState>(companionChatProvider, (prev, next) {
      if (firstTokenMs == null &&
          next.isGenerating &&
          next.messages.isNotEmpty &&
          next.messages.last.sender != ChatSender.user &&
          next.messages.last.text.isNotEmpty) {
        firstTokenMs = gemmaWatch.elapsedMilliseconds;
        state = state.copyWith(
          aiResponseText: next.messages.last.text,
          latency: state.latency.copyWith(gemmaFirstTokenMs: firstTokenMs),
        );
      } else if (next.messages.isNotEmpty &&
          next.messages.last.sender != ChatSender.user) {
        state = state.copyWith(aiResponseText: next.messages.last.text);
      }
    });

    try {
      await chatNotifier.sendMessage(transcript);
    } catch (e) {
      sub.close();
      state = state.copyWith(
        isSubmitting: false,
        voiceStage: AriaLinkVoiceStage.failed,
        errorMessage: 'Companion AI error: $e',
      );
      _resetRobotExpression();
      return;
    }
    sub.close();

    if (_cancelled) return;

    final chatState = ref.read(companionChatProvider);
    final responseText = (chatState.messages.isNotEmpty &&
            chatState.messages.last.sender != ChatSender.user)
        ? chatState.messages.last.text.trim()
        : state.aiResponseText.trim();

    if (responseText.isEmpty) {
      state = state.copyWith(
        isSubmitting: false,
        voiceStage: AriaLinkVoiceStage.failed,
        errorMessage: 'ARIA produced an empty response.',
      );
      _resetRobotExpression();
      return;
    }

    // Step 3: Synthesize & Play strictly through snapshotted speaker (NO silent fallback!)
    await _speakToSelectedOutput(responseText, spkSource);
  }

  Future<void> _speakToSelectedOutput(
    String text,
    AudioRoutePreference spkSource,
  ) async {
    final comp = ref.read(companionControllerProvider);
    if (spkSource == AudioRoutePreference.robot &&
        (!comp.isConnected || !comp.voiceLink.audioWifiConnected)) {
      state = state.copyWith(
        isSubmitting: false,
        voiceStage: AriaLinkVoiceStage.failed,
        errorMessage:
            'Robot Speaker is selected, but VoiceLink audio disconnected before playback.',
      );
      _resetRobotExpression();
      return;
    }

    final ttsWatch = Stopwatch()..start();
    state = state.copyWith(
      aiResponseText: text,
      voiceStage: spkSource == AudioRoutePreference.robot
          ? AriaLinkVoiceStage.buffering
          : AriaLinkVoiceStage.ttsGenerating,
    );

    final ttsSvc = ref.read(ttsServiceProvider);
    final voiceConfig = ref.read(companionVoiceProvider).ttsVoiceConfig;
    bool firstPcmRecorded = false;

    if (spkSource == AudioRoutePreference.robot) {
      _router.onRobotSpkAckStart = (_) {
        if (_cancelled) return;
        state = state.copyWith(
          voiceStage: AriaLinkVoiceStage.speaking,
          latency: state.latency.copyWith(
            firstPlaybackMs: _totalWatch?.elapsedMilliseconds,
          ),
        );
        _setRobotExpression('talking');
      };
      ttsSvc.setExternalOutputSink(
        (pcmBytes, sampleRate) async {
          if (!firstPcmRecorded) {
            firstPcmRecorded = true;
            state = state.copyWith(
              latency: state.latency.copyWith(
                ttsFirstPcmMs: ttsWatch.elapsedMilliseconds,
              ),
            );
          }
          return _router.sendRobotSpeakerPcm(pcmBytes, sampleRate);
        },
        _router.cancelRobotAudio,
      );
    } else {
      ttsSvc.setExternalOutputSink(null, null);
      state = state.copyWith(
        voiceStage: AriaLinkVoiceStage.speaking,
        latency: state.latency.copyWith(
          ttsFirstPcmMs: ttsWatch.elapsedMilliseconds,
          firstPlaybackMs: _totalWatch?.elapsedMilliseconds,
        ),
      );
      _setRobotExpression('talking');
    }

    try {
      await ttsSvc.speakText(
        text,
        modeName: 'aria_link',
        config: voiceConfig,
        onDone: () {
          if (_cancelled) return;
          final totalMs = _totalWatch?.elapsedMilliseconds;
          state = state.copyWith(
            isSubmitting: false,
            voiceStage: AriaLinkVoiceStage.completed,
            latency: state.latency.copyWith(totalResponseMs: totalMs),
          );
          _resetRobotExpression();
        },
      );
    } catch (e) {
      state = state.copyWith(
        isSubmitting: false,
        voiceStage: AriaLinkVoiceStage.failed,
        errorMessage: 'TTS playback failed: $e',
      );
      _resetRobotExpression();
    }
  }

  Future<void> cancelRecording() async {
    _cancelled = true;
    _maxDurationTimer?.cancel();
    _maxDurationTimer = null;
    _phoneRecSub?.cancel();
    _phoneRecSub = null;

    if (_sessionMicSnapshot == AudioRoutePreference.robot ||
        state.micSource == AudioRoutePreference.robot) {
      await _router.cancelRobotAudio();
    } else {
      await ref.read(audioRecordingServiceProvider).cancelRecording();
    }
    await ref.read(sttServiceProvider).cancelTranscription();
    _deleteTempFile(state.lastRecordingPath);

    _sessionMicSnapshot = null;
    _sessionSpeakerSnapshot = null;
    state = state.copyWith(
      voiceStage: AriaLinkVoiceStage.cancelled,
      isSubmitting: false,
      isTestRecording: false,
      recordingDurationMs: 0,
      recordingAmplitude: 0.0,
      waveformSamples: const [],
      clearLastRecording: true,
      clearError: true,
    );
    _resetRobotExpression();
  }

  Future<void> stopSpeaking() async {
    _cancelled = true;
    await ref.read(ttsServiceProvider).stop();
    await _router.cancelRobotAudio();
    await ref.read(audioPlaybackServiceProvider).stop();
    state = state.copyWith(
      isSubmitting: false,
      voiceStage: AriaLinkVoiceStage.ready,
    );
    _resetRobotExpression();
  }

  // --- Independent Hardware Test Lab ---

  Future<void> startPhoneMicTest() async {
    if (state.isBusy) return;
    final permSvc = ref.read(audioPermissionServiceProvider);
    var perm = await permSvc.checkPermission();
    if (perm != AudioPermissionStatus.granted) {
      perm = await permSvc.requestPermission();
    }
    if (perm != AudioPermissionStatus.granted) {
      state = state.copyWith(errorMessage: 'Microphone permission denied.');
      return;
    }
    final recSvc = ref.read(audioRecordingServiceProvider);
    _phoneRecSub?.cancel();
    _phoneRecSub = recSvc.progressStream.listen((ev) {
      _appendWaveformSample(ev.durationMs, ev.amplitude);
    });
    await recSvc.startRecording(maxDurationSeconds: 30);
    state = state.copyWith(
      isTestRecording: true,
      recordingDurationMs: 0,
      waveformSamples: const [],
      activeTestStatus: 'Recording Phone Mic...',
      clearError: true,
    );
  }

  Future<void> stopPhoneMicTest() async {
    if (!state.isTestRecording) return;
    _phoneRecSub?.cancel();
    _phoneRecSub = null;
    final res = await ref.read(audioRecordingServiceProvider).stopRecording();
    state = state.copyWith(
      isTestRecording: false,
      lastRecordingPath: res?.filePath,
      lastRecordingDurationMs: res?.durationMs ?? state.recordingDurationMs,
      lastRecordingSourceLabel: 'Phone Mic Test',
      activeTestStatus: res != null
          ? 'Phone Mic captured (${((res.durationMs) / 1000).toStringAsFixed(1)}s)'
          : 'Phone Mic test stopped',
    );
  }

  Future<void> startRobotMicTest() async {
    if (state.isBusy) return;
    final comp = ref.read(companionControllerProvider);
    if (!comp.isConnected || !comp.voiceLink.audioWifiConnected) {
      state = state.copyWith(
        errorMessage: 'Connect BLE and VoiceLink Wi-Fi before testing Robot Mic.',
      );
      return;
    }
    _router.onRobotMicProgress = (durationMs, rms, _) {
      _appendWaveformSample(durationMs, (rms * 3.5).clamp(0.0, 1.0));
    };
    final ok = await _router.startRobotMic();
    state = state.copyWith(
      isTestRecording: ok,
      recordingDurationMs: 0,
      waveformSamples: const [],
      activeTestStatus: ok ? 'Recording Robot INMP441 Mic...' : 'Robot Mic start failed',
    );
  }

  Future<void> stopRobotMicTest() async {
    if (!state.isTestRecording) return;
    final res = await _router.stopRobotMic();
    state = state.copyWith(
      isTestRecording: false,
      lastRecordingPath: res?.filePath,
      lastRecordingDurationMs: res?.durationMs ?? state.recordingDurationMs,
      lastRecordingSourceLabel: 'Robot Mic Test',
      activeTestStatus: res != null
          ? 'Robot Mic captured (${(res.durationMs / 1000).toStringAsFixed(1)}s, ${res.fileSizeBytes} B)'
          : 'Robot Mic stopped (no audio received)',
    );
  }

  Future<void> replayLastRecording({required AudioRoutePreference target}) async {
    final path = state.lastRecordingPath;
    if (path == null || path.isEmpty || !File(path).existsSync()) {
      state = state.copyWith(errorMessage: 'No recorded test audio to replay.');
      return;
    }
    if (target == AudioRoutePreference.phone) {
      state = state.copyWith(activeTestStatus: 'Replaying on Phone Speaker...');
      await ref.read(audioPlaybackServiceProvider).playFile(path);
    } else {
      final comp = ref.read(companionControllerProvider);
      if (!comp.isConnected || !comp.voiceLink.audioWifiConnected) {
        state = state.copyWith(errorMessage: 'Robot Speaker audio is not connected.');
        return;
      }
      state = state.copyWith(activeTestStatus: 'Streaming replay to Robot Speaker...');
      await ref.read(companionRepositoryProvider).sendRobotSpeakerWav(
            DateTime.now().millisecondsSinceEpoch & 0x7FFFFFFF,
            path,
          );
    }
  }

  void discardLastRecording() {
    _deleteTempFile(state.lastRecordingPath);
    state = state.copyWith(
      clearLastRecording: true,
      waveformSamples: const [],
      activeTestStatus: 'Test recording discarded',
    );
  }

  Future<void> transcribeLastRecordingOnly() async {
    final path = state.lastRecordingPath;
    if (path == null || path.isEmpty) {
      state = state.copyWith(errorMessage: 'Record audio first to test STT.');
      return;
    }
    final watch = Stopwatch()..start();
    state = state.copyWith(activeTestStatus: 'Running Whisper STT...');
    final lang = ref.read(companionVoiceProvider).selectedLanguage;
    final res = await ref.read(sttServiceProvider).transcribeAudioFile(path, language: lang);
    state = state.copyWith(
      recognizedText: res.text,
      latency: state.latency.copyWith(sttMs: watch.elapsedMilliseconds),
      activeTestStatus: 'STT complete in ${watch.elapsedMilliseconds} ms',
    );
  }

  Future<void> playSampleToSelectedSpeaker(String text) async {
    if (state.isBusy) return;
    _cancelled = false;
    _totalWatch = Stopwatch()..start();
    await _speakToSelectedOutput(text, state.speakerSource);
  }

  Future<void> sendTextToAiAndSpeak(String text) async {
    final clean = text.trim();
    if (clean.isEmpty || state.isBusy) return;
    _cancelled = false;
    _totalWatch = Stopwatch()..start();
    state = state.copyWith(
      isSubmitting: true,
      recognizedText: clean,
      voiceStage: AriaLinkVoiceStage.thinking,
      clearError: true,
    );
    _setRobotExpression('thinking');
    await ref.read(companionChatProvider.notifier).sendMessage(clean);
    final chatState = ref.read(companionChatProvider);
    final reply = (chatState.messages.isNotEmpty &&
            chatState.messages.last.sender != ChatSender.user)
        ? chatState.messages.last.text.trim()
        : '';
    if (reply.isEmpty) {
      state = state.copyWith(
        isSubmitting: false,
        voiceStage: AriaLinkVoiceStage.failed,
        errorMessage: 'AI returned an empty response.',
      );
      _resetRobotExpression();
      return;
    }
    await _speakToSelectedOutput(reply, state.speakerSource);
  }

  void setSyncExpressionsEnabled(bool enabled) {
    state = state.copyWith(syncExpressionsEnabled: enabled);
  }

  void setSyncActivityEnabled(bool enabled) {
    state = state.copyWith(syncActivityEnabled: enabled);
  }

  Future<void> syncAllNow() async {
    await _companionCtrl.refreshState();
    await _companionCtrl.requestVoiceLinkStatus();
    await _companionCtrl.requestDiagStats();
  }

  String buildDiagnosticsReport(CompanionState comp) {
    final vl = comp.voiceLink;
    final buf = StringBuffer()
      ..writeln('=== ARIA Link Diagnostics ===')
      ..writeln('BLE State: ${comp.connectionState.name}')
      ..writeln('BLE Authenticated: ${vl.bleAuthenticated}')
      ..writeln('Device: ${comp.connectedDeviceName ?? "None"} (${comp.connectedDeviceAddress ?? "-"})')
      ..writeln('Firmware Protocol: ${comp.mapTransport.firmwareProtocolVersion ?? "unknown"}')
      ..writeln('BLE MTU / Max Payload: ${comp.mapTransport.negotiatedMtu} / ${comp.mapTransport.maxAttPayload}')
      ..writeln('Wi-Fi Method: ${state.wifiMethod.label}')
      ..writeln('Wi-Fi NetState: ${vl.netStateLabel} (${vl.netState})')
      ..writeln('Direct Wi-Fi State: ${vl.directWifiState}')
      ..writeln('Phone Route: ${vl.directWifiRoute.isEmpty ? "Default/Unknown" : vl.directWifiRoute}')
      ..writeln('Phone Hotspot Active: ${vl.phoneHotspotActive}')
      ..writeln('Robot Endpoint: ${vl.robotIp}:${vl.audioPort}')
      ..writeln('Audio TCP Connected: ${vl.audioWifiConnected}')
      ..writeln('Audio Authenticated (VL02): ${vl.audioAuthenticated}')
      ..writeln('Mic Init / Pin Reserved: ${vl.micInitialized} / ${vl.micPinReserved}')
      ..writeln('Spk Init / Pin Reserved: ${vl.spkInitialized} / ${vl.spkPinReserved}')
      ..writeln('Audio Bytes Sent / Rx: ${vl.voiceBytesSent} / ${vl.voiceBytesReceived}')
      ..writeln('ESP32 Free Heap / Largest Block: ${vl.diagFreeHeap} / ${vl.diagLargestBlock} B')
      ..writeln('ESP32 Mic Samples / Overruns: ${vl.diagMicSamples} / ${vl.diagMicOverruns}')
      ..writeln('ESP32 Spk Samples / Underruns: ${vl.diagSpkSamples} / ${vl.diagSpkUnderruns}')
      ..writeln('ESP32 Dropped Pkts / Auth Fails: ${vl.diagDroppedPackets} / ${vl.diagAuthFailures}')
      ..writeln('Last Friendly Error: ${state.errorMessage ?? vl.audioWifiError ?? "None"}')
      ..writeln('Last Raw Error: ${vl.rawAudioWifiError ?? "None"}');
    return buf.toString();
  }

  Future<void> _abortOnConnectionLoss(String reason) async {
    _cancelled = true;
    _maxDurationTimer?.cancel();
    _phoneRecSub?.cancel();
    await ref.read(ttsServiceProvider).stop();
    await _router.cancelRobotAudio();
    state = state.copyWith(
      isSubmitting: false,
      isTestRecording: false,
      voiceStage: AriaLinkVoiceStage.failed,
      errorMessage: reason,
    );
  }

  void _setRobotExpression(String expr) {
    final comp = ref.read(companionControllerProvider);
    if (comp.isConnected && state.syncExpressionsEnabled) {
      unawaited(_companionCtrl.sendExpression(expr));
    }
  }

  void _resetRobotExpression() {
    final comp = ref.read(companionControllerProvider);
    if (comp.isConnected && state.syncExpressionsEnabled) {
      unawaited(_companionCtrl.sendExpression('neutral'));
    }
  }

  void _deleteTempFile(String? path) {
    if (path == null || path.isEmpty) return;
    try {
      final f = File(path);
      if (f.existsSync()) f.deleteSync();
    } catch (_) {}
  }
}
