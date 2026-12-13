import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:syncfusion_flutter_pdf/pdf.dart';
import 'package:ai_companion/core/ai/ai_mode.dart';
import 'package:ai_companion/core/ai/context_budget_manager.dart';
import 'package:ai_companion/core/ai/conversation_repository.dart';
import 'package:ai_companion/core/multimodal/document_context_retriever.dart';
import 'package:ai_companion/core/multimodal/document_processing_service.dart';
import 'package:ai_companion/core/multimodal/media_models.dart';
import 'package:ai_companion/core/services/ai_runtime_service.dart';
import 'package:ai_companion/features/ai_models/domain/ai_response.dart';
import 'package:ai_companion/features/ai_models/presentation/controllers/model_manager_controller.dart';
import 'package:ai_companion/features/ai_chat/presentation/controllers/ai_chat_controller.dart';
import 'package:ai_companion/features/companion/presentation/controllers/companion_chat_controller.dart';
import 'package:ai_companion/shared/models/chat_message.dart';

/// Mock runtime for testing token budgets, streaming, and error mapping
class MockOverflowTestAiRuntime implements AIRuntimeService {
  bool loaded = true;
  bool visionReady = true;
  bool shouldThrowOverflow = false;
  String? lastPrompt;
  String? lastSystemPrompt;
  final List<String> recordedPrompts = [];

  @override
  bool get isModelLoaded => loaded;

  @override
  bool get isVisionReady => visionReady;

  @override
  String get visionState => 'ready';

  @override
  String? get visionFailureReason => null;

  @override
  String? get activeSessionKey => 'test-session';

  @override
  Stream<String> generateStream({
    void Function(int generation, int conversation)? onNativeTrace,
    required String prompt,
    String? systemPrompt,
    String? sessionKey,
    List<List<int>>? imageBytes,
    List<List<int>>? audioBytes,
    List<String>? imagePaths,
  }) async* {
    lastPrompt = prompt;
    lastSystemPrompt = systemPrompt;
    recordedPrompts.add(prompt);

    if (shouldThrowOverflow) {
      throw Exception(
        'Input token ids are too long. Exceeding the maximum number of tokens allowed: 5486 >= 4096',
      );
    }

    yield 'Answer based on the relevant pages.';
  }

  @override
  Future<AiResponse> generate({
    required String prompt,
    String? systemPrompt,
    String? sessionKey,
    List<String>? imagePaths,
  }) async {
    lastPrompt = prompt;
    lastSystemPrompt = systemPrompt;
    recordedPrompts.add(prompt);
    return const AiResponse(
      text: 'Answer based on the relevant pages.',
      latencyMs: 12,
      tokensGenerated: 6,
    );
  }

  @override
  Future<Map<String, dynamic>> getStatus() async => {'isLoaded': loaded};

  @override
  Future<Map<String, dynamic>> getStorageInfo() async => {};

  @override
  Future<String> getModelDirectory() async => '/mock/models';

  @override
  Future<bool> initializeModel({
    required String modelPath,
    String backend = 'CPU',
  }) async {
    loaded = true;
    return true;
  }

  @override
  Future<bool> unloadModel() async {
    loaded = false;
    return true;
  }

  @override
  Future<Map<String, dynamic>> validateModel(String modelPath) async => {
    'isValid': true,
  };
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempDir;

  setUpAll(() {
    tempDir = Directory.systemTemp.createTempSync('pdf_overflow_test_');
  });

  tearDownAll(() {
    try {
      if (tempDir.existsSync()) {
        tempDir.deleteSync(recursive: true);
      }
    } catch (_) {}
  });

  File createTestPdf({
    required String fileName,
    required List<String> pageTexts,
  }) {
    final doc = PdfDocument();
    for (final text in pageTexts) {
      final page = doc.pages.add();
      if (text.isNotEmpty) {
        page.graphics.drawString(
          text,
          PdfStandardFont(PdfFontFamily.helvetica, 12),
          bounds: const Rect.fromLTWH(0, 0, 400, 600),
        );
      }
    }
    final bytes = doc.saveAsBytesSync();
    doc.dispose();
    final file = File('${tempDir.path}/$fileName');
    file.writeAsBytesSync(bytes);
    return file;
  }

  /// Helper to build a synthetic 137-page document index with 5 units
  DocumentIndex create137PageDocumentIndex() {
    final chunks = <DocumentChunk>[];
    final outline = <DocumentOutlineEntry>[
      const DocumentOutlineEntry(
        title: 'Unit 1: Introduction & Kinematics',
        startPage: 1,
        endPage: 25,
      ),
      const DocumentOutlineEntry(
        title: 'Unit 2: Dynamics & Force Analysis',
        startPage: 26,
        endPage: 55,
      ),
      const DocumentOutlineEntry(
        title: 'Unit 3: Thermodynamics & Heat Transfer',
        startPage: 56,
        endPage: 85,
      ),
      const DocumentOutlineEntry(
        title: 'Unit 4: Fluid Mechanics & Pressure',
        startPage: 86,
        endPage: 110,
      ),
      const DocumentOutlineEntry(
        title: 'Unit 5: Review, Question Bank & Exam Prep',
        startPage: 111,
        endPage: 137,
      ),
    ];

    var chunkCounter = 0;
    for (var page = 1; page <= 137; page++) {
      String unitName;
      String content;

      if (page <= 25) {
        unitName = 'Unit 1: Introduction & Kinematics';
        content =
            'Page $page covers kinematic displacement vectors, velocity profiles, and rotational trajectories.';
      } else if (page <= 55) {
        unitName = 'Unit 2: Dynamics & Force Analysis';
        content =
            'Page $page covers Newton force equations, friction coefficients, tension forces, and momentum equilibrium.';
      } else if (page <= 85) {
        unitName = 'Unit 3: Thermodynamics & Heat Transfer';
        if (page == 60) {
          content =
              'Unit 3 Key Questions: 1. Explain the Second Law of Thermodynamics (16 marks). 2. Define Carnot engine efficiency (2 marks). 3. Derive entropy change for ideal gas.';
        } else if (page == 75) {
          content =
              'Unit 3 Review and Important Problems: Heat conduction across composite walls, Fourier Law, Nusselt number calculations.';
        } else {
          content =
              'Page $page covers thermodynamic cycles, Rankine cycles, enthalpy calculations, and adiabatic expansions in Unit 3.';
        }
      } else if (page <= 110) {
        unitName = 'Unit 4: Fluid Mechanics & Pressure';
        content =
            'Page $page covers Navier-Stokes equations, Reynolds numbers, boundary layer thickness, and laminar flow.';
      } else {
        unitName = 'Unit 5: Review, Question Bank & Exam Prep';
        content =
            'Page $page: Comprehensive Question Bank. Important 2-mark and 16-mark questions covering all engineering syllabus modules.';
      }

      final estTokens = ContextBudgetManager.estimateTokens(content);
      chunks.add(
        DocumentChunk(
          id: 'chunk_p${page}_0',
          pageNumber: page,
          chunkIndex: chunkCounter++,
          text: content,
          estimatedTokens: estTokens,
          heading: unitName,
        ),
      );
    }

    return DocumentIndex(
      fileName: 'engineering_textbook_137pages.pdf',
      totalPages: 137,
      chunks: chunks,
      outline: outline,
    );
  }

  group('Phase 6 Prompt 3.1: Page-Aware Document Retrieval & Ranking', () {
    late DocumentIndex docIndex;
    late DocumentContext docContext;
    const retriever = DocumentContextRetriever();

    setUp(() {
      docIndex = create137PageDocumentIndex();
      docContext = DocumentContext(
        fileName: docIndex.fileName,
        fileSizeBytes: 12500000,
        pageCount: 137,
        pages: const [],
        documentIndex: docIndex,
      );
    });

    test('1. 137-page PDF index contains chunks across all units', () {
      expect(docIndex.totalPages, 137);
      expect(docIndex.chunks.length, 137);
      expect(docIndex.outline.length, 5);
      expect(docIndex.chunks.first.pageNumber, 1);
      expect(docIndex.chunks.last.pageNumber, 137);
    });

    test(
      '2. Unit-specific query retrieves only matching unit chunks without dumping 137 pages',
      () {
        final result = retriever.retrieveContext(
          document: docContext,
          userQuery: 'What are the important questions in Unit 3?',
        );

        expect(result.hasRelevantMatches, isTrue);
        expect(result.chunks.isNotEmpty, isTrue);
        // Ensure retrieved chunks do not exceed configured max
        expect(result.chunks.length, lessThanOrEqualTo(8));

        // Every retrieved chunk must come from Unit 3 (pages 56-85)
        for (final chunk in result.chunks) {
          expect(chunk.pageNumber, inInclusiveRange(56, 85));
          expect(chunk.heading, contains('Unit 3'));
        }

        // Must prioritize page 60 where questions are explicitly listed
        final hasPage60 = result.chunks.any((c) => c.pageNumber == 60);
        expect(hasPage60, isTrue);

        // Formatted context block includes Unit 3 and [Page 60]
        expect(result.contextBlock, contains('[Page 60'));
        expect(result.contextBlock, contains('Unit 3'));
      },
    );

    test('3. Specific page query targets exact requested page', () {
      final result = retriever.retrieveContext(
        document: docContext,
        userQuery: 'Explain page 25 of this document',
      );

      expect(result.hasRelevantMatches, isTrue);
      expect(result.chunks.length, 1);
      expect(result.chunks.first.pageNumber, 25);
      expect(result.contextBlock, contains('[Page 25'));
      expect(result.contextBlock, contains('displacement vectors'));
    });

    test(
      '4. Comparative query selects representative chunks from both target topics',
      () {
        final result = retriever.retrieveContext(
          document: docContext,
          userQuery:
              'Compare kinematic displacement in Unit 1 and friction forces in Unit 2',
        );

        expect(result.hasRelevantMatches, isTrue);
        final pageNumbers = result.chunks.map((c) => c.pageNumber).toSet();

        // Chunks from Unit 1 (pages 1-25) and Unit 2 (pages 26-55) should both be present
        final hasUnit1 = pageNumbers.any((p) => p <= 25);
        final hasUnit2 = pageNumbers.any((p) => p >= 26 && p <= 55);
        expect(hasUnit1, isTrue);
        expect(hasUnit2, isTrue);
      },
    );

    test(
      '5. Global overview query samples document units with explicit coverage disclosure',
      () {
        final result = retriever.retrieveContext(
          document: docContext,
          userQuery:
              'Give me a summary of all 2-mark and 16-mark important questions in this entire PDF',
        );

        expect(result.hasRelevantMatches, isTrue);
        // Must provide explicit coverage notice
        expect(result.coverageNotice, isNotNull);
        expect(result.coverageNotice, contains('Sampled key sections across'));
        expect(
          result.coverageNotice,
          contains('For detailed answers on a specific chapter or page'),
        );

        // Context block contains the coverage notice
        expect(result.contextBlock, contains('[Coverage Notice:'));
      },
    );

    test(
      '6. Completely irrelevant query produces graceful fallback suggesting outline units',
      () {
        final result = retriever.retrieveContext(
          document: docContext,
          userQuery:
              'Tell me about cellular biology mitochondria and DNA transcription',
        );

        expect(result.hasRelevantMatches, isFalse);
        expect(result.fallbackMessage, isNotNull);
        expect(
          result.fallbackMessage,
          contains("couldn't find specific information matching"),
        );
        expect(
          result.fallbackMessage,
          contains('Available document sections:'),
        );
      },
    );
  });

  group('Phase 6 Prompt 3.1: Context Budget Manager & Overflow Guard', () {
    const budgetManager = ContextBudgetManager();

    test('1. Upper-bound token estimator accurately bounds text complexity', () {
      const simpleEnglish = 'This is a straightforward engineering sentence.';
      final estEnglish = ContextBudgetManager.estimateTokens(simpleEnglish);
      expect(estEnglish, greaterThan(0));
      expect(estEnglish, greaterThanOrEqualTo(simpleEnglish.split(' ').length));

      // UTF-8 non-ASCII characters & complex symbols receive conservative multiplier
      const complexText =
          '∫(∂f/∂x)dx = ∑_{i=1}^n [λ_i · θ_i] → 100% ⚡ 🚀 α, β, γ';
      final estComplex = ContextBudgetManager.estimateTokens(complexText);
      expect(estComplex, greaterThan(complexText.split(' ').length * 1.5));
    });

    test(
      '2. Centralized budget strictly caps total tokens under 3,384 effective input tokens',
      () {
        final docIndex = create137PageDocumentIndex();

        // Simulate 60 historical conversation turns so history exceeds available quota
        final history = <ChatMessage>[];
        for (var i = 0; i < 60; i++) {
          history.add(
            ChatMessage(
              id: 'hist_$i',
              text:
                  'Turn $i: This is a verbose and extended historical conversation message discussing detailed mechanical engineering principles, thermodynamics, fluid dynamics equations, and kinematic trajectory analysis.',
              sender: i.isEven ? ChatSender.user : ChatSender.companion,
              timestamp: DateTime.now().subtract(Duration(minutes: 60 - i)),
            ),
          );
        }

        const longSystemPrompt =
            'You are Aria, an advanced and warmly conversational AI companion. '
            'You have personal memories and adhere to user preferences. '
            'Always be helpful, supportive, and cite sources accurately.';

        const userQuery =
            'What are all the important derivations and formulas in Unit 3 thermodynamics?';
        const modeGuidance =
            'Cite page numbers like [Page X] for factual statements.';

        // Attempt to pass all 137 chunks into budget manager
        final budgetResult = budgetManager.enforceBudget(
          mode: AiMode.companion,
          systemPrompt: longSystemPrompt,
          userQuery: userQuery,
          modeGuidance: modeGuidance,
          candidateChunks: docIndex.chunks,
          history: history,
          documentFileName: docIndex.fileName,
          totalDocumentPages: docIndex.totalPages,
        );

        // Verification of strict invariants
        expect(budgetResult.isWithinBudget, isTrue);
        expect(
          budgetResult.estimatedInputTokens,
          lessThanOrEqualTo(ContextBudgetManager.maxEffectiveInputTokens),
        );
        expect(budgetResult.estimatedInputTokens, lessThanOrEqualTo(3384));

        // Effective input + reserved output (512) must not exceed 4,096
        expect(
          budgetResult.estimatedInputTokens +
              ContextBudgetManager.reservedOutputTokens,
          lessThanOrEqualTo(ContextBudgetManager.maxModelTokens),
        );

        // Verify history turns were dropped safely to fit under budget
        expect(budgetResult.droppedHistoryCount, greaterThan(0));
        expect(budgetResult.selectedChunks.isNotEmpty, isTrue);
      },
    );

    test('3. Chunk deduplication strips duplicate page chunks', () {
      final retriever = const DocumentContextRetriever();
      final duplicateChunks = [
        DocumentChunk(
          id: 'chunk_1',
          pageNumber: 10,
          chunkIndex: 0,
          text: 'Introduction to rotational dynamics part 1',
          estimatedTokens: ContextBudgetManager.estimateTokens(
            'Introduction to rotational dynamics part 1',
          ),
        ),
        DocumentChunk(
          id: 'chunk_2',
          pageNumber: 10,
          chunkIndex: 1,
          text: 'Rotational dynamics part 1 with slight overlap',
          estimatedTokens: ContextBudgetManager.estimateTokens(
            'Rotational dynamics part 1 with slight overlap',
          ),
        ),
        DocumentChunk(
          id: 'chunk_3',
          pageNumber: 11,
          chunkIndex: 0,
          text: 'Angular momentum definitions part 2',
          estimatedTokens: ContextBudgetManager.estimateTokens(
            'Angular momentum definitions part 2',
          ),
        ),
      ];

      final deduplicated = retriever.deduplicateChunks(duplicateChunks);
      expect(deduplicated.length, 2);
      expect(deduplicated[0].pageNumber, 10);
      expect(deduplicated[1].pageNumber, 11);
    });
  });

  group(
    'Phase 6 Prompt 3.1: Model Readiness Guard & Error Interception Integration',
    () {
      test(
        '1. Model unloaded guard preserves user message, attachment and shows clear guidance',
        () async {
          final mockRuntime = MockOverflowTestAiRuntime();
          mockRuntime.loaded = false; // Model NOT loaded

          final testPdf = createTestPdf(
            fileName: 'sample_textbook.pdf',
            pageTexts: ['Unit 1 kinematics and dynamics textbook page 1'],
          );

          final service = DefaultDocumentProcessingService(
            overrideCacheDir: tempDir,
          );

          final container = ProviderContainer(
            overrides: [
              documentProcessingServiceProvider.overrideWithValue(service),
              aiRuntimeServiceProvider.overrideWithValue(mockRuntime),
              conversationRepositoryProvider.overrideWithValue(
                LocalConversationRepository(),
              ),
            ],
          );
          addTearDown(container.dispose);

          final notifier = container.read(companionChatProvider.notifier);

          // User attaches a real PDF input
          final input = MediaInput(
            sourcePath: testPdf.path,
            type: MediaType.documentPdf,
            sourceType: MediaSourceType.fileSystem,
            originalFileName: 'sample_textbook.pdf',
            rawFileSizeBytes: testPdf.lengthSync(),
            capturedAt: DateTime.now(),
          );

          // Attach media should succeed in state
          final attached = await notifier.attachMedia(input);
          expect(attached, isTrue);
          expect(
            container.read(companionChatProvider).pendingAttachments.isNotEmpty,
            isTrue,
          );

          // User attempts to send question
          await notifier.sendMessage('What is in Unit 3?');
          await Future<void>.delayed(const Duration(milliseconds: 50));

          final state = container.read(companionChatProvider);

          // Invariant 1: User message is preserved in chat history
          final userMessages = state.messages.where(
            (m) => m.sender == ChatSender.user,
          );
          expect(userMessages.isNotEmpty, isTrue);
          expect(userMessages.first.text, 'What is in Unit 3?');

          // Invariant 2: Attachment is NOT silently discarded from composer
          expect(state.pendingAttachments.isNotEmpty, isTrue);

          // Invariant 3: Clear prompt to load model in Model Manager is displayed
          final botMessages = state.messages.where(
            (m) => m.sender == ChatSender.companion,
          );
          expect(botMessages.isNotEmpty, isTrue);
          expect(
            botMessages.last.text,
            contains('Local Gemma 4 E2B model is not loaded in memory'),
          );
          expect(
            botMessages.last.text,
            contains('Please open AI Model Manager to install and load'),
          );

          // Invariant 4: No native inference was initiated
          expect(mockRuntime.recordedPrompts.isEmpty, isTrue);
        },
      );

      test(
        '2. Native token overflow exception is caught and replaced with friendly advice',
        () async {
          final mockRuntime = MockOverflowTestAiRuntime();
          mockRuntime.loaded = true;
          mockRuntime.shouldThrowOverflow = true; // Throws 5486 >= 4096 error

          final container = ProviderContainer(
            overrides: [
              aiRuntimeServiceProvider.overrideWithValue(mockRuntime),
              conversationRepositoryProvider.overrideWithValue(
                LocalConversationRepository(),
              ),
            ],
          );
          addTearDown(container.dispose);

          final notifier = container.read(aiChatProvider.notifier);

          await notifier.sendMessage('Summarize everything');
          await Future<void>.delayed(const Duration(milliseconds: 50));

          final state = container.read(aiChatProvider);
          final botMessages = state.messages.where(
            (m) => m.sender == ChatSender.assistant,
          );
          expect(botMessages.isNotEmpty, isTrue);

          final reply = botMessages.last.text;

          // Raw JNI/C++ exception must NEVER be shown to the user
          expect(reply, isNot(contains('PlatformException')));
          expect(reply, isNot(contains('Input token ids are too long')));

          // Actionable user-friendly guidance is shown instead
          expect(reply, contains("exceeded Gemma's 4,096-token limit"));
          expect(reply, contains('try asking about a specific unit or page'));
        },
      );

      test(
        '3. Regression Test: No request sent to engine exceeds configured model limit',
        () async {
          final mockRuntime = MockOverflowTestAiRuntime();
          mockRuntime.loaded = true;

          final container = ProviderContainer(
            overrides: [
              aiRuntimeServiceProvider.overrideWithValue(mockRuntime),
              conversationRepositoryProvider.overrideWithValue(
                LocalConversationRepository(),
              ),
            ],
          );
          addTearDown(container.dispose);

          final notifier = container.read(companionChatProvider.notifier);

          // Seed multiple turns
          for (var i = 0; i < 15; i++) {
            await notifier.sendMessage(
              'User inquiry turn $i with detailed context',
            );
          }

          expect(mockRuntime.recordedPrompts.isNotEmpty, isTrue);

          // Verify every prompt recorded across all turns stayed under 3,384 tokens
          for (final prompt in mockRuntime.recordedPrompts) {
            final estimatedTokens = ContextBudgetManager.estimateTokens(prompt);
            expect(
              estimatedTokens,
              lessThanOrEqualTo(ContextBudgetManager.maxEffectiveInputTokens),
              reason:
                  'Prompt exceeded max effective input tokens: $estimatedTokens > ${ContextBudgetManager.maxEffectiveInputTokens}',
            );
          }
        },
      );
    },
  );
}
