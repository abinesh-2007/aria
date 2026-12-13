import '../search/data/search_mob_client.dart';
import '../search/domain/aria_search_provider.dart';
import '../search/domain/hybrid_search_intent_classifier.dart';
import '../search/domain/search_answer_guard.dart';
import '../search/domain/search_cancellation.dart';
import '../search/domain/search_diagnostics.dart';
import '../search/domain/search_intent.dart';
import '../search/domain/search_settings.dart';
import '../search/domain/structured_fact.dart';
import '../search/domain/structured_fact_extractor.dart';
import 'dart:async';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../features/ai_models/presentation/controllers/model_manager_controller.dart';
import '../../shared/models/chat_message.dart';
import '../logging/app_logger.dart';
import '../memory/memory_context_builder.dart';
import '../memory/memory_manager.dart';
import '../multimodal/document_context_retriever.dart';
import '../multimodal/document_processing_service.dart';
import '../multimodal/image_processor.dart';
import '../multimodal/media_models.dart';
import '../multimodal/video_processing_service.dart';
import '../search/domain/search_evidence_builder.dart';
import '../search/domain/search_intent_router.dart';
import '../search/domain/search_query_planner.dart';
import '../search/domain/search_relevance.dart';
import '../search/domain/search_result.dart';
import '../search/domain/search_state.dart';
import '../search/presentation/search_settings_controller.dart';
import '../services/gemma_engine.dart';
import 'ai_mode.dart';
import 'ai_prompt_manager.dart';
import 'context_budget_manager.dart';
import 'conversation_repository.dart';
import 'conversation_session.dart';
import 'conversational_emotion_detector.dart';
import 'expressive_speech_metadata.dart';
import 'language_style_detector.dart';
import 'native_session_tracker.dart';
import 'speech_formatter.dart';

/// Immutable UI and conversation state for a single independent [AiMode].
class ModeChatState {
  final AiMode mode;
  final String activeConversationId;
  final List<ConversationSession> conversations;
  final bool isGenerating;
  final bool isRestoring;
  final List<MediaAttachment> pendingAttachments;
  final bool isProcessingAttachment;
  final String? processingMessage;
  final String? attachmentError;
  final SearchExecutionState searchState;
  final List<SearchResult>? lastSearchSources;
  final String? lastSearchError;
  final String? lastFailedSearchQuery;

  const ModeChatState({
    required this.mode,
    required this.activeConversationId,
    required this.conversations,
    this.isGenerating = false,
    this.isRestoring = false,
    this.pendingAttachments = const [],
    this.isProcessingAttachment = false,
    this.processingMessage,
    this.attachmentError,
    this.searchState = SearchExecutionState.idle,
    this.lastSearchSources,
    this.lastSearchError,
    this.lastFailedSearchQuery,
  });

  ConversationSession? get activeConversation {
    for (final session in conversations) {
      if (session.id == activeConversationId) return session;
    }
    return conversations.isNotEmpty ? conversations.first : null;
  }

  List<ChatMessage> get messages => activeConversation?.messages ?? const [];

  ModeChatState copyWith({
    AiMode? mode,
    String? activeConversationId,
    List<ConversationSession>? conversations,
    bool? isGenerating,
    bool? isRestoring,
    List<MediaAttachment>? pendingAttachments,
    bool? isProcessingAttachment,
    String? processingMessage,
    bool clearProcessingMessage = false,
    String? attachmentError,
    bool clearAttachmentError = false,
    SearchExecutionState? searchState,
    List<SearchResult>? lastSearchSources,
    bool clearSearchSources = false,
    String? lastSearchError,
    bool clearSearchError = false,
    String? lastFailedSearchQuery,
    bool clearFailedSearchQuery = false,
  }) {
    return ModeChatState(
      mode: mode ?? this.mode,
      activeConversationId: activeConversationId ?? this.activeConversationId,
      conversations: conversations ?? this.conversations,
      isGenerating: isGenerating ?? this.isGenerating,
      isRestoring: isRestoring ?? this.isRestoring,
      pendingAttachments: pendingAttachments ?? this.pendingAttachments,
      isProcessingAttachment:
          isProcessingAttachment ?? this.isProcessingAttachment,
      processingMessage: clearProcessingMessage
          ? null
          : (processingMessage ?? this.processingMessage),
      attachmentError: clearAttachmentError
          ? null
          : (attachmentError ?? this.attachmentError),
      searchState: searchState ?? this.searchState,
      lastSearchSources: clearSearchSources
          ? null
          : (lastSearchSources ?? this.lastSearchSources),
      lastSearchError: clearSearchError
          ? null
          : (lastSearchError ?? this.lastSearchError),
      lastFailedSearchQuery: clearFailedSearchQuery
          ? null
          : (lastFailedSearchQuery ?? this.lastFailedSearchQuery),
    );
  }
}

/// Shared base notifier managing mode-isolated prompts, context truncation,
/// multimodal attachments, local persistence, and shared Gemma inference streaming.
abstract class BaseModeChatNotifier extends Notifier<ModeChatState> {
  SearchCancellation? _searchCancellation;
  StreamSubscription<String>? _streamSub;
  Timer? _uiThrottleTimer;
  Timer? _persistTimer;
  bool _persistDirty = false;
  Future<void>? _inFlightPersist;
  ModeConversationStoreData? _latestSnapshot;
  int _lastPersistWriteMs = 0;
  String? _primedNativeSessionKey;
  int _generationId = 0;
  final MemoryContextBuilder _memoryContextBuilder =
      const MemoryContextBuilder();
  bool _hasMutatedSinceBuild = false;

  AiMode get aiMode;
  ChatSender get botSender;
  String get defaultTitle;
  List<ChatMessage> buildInitialMessages();

  @override
  ModeChatState build() {
    final tracker = ref.read(nativeSessionTrackerProvider);
    final repo = ref.read(conversationRepositoryProvider);
    ref.onDispose(() {
      _searchCancellation?.cancel();
      _uiThrottleTimer?.cancel();
      _uiThrottleTimer = null;
      _persistTimer?.cancel();
      _persistTimer = null;
      final pendingSnapshot = _latestSnapshot;
      if (_persistDirty &&
          _inFlightPersist == null &&
          pendingSnapshot != null) {
        _persistDirty = false;
        unawaited(repo.saveModeData(aiMode, pendingSnapshot));
      }
      _streamSub?.cancel();
      _streamSub = null;
      _primedNativeSessionKey = null;
      tracker.reset();
    });

    _hasMutatedSinceBuild = false;
    final now = DateTime.now();
    final initialId = '${aiMode.id}_${now.microsecondsSinceEpoch}';
    final initialSession = ConversationSession(
      id: initialId,
      mode: aiMode,
      title: defaultTitle,
      messages: buildInitialMessages(),
      createdAt: now,
      updatedAt: now,
    );

    Future.microtask(_restorePersistedConversations);

    return ModeChatState(
      mode: aiMode,
      activeConversationId: initialId,
      conversations: [initialSession],
    );
  }

  Future<void> _restorePersistedConversations() async {
    final repo = ref.read(conversationRepositoryProvider);
    final saved = await repo.loadModeData(aiMode);
    if (saved == null || saved.conversations.isEmpty || _hasMutatedSinceBuild) {
      return;
    }

    final validActiveId =
        saved.conversations.any((c) => c.id == saved.activeConversationId)
        ? saved.activeConversationId
        : saved.conversations.first.id;

    state = state.copyWith(
      activeConversationId: validActiveId,
      conversations: saved.conversations,
    );
  }

  Future<void> _persist({bool immediate = false}) {
    _persistDirty = true;
    _latestSnapshot = ModeConversationStoreData(
      activeConversationId: state.activeConversationId,
      conversations: List.of(state.conversations),
    );
    if (!immediate) {
      if (_inFlightPersist != null) {
        return _inFlightPersist!;
      }
      _persistTimer ??= Timer(const Duration(milliseconds: 120), () {
        _persistTimer = null;
        unawaited(_drainPersistQueue());
      });
      return Future.value();
    }
    _persistTimer?.cancel();
    _persistTimer = null;
    return _drainPersistQueue();
  }

  /// Flushes any coalesced pending conversation writes immediately.
  Future<void> flushPendingPersist() {
    if (!_persistDirty) {
      return _inFlightPersist ?? Future.value();
    }
    return _persist(immediate: true);
  }

  /// Reconciles Dart's cached native-session state with the real native engine
  /// status when returning from background or OS memory-pressure events.
  Future<bool> syncRuntimeLifecycleOnResume() async {
    final runtime = ref.read(aiRuntimeServiceProvider);
    final status = await runtime.getStatus();
    final isLoaded = (status['isLoaded'] as bool?) ?? runtime.isModelLoaded;
    if (!isLoaded || !runtime.isModelLoaded) {
      _primedNativeSessionKey = null;
      ref.read(nativeSessionTrackerProvider).reset();
      return false;
    }
    return true;
  }

  Future<void> _drainPersistQueue() {
    if (!ref.mounted) {
      return Future.value();
    }
    if (_inFlightPersist != null) {
      return _inFlightPersist!;
    }
    final completer = Completer<void>();
    _inFlightPersist = completer.future;
    () async {
      final repo = ref.read(conversationRepositoryProvider);
      try {
        while (_persistDirty && ref.mounted) {
          _persistDirty = false;
          final sw = kDebugMode ? (Stopwatch()..start()) : null;
          final snapshot = ModeConversationStoreData(
            activeConversationId: state.activeConversationId,
            conversations: List.of(state.conversations),
          );
          await repo.saveModeData(aiMode, snapshot);
          if (sw != null) {
            sw.stop();
            _lastPersistWriteMs = sw.elapsedMilliseconds;
          }
        }
      } finally {
        _inFlightPersist = null;
        if (!completer.isCompleted) {
          completer.complete();
        }
        if (_persistDirty && ref.mounted) {
          unawaited(_drainPersistQueue());
        }
      }
    }();
    return completer.future;
  }

  /// Attach and process media (photo, gallery image, PDF/text document, or video).
  /// Enforces mode limits:
  /// - Companion Mode: Max 1 media item (replaces existing if present).
  /// - AI Chat Mode: Max 1 document/video or up to 3 images per turn.
  Future<bool> attachMedia(MediaInput input) async {
    final isPdf = input.type == MediaType.documentPdf;
    final isTextDoc = input.type == MediaType.documentText;
    final isDoc = isPdf || isTextDoc;
    final isVideo = input.type == MediaType.video;
    final processor = ref.read(imageProcessorProvider);
    final docService = ref.read(documentProcessingServiceProvider);
    final videoService = ref.read(videoProcessingServiceProvider);

    // Limit check
    if (aiMode == AiMode.companion && state.pendingAttachments.isNotEmpty) {
      // Companion Mode replaces previous pending media
      for (final prev in state.pendingAttachments) {
        await _disposeSingleAttachment(
          prev,
          processor,
          docService,
          videoService,
        );
      }
      state = state.copyWith(pendingAttachments: const []);
    } else if (aiMode == AiMode.aiChat) {
      if ((isDoc || isVideo) &&
          state.pendingAttachments.any(
            (a) =>
                a.type == MediaType.documentPdf ||
                a.type == MediaType.documentText ||
                a.type == MediaType.video,
          )) {
        // AI Chat replaces existing document/video if attaching a new one
        for (final prev in state.pendingAttachments.where(
          (a) =>
              a.type == MediaType.documentPdf ||
              a.type == MediaType.documentText ||
              a.type == MediaType.video,
        )) {
          await _disposeSingleAttachment(
            prev,
            processor,
            docService,
            videoService,
          );
        }
        state = state.copyWith(
          pendingAttachments: state.pendingAttachments
              .where(
                (a) =>
                    a.type != MediaType.documentPdf &&
                    a.type != MediaType.documentText &&
                    a.type != MediaType.video,
              )
              .toList(),
        );
      } else if (state.pendingAttachments.length >= 3) {
        state = state.copyWith(
          attachmentError:
              'Maximum of 3 attachments allowed per turn in AI Chat.',
        );
        return false;
      }
    }

    state = state.copyWith(
      isProcessingAttachment: true,
      processingMessage: isDoc
          ? 'Reading document...'
          : (isVideo ? 'Validating video...' : 'Preparing image...'),
      clearAttachmentError: true,
    );

    try {
      final MediaAttachment processed;
      if (isDoc) {
        processed = await docService.processDocument(
          input,
          onProgress: (p) {
            state = state.copyWith(processingMessage: p.message);
          },
        );
      } else if (isVideo) {
        processed = await videoService.processVideo(
          input,
          onProgress: (_, message) {
            state = state.copyWith(processingMessage: message);
          },
        );
      } else {
        processed = await processor.processImage(
          input,
          maxDimension: aiMode == AiMode.companion ? 768 : 1024,
        );
      }

      final runtime = ref.read(aiRuntimeServiceProvider);
      String? warning;
      if (!runtime.isModelLoaded) {
        warning =
            'Local Gemma 4 E2B model is not loaded. Please load the model in AI Model Manager before querying.';
      } else if ((isVideo || !isDoc) && !runtime.isVisionReady) {
        warning = isVideo
            ? 'Vision executor is not ready. Video keyframe analysis requires reloading Gemma 4 E2B.'
            : 'Vision executor is not ready. Text chat is active, but image analysis requires reloading the model.';
      } else if (isPdf && processed.isScannedPdf && !runtime.isVisionReady) {
        warning =
            'Document contains scanned pages, but Gemma vision executor is not ready. Text pages will still be analyzed.';
      }

      state = state.copyWith(
        pendingAttachments: [...state.pendingAttachments, processed],
        isProcessingAttachment: false,
        clearProcessingMessage: true,
        attachmentError: warning,
      );
      return true;
    } catch (e) {
      AppLogger.e(
        'Failed to process attachment: $e',
        tag: 'BaseModeChatNotifier',
      );
      final userError = e is DocumentProcessingException
          ? e.message
          : (e is VideoProcessingException
                ? e.userMessage
                : 'Failed to process attachment. Please check the file and try again.');
      state = state.copyWith(
        isProcessingAttachment: false,
        clearProcessingMessage: true,
        attachmentError: userError,
      );
      return false;
    }
  }

  Future<void> _disposeSingleAttachment(
    MediaAttachment attachment,
    ImageProcessor processor,
    DocumentProcessingService docService,
    VideoProcessingService videoService,
  ) async {
    if (attachment.type == MediaType.documentPdf ||
        attachment.type == MediaType.documentText) {
      await docService.disposeDocument(attachment);
    } else if (attachment.type == MediaType.video) {
      await videoService.disposeVideo(attachment);
    } else {
      await processor.disposeAttachment(attachment);
    }
  }

  /// Update page range selection on a pending PDF/text document attachment.
  void updateAttachmentPageRange(
    String attachmentId, {
    int? startPage,
    int? endPage,
    bool clearPageRange = false,
  }) {
    final updated = state.pendingAttachments.map((a) {
      if (a.id != attachmentId) return a;
      return a.copyWith(
        selectedStartPage: startPage,
        selectedEndPage: endPage,
        clearPageRange: clearPageRange,
      );
    }).toList();
    state = state.copyWith(pendingAttachments: updated);
  }

  /// Cancel in-progress attachment processing (e.g. video keyframe extraction).
  Future<void> cancelAttachmentProcessing() async {
    final videoService = ref.read(videoProcessingServiceProvider);
    await videoService.cancelProcessing();
    state = state.copyWith(
      isProcessingAttachment: false,
      clearProcessingMessage: true,
    );
  }

  /// Remove a pending attachment before sending.
  Future<void> removePendingAttachment(String attachmentId) async {
    final processor = ref.read(imageProcessorProvider);
    final docService = ref.read(documentProcessingServiceProvider);
    final videoService = ref.read(videoProcessingServiceProvider);
    MediaAttachment? target;
    final remaining = <MediaAttachment>[];

    for (final a in state.pendingAttachments) {
      if (a.id == attachmentId) {
        target = a;
      } else {
        remaining.add(a);
      }
    }

    if (target != null) {
      await _disposeSingleAttachment(
        target,
        processor,
        docService,
        videoService,
      );
    }

    state = state.copyWith(
      pendingAttachments: remaining,
      clearAttachmentError: true,
      clearProcessingMessage: true,
    );
  }

  /// Clear all pending attachments.
  Future<void> clearPendingAttachments() async {
    final processor = ref.read(imageProcessorProvider);
    final docService = ref.read(documentProcessingServiceProvider);
    final videoService = ref.read(videoProcessingServiceProvider);
    for (final a in state.pendingAttachments) {
      await _disposeSingleAttachment(a, processor, docService, videoService);
    }
    state = state.copyWith(
      pendingAttachments: const [],
      clearAttachmentError: true,
      clearProcessingMessage: true,
    );
  }

  Future<void> sendMessage(
    String text, {
    String? attachmentName,
    List<String>? explicitImagePaths,
    bool forceSearch = false,
  }) async {
    if (state.isGenerating) {
      return; // Prevent duplicate concurrent inference requests
    }

    final trimmed = text.trim();
    final hasPending = state.pendingAttachments.isNotEmpty;
    final hasExplicit =
        explicitImagePaths != null && explicitImagePaths.isNotEmpty;

    if (trimmed.isEmpty &&
        !hasPending &&
        !hasExplicit &&
        attachmentName == null) {
      return;
    }

    _hasMutatedSinceBuild = true;
    final generationId = ++_generationId;
    final now = DateTime.now();

    // Determine final attachment paths
    final activeAttachments = List<MediaAttachment>.from(
      state.pendingAttachments,
    );

    final explicitPaths = explicitImagePaths ?? const [];
    final imagePaths = <String>[...explicitPaths];

    // Gather images from image attachments, video keyframes, and scanned PDF pages
    for (final a in activeAttachments) {
      if (a.type == MediaType.image) {
        if (!imagePaths.contains(a.normalizedPath)) {
          imagePaths.add(a.normalizedPath);
        }
      } else if (a.type == MediaType.video && a.videoKeyframes != null) {
        for (final k in a.videoKeyframes!) {
          if (k.framePath.isNotEmpty && !imagePaths.contains(k.framePath)) {
            imagePaths.add(k.framePath);
          }
        }
      } else if (a.type == MediaType.documentPdf && a.documentPages != null) {
        for (final p in a.documentPages!) {
          if (p.scannedImagePath != null &&
              !imagePaths.contains(p.scannedImagePath!)) {
            imagePaths.add(p.scannedImagePath!);
          }
        }
      }
    }

    final docAttachments = activeAttachments
        .where(
          (a) =>
              a.type == MediaType.documentPdf ||
              a.type == MediaType.documentText,
        )
        .toList();
    final hasDoc = docAttachments.isNotEmpty;
    final primaryDoc = hasDoc ? docAttachments.first : null;

    final videoAttachments = activeAttachments
        .where((a) => a.type == MediaType.video)
        .toList();
    final hasVideo = videoAttachments.isNotEmpty;
    final primaryVideo = hasVideo ? videoAttachments.first : null;
    final videoService = ref.read(videoProcessingServiceProvider);

    void cleanupVideoTempFrames() {
      if (hasVideo) {
        for (final v in videoAttachments) {
          unawaited(videoService.disposeVideo(v));
        }
      }
    }

    void cleanupVideoSourceCopy() {
      if (hasVideo) {
        for (final v in videoAttachments) {
          unawaited(videoService.disposeSourceVideoCopy(v));
        }
      }
    }

    final defaultPromptText = hasVideo
        ? (aiMode == AiMode.companion
              ? 'Check out this video! What is happening in it?'
              : 'Summarize and describe what is happening in this video.')
        : (hasDoc
              ? (aiMode == AiMode.companion
                    ? 'What is this document about?'
                    : 'Summarize and analyze this document.')
              : (imagePaths.isNotEmpty
                    ? (aiMode == AiMode.companion
                          ? 'Check out this picture!'
                          : 'What is visible in this image?')
                    : 'Shared input: $attachmentName'));

    final userText = trimmed.isEmpty ? defaultPromptText : trimmed;

    final pipelineStopwatch = Stopwatch()..start();
    final searchMobStopwatch = Stopwatch();
    final readerStopwatch = Stopwatch();
    final gemmaStopwatch = Stopwatch();
    final ttftStopwatch = Stopwatch();
    int? gemmaTtftMs;
    int sourcePagesAttempted = 0;
    int sourcePagesEnriched = 0;
    int searchMobLatencyMs = 0;
    int sourcePageReaderLatencyMs = 0;

    final videoLabel = primaryVideo != null
        ? '${primaryVideo.fileName ?? 'Video'} (${DefaultVideoProcessingService.formatDuration(primaryVideo.duration ?? Duration.zero)})'
        : null;

    final userMsg = ChatMessage(
      id: '${aiMode.id}_u_${now.microsecondsSinceEpoch}',
      text: userText,
      sender: ChatSender.user,
      timestamp: now,
      attachmentName:
          attachmentName ??
          (hasVideo
              ? videoLabel
              : (hasDoc
                    ? (primaryDoc?.fileName ?? 'Document (PDF)')
                    : (imagePaths.isNotEmpty
                          ? '${imagePaths.length} image(s)'
                          : null))),
      attachmentPath:
          primaryVideo?.normalizedPath ??
          primaryDoc?.normalizedPath ??
          (imagePaths.isNotEmpty ? imagePaths.first : null),
      attachmentPaths: hasDoc ? [primaryDoc!.normalizedPath] : imagePaths,
      documentPageCount: primaryDoc?.pageCount,
    );

    final historyBeforeSend = List<ChatMessage>.from(state.messages);
    _appendMessageToActive(userMsg, candidateTitle: userText);

    final runtime = ref.read(aiRuntimeServiceProvider);

    // 1. Model Readiness Guard: Never clear pending attachments or discard question if model is unloaded
    if (!runtime.isModelLoaded) {
      final hasAnyAttachment = hasDoc || imagePaths.isNotEmpty || hasVideo;
      final notLoadedMsg = ChatMessage(
        id: '${aiMode.id}_err_${DateTime.now().microsecondsSinceEpoch}',
        text: hasAnyAttachment
            ? 'Local Gemma 4 E2B model is not loaded in memory. '
                  'Your attachment and question have been preserved. '
                  'Please open AI Model Manager to install and load the model weights, then tap send.'
            : 'Local Gemma 4 E2B model is not loaded in memory. '
                  'Please open AI Model Manager to install and load the model weights, then try again.',
        sender: botSender,
        timestamp: DateTime.now(),
      );
      _appendMessageToActive(notLoadedMsg);
      state = state.copyWith(
        attachmentError:
            'Local Gemma 4 E2B model is not loaded. Please open AI Model Manager to load the model before sending.',
        clearProcessingMessage: true,
      );
      await _persist();
      return;
    }

    final turnCancellation = SearchCancellation();
    _searchCancellation = turnCancellation;

    // Mark as generating early so cancellation can be handled safely at any point
    state = state.copyWith(
      isGenerating: true,
      searchState: SearchExecutionState.idle,
      clearSearchSources: true,
      pendingAttachments: const [],
      clearAttachmentError: true,
      clearProcessingMessage: true,
    );

    // Extract memory suggestions when enabled (never stores sensitive data or bypasses consent)
    unawaited(
      ref
          .read(memoryManagerProvider.notifier)
          .processUserMessage(
            userText,
            mode: aiMode,
            conversationId: state.activeConversationId,
          ),
    );

    if (imagePaths.isNotEmpty && !runtime.isVisionReady) {
      if (hasDoc && (primaryDoc?.extractedText?.isNotEmpty ?? false)) {
        // Document has usable text pages: clear scanned images and proceed with text-only extraction
        imagePaths.clear();
      } else {
        final reason = runtime.visionFailureReason?.isNotEmpty == true
            ? ' (${runtime.visionFailureReason})'
            : '';
        final visionMsg = ChatMessage(
          id: '${aiMode.id}_err_${DateTime.now().microsecondsSinceEpoch}',
          text:
              'Vision understanding is currently unavailable$reason. '
              'Text chat remains fully functional, but processing images or scanned documents requires the Gemma 4 E2B vision executor. '
              'Please reload the model in Model Manager.',
          sender: botSender,
          timestamp: DateTime.now(),
        );
        _appendMessageToActive(visionMsg);
        state = state.copyWith(
          isGenerating: false,
          clearProcessingMessage: true,
        );
        await _persist();
        return;
      }
    }

    // Verify image files are readable on disk before invoking native vision inference
    if (imagePaths.isNotEmpty && !hasVideo && !hasDoc) {
      final readablePaths = imagePaths
          .where((p) => p.isNotEmpty && File(p).existsSync())
          .toList();
      if (readablePaths.isEmpty) {
        final missingMsg = ChatMessage(
          id: '${aiMode.id}_err_${DateTime.now().microsecondsSinceEpoch}',
          text:
              'The shared image file is no longer accessible in temporary storage. '
              'Please attach the image again if you would like me to analyze it.',
          sender: botSender,
          timestamp: DateTime.now(),
        );
        _appendMessageToActive(missingMsg);
        state = state.copyWith(
          isGenerating: false,
          clearProcessingMessage: true,
        );
        await _persist();
        return;
      }
      imagePaths
        ..clear()
        ..addAll(readablePaths);
    }

    final contextStopwatch = kDebugMode ? (Stopwatch()..start()) : null;
    final promptConfig = ref.read(promptConfigurationProvider);
    final memoryState = ref.read(memoryManagerProvider);

    const languageDetector = LanguageStyleDetector();
    final detectedLanguageStyle = languageDetector.detectStyle(
      userText,
      recentTurns: historyBeforeSend,
    );
    final languageGuidance = languageDetector.getGuidance(
      style: detectedLanguageStyle,
      mode: aiMode,
      companionName: promptConfig.companionName,
      userName: promptConfig.userName,
    );

    const emotionDetector = ConversationalEmotionDetector();
    final detectedEmotion = emotionDetector.detectEmotion(
      userText,
      recentTurns: historyBeforeSend,
      mode: aiMode,
    );
    final detectedIntent = emotionDetector.detectIntent(
      userText,
      recentTurns: historyBeforeSend,
    );
    final resolvedTone = emotionDetector.resolveAdaptiveTone(
      emotion: detectedEmotion,
      mode: aiMode,
      presetPersonality: promptConfig.companionPersonality,
      intent: detectedIntent,
    );
    final conversationalGuidance = emotionDetector.buildGuidance(
      emotion: detectedEmotion,
      tone: resolvedTone,
      mode: aiMode,
      companionName: promptConfig.companionName,
      userQuery: userText,
      recentTurns: historyBeforeSend,
      presetPersonality: promptConfig.companionPersonality,
    );

    final builtContext = _memoryContextBuilder.buildPrompt(
      mode: aiMode,
      promptConfig: promptConfig,
      userQuery: userText,
      allMemories: memoryState.items,
      settings: memoryState.settings,
      detectedStyle: detectedLanguageStyle,
    );
    final baseSystemPrompt = builtContext.systemPrompt;

    // 2. Intelligent Page-Aware Chunk Retrieval (with follow-up document persistence)
    DocumentContext? effectiveDocContext;
    if (hasDoc && primaryDoc != null) {
      effectiveDocContext = DocumentContext(
        fileName: primaryDoc.fileName ?? 'document.pdf',
        fileSizeBytes: primaryDoc.fileSizeBytes,
        pageCount: primaryDoc.pageCount ?? 0,
        pages: primaryDoc.documentPages ?? const [],
        documentIndex: primaryDoc.documentIndex,
        selectedStartPage: primaryDoc.selectedStartPage,
        selectedEndPage: primaryDoc.selectedEndPage,
      );
      // Persist activeDocument on the current ConversationSession for follow-up questions
      final updatedConvs = state.conversations.map((c) {
        if (c.id != state.activeConversationId) return c;
        return c.copyWith(activeDocument: effectiveDocContext);
      }).toList();
      state = state.copyWith(conversations: updatedConvs);
    } else if (!hasVideo && imagePaths.isEmpty) {
      effectiveDocContext = state.activeConversation?.activeDocument;
    }

    final hasEffectiveDoc = effectiveDocContext != null;
    DocumentRetrievalResult? docRetrieval;
    String? stagedSummaryBlock;

    if (hasEffectiveDoc) {
      state = state.copyWith(processingMessage: 'Finding relevant pages...');

      const retriever = DocumentContextRetriever();
      if (retriever.isGlobalOverviewRequest(userText)) {
        final batches = retriever.buildStagedBatches(effectiveDocContext);
        if (batches.length > 1) {
          stagedSummaryBlock = await _runStagedDocumentAnalysis(
            runtime: runtime,
            document: effectiveDocContext,
            batches: batches,
            userQuery: userText,
            baseSystemPrompt: baseSystemPrompt,
            sessionKeyBase: '${aiMode.id}:${state.activeConversationId}',
          );
        }
      }

      if (!state.isGenerating) {
        cleanupVideoTempFrames();
        cleanupVideoSourceCopy();
        return;
      }

      if (stagedSummaryBlock == null) {
        docRetrieval = retriever.retrieveContext(
          document: effectiveDocContext,
          userQuery: userText,
        );

        // Fallback check: if no relevant content found at all in the document
        if (!docRetrieval.hasRelevantMatches &&
            docRetrieval.fallbackMessage != null) {
          state = state.copyWith(
            isGenerating: false,
            clearProcessingMessage: true,
          );
          final fallbackMsg = ChatMessage(
            id: '${aiMode.id}_b_${DateTime.now().microsecondsSinceEpoch}',
            text: docRetrieval.fallbackMessage!,
            sender: botSender,
            timestamp: DateTime.now(),
          );
          _appendMessageToActive(fallbackMsg);
          await _persist();
          return;
        }
      }
    }

    state = state.copyWith(processingMessage: 'Preparing context...');

    // 2a. Follow-up Video Persistence & Frame Verification
    MediaAttachment? effectiveVideo;
    if (hasVideo && primaryVideo != null) {
      effectiveVideo = primaryVideo;
      final previousVideo = state.activeConversation?.activeVideo;
      if (previousVideo != null && previousVideo.id != primaryVideo.id) {
        unawaited(videoService.disposeVideo(previousVideo));
      }
      final updatedConvs = state.conversations.map((c) {
        if (c.id != state.activeConversationId) return c;
        return c.copyWith(activeVideo: primaryVideo);
      }).toList();
      state = state.copyWith(conversations: updatedConvs);
    } else if (!hasDoc && imagePaths.isEmpty) {
      final savedVideo = state.activeConversation?.activeVideo;
      if (savedVideo != null && savedVideo.videoKeyframes != null) {
        final existingFrames = savedVideo.videoKeyframes!
            .where(
              (k) => k.framePath.isNotEmpty && File(k.framePath).existsSync(),
            )
            .map((k) => k.framePath)
            .toList();
        if (existingFrames.isNotEmpty) {
          effectiveVideo = savedVideo;
          imagePaths.addAll(existingFrames);
        }
      }
    }

    final hasEffectiveVideo = effectiveVideo != null;
    if (hasEffectiveVideo && imagePaths.isEmpty) {
      final missingFramesMsg = ChatMessage(
        id: '${aiMode.id}_err_${DateTime.now().microsecondsSinceEpoch}',
        text:
            'No readable video keyframes were found for analysis. Please re-attach the video file and try again.',
        sender: botSender,
        timestamp: DateTime.now(),
      );
      _appendMessageToActive(missingFramesMsg);
      state = state.copyWith(
        isGenerating: false,
        clearProcessingMessage: true,
        searchState: SearchExecutionState.idle,
        clearSearchSources: true,
      );
      await _persist();
      return;
    }

    if (hasEffectiveVideo && !runtime.isVisionReady) {
      final reason = runtime.visionFailureReason?.isNotEmpty == true
          ? ' (${runtime.visionFailureReason})'
          : '';
      final visionMsg = ChatMessage(
        id: '${aiMode.id}_err_${DateTime.now().microsecondsSinceEpoch}',
        text:
            'Vision understanding is currently unavailable$reason. '
            'Video keyframe analysis requires the Gemma 4 E2B vision executor. '
            'Please reload the model in Model Manager.',
        sender: botSender,
        timestamp: DateTime.now(),
      );
      _appendMessageToActive(visionMsg);
      state = state.copyWith(
        isGenerating: false,
        clearProcessingMessage: true,
        searchState: SearchExecutionState.idle,
        clearSearchSources: true,
      );
      await _persist();
      return;
    }

    // 3. Mode-Specific Guidance (Document, Video, or Image)
    String modeGuidance = '';
    if (hasEffectiveVideo) {
      final videoContext = videoService.buildVideoPromptContext(
        video: effectiveVideo,
        mode: aiMode,
      );
      final modeTone = aiMode == AiMode.companion
          ? 'Respond naturally and warmly as a friendly companion, keeping your configured language/personality style. Discuss the video conversationally without unnecessarily long descriptions. Only describe what is visible in the sampled frames.'
          : 'Provide a detailed, objective video analysis. Explain visible activities, objects, and environmental details, and answer the user question accurately using the frame timestamps. Distinguish between observed keyframes and events that cannot be verified between sampled frames.';
      modeGuidance = '$videoContext\n\n$modeTone';
    } else if (hasEffectiveDoc) {
      final baseDocGuidance = aiMode == AiMode.companion
          ? 'The user shared this document with you. Talk warmly and conversationally about what is in it. Use simple, friendly language and cite page numbers (e.g. [Page X]) when referencing specific details. If what the user asks is not in the document, let them know gently.'
          : 'You are analyzing an attached document. Carefully answer the user query based on the document content below. Always cite the relevant page numbers (e.g. [Page X]) for your factual claims. If the information requested is not present in the document, state that the information is not mentioned in the document rather than speculating.';
      modeGuidance = stagedSummaryBlock != null
          ? '$stagedSummaryBlock\n\n$baseDocGuidance'
          : baseDocGuidance;
    } else if (imagePaths.isNotEmpty) {
      modeGuidance = aiMode == AiMode.companion
          ? 'The user shared a photo with you! Respond naturally and warmly in your configured language (Tamil, Tanglish, Hindi, or English). Keep your reaction friendly and conversational, avoid unnecessarily long formal descriptions, and ask a relevant follow-up question when appropriate. Only describe what you actually see in the image; never claim to recognize a person or see an image that failed to load.'
          : 'Analyze the attached image(s) accurately and objectively based only on visible evidence.';
    }

    // Continuity and continuation resolution
    String? continuationDirective;
    if (languageDetector.isContinuationIntent(userText)) {
      final priorUserMsg = historyBeforeSend.reversed.firstWhere(
        (m) =>
            m.sender == ChatSender.user &&
            !languageDetector.isContinuationIntent(m.text) &&
            m.text.trim().isNotEmpty,
        orElse: () => userMsg,
      );
      if (priorUserMsg.id != userMsg.id) {
        continuationDirective =
            '[Continuation Directive: "${userText.trim()}" continues "${priorUserMsg.text.trim()}". Fulfill directly without repeating.]';
      }
    } else if (aiMode == AiMode.companion &&
        emotionDetector.isFollowUpQuery(userText)) {
      final priorAssistantMsg = historyBeforeSend.reversed
          .where((m) => m.sender != ChatSender.user && m.text.trim().isNotEmpty)
          .firstOrNull;
      if (priorAssistantMsg != null) {
        final rawPrev = priorAssistantMsg.text.trim();
        final prevSnippet = rawPrev.length > 100
            ? '${rawPrev.substring(0, 100)}...'
            : rawPrev;
        continuationDirective =
            '[Continuation Directive: "${userText.trim()}" follows your last reply ("$prevSnippet"). Continue naturally without repeating.]';
      }
    }

    final languageDirectiveLine =
        '[Language: ${languageGuidance.shortDirective}]';
    final emotionDirectiveLine = conversationalGuidance.shortDirective;

    if (turnCancellation.isCancelled) return;

    // 4. Search Intent Classification & Execution (Phase D3 / Automatic Search)
    final searchSettings = ref.read(searchSettingsProvider);
    const intentRouter = SearchIntentRouter();

    // Contextual Follow-up Directive: Resolve pronouns and formatting on previous answer without asking clarification
    String? contextualFollowUpDirective;
    if (intentRouter.isExtractionOrFormattingFollowUp(userText)) {
      final priorSubject = intentRouter.extractPriorSubject(historyBeforeSend);
      final priorAssistant = intentRouter.extractPriorAssistantText(
        historyBeforeSend,
      );
      if (priorSubject != null && priorSubject.isNotEmpty) {
        final priorSnippet = priorAssistant != null && priorAssistant.isNotEmpty
            ? (priorAssistant.length > 80
                  ? '${priorAssistant.substring(0, 80)}...'
                  : priorAssistant)
            : priorSubject;
        contextualFollowUpDirective =
            '[Contextual Follow-Up Directive: "${userText.trim()}" refers to "$priorSubject" ("$priorSnippet"). Resolve pronouns (he/she/his/avan/avar/woh) from history and follow formatting directly without asking back.]';
      }
    }

    final routingStopwatch = kDebugMode ? (Stopwatch()..start()) : null;
    final ruleIntentResult = intentRouter.classify(
      query: userText,
      // Detect freshness even when disabled so offline facts are not passed off as current.
      settings: searchSettings.copyWith(
        isEnabled: true,
        routingMode: searchSettings.routingMode == SearchRoutingMode.disabled
            ? SearchRoutingMode.automatic
            : searchSettings.routingMode,
      ),
      forceSearch: forceSearch,
      conversationHistory: historyBeforeSend,
    );
    var intentResult = ruleIntentResult;
    var turnClassifierInvoked = false;
    var turnClassifierLatencyMs = 0;
    var turnClassifierTimedOut = false;
    var turnClassifierValidOutput = false;
    if (!forceSearch &&
        !hasEffectiveDoc &&
        !hasVideo &&
        imagePaths.isEmpty &&
        searchSettings.isEnabled &&
        searchSettings.routingMode != SearchRoutingMode.manualOnly &&
        intentRouter.isAmbiguousForHybridClassifier(userText, ruleIntentResult)) {
      final hybridOutcome = await const HybridSearchIntentClassifier().classify(
        query: userText,
        ruleResult: ruleIntentResult,
        runtime: runtime,
      );
      intentResult = hybridOutcome.result;
      turnClassifierInvoked = hybridOutcome.invoked;
      turnClassifierLatencyMs = hybridOutcome.latencyMs;
      turnClassifierTimedOut = hybridOutcome.timedOut;
      turnClassifierValidOutput = hybridOutcome.validOutput;
      if (hybridOutcome.invoked) {
        // Hybrid classifier used an isolated native session; ensure main turn
        // resets cleanly without KV cache cross-talk.
        _primedNativeSessionKey = null;
      }
    }
    routingStopwatch?.stop();

    // Diagnostic logging: Search Intent & Trigger (Task 2)
    AppLogger.i(
      'Detected search intent: ${intentResult.intentType.name} (confidence: ${intentResult.confidence.toStringAsFixed(2)}, shouldSearch: ${intentResult.shouldSearch})',
      tag: 'SearchPipeline',
    );
    AppLogger.i(
      'Automatic search triggered: ${intentResult.shouldSearch && !forceSearch} (forceSearch: $forceSearch, settingsEnabled: ${searchSettings.isEnabled})',
      tag: 'SearchPipeline',
    );

    String? searchEvidencePrompt;
    List<SearchResult>? turnSearchSources;
    List<ExtractedFact>? turnStructuredFacts;
    String? turnDirectGroundedAnswer;
    String? searchNotice;
    String? correctionFallback;

    String? turnPrimaryQuery;
    List<String> turnRecoveryQueries = const [];
    int turnExecutedQueriesCount = 0;
    String? turnProviderInvoked;
    int turnSearchMobLatencyMs = 0;
    String turnSearchMobStatus = 'none';
    int? turnSearchMobStatusCode;
    int turnSearchMobResultsCount = 0;
    List<String> turnResultTitles = const [];
    List<String> turnResultUrls = const [];
    String? turnSearchMobDidYouMean;
    String? turnSearchMobShowingResultsFor;
    int turnSourcePageReaderLatencyMs = 0;
    int turnSourcePagesAttempted = 0;
    int turnSourcePagesEnriched = 0;
    int turnFactsExtractedCount = 0;
    List<String> turnFactCategories = const [];
    bool turnHasDirectlySupportedFact = false;
    String? turnSufficiencyStatus;
    String? turnSufficiencyReason;

    if (intentResult.requiresLocationClarification) {
      final clarificationText = switch (detectedLanguageStyle) {
        ConversationLanguageStyle.tamilScript =>
          'நிச்சயமாக! எந்த ஊரின் வானிலை வேண்டும் என்று சொல்வீர்களா?',
        ConversationLanguageStyle.tanglish =>
          'Sure da! Endha city-oda weather paakanum?',
        ConversationLanguageStyle.hindiScript =>
          'ज़रूर! आप किस शहर का मौसम जानना चाहते हैं?',
        ConversationLanguageStyle.hinglish =>
          'Zaroor! Aap kis shehar ka mausam jaanna chahte hain?',
        _ => 'Sure! Which city would you like the weather for?',
      };

      final assistantMsgId =
          '${aiMode.id}_b_${DateTime.now().microsecondsSinceEpoch}';
      final reply = ChatMessage(
        id: assistantMsgId,
        text: clarificationText,
        sender: botSender,
        timestamp: DateTime.now(),
      );
      _appendMessageToActive(reply);
      state = state.copyWith(
        isGenerating: false,
        clearProcessingMessage: true,
        searchState: SearchExecutionState.idle,
        clearSearchSources: true,
      );
      _persist();
      cleanupVideoTempFrames();
      cleanupVideoSourceCopy();

      pipelineStopwatch.stop();
      ref
          .read(searchDiagnosticsProvider.notifier)
          .recordTurn(
            SearchDiagnosticTurn(
              id: 'turn_$generationId',
              timestamp: now,
              userQuery: userText,
              detectedLanguage: detectedLanguageStyle.name,
              intentType: intentResult.intentType,
              intentConfidence: intentResult.confidence,
              shouldSearch: intentResult.shouldSearch,
              resolvedLocation: intentResult.resolvedLocation,
              finalAnswerSnippet: clarificationText,
              finalSearchState: SearchExecutionState.idle,
              totalPipelineLatencyMs: pipelineStopwatch.elapsedMilliseconds,
            ),
          );
      return;
    }

    if (intentResult.shouldSearch) {
      if (searchSettings.strictOnDeviceOnly) {
        state = state.copyWith(
          searchState: SearchExecutionState.blockedByStrictPrivacy,
        );
        searchEvidencePrompt =
            '=== SEARCH BLOCKED NOTICE (STRICT ON-DEVICE PRIVACY) ===\n'
            'CRITICAL INSTRUCTIONS FOR THE MODEL:\n'
            '1. PRIVACY RESTRICTION ACTIVE: Web search was relevant for this query, but Strict On-Device Only Mode is active. '
            'External search queries are blocked to preserve complete privacy.\n'
            '2. MANDATORY USER DISCLOSURE: Inform the user that live web search was blocked by Strict On-Device Only Mode.\n'
            '3. NEVER ASSERT UNVERIFIED KNOWLEDGE AS CONFIRMED CURRENT FACTS: Answer only from your existing on-device knowledge.\n'
            '=== END SEARCH BLOCKED NOTICE ===';
        AppLogger.i(
          'Search blocked by Strict On-Device Only Mode (automatic & manual blocked)',
          tag: 'SearchPipeline',
        );
      } else if (searchSettings.isEnabled) {
        state = state.copyWith(
          searchState: SearchExecutionState.searchingWeb,
          processingMessage: 'Searching the web...',
          clearSearchError: true,
        );

        AppLogger.i(
          'SearchMob connection request initiated: port=${searchSettings.port}, maxResults=${searchSettings.maxResults}',
          tag: 'SearchPipeline',
        );

        final searchProvider = ref.read(ariaSearchProvider);
        final searchLanguageCode = switch (detectedLanguageStyle.name) {
          'tamilScript' => 'ta',
          'hindiScript' => 'hi',
          _ => 'en',
        };
        const queryPlanner = SearchQueryPlanner();
        const relevance = SearchRelevance();
        final queryPlan = queryPlanner.plan(
          query: intentResult.query,
          intentType: intentResult.intentType,
          resolvedLocation: intentResult.resolvedLocation,
        );
        final isMultilingualPriceQuery =
            (intentResult.intentType == SearchIntentType.priceMarket ||
                intentResult.intentType == SearchIntentType.pricesAndMarkets) &&
            (RegExp(
                  r'\b(aaj|kya|hai|inaiku|enna|da|sollu)\b',
                  caseSensitive: false,
                ).hasMatch(intentResult.query) ||
                RegExp(r'[^\x00-\x7f]').hasMatch(intentResult.query));
        final needsQueryExpansion =
            (queryPlan.isCurrentOfficeholder &&
                (RegExp(
                      r'\b(cm|pm|tn|yaaru|yaru|sollu|sollunga|kaun)\b',
                      caseSensitive: false,
                    ).hasMatch(intentResult.query) ||
                    RegExp(r'[^\x00-\x7f]').hasMatch(intentResult.query))) ||
            (queryPlan.isHistorical &&
                RegExp(
                  r'\b(chief\s+minister|prime\s+minister|president|governor|cm|pm)\b',
                  caseSensitive: false,
                ).hasMatch(intentResult.query)) ||
            isMultilingualPriceQuery ||
            ((intentResult.intentType == SearchIntentType.news ||
                    intentResult.intentType == SearchIntentType.currentNews) &&
                intentResult.query.toLowerCase().contains('india')) ||
            RegExp(
              r'^(?:hello|hi|hey|vanakkam|namaste|tell\s+me\s+about)\b',
              caseSensitive: false,
            ).hasMatch(intentResult.query.trim()) ||
            intentResult.decisionSource == 'gemma_classifier';
        final primaryQuery = needsQueryExpansion && queryPlan.primaryQuery.isNotEmpty
            ? queryPlan.primaryQuery
            : intentResult.query;

        turnProviderInvoked = searchProvider.id;
        turnPrimaryQuery = primaryQuery;
        turnRecoveryQueries = queryPlan.recoveryQueries;

        final searchOptions = AriaSearchOptions(
          maxResults: searchSettings.maxResults,
          languageCode: searchLanguageCode,
          preferNews: queryPlan.intentType == SearchIntentType.news,
          cancellation: turnCancellation,
        );

        var executedQueriesCount = 1;
        searchMobStopwatch.start();
        var searchResponse = await searchProvider.search(
          primaryQuery,
          searchOptions,
        );
        searchMobStopwatch.stop();
        searchMobLatencyMs += searchMobStopwatch.elapsedMilliseconds;
        turnExecutedQueriesCount = executedQueriesCount;
        turnSearchMobStatus = searchResponse.status.name;
        turnSearchMobStatusCode = searchResponse.statusCode;
        turnSearchMobResultsCount = searchResponse.results.length;
        turnSearchMobDidYouMean = searchResponse.didYouMean;
        turnSearchMobShowingResultsFor = searchResponse.showingResultsFor;
        turnSearchMobLatencyMs = searchMobLatencyMs;

        if (turnCancellation.isCancelled ||
            !state.isGenerating ||
            generationId != _generationId) {
          cleanupVideoTempFrames();
          cleanupVideoSourceCopy();
          return;
        }

        AppLogger.i(
          'SearchPipeline[gen=$generationId]: provider=${searchProvider.id}, '
          'resolved=${searchResponse.providerName ?? searchProvider.id}, '
          'intent=${intentResult.intentType.name}, '
          'decisionSource=${intentResult.decisionSource}, status=${searchResponse.status.name}, '
          'http=${searchResponse.statusCode ?? -1}, results=${searchResponse.results.length}, '
          'isCurrentOfficeholder=${queryPlan.isCurrentOfficeholder}',
          tag: 'SearchPipeline',
        );

        final sentQuery = SearchMobClient.sanitizeQuery(primaryQuery);
        if (searchResponse.needsQueryConfirmation(sentQuery)) {
          final corrected =
              searchResponse.showingResultsFor ?? searchResponse.query!;
          searchNotice =
              'Results were returned for “$corrected” instead of “$primaryQuery”.';
          correctionFallback =
              'The search used different wording, so I can’t verify an answer to your original question. '
              'Please send the intended search wording again.';
          searchResponse = const AriaSearchResponse(
            status: AriaSearchStatus.empty,
          );
        } else if (searchResponse.didYouMean != null) {
          searchNotice =
              'Suggested search: “${searchResponse.didYouMean}”. Your original query was used.';
        }

        const evidenceBuilder = SearchEvidenceBuilder();

        // If the primary query returned empty [] (without a query-rewrite mismatch),
        // try bounded recovery queries (e.g. stripped subject or "current ..." form)
        // before concluding no results exist.
        if (searchResponse.status == AriaSearchStatus.empty &&
            correctionFallback == null &&
            queryPlan.recoveryQueries.isNotEmpty) {
          final candidates = <String>[
            if (queryPlan.primaryQuery.toLowerCase() !=
                primaryQuery.toLowerCase())
              queryPlan.primaryQuery,
            ...queryPlan.recoveryQueries,
          ];
          for (final recoveryQuery in candidates) {
            if (turnCancellation.isCancelled ||
                !state.isGenerating ||
                generationId != _generationId) {
              cleanupVideoTempFrames();
              cleanupVideoSourceCopy();
              return;
            }
            if (recoveryQuery.toLowerCase() == primaryQuery.toLowerCase()) {
              continue;
            }
            executedQueriesCount++;
            turnExecutedQueriesCount = executedQueriesCount;
            searchMobStopwatch.reset();
            searchMobStopwatch.start();
            final extra = await searchProvider.search(
              recoveryQuery,
              searchOptions,
            );
            searchMobStopwatch.stop();
            searchMobLatencyMs += searchMobStopwatch.elapsedMilliseconds;
            turnSearchMobLatencyMs = searchMobLatencyMs;
            if (turnCancellation.isCancelled ||
                !state.isGenerating ||
                generationId != _generationId) {
              cleanupVideoTempFrames();
              cleanupVideoSourceCopy();
              return;
            }
            if (extra.status == AriaSearchStatus.success &&
                !extra.needsQueryConfirmation(
                  SearchMobClient.sanitizeQuery(recoveryQuery),
                )) {
              searchResponse = extra;
              turnSearchMobStatus = extra.status.name;
              turnSearchMobStatusCode = extra.statusCode;
              turnSearchMobResultsCount = extra.results.length;
              break;
            } else if (extra.status == AriaSearchStatus.unavailable ||
                extra.status == AriaSearchStatus.timeout) {
              searchResponse = extra;
              break;
            }
          }
        }

        if (searchResponse.status == AriaSearchStatus.success) {
          var combinedResults = List<SearchResult>.from(
            searchResponse.results,
          );
          var ranked = relevance.select(
            primaryQuery,
            combinedResults,
            isCurrentOfficeholder: queryPlan.isCurrentOfficeholder,
          );
          var sufficiency = relevance.evaluateSufficiency(
            primaryQuery,
            ranked,
            isCurrentOfficeholder: queryPlan.isCurrentOfficeholder,
            queryPlan: queryPlan,
          );

          // Stage 2: Initial structured fact extraction from SearchMob snippets
          const factExtractor = StructuredFactExtractor();
          var factReport = factExtractor.extract(
            query: primaryQuery,
            queryPlan: queryPlan,
            sources: ranked,
          );

          final isStructuredFactQuery =
              queryPlan.isHistorical ||
              queryPlan.isCurrentOfficeholder ||
              queryPlan.intentType == SearchIntentType.weather ||
              queryPlan.intentType == SearchIntentType.news;

          if (isStructuredFactQuery && !factReport.hasDirectlySupportedFact) {
            sufficiency = EvidenceSufficiencyReport(
              status: EvidenceSufficiency.weak,
              reason:
                  factReport.diagnosticReason ??
                  'insufficient_structured_facts',
              selectedIndices: sufficiency.selectedIndices,
              rejectedReasons: sufficiency.rejectedReasons,
            );
          }

          final hasSingleHistoricalCandidate =
              queryPlan.isHistorical &&
              factReport.facts
                      .where((f) => f.category == FactCategory.historicalTenure)
                      .map((f) => f.answerCandidate.toLowerCase())
                      .toSet()
                      .length <=
                  1 &&
              ranked.any((r) => r.url.contains('wikipedia.org'));

          // Selective webpage reading: If snippets are insufficient/thin and external web access is permitted
          // Never fetch full third-party publisher pages for headline-only GDELT discovery metadata.
          final hasFetchableNonHeadline = ranked.any((r) => !r.isHeadlineOnly);
          if ((!factReport.hasDirectlySupportedFact ||
                  hasSingleHistoricalCandidate) &&
              hasFetchableNonHeadline &&
              !searchSettings.strictOnDeviceOnly &&
              searchSettings.isEnabled) {
            final sourcePageReader = ref.read(sourcePageReaderProvider);
            readerStopwatch.start();
            final enriched = await sourcePageReader
                .enrichResultsWithPageContent(
                  results: ranked,
                  query: primaryQuery,
                  strictOnDeviceOnly: searchSettings.strictOnDeviceOnly,
                  cancellation: turnCancellation,
                  maxPagesToFetch: 2,
                );
            readerStopwatch.stop();
            sourcePageReaderLatencyMs += readerStopwatch.elapsedMilliseconds;
            sourcePagesAttempted = ranked.length < 2 ? ranked.length : 2;
            sourcePagesEnriched = 0;
            for (var i = 0; i < enriched.length && i < ranked.length; i++) {
              if (enriched[i].snippet != ranked[i].snippet) {
                sourcePagesEnriched++;
              }
            }
            turnSourcePageReaderLatencyMs = sourcePageReaderLatencyMs;
            turnSourcePagesAttempted = sourcePagesAttempted;
            turnSourcePagesEnriched = sourcePagesEnriched;

            if (turnCancellation.isCancelled ||
                !state.isGenerating ||
                generationId != _generationId) {
              cleanupVideoTempFrames();
              cleanupVideoSourceCopy();
              return;
            }

            if (sourcePagesEnriched > 0) {
              ranked = relevance.select(
                primaryQuery,
                enriched,
                isCurrentOfficeholder: queryPlan.isCurrentOfficeholder,
              );
              factReport = factExtractor.extract(
                query: primaryQuery,
                queryPlan: queryPlan,
                sources: ranked,
              );
              sufficiency = relevance.evaluateSufficiency(
                primaryQuery,
                ranked,
                isCurrentOfficeholder: queryPlan.isCurrentOfficeholder,
                queryPlan: queryPlan,
              );
            } else {
              ranked = enriched;
            }
            if (isStructuredFactQuery && !factReport.hasDirectlySupportedFact) {
              sufficiency = EvidenceSufficiencyReport(
                status: EvidenceSufficiency.weak,
                reason:
                    factReport.diagnosticReason ??
                    'insufficient_structured_facts',
                selectedIndices: sufficiency.selectedIndices,
                rejectedReasons: sufficiency.rejectedReasons,
              );
            }
          }

          // Bounded multi-query evidence recovery when primary snippets are weak/historical
          // or when a current-officeholder fact comes only from an undated source (e.g. old wiki bio)
          final stillSingleHistoricalCandidate =
              queryPlan.isHistorical &&
              factReport.facts
                      .where((f) => f.category == FactCategory.historicalTenure)
                      .map((f) => f.answerCandidate.toLowerCase())
                      .toSet()
                      .length <=
                  1;
          final currentYearStr = '${DateTime.now().year}';
          final needsTimelyOfficeholderRecovery =
              queryPlan.isCurrentOfficeholder &&
              (factReport.overallSufficiency == FactSufficiency.conflicting ||
                  (RegExp(r'[^\x00-\x7f]').hasMatch(intentResult.query) &&
                      !factReport.facts.any(
                        (f) =>
                            f.supportingText.contains(currentYearStr) ||
                            f.sourceUrl.contains(currentYearStr) ||
                            (f.publishedDate?.contains(currentYearStr) ?? false),
                      )));
          if ((sufficiency.needsRecovery ||
                  stillSingleHistoricalCandidate ||
                  needsTimelyOfficeholderRecovery) &&
              queryPlan.recoveryQueries.isNotEmpty) {
            final seenUrls = combinedResults
                .map((r) => SearchResult.normalizeUrl(r.url))
                .toSet();
            for (final recoveryQuery in queryPlan.recoveryQueries) {
              if (turnCancellation.isCancelled ||
                  !state.isGenerating ||
                  generationId != _generationId) {
                cleanupVideoTempFrames();
                cleanupVideoSourceCopy();
                return;
              }
              if (recoveryQuery.toLowerCase() == primaryQuery.toLowerCase()) {
                continue;
              }
              executedQueriesCount++;
              turnExecutedQueriesCount = executedQueriesCount;
              searchMobStopwatch.reset();
              searchMobStopwatch.start();
              final extra = await searchProvider.search(
                recoveryQuery,
                searchOptions,
              );
              searchMobStopwatch.stop();
              searchMobLatencyMs += searchMobStopwatch.elapsedMilliseconds;
              turnSearchMobLatencyMs = searchMobLatencyMs;
              if (turnCancellation.isCancelled ||
                  !state.isGenerating ||
                  generationId != _generationId) {
                cleanupVideoTempFrames();
                cleanupVideoSourceCopy();
                return;
              }
              if (extra.status == AriaSearchStatus.success &&
                  !extra.needsQueryConfirmation(recoveryQuery)) {
                for (final item in extra.results) {
                  final norm = SearchResult.normalizeUrl(item.url);
                  if (seenUrls.add(norm)) {
                    combinedResults.add(
                      SearchResult(
                        index: combinedResults.length + 1,
                        title: item.title,
                        url: item.url,
                        snippet: item.snippet,
                        engine: item.engine,
                        publishedDate: item.publishedDate,
                        retrievedAt: item.retrievedAt,
                        relevanceScore: item.relevanceScore,
                      ),
                    );
                  }
                }
                ranked = relevance.select(
                  primaryQuery,
                  combinedResults,
                  isCurrentOfficeholder: queryPlan.isCurrentOfficeholder,
                );
                factReport = factExtractor.extract(
                  query: primaryQuery,
                  queryPlan: queryPlan,
                  sources: ranked,
                );
                sufficiency = relevance.evaluateSufficiency(
                  primaryQuery,
                  ranked,
                  isCurrentOfficeholder: queryPlan.isCurrentOfficeholder,
                  queryPlan: queryPlan,
                );
                if (isStructuredFactQuery &&
                    !factReport.hasDirectlySupportedFact) {
                  sufficiency = EvidenceSufficiencyReport(
                    status: EvidenceSufficiency.weak,
                    reason:
                        factReport.diagnosticReason ??
                        'insufficient_structured_facts',
                    selectedIndices: sufficiency.selectedIndices,
                    rejectedReasons: sufficiency.rejectedReasons,
                  );
                }
                if (!sufficiency.needsRecovery ||
                    factReport.hasDirectlySupportedFact) {
                  break;
                }
              } else if (extra.status == AriaSearchStatus.unavailable ||
                  extra.status == AriaSearchStatus.timeout) {
                break; // Do not hammer an unreachable/timed-out service
              }
            }
          }

          // Only re-index when recovery merged additional sources; preserve
          // original source indices on single-pass searches (no silent renumbering).
          final finalRanked = executedQueriesCount > 1
              ? <SearchResult>[
                  for (var idx = 0; idx < ranked.length; idx++)
                    ranked[idx].copyWith(index: idx + 1),
                ]
              : ranked;

          factReport = factExtractor.extract(
            query: primaryQuery,
            queryPlan: queryPlan,
            sources: finalRanked,
          );

          turnResultTitles = finalRanked
              .take(5)
              .map((s) => s.title)
              .toList(growable: false);
          turnResultUrls = finalRanked
              .take(5)
              .map((s) => s.url)
              .toList(growable: false);

          turnStructuredFacts = factReport.facts;
          turnDirectGroundedAnswer = factReport.directGroundedAnswer;
          turnFactsExtractedCount = turnStructuredFacts.length;
          turnFactCategories = turnStructuredFacts
              .map((f) => f.category.name)
              .toSet()
              .toList();
          turnHasDirectlySupportedFact = factReport.hasDirectlySupportedFact;
          turnSufficiencyStatus = sufficiency.status.name;
          turnSufficiencyReason = sufficiency.reason;

          AppLogger.i(
            'SearchPipeline[gen=$generationId]: queriesRun=$executedQueriesCount, '
            'merged=${combinedResults.length}, sufficiency=${sufficiency.status.name} '
            '(${sufficiency.reason}), factsExtracted=${turnStructuredFacts.length}',
            tag: 'SearchPipeline',
          );

          searchEvidencePrompt = evidenceBuilder.buildEvidencePrompt(
            results: finalRanked,
            extractedFacts: turnStructuredFacts,
            userQuery: primaryQuery,
            isCurrentOfficeholder: queryPlan.isCurrentOfficeholder,
            alreadyRanked: true,
          );
          turnSearchSources = finalRanked
              .where(
                (source) =>
                    searchEvidencePrompt?.contains(
                      '[${source.index}] Title:',
                    ) ==
                    true,
              )
              .toList();
          // Ensure extracted facts & directGroundedAnswer never cite evicted/unranked indices
          final includedSourceIds =
              turnSearchSources.map((s) => s.index).toSet();
          turnStructuredFacts = turnStructuredFacts
              .where((f) => includedSourceIds.contains(f.sourceIndex))
              .toList();
          if (turnDirectGroundedAnswer != null) {
            final citedInDirect = RegExp(r'\[(\d+)\]')
                .allMatches(turnDirectGroundedAnswer)
                .map((m) => int.tryParse(m.group(1)!))
                .whereType<int>()
                .toSet();
            if (citedInDirect.any((id) => !includedSourceIds.contains(id))) {
              turnDirectGroundedAnswer = null;
            }
          }
          searchEvidencePrompt ??= evidenceBuilder.buildNoResultsNotice(
            query: userText,
          );
          state = state.copyWith(
            searchState: turnSearchSources.isEmpty
                ? SearchExecutionState.noUsefulResults
                : SearchExecutionState.searchCompleted,
            lastSearchSources: turnSearchSources,
          );
        } else if (searchResponse.status == AriaSearchStatus.empty) {
          turnSearchMobStatus = searchResponse.status.name;
          turnSearchMobStatusCode = searchResponse.statusCode;
          searchEvidencePrompt = evidenceBuilder.buildNoResultsNotice(
            query: userText,
          );
          state = state.copyWith(
            searchState: SearchExecutionState.noUsefulResults,
            clearSearchSources: true,
          );
        } else if (searchResponse.status == AriaSearchStatus.unsupportedQuery) {
          turnSearchMobStatus = searchResponse.status.name;
          turnSearchMobStatusCode = searchResponse.statusCode;
          searchEvidencePrompt =
              'No authorized built-in live provider is configured for this query '
              'category. Tell the user clearly that you cannot verify this live '
              'information right now, and do not guess or invent facts.';
          state = state.copyWith(
            searchState: SearchExecutionState.searchUnavailable,
            clearSearchSources: true,
            lastSearchError: searchResponse.errorMessage,
            lastFailedSearchQuery: userText,
          );
        } else {
          // Unavailable, timeout, or invalidResponse
          turnSearchMobStatus = searchResponse.status.name;
          turnSearchMobStatusCode = searchResponse.statusCode;
          searchEvidencePrompt = evidenceBuilder.buildUnavailableNotice(
            query: userText,
          );
          state = state.copyWith(
            searchState: SearchExecutionState.searchUnavailable,
            clearSearchSources: true,
            lastSearchError: searchResponse.errorMessage,
            lastFailedSearchQuery: userText,
          );
        }
      } else {
        searchEvidencePrompt =
            'Web search is disabled. Tell the user that current facts '
            'cannot be verified. Do not guess live facts or claim a search was performed.';
        state = state.copyWith(
          searchState: SearchExecutionState.searchDisabled,
        );
      }
    } else {
      state = state.copyWith(
        searchState: SearchExecutionState.idle,
        clearSearchSources: true,
      );
    }

    state = state.copyWith(processingMessage: 'Generating answer...');

    final evidenceChars = searchEvidencePrompt?.length ?? 0;
    final estimatedTokens = (evidenceChars / 4).round();
    AppLogger.i(
      'Evidence generated: $evidenceChars chars (~$estimatedTokens tokens)',
      tag: 'SearchPipeline',
    );
    AppLogger.i(
      'Final search state: ${state.searchState.name}',
      tag: 'SearchPipeline',
    );

    // Calibrate repetition guard: provide fresh direct information without repeating failure filler
    final bool turnSearchFailed =
        intentResult.shouldSearch &&
        (state.searchState == SearchExecutionState.searchDisabled ||
            state.searchState == SearchExecutionState.searchUnavailable ||
            state.searchState == SearchExecutionState.noUsefulResults ||
            state.searchState == SearchExecutionState.blockedByStrictPrivacy);

    final String? searchFallback =
        correctionFallback ??
        (turnSearchFailed
            ? switch (state.searchState) {
                SearchExecutionState.blockedByStrictPrivacy =>
                  'Web search is blocked by Strict On-Device Only mode, so I can’t verify current information.',
                SearchExecutionState.searchDisabled =>
                  'Web search is disabled, so I can’t verify current information.',
                SearchExecutionState.noUsefulResults =>
                  'I couldn’t find useful results to verify that. Please try a more specific search.',
                _ =>
                  'Live search is unavailable, so I can’t verify current information right now.',
              }
            : null);

    const repetitionGuard =
        '[Repetition Guard: Do NOT repeat previous responses verbatim.]';
    const weekdays = [
      'Monday',
      'Tuesday',
      'Wednesday',
      'Thursday',
      'Friday',
      'Saturday',
      'Sunday',
    ];
    final localNow = DateTime.now();
    final hh = localNow.hour.toString().padLeft(2, '0');
    final mm = localNow.minute.toString().padLeft(2, '0');
    final isoDate = localNow.toIso8601String().split('T').first;
    final clockDirective =
        '[Clock: ${weekdays[localNow.weekday - 1]}, $isoDate $hh:$mm; answer date/time in 1 plain sentence.]';

    final isClockOrTemporalQuery = RegExp(
      r'\b(date|day|time|clock|today|tomorrow|yesterday|weekday|weekend|month|year)\b|'
      r'(இன்று|நேரம்|தேதி|आज|समय|तारीख|inaiku|innaiku)',
      caseSensitive: false,
    ).hasMatch(userText);

    var combinedGuidance = '$languageDirectiveLine\n$emotionDirectiveLine';
    if (isClockOrTemporalQuery) {
      combinedGuidance = '$combinedGuidance\n$clockDirective';
    }
    combinedGuidance = '$combinedGuidance\n$repetitionGuard';
    if (continuationDirective != null) {
      combinedGuidance = '$combinedGuidance\n$continuationDirective';
    }
    if (contextualFollowUpDirective != null) {
      combinedGuidance = '$combinedGuidance\n$contextualFollowUpDirective';
    }

    if (modeGuidance.isNotEmpty) {
      modeGuidance = '$combinedGuidance\n\n$modeGuidance';
    } else {
      modeGuidance = combinedGuidance;
    }

    // 5. Centralized Context Budget Enforcement (Strict Gemma 4,096-token guard)
    final sessionKey = '${aiMode.id}:${state.activeConversationId}';
    final tracker = ref.read(nativeSessionTrackerProvider);
    if (!runtime.isModelLoaded) {
      _primedNativeSessionKey = null;
      tracker.reset(sessionKey);
    }
    final isRecall = detectedIntent == ConversationalIntent.conversationRecall;
    if (isRecall) {
      _primedNativeSessionKey = null;
      tracker.reset(sessionKey);
    }
    final isWarm = tracker.isWarmSession(
      sessionKey: sessionKey,
      systemPrompt: baseSystemPrompt,
    );
    final isContinuingNativeSession =
        searchEvidencePrompt == null &&
        !isRecall &&
        _primedNativeSessionKey == sessionKey &&
        isWarm &&
        !hasEffectiveDoc &&
        !hasVideo &&
        imagePaths.isEmpty;

    final String sessionResetReason = isContinuingNativeSession
        ? 'warm'
        : !runtime.isModelLoaded
        ? 'model_not_loaded'
        : searchEvidencePrompt != null
        ? 'search_evidence'
        : isRecall
        ? 'recall'
        : (hasEffectiveDoc || hasVideo || imagePaths.isNotEmpty)
        ? 'multimodal'
        : _primedNativeSessionKey == null
        ? 'cold_initial'
        : _primedNativeSessionKey != sessionKey
        ? 'session_switch'
        : 'system_prompt_changed';

    final isPureGreeting =
        !intentResult.shouldSearch &&
        intentResult.intentType == SearchIntentType.normalConversation &&
        RegExp(
          r'^(?:hello|hi|hey|how\s+are\s+you|epdi\s+iruka|epdi\s+irukinga|vanakkam|namaste|kaise\s+ho|kya\s+haal\s+hai|good\s+(?:morning|evening|night)|வணக்கம்|नमस्ते)\b',
          caseSensitive: false,
        ).hasMatch(userText.trim());
    List<ChatMessage> historyForPrompt;
    if (isContinuingNativeSession) {
      historyForPrompt = const <ChatMessage>[];
    } else if (isPureGreeting) {
      // Strip (user, assistant) pairs that were web-search grounded so a
      // greeting (e.g. "Epdi iruka da?") never echoes the prior search topic,
      // while preserving normal non-search turns in Recent conversation.
      final filtered = <ChatMessage>[];
      for (var i = 0; i < historyBeforeSend.length; i++) {
        final msg = historyBeforeSend[i];
        final nextIsSearch =
            msg.sender == ChatSender.user &&
            i + 1 < historyBeforeSend.length &&
            historyBeforeSend[i + 1].sender != ChatSender.user &&
            ((historyBeforeSend[i + 1].searchSources?.isNotEmpty ?? false) ||
                historyBeforeSend[i + 1].searchNotice != null);
        if (nextIsSearch) {
          i++; // skip both the search user turn and its grounded reply
          continue;
        }
        if ((msg.searchSources?.isNotEmpty ?? false) ||
            msg.searchNotice != null) {
          continue;
        }
        filtered.add(msg);
      }
      historyForPrompt = filtered;
    } else {
      historyForPrompt = historyBeforeSend;
    }
    final effectiveModeGuidance = isPureGreeting
        ? '$modeGuidance\n[New Conversational Turn: Reply naturally to the user\'s greeting/message without repeating previous web search topics.]'
        : modeGuidance;

    final reservedVisionTokens = imagePaths.length * 256;
    const budgetManager = ContextBudgetManager();
    final budgetResult = budgetManager.enforceBudget(
      mode: aiMode,
      systemPrompt: baseSystemPrompt,
      userQuery: userText,
      modeGuidance: effectiveModeGuidance,
      candidateChunks: docRetrieval?.chunks ?? const [],
      history: historyForPrompt,
      documentFileName: effectiveDocContext?.fileName,
      totalDocumentPages: effectiveDocContext?.pageCount,
      coverageNotice: docRetrieval?.coverageNotice,
      reservedVisionTokens: reservedVisionTokens,
      searchEvidence: searchEvidencePrompt,
      isRecall: isRecall,
    );

    final promptForEngine = budgetResult.finalPromptForEngine;
    final systemPrompt = budgetResult.finalSystemPrompt;
    contextStopwatch?.stop();

    final bool isEvidenceIncludedInPrompt =
        searchEvidencePrompt != null &&
        searchEvidencePrompt.isNotEmpty &&
        promptForEngine.contains(
          searchEvidencePrompt.length > 25
              ? searchEvidencePrompt.substring(0, 25)
              : searchEvidencePrompt,
        );
    AppLogger.i(
      'Search evidence included in Gemma engine prompt: $isEvidenceIncludedInPrompt',
      tag: 'SearchPipeline',
    );

    if (!state.isGenerating) {
      cleanupVideoTempFrames();
      cleanupVideoSourceCopy();
      return;
    }

    final assistantMsgId =
        '${aiMode.id}_b_${DateTime.now().microsecondsSinceEpoch}';

    final initialReply = ChatMessage(
      id: assistantMsgId,
      text: '',
      sender: botSender,
      timestamp: DateTime.now(),
      searchSources: turnSearchSources,
      searchNotice: searchNotice,
    );

    _appendMessageToActive(initialReply, persist: false);
    state = state.copyWith(
      isGenerating: true,
      processingMessage: 'Generating answer...',
    );

    final tokenBuffer = StringBuffer();
    _uiThrottleTimer?.cancel();
    _uiThrottleTimer = null;
    await _streamSub?.cancel();

    if (!state.isGenerating) {
      cleanupVideoTempFrames();
      cleanupVideoSourceCopy();
      return;
    }

    try {
      gemmaStopwatch.start();
      ttftStopwatch.start();
      final dispatchStopwatch = kDebugMode ? (Stopwatch()..start()) : null;

      int? nativeGeneration;
      int? nativeConversation;
      final stream = runtime.generateStream(
        onNativeTrace: kDebugMode
            ? (generation, conversation) {
                nativeGeneration = generation;
                nativeConversation = conversation;
              }
            : null,
        prompt: promptForEngine,
        systemPrompt: systemPrompt,
        sessionKey: sessionKey,
        imagePaths: imagePaths.isNotEmpty ? imagePaths : null,
      );

      var hasDisplayedFirstToken = false;

      _streamSub = stream.listen(
        (tokenChunk) {
          if (generationId != _generationId ||
              !state.isGenerating ||
              _streamSub == null) {
            return;
          }
          if (tokenChunk.isEmpty) return;
          if (gemmaTtftMs == null) {
            ttftStopwatch.stop();
            gemmaTtftMs = ttftStopwatch.elapsedMilliseconds;
          }
          tokenBuffer.write(tokenChunk);
          // Search replies become visible after citation validation in onDone.
          if (searchEvidencePrompt != null) return;
          if (!hasDisplayedFirstToken) {
            hasDisplayedFirstToken = true;
            _updateMessageText(assistantMsgId, tokenBuffer.toString());
          } else {
            _uiThrottleTimer ??= Timer(const Duration(milliseconds: 48), () {
              _uiThrottleTimer = null;
              if (tokenBuffer.isNotEmpty) {
                _updateMessageText(assistantMsgId, tokenBuffer.toString());
              }
            });
          }
        },
        onError: (err) {
          if (generationId != _generationId ||
              (!state.isGenerating && _streamSub == null)) {
            _uiThrottleTimer?.cancel();
            _uiThrottleTimer = null;
            cleanupVideoTempFrames();
            cleanupVideoSourceCopy();
            return;
          }
          _uiThrottleTimer?.cancel();
          _uiThrottleTimer = null;
          _primedNativeSessionKey = null;
          ref.read(nativeSessionTrackerProvider).reset(sessionKey);
          _resetNativeSession(state.activeConversationId);
          cleanupVideoTempFrames();
          final errStr = err.toString();
          String userFacingError;

          if (errStr.contains('Exceeding the maximum number of tokens') ||
              errStr.contains('too long') ||
              errStr.contains('4096')) {
            userFacingError = hasVideo
                ? 'The video prompt exceeded Gemma\'s 4,096-token limit. Please try a shorter question.'
                : 'The document context for this question exceeded Gemma\'s 4,096-token limit. '
                      'We have dynamically adjusted the context to include only the highest-priority page sections. '
                      'Tip: For large documents, try asking about a specific unit or page (e.g. "Explain Unit 3" or "What is on page 25?").';
          } else if (errStr.contains('not loaded') ||
              errStr.contains('UNINITIALIZED')) {
            userFacingError =
                'Local Gemma 4 E2B model is not loaded in memory. '
                'Please open AI Model Manager to load the model.';
          } else {
            userFacingError = tokenBuffer.isEmpty
                ? 'Inference was interrupted. Please ensure Gemma 4 E2B is loaded in Model Manager and try again.'
                : '${tokenBuffer.toString()}\n\n[Inference interrupted: Please check model status in Model Manager.]';
          }

          _updateMessageText(
            assistantMsgId,
            searchEvidencePrompt != null
                ? (searchFallback ?? SearchAnswerGuard.unverified)
                : userFacingError,
          );
          state = state.copyWith(
            isGenerating: false,
            clearProcessingMessage: true,
          );
          _persist(immediate: true);

          gemmaStopwatch.stop();
          pipelineStopwatch.stop();
          ref
              .read(searchDiagnosticsProvider.notifier)
              .recordTurn(
                SearchDiagnosticTurn(
                  id: 'turn_$generationId',
                  timestamp: now,
                  userQuery: userText,
                  detectedLanguage: detectedLanguageStyle.name,
                  intentType: intentResult.intentType,
                  intentConfidence: intentResult.confidence,
                  shouldSearch: intentResult.shouldSearch,
                  decisionSource: intentResult.decisionSource,
                  classificationReason: intentResult.reason,
                  resolvedLocation: intentResult.resolvedLocation,
                  classifierInvoked: turnClassifierInvoked,
                  classifierLatencyMs: turnClassifierLatencyMs,
                  classifierTimedOut: turnClassifierTimedOut,
                  classifierValidOutput: turnClassifierValidOutput,
                  primaryQuery: turnPrimaryQuery,
                  recoveryQueries: turnRecoveryQueries,
                  executedQueriesCount: turnExecutedQueriesCount,
                  providerInvoked: turnProviderInvoked,
                  searchMobLatencyMs: turnSearchMobLatencyMs,
                  searchMobStatus: turnSearchMobStatus,
                  searchMobStatusCode: turnSearchMobStatusCode,
                  searchMobResultsCount: turnSearchMobResultsCount,
                  resultTitles: turnResultTitles,
                  resultUrls: turnResultUrls,
                  citationMap: {
                    for (final s in (turnSearchSources ?? const <SearchResult>[]))
                      '[${s.index}]': s.url,
                  },
                  searchMobDidYouMean: turnSearchMobDidYouMean,
                  searchMobShowingResultsFor: turnSearchMobShowingResultsFor,
                  sourcePageReaderLatencyMs: turnSourcePageReaderLatencyMs,
                  sourcePagesAttempted: turnSourcePagesAttempted,
                  sourcePagesEnriched: turnSourcePagesEnriched,
                  factsExtractedCount: turnFactsExtractedCount,
                  factCategories: turnFactCategories,
                  hasDirectlySupportedFact: turnHasDirectlySupportedFact,
                  directGroundedAnswerSnippet: turnDirectGroundedAnswer,
                  sufficiencyStatus: turnSufficiencyStatus,
                  sufficiencyReason: turnSufficiencyReason,
                  evidencePromptChars: evidenceChars,
                  estimatedEvidenceTokens: estimatedTokens,
                  searchSourcesCount: turnSearchSources?.length ?? 0,
                  gemmaTtftMs: gemmaTtftMs,
                  gemmaTotalLatencyMs: gemmaStopwatch.elapsedMilliseconds,
                  gemmaTokensGenerated: tokenBuffer.length ~/ 4,
                  finalAnswerSnippet: searchEvidencePrompt != null
                      ? (searchFallback ?? SearchAnswerGuard.unverified)
                      : userFacingError,
                  finalSearchState: state.searchState,
                  totalPipelineLatencyMs: pipelineStopwatch.elapsedMilliseconds,
                  errorMessage: err.toString(),
                ),
              );
        },
        onDone: () {
          if (generationId != _generationId ||
              !state.isGenerating ||
              _streamSub == null) {
            _uiThrottleTimer?.cancel();
            _uiThrottleTimer = null;
            cleanupVideoSourceCopy();
            return;
          }
          _uiThrottleTimer?.cancel();
          _uiThrottleTimer = null;
          SearchValidationDecision? guardDecision;
          String? guardReason;
          bool wasNormalized = false;
          if (searchEvidencePrompt != null) {
            final verdict = const SearchAnswerGuard().validateDetailed(
              _cleanLeadingBotPrefix(tokenBuffer.toString()),
              turnSearchSources ?? const [],
              fallback: searchFallback,
              userQuery: intentResult.query,
              allowGroundedSynthesisOnPromise: true,
              extractedFacts: turnStructuredFacts,
              directGroundedAnswer: turnDirectGroundedAnswer,
            );
            guardDecision = verdict.decision;
            guardReason = verdict.reason;
            wasNormalized = verdict.wasNormalized;
            AppLogger.i(
              'SearchPipeline[gen=$generationId]: validator=${verdict.decision.name} '
              '(${verdict.reason}, normalized=${verdict.wasNormalized})',
              tag: 'SearchPipeline',
            );
            tokenBuffer
              ..clear()
              ..write(verdict.text);
          }

          gemmaStopwatch.stop();
          pipelineStopwatch.stop();
          ref
              .read(searchDiagnosticsProvider.notifier)
              .recordTurn(
                SearchDiagnosticTurn(
                  id: 'turn_$generationId',
                  timestamp: now,
                  userQuery: userText,
                  detectedLanguage: detectedLanguageStyle.name,
                  intentType: intentResult.intentType,
                  intentConfidence: intentResult.confidence,
                  shouldSearch: intentResult.shouldSearch,
                  decisionSource: intentResult.decisionSource,
                  classificationReason: intentResult.reason,
                  resolvedLocation: intentResult.resolvedLocation,
                  classifierInvoked: turnClassifierInvoked,
                  classifierLatencyMs: turnClassifierLatencyMs,
                  classifierTimedOut: turnClassifierTimedOut,
                  classifierValidOutput: turnClassifierValidOutput,
                  primaryQuery: turnPrimaryQuery,
                  recoveryQueries: turnRecoveryQueries,
                  executedQueriesCount: turnExecutedQueriesCount,
                  providerInvoked: turnProviderInvoked,
                  searchMobLatencyMs: turnSearchMobLatencyMs,
                  searchMobStatus: turnSearchMobStatus,
                  searchMobStatusCode: turnSearchMobStatusCode,
                  searchMobResultsCount: turnSearchMobResultsCount,
                  resultTitles: turnResultTitles,
                  resultUrls: turnResultUrls,
                  citationMap: {
                    for (final s in (turnSearchSources ?? const <SearchResult>[]))
                      '[${s.index}]': s.url,
                  },
                  searchMobDidYouMean: turnSearchMobDidYouMean,
                  searchMobShowingResultsFor: turnSearchMobShowingResultsFor,
                  sourcePageReaderLatencyMs: turnSourcePageReaderLatencyMs,
                  sourcePagesAttempted: turnSourcePagesAttempted,
                  sourcePagesEnriched: turnSourcePagesEnriched,
                  factsExtractedCount: turnFactsExtractedCount,
                  factCategories: turnFactCategories,
                  hasDirectlySupportedFact: turnHasDirectlySupportedFact,
                  directGroundedAnswerSnippet: turnDirectGroundedAnswer,
                  sufficiencyStatus: turnSufficiencyStatus,
                  sufficiencyReason: turnSufficiencyReason,
                  evidencePromptChars: evidenceChars,
                  estimatedEvidenceTokens: estimatedTokens,
                  searchSourcesCount: turnSearchSources?.length ?? 0,
                  gemmaTtftMs: gemmaTtftMs,
                  gemmaTotalLatencyMs: gemmaStopwatch.elapsedMilliseconds,
                  gemmaTokensGenerated: tokenBuffer.length ~/ 4,
                  guardDecision: guardDecision,
                  guardReason: guardReason,
                  wasNormalized: wasNormalized,
                  finalAnswerSnippet: tokenBuffer.toString(),
                  finalSearchState: state.searchState,
                  failureCategory: (guardDecision != null &&
                          guardDecision != SearchValidationDecision.accepted &&
                          guardDecision !=
                              SearchValidationDecision.normalizedCitationSyntax &&
                          guardDecision !=
                              SearchValidationDecision
                                  .corroboratedWithoutCitation &&
                          guardDecision !=
                              SearchValidationDecision
                                  .acceptedUncertaintyDisclosure &&
                          guardDecision !=
                              SearchValidationDecision
                                  .synthesizedFromSourcesAfterPromise)
                      ? guardDecision.name
                      : turnSearchFailed
                      ? state.searchState.name
                      : 'none',
                  totalPipelineLatencyMs: pipelineStopwatch.elapsedMilliseconds,
                ),
              );
          if (tokenBuffer.isNotEmpty) {
            _updateMessageText(assistantMsgId, tokenBuffer.toString());
          }
          if (turnSearchFailed || searchEvidencePrompt != null) {
            // Search evidence and failure instructions are scoped to this turn.
            // Do not retain either in the next native-session context.
            _primedNativeSessionKey = null;
            ref.read(nativeSessionTrackerProvider).reset(sessionKey);
            _resetNativeSession(state.activeConversationId);
          } else if (tokenBuffer.isNotEmpty) {
            _primedNativeSessionKey = sessionKey;
            ref
                .read(nativeSessionTrackerProvider)
                .markWarm(
                  sessionKey: sessionKey,
                  systemPrompt: baseSystemPrompt,
                );
          }
          cleanupVideoSourceCopy();
          if (tokenBuffer.isNotEmpty) {
            final cleanedResponse = _cleanLeadingBotPrefix(
              tokenBuffer.toString(),
            );
            final formatted = const MultilingualSpeechFormatter()
                .formatResponse(
                  searchEvidencePrompt != null
                      ? const SearchAnswerGuard().speechText(cleanedResponse)
                      : cleanedResponse,
                  hintStyle: detectedLanguageStyle,
                );
            _updateMessageSpeechMetadata(
              assistantMsgId,
              formatted,
              speechMetadata: conversationalGuidance.speechMetadata,
              searchSources: turnSearchSources,
            );
          }
          if (imagePaths.isNotEmpty &&
              !hasEffectiveVideo &&
              !hasEffectiveDoc &&
              tokenBuffer.isNotEmpty) {
            final imgAttachment = activeAttachments
                .where((a) => a.type == MediaType.image)
                .firstOrNull;
            final imgName =
                imgAttachment?.fileName ??
                (imagePaths.first.split(RegExp(r'[/\\]')).last);
            unawaited(
              ref
                  .read(memoryManagerProvider.notifier)
                  .proposeVisualMemory(
                    userMessage: userText,
                    aiDescription: _cleanLeadingBotPrefix(
                      tokenBuffer.toString(),
                    ),
                    attachmentName: imgName,
                    mode: aiMode,
                    conversationId: state.activeConversationId,
                  ),
            );
          }
          state = state.copyWith(
            isGenerating: false,
            clearProcessingMessage: true,
          );
          _persist(immediate: true);
          if (kDebugMode) {
            AppLogger.i(
              '[PerfTrace] gen=$nativeGeneration conv=$nativeConversation mode=${aiMode.id} totalMs=${pipelineStopwatch.elapsedMilliseconds} '
              'sessionReused=$isContinuingNativeSession '
              'resetReason=$sessionResetReason '
              'sysLen=${systemPrompt.length} '
              'guidLen=${modeGuidance.length} '
              'historyReplayed=${budgetResult.selectedHistory.length} '
              'contextMs=${contextStopwatch?.elapsedMilliseconds ?? 0} '
              'routingMs=${routingStopwatch?.elapsedMilliseconds ?? 0} '
              'searchMs=$turnSearchMobLatencyMs '
              'readerMs=$turnSourcePageReaderLatencyMs '
              'persistMs=$_lastPersistWriteMs '
              'dispatchMs=${dispatchStopwatch?.elapsedMilliseconds ?? 0} '
              'ttftMs=${gemmaTtftMs ?? -1} '
              'genMs=${gemmaStopwatch.elapsedMilliseconds}',
              tag: 'PerfTrace',
            );
          }
        },
      );
      dispatchStopwatch?.stop();
    } catch (e) {
      _uiThrottleTimer?.cancel();
      _uiThrottleTimer = null;
      _primedNativeSessionKey = null;
      ref.read(nativeSessionTrackerProvider).reset(sessionKey);
      _resetNativeSession(state.activeConversationId);
      cleanupVideoTempFrames();
      _updateMessageText(
        assistantMsgId,
        'Unable to start local inference. Please ensure Gemma 4 E2B is loaded in Model Manager.',
      );
      state = state.copyWith(
        isGenerating: false,
        clearProcessingMessage: true,
        searchState: SearchExecutionState.idle,
        clearSearchSources: true,
      );
      await _persist(immediate: true);
    }
  }

  /// Processes large documents in sequential token-bounded batches and combines
  /// compact intermediate summaries for whole-document queries.
  Future<String?> _runStagedDocumentAnalysis({
    required dynamic runtime,
    required DocumentContext document,
    required List<List<DocumentChunk>> batches,
    required String userQuery,
    required String baseSystemPrompt,
    required String sessionKeyBase,
  }) async {
    const budgetManager = ContextBudgetManager();
    final intermediateSummaries = <String>[];
    var highestCoveredPage = 0;

    for (var i = 0; i < batches.length; i++) {
      final batch = batches[i];
      if (batch.isEmpty) continue;
      final startP = batch.first.pageNumber;
      final endP = batch.last.pageNumber;
      if (endP > highestCoveredPage) highestCoveredPage = endP;

      state = state.copyWith(
        processingMessage:
            'Analyzing document section ${i + 1}/${batches.length} (Pages $startP–$endP)...',
      );

      final batchBudget = budgetManager.enforceBudget(
        mode: aiMode,
        systemPrompt: baseSystemPrompt,
        userQuery:
            'Extract key points, important questions, and facts relevant to: $userQuery',
        modeGuidance:
            'Summarize these pages concisely in bullet points with [Page X] citations.',
        candidateChunks: batch,
        history: const [],
        documentFileName: document.fileName,
        totalDocumentPages: document.pageCount,
      );

      try {
        final resp = await runtime.generate(
          prompt: batchBudget.finalPromptForEngine,
          systemPrompt: batchBudget.finalSystemPrompt,
          sessionKey: '$sessionKeyBase:stage_$i',
        );
        final summaryText = (resp.text as String).trim();
        if (summaryText.isNotEmpty) {
          intermediateSummaries.add(
            '[Section ${i + 1}: Pages $startP–$endP]\n$summaryText',
          );
        }
      } catch (e) {
        AppLogger.w(
          'Staged batch $i failed, falling back: $e',
          tag: 'ModeChat',
        );
        return null;
      }
    }

    if (intermediateSummaries.isEmpty) return null;

    final coverageNote = highestCoveredPage < document.pageCount
        ? 'Note: Processed pages 1–$highestCoveredPage of ${document.pageCount} total pages in ${batches.length} staged batches. Use the Page Range selector on the attachment to analyze later pages.'
        : 'Processed all ${document.pageCount} pages in ${batches.length} staged batches.';

    return '<staged_document_summaries file="${document.fileName}" total_pages="${document.pageCount}">\n'
        '$coverageNote\n\n'
        '${intermediateSummaries.join('\n\n')}\n'
        '</staged_document_summaries>';
  }

  void _resetNativeSession(String conversationId) {
    final key = '${aiMode.id}:$conversationId';
    if (_primedNativeSessionKey == key) {
      _primedNativeSessionKey = null;
    }
    ref.read(nativeSessionTrackerProvider).reset(key);
    final runtime = ref.read(aiRuntimeServiceProvider);
    if (runtime is GemmaEngine) {
      unawaited(runtime.closeSession(key));
    }
  }

  void cancelGeneration() {
    _generationId++;
    _searchCancellation?.cancel();
    _uiThrottleTimer?.cancel();
    _uiThrottleTimer = null;
    _streamSub?.cancel();
    _streamSub = null;
    _primedNativeSessionKey = null;
    _resetNativeSession(state.activeConversationId);
    state = state.copyWith(
      isGenerating: false,
      clearProcessingMessage: true,
      searchState: state.searchState.isSearching
          ? SearchExecutionState.searchCancelled
          : SearchExecutionState.idle,
      clearSearchSources: true,
      clearSearchError: true,
    );
    _persist();
  }

  /// Retries the most recent failed live web search cleanly without requiring app restart.
  Future<void> retryLastSearch() async {
    final query = state.lastFailedSearchQuery?.trim();
    if (query == null || query.isEmpty || state.isGenerating) return;
    state = state.copyWith(
      searchState: SearchExecutionState.idle,
      clearSearchError: true,
      clearFailedSearchQuery: true,
    );
    await sendMessage(query, forceSearch: true);
  }

  void startNewChat({String? title}) {
    _generationId++;
    _searchCancellation?.cancel();
    _hasMutatedSinceBuild = true;
    _uiThrottleTimer?.cancel();
    _uiThrottleTimer = null;
    _streamSub?.cancel();
    _streamSub = null;
    _primedNativeSessionKey = null;
    _resetNativeSession(state.activeConversationId);

    final prevVideo = state.activeConversation?.activeVideo;
    if (prevVideo != null) {
      unawaited(
        ref.read(videoProcessingServiceProvider).disposeVideo(prevVideo),
      );
    }

    final now = DateTime.now();
    final newId = '${aiMode.id}_${now.microsecondsSinceEpoch}';
    final newSession = ConversationSession(
      id: newId,
      mode: aiMode,
      title: title ?? defaultTitle,
      messages: const [],
      createdAt: now,
      updatedAt: now,
    );

    state = state.copyWith(
      activeConversationId: newId,
      conversations: [newSession, ...state.conversations],
      isGenerating: false,
      searchState: SearchExecutionState.idle,
      clearSearchSources: true,
      pendingAttachments: const [],
      clearAttachmentError: true,
      clearProcessingMessage: true,
    );
    _persist(immediate: true);
  }

  void selectConversation(String conversationId) {
    if (conversationId == state.activeConversationId) return;
    _searchCancellation?.cancel();
    _hasMutatedSinceBuild = true;
    _uiThrottleTimer?.cancel();
    _uiThrottleTimer = null;
    _streamSub?.cancel();
    _streamSub = null;
    _resetNativeSession(state.activeConversationId);

    state = state.copyWith(
      activeConversationId: conversationId,
      isGenerating: false,
      searchState: SearchExecutionState.idle,
      clearSearchSources: true,
      pendingAttachments: const [],
      clearAttachmentError: true,
      clearProcessingMessage: true,
    );
    _persist(immediate: true);
  }

  void renameConversation(String conversationId, String newTitle) {
    _hasMutatedSinceBuild = true;
    final trimmed = newTitle.trim();
    if (trimmed.isEmpty) return;

    final updated = state.conversations.map((c) {
      if (c.id == conversationId) {
        return c.copyWith(title: trimmed, updatedAt: DateTime.now());
      }
      return c;
    }).toList();

    state = state.copyWith(conversations: updated);
    _persist(immediate: true);
  }

  void deleteConversation(String conversationId) {
    if (conversationId == state.activeConversationId) cancelGeneration();
    _hasMutatedSinceBuild = true;
    _resetNativeSession(conversationId);
    final target = state.conversations
        .where((c) => c.id == conversationId)
        .firstOrNull;
    if (target?.activeVideo != null) {
      unawaited(
        ref
            .read(videoProcessingServiceProvider)
            .disposeVideo(target!.activeVideo!),
      );
    }

    final updated = state.conversations
        .where((c) => c.id != conversationId)
        .toList();

    if (updated.isEmpty) {
      startNewChat();
      return;
    }

    final newActiveId = state.activeConversationId == conversationId
        ? updated.first.id
        : state.activeConversationId;

    state = state.copyWith(
      conversations: updated,
      activeConversationId: newActiveId,
      isGenerating: state.activeConversationId == conversationId
          ? false
          : state.isGenerating,
    );
    _persist(immediate: true);
  }

  void clearCurrentConversation() {
    _searchCancellation?.cancel();
    _hasMutatedSinceBuild = true;
    _uiThrottleTimer?.cancel();
    _uiThrottleTimer = null;
    _streamSub?.cancel();
    _streamSub = null;
    _resetNativeSession(state.activeConversationId);

    final updated = state.conversations.map((c) {
      if (c.id == state.activeConversationId) {
        return c.copyWith(messages: const [], updatedAt: DateTime.now());
      }
      return c;
    }).toList();

    state = state.copyWith(
      conversations: updated,
      isGenerating: false,
      searchState: SearchExecutionState.idle,
      clearSearchSources: true,
      pendingAttachments: const [],
      clearAttachmentError: true,
      clearProcessingMessage: true,
    );
    _persist(immediate: true);
  }

  void _appendMessageToActive(
    ChatMessage msg, {
    String? candidateTitle,
    bool persist = true,
  }) {
    final activeId = state.activeConversationId;
    final idx = state.conversations.indexWhere((s) => s.id == activeId);
    if (idx == -1) return;

    final session = state.conversations[idx];
    final messages = [...session.messages, msg];
    var title = session.title;
    if ((session.title == defaultTitle ||
            session.title.startsWith('New ') ||
            session.title.startsWith('Companion Chat') ||
            session.title.startsWith('AI Chat')) &&
        candidateTitle != null &&
        candidateTitle.trim().isNotEmpty) {
      final words = candidateTitle.trim().split(' ').take(5).join(' ');
      title = words.length > 30 ? '${words.substring(0, 30)}...' : words;
    }

    final updated = List.of(state.conversations);
    updated[idx] = session.copyWith(
      messages: messages,
      title: title,
      updatedAt: DateTime.now(),
    );

    state = state.copyWith(conversations: updated);
    if (persist) {
      _persist();
    }
  }

  String _cleanLeadingBotPrefix(String text) {
    if (text.isEmpty) return text;
    try {
      final config = ref.read(promptConfigurationProvider);
      final customName = config.companionName.trim();
      final nameRegex = customName.isNotEmpty
          ? 'aria|assistant|gemma|model|${RegExp.escape(customName)}'
          : 'aria|assistant|gemma|model';
      final regExp = RegExp('^\\s*($nameRegex)\\s*:\\s*', caseSensitive: false);
      return text.replaceFirst(regExp, '');
    } catch (_) {
      final regExp = RegExp(
        r'^\s*(aria|assistant|gemma|model)\s*:\s*',
        caseSensitive: false,
      );
      return text.replaceFirst(regExp, '');
    }
  }

  void _updateMessageText(String messageId, String newText) {
    final cleanedText = _cleanLeadingBotPrefix(newText);
    final activeId = state.activeConversationId;
    final convIdx = state.conversations.indexWhere((s) => s.id == activeId);
    if (convIdx == -1) return;

    final session = state.conversations[convIdx];
    final msgs = session.messages;
    if (msgs.isEmpty) return;

    // Fast path: streaming always updates the latest assistant message.
    final msgIdx = msgs.last.id == messageId
        ? msgs.length - 1
        : msgs.indexWhere((m) => m.id == messageId);
    if (msgIdx == -1) return;

    final existing = msgs[msgIdx];
    if (existing.text == cleanedText) return;

    final updatedMessages = List<ChatMessage>.of(msgs);
    updatedMessages[msgIdx] = existing.copyWith(text: cleanedText);

    final updatedConversations = List.of(state.conversations);
    updatedConversations[convIdx] = session.copyWith(
      messages: updatedMessages,
      updatedAt: DateTime.now(),
    );

    state = state.copyWith(conversations: updatedConversations);
  }

  void _updateMessageSpeechMetadata(
    String messageId,
    FormattedAiResponse formatted, {
    ExpressiveSpeechMetadata? speechMetadata,
    List<SearchResult>? searchSources,
  }) {
    final activeId = state.activeConversationId;
    final updated = state.conversations.map((session) {
      if (session.id == activeId) {
        final messages = session.messages.map((m) {
          if (m.id == messageId) {
            return m.copyWith(
              speechText: formatted.speechText,
              detectedLanguage: formatted.detectedLanguage.name,
              conversionStatus: formatted.conversionStatus.name,
              speechMetadata: speechMetadata,
              searchSources: searchSources,
            );
          }
          return m;
        }).toList();
        return session.copyWith(messages: messages);
      }
      return session;
    }).toList();

    state = state.copyWith(conversations: updated);
  }
}
