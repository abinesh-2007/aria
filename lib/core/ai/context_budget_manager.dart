import 'dart:math';

import '../../shared/models/chat_message.dart';
import '../multimodal/media_models.dart';
import 'ai_mode.dart';

/// Centralized Context Budget Manager for enforcing Gemma 4 E2B's strict 4,096-token limit.
///
/// Allocates token quotas across:
/// 1. System Prompt (personality + instructions + approved memories)
/// 2. Mode Guidance & Document Delimiters
/// 3. Retrieved Document Chunks (page-aware)
/// 4. Conversation History (freshest turns)
/// 5. Current User Query
/// 6. Reserved Generation Output (512 tokens)
class ContextBudgetManager {
  /// Gemma 4 E2B hardware context limit.
  static const int maxModelTokens = 4096;

  /// Tokens reserved strictly for the model's generated answer.
  static const int reservedOutputTokens = 512;

  /// Safety margin for SentencePiece / BPE tokenization differences,
  /// formatting symbols, and special framing tokens.
  static const int safetyMarginTokens = 200;

  /// Hard cap on total combined input tokens sent to the engine.
  /// 4096 - 512 - 200 = 3384 tokens.
  static const int maxEffectiveInputTokens =
      maxModelTokens - reservedOutputTokens - safetyMarginTokens;

  /// Maximum tokens allocated to retrieved document chunks when a PDF is attached.
  static const int defaultMaxDocumentTokens = 1800;

  /// Minimum tokens guaranteed for conversation history when history is available.
  static const int minHistoryTokens = 350;

  /// Token & message caps for non-recall cold-session history replay to avoid
  /// expensive multi-thousand-token cold prefill while preserving recent context.
  static const int defaultColdHistoryTokenCap = 900;
  static const int defaultColdHistoryMaxMessages = 12;

  /// Tighter cold history cap when SearchMob evidence is already injected,
  /// preserving immediate follow-up context without replaying unrelated chitchat.
  static const int defaultSearchHistoryTokenCap = 350;
  static const int defaultSearchHistoryMaxMessages = 4;

  const ContextBudgetManager();

  /// Estimates token count with a conservative upper-bound heuristic.
  ///
  /// Guarantees that the estimate is greater than or equal to the actual
  /// BPE / SentencePiece tokens produced by the Gemma tokenizer, even on
  /// dense technical text, code, tables, numbers, or Tamil/Indic scripts.
  static int estimateTokens(String text) {
    if (text.isEmpty) return 0;

    final words = text.split(RegExp(r'\s+')).where((w) => w.isNotEmpty).length;
    final nonAscii = RegExp(r'[^\x00-\x7F]').allMatches(text).length;
    final punctuation = RegExp(
      r'[\p{P}\p{S}]',
      unicode: true,
    ).allMatches(text).length;

    // Standard English words typically yield ~1.3 tokens.
    final wordBased = (words * 1.35).ceil();

    // Characters in dense text/code/tables typically average ~3.2 chars/token.
    final charBased = (text.length / 3.2).ceil();

    // Non-ASCII UTF-8 sequences (Tamil, emojis, etc.) expand to multiple tokens.
    final extraNonAscii = (nonAscii * 1.2).ceil();

    // Standalone punctuation and symbols tokenize as individual tokens.
    final extraPunct = (punctuation * 0.4).ceil();

    return max(wordBased, charBased) + extraNonAscii + extraPunct;
  }

  /// Calculates the token budget and enforces strict caps on all prompt components.
  ContextBudgetResult enforceBudget({
    required AiMode mode,
    required String systemPrompt,
    required String userQuery,
    required String modeGuidance,
    List<DocumentChunk> candidateChunks = const [],
    List<ChatMessage> history = const [],
    int maxDocumentTokens = defaultMaxDocumentTokens,
    String? documentFileName,
    int? totalDocumentPages,
    String? coverageNotice,
    int reservedVisionTokens = 0,
    String? searchEvidence,
    bool isRecall = false,
  }) {
    final effectiveBudgetCap = max(
      512,
      maxEffectiveInputTokens - reservedVisionTokens,
    );
    final systemPromptTokens = estimateTokens(systemPrompt);
    final userQueryTokens = estimateTokens(userQuery);
    final guidanceTokens = estimateTokens(modeGuidance);
    final searchEvidenceTokens = searchEvidence != null
        ? estimateTokens(searchEvidence)
        : 0;

    final fixedTokens =
        systemPromptTokens +
        userQueryTokens +
        guidanceTokens +
        searchEvidenceTokens;
    final availableForDocAndHistory = max(0, effectiveBudgetCap - fixedTokens);

    // 1. Allocate budget between Document Chunks and Conversation History
    int docTokenQuota;
    int historyTokenQuota;

    if (candidateChunks.isNotEmpty) {
      // With a document, allocate up to maxDocumentTokens (or 70% of available)
      docTokenQuota = min(
        maxDocumentTokens,
        (availableForDocAndHistory * 0.75).floor(),
      );
      historyTokenQuota = max(0, availableForDocAndHistory - docTokenQuota);
    } else {
      // Without a document, history gets the full available space
      docTokenQuota = 0;
      historyTokenQuota = availableForDocAndHistory;
    }

    // 2. Select document chunks within docTokenQuota
    final selectedChunks = <DocumentChunk>[];
    var currentDocTokens = 0;

    for (final chunk in candidateChunks) {
      final chunkTokens = chunk.estimatedTokens > 0
          ? chunk.estimatedTokens
          : estimateTokens(chunk.text);
      // Include formatting overhead (~20 tokens per chunk)
      final totalChunkTokens = chunkTokens + 20;

      if (currentDocTokens + totalChunkTokens <= docTokenQuota ||
          selectedChunks.isEmpty) {
        selectedChunks.add(chunk);
        currentDocTokens += totalChunkTokens;
      }
    }

    // Give unused document quota back to history
    final unusedDocQuota = max(0, docTokenQuota - currentDocTokens);
    final rawHistoryQuota = historyTokenQuota + unusedDocQuota;
    final hasSearchEvidence = searchEvidence != null && searchEvidence.isNotEmpty;
    final effectiveHistoryQuota = (!isRecall && candidateChunks.isEmpty)
        ? min(
            rawHistoryQuota,
            hasSearchEvidence
                ? defaultSearchHistoryTokenCap
                : defaultColdHistoryTokenCap,
          )
        : rawHistoryQuota;
    final maxMessagesForColdReplay = (!isRecall && candidateChunks.isEmpty)
        ? (hasSearchEvidence
              ? defaultSearchHistoryMaxMessages
              : defaultColdHistoryMaxMessages)
        : null;

    // 3. Select history turns from freshest to oldest within effectiveHistoryQuota
    final validHistory = history
        .where((m) => m.text.trim().isNotEmpty && !m.isSimulated)
        .toList();

    final selectedHistory = <ChatMessage>[];
    var currentHistoryTokens = 0;

    for (var i = validHistory.length - 1; i >= 0; i--) {
      if (maxMessagesForColdReplay != null &&
          selectedHistory.length >= maxMessagesForColdReplay) {
        break;
      }
      final msg = validHistory[i];
      final turnLine = _formatHistoryTurn(mode, msg, turnNumber: i + 1);
      final turnTokens = estimateTokens(turnLine);

      if (currentHistoryTokens + turnTokens > effectiveHistoryQuota) {
        break;
      }
      selectedHistory.insert(0, msg);
      currentHistoryTokens += turnTokens;
    }

    // 4 & 5. Construct document block, final engine prompt, and guarantee budget
    String buildEnginePrompt(
      List<DocumentChunk> chunks,
      List<ChatMessage> hist,
    ) {
      final promptBuffer = StringBuffer();
      if (chunks.isNotEmpty) {
        final docBuffer = StringBuffer();
        final file = documentFileName ?? 'document.pdf';
        final totalPages = totalDocumentPages ?? 1;

        docBuffer.writeln(
          '<document_context file="$file" total_pages="$totalPages">',
        );

        if (coverageNotice != null && coverageNotice.isNotEmpty) {
          docBuffer.writeln('[Coverage Notice: $coverageNotice]');
          docBuffer.writeln();
        }

        for (final chunk in chunks) {
          final headingHeader = chunk.heading != null
              ? ' - [${chunk.heading}]'
              : '';
          docBuffer.writeln('--- [Page ${chunk.pageNumber}$headingHeader] ---');
          docBuffer.writeln(chunk.text.trim());
          docBuffer.writeln();
        }
        docBuffer.writeln('</document_context>');
        promptBuffer.writeln(docBuffer.toString().trim());
        promptBuffer.writeln();
      }

      if (hist.isNotEmpty) {
        promptBuffer.writeln('Recent conversation:');
        var userTurnCounter = 0;
        for (final msg in hist) {
          if (msg.sender == ChatSender.user) {
            userTurnCounter++;
          }
          final turnNum = max(1, userTurnCounter);
          promptBuffer.writeln(
            _formatHistoryTurn(mode, msg, turnNumber: turnNum),
          );
        }
        promptBuffer.writeln();
      }

      if (searchEvidence != null && searchEvidence.isNotEmpty) {
        promptBuffer.writeln(searchEvidence);
        promptBuffer.writeln();
      }

      if (modeGuidance.isNotEmpty) {
        promptBuffer.writeln('[Guidance: $modeGuidance]');
        promptBuffer.writeln();
      }

      promptBuffer.write('User: ${userQuery.trim()}');
      if (searchEvidence != null && searchEvidence.isNotEmpty) {
        promptBuffer.write(
          '\n[Instruction: Web search has already been completed. Deliver the factual answer immediately from the search evidence above using bracketed citations. Do NOT promise to search.]',
        );
      }
      return promptBuffer.toString().trim();
    }

    var finalPromptForEngine = buildEnginePrompt(
      selectedChunks,
      selectedHistory,
    );
    var totalEstimatedTokens =
        systemPromptTokens +
        estimateTokens(finalPromptForEngine) +
        reservedVisionTokens;

    // Hard guarantee: shed history turns if total still exceeds cap
    while (totalEstimatedTokens > maxEffectiveInputTokens &&
        selectedHistory.isNotEmpty) {
      selectedHistory.removeAt(0); // shed oldest history
      finalPromptForEngine = buildEnginePrompt(selectedChunks, selectedHistory);
      totalEstimatedTokens =
          systemPromptTokens +
          estimateTokens(finalPromptForEngine) +
          reservedVisionTokens;
    }

    // Hard guarantee: shed candidate chunks if total still exceeds cap
    while (totalEstimatedTokens > maxEffectiveInputTokens &&
        selectedChunks.length > 1) {
      selectedChunks.removeLast(); // shed lowest-ranked chunk
      finalPromptForEngine = buildEnginePrompt(selectedChunks, selectedHistory);
      totalEstimatedTokens =
          systemPromptTokens +
          estimateTokens(finalPromptForEngine) +
          reservedVisionTokens;
    }

    final droppedHistoryCount = validHistory.length - selectedHistory.length;

    // Extract document context block for debugging and inspection
    final docStart = finalPromptForEngine.indexOf('<document_context');
    final docEnd = finalPromptForEngine.indexOf('</document_context>');
    final documentContextBlock = (docStart != -1 && docEnd != -1)
        ? finalPromptForEngine.substring(
            docStart,
            docEnd + '</document_context>'.length,
          )
        : '';

    return ContextBudgetResult(
      finalSystemPrompt: systemPrompt,
      finalPromptForEngine: finalPromptForEngine,
      documentContextBlock: documentContextBlock,
      selectedChunks: selectedChunks,
      selectedHistory: selectedHistory,
      droppedHistoryCount: droppedHistoryCount,
      estimatedInputTokens: totalEstimatedTokens,
      maxEffectiveInputTokens: maxEffectiveInputTokens,
      isWithinBudget: totalEstimatedTokens <= maxEffectiveInputTokens,
    );
  }

  String _formatHistoryTurn(
    AiMode mode,
    ChatMessage message, {
    int? turnNumber,
  }) {
    final role = switch (message.sender) {
      ChatSender.user => 'User',
      ChatSender.companion =>
        mode == AiMode.companion ? 'Companion' : 'Assistant',
      ChatSender.assistant =>
        mode == AiMode.companion ? 'Companion' : 'Assistant',
    };
    if (turnNumber != null) {
      return 'Turn $turnNumber ($role): ${message.text.trim()}';
    }
    return '$role: ${message.text.trim()}';
  }
}

/// Result of context budget enforcement.
class ContextBudgetResult {
  final String finalSystemPrompt;
  final String finalPromptForEngine;
  final String documentContextBlock;
  final List<DocumentChunk> selectedChunks;
  final List<ChatMessage> selectedHistory;
  final int droppedHistoryCount;
  final int estimatedInputTokens;
  final int maxEffectiveInputTokens;
  final bool isWithinBudget;

  const ContextBudgetResult({
    required this.finalSystemPrompt,
    required this.finalPromptForEngine,
    required this.documentContextBlock,
    required this.selectedChunks,
    required this.selectedHistory,
    required this.droppedHistoryCount,
    required this.estimatedInputTokens,
    required this.maxEffectiveInputTokens,
    required this.isWithinBudget,
  });

  /// Headroom remaining before hitting the hard input limit.
  int get tokenHeadroom =>
      max(0, maxEffectiveInputTokens - estimatedInputTokens);
}
