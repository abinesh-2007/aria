import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:syncfusion_flutter_pdf/pdf.dart';

import 'package:ai_companion/core/ai/context_budget_manager.dart';
import 'package:ai_companion/core/ai/conversation_repository.dart';
import 'package:ai_companion/core/multimodal/document_context_retriever.dart';
import 'package:ai_companion/core/multimodal/document_processing_service.dart';
import 'package:ai_companion/core/multimodal/media_models.dart';
import 'package:ai_companion/core/services/ai_runtime_service.dart';
import 'package:ai_companion/features/ai_chat/presentation/controllers/ai_chat_controller.dart';
import 'package:ai_companion/features/ai_models/domain/ai_response.dart';
import 'package:ai_companion/features/ai_models/presentation/controllers/model_manager_controller.dart';
import 'package:ai_companion/features/companion/presentation/controllers/companion_chat_controller.dart';
import 'package:ai_companion/shared/widgets/app_attachment_preview.dart';

class MockDocumentPrompt3Runtime implements AIRuntimeService {
  final List<String> recordedPrompts = [];
  final List<String?> recordedSystemPrompts = [];
  int stagedGenerateCalls = 0;
  bool loaded = true;

  @override
  bool get isModelLoaded => loaded;

  @override
  bool get isVisionReady => true;

  @override
  String get visionState => 'VISION_READY';

  @override
  String? get visionFailureReason => null;

  @override
  String? get activeSessionKey => 'doc-p3-session';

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
    recordedPrompts.add(prompt);
    recordedSystemPrompts.add(systemPrompt);
    yield 'Analyzed response with [Page 1].';
  }

  @override
  Future<AiResponse> generate({
    required String prompt,
    String? systemPrompt,
    String? sessionKey,
    List<String>? imagePaths,
  }) async {
    stagedGenerateCalls++;
    recordedPrompts.add(prompt);
    recordedSystemPrompts.add(systemPrompt);
    return AiResponse(
      text: 'Batch $stagedGenerateCalls intermediate summary [Page 1].',
      latencyMs: 10,
      tokensGenerated: 8,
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
  }) async => true;

  @override
  Future<bool> unloadModel() async => true;

  @override
  Future<Map<String, dynamic>> validateModel(String modelPath) async => {
    'isValid': true,
  };
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempDir;

  setUpAll(() {
    tempDir = Directory.systemTemp.createTempSync('phase6_doc_txt_test_');
  });

  tearDownAll(() {
    try {
      if (tempDir.existsSync()) {
        tempDir.deleteSync(recursive: true);
      }
    } catch (_) {}
  });

  File createMultiPagePdf(String name, List<String> pageTexts) {
    final doc = PdfDocument();
    for (final t in pageTexts) {
      final page = doc.pages.add();
      page.graphics.drawString(
        t,
        PdfStandardFont(PdfFontFamily.helvetica, 12),
        bounds: const Rect.fromLTWH(0, 0, 400, 600),
      );
    }
    final bytes = doc.saveAsBytesSync();
    doc.dispose();
    final f = File('${tempDir.path}/$name');
    f.writeAsBytesSync(bytes);
    return f;
  }

  group('Phase 6 Prompt 3: TXT File Processing & Validation', () {
    test(
      '1. Extracts, sections, and indexes plain text (.txt) files',
      () async {
        final txtFile = File('${tempDir.path}/study_notes.txt');
        txtFile.writeAsStringSync(
          'Unit 1: Operating Systems\n'
          'Process scheduling manages CPU allocation among ready processes.\n\n'
          'Unit 2: Deadlocks\n'
          'Mutual exclusion, hold and wait, no preemption, and circular wait.',
        );

        final service = DefaultDocumentProcessingService(
          overrideCacheDir: tempDir,
        );
        final attachment = await service.processDocument(
          MediaInput(
            sourcePath: txtFile.path,
            type: MediaType.documentText,
            sourceType: MediaSourceType.fileSystem,
            mimeType: 'text/plain',
            rawFileSizeBytes: txtFile.lengthSync(),
            capturedAt: DateTime.now(),
            originalFileName: 'study_notes.txt',
          ),
        );

        expect(attachment.type, MediaType.documentText);
        expect(attachment.fileName, 'study_notes.txt');
        expect(attachment.extractedText, contains('Process scheduling'));
        expect(attachment.documentPages, isNotEmpty);
        expect(attachment.documentIndex, isNotNull);
        expect(attachment.documentIndex!.chunks, isNotEmpty);
        expect(attachment.estimatedVisionTokens, 0);
      },
    );

    test('2. Rejects empty and unsupported document formats cleanly', () async {
      final emptyTxt = File('${tempDir.path}/empty.txt')
        ..writeAsStringSync('   ');
      final badExt = File('${tempDir.path}/archive.docx')
        ..writeAsStringSync('fake docx bytes');

      final service = DefaultDocumentProcessingService(
        overrideCacheDir: tempDir,
      );

      expect(
        () => service.processDocument(
          MediaInput(
            sourcePath: emptyTxt.path,
            type: MediaType.documentText,
            sourceType: MediaSourceType.fileSystem,
            rawFileSizeBytes: emptyTxt.lengthSync(),
            capturedAt: DateTime.now(),
            originalFileName: 'empty.txt',
          ),
        ),
        throwsA(
          isA<DocumentProcessingException>().having(
            (e) => e.code,
            'code',
            'EMPTY',
          ),
        ),
      );

      expect(
        () => service.processDocument(
          MediaInput(
            sourcePath: badExt.path,
            type: MediaType.documentPdf,
            sourceType: MediaSourceType.fileSystem,
            rawFileSizeBytes: badExt.lengthSync(),
            capturedAt: DateTime.now(),
            originalFileName: 'archive.docx',
          ),
        ),
        throwsA(
          isA<DocumentProcessingException>().having(
            (e) => e.code,
            'code',
            'UNSUPPORTED_FORMAT',
          ),
        ),
      );
    });
  });

  group('Phase 6 Prompt 3: Page-Range Selection, Follow-Up & Staged Analysis', () {
    test('1. Page-range selection restricts retrieval to selected pages', () {
      const retriever = DocumentContextRetriever();
      final pages = List.generate(
        10,
        (i) => DocumentPage(
          pageNumber: i + 1,
          text: 'Page ${i + 1} discusses topic_${i + 1} in detail.',
        ),
      );

      final doc = DocumentContext(
        fileName: 'range_test.pdf',
        fileSizeBytes: 5000,
        pageCount: 10,
        pages: pages,
        selectedStartPage: 4,
        selectedEndPage: 6,
      );

      final res = retriever.retrieveContext(
        document: doc,
        userQuery: 'Summarize the selected pages',
      );

      expect(res.hasRelevantMatches, isTrue);
      for (final chunk in res.chunks) {
        expect(chunk.pageNumber, inInclusiveRange(4, 6));
      }
      expect(res.contextBlock, isNot(contains('[Page 1]')));
      expect(res.contextBlock, isNot(contains('[Page 9]')));
    });

    test(
      '2. Follow-up questions preserve document context within same conversation & isolate modes',
      () async {
        final pdfFile = createMultiPagePdf('lecture.pdf', [
          'Page 1 covers Binary Search Trees and AVL rotations.',
          'Page 2 covers Dijkstra shortest path algorithm and priority queues.',
        ]);
        final service = DefaultDocumentProcessingService(
          overrideCacheDir: tempDir,
        );
        final runtime = MockDocumentPrompt3Runtime();

        final container = ProviderContainer(
          overrides: [
            documentProcessingServiceProvider.overrideWithValue(service),
            aiRuntimeServiceProvider.overrideWithValue(runtime),
            conversationRepositoryProvider.overrideWithValue(
              LocalConversationRepository(),
            ),
          ],
        );
        addTearDown(container.dispose);

        final aiNotifier = container.read(aiChatProvider.notifier);
        final companionNotifier = container.read(
          companionChatProvider.notifier,
        );

        await aiNotifier.attachMedia(
          MediaInput(
            sourcePath: pdfFile.path,
            type: MediaType.documentPdf,
            sourceType: MediaSourceType.fileSystem,
            rawFileSizeBytes: pdfFile.lengthSync(),
            capturedAt: DateTime.now(),
            originalFileName: 'lecture.pdf',
          ),
        );

        // Turn 1: initial question
        await aiNotifier.sendMessage('What is on page 1?');
        await Future<void>.delayed(const Duration(milliseconds: 40));
        expect(container.read(aiChatProvider).pendingAttachments, isEmpty);
        expect(
          container.read(aiChatProvider).activeConversation?.activeDocument,
          isNotNull,
        );

        // Turn 2: follow-up question WITHOUT re-attaching PDF
        await aiNotifier.sendMessage('Now explain Dijkstra from page 2');
        await Future<void>.delayed(const Duration(milliseconds: 40));

        expect(runtime.recordedPrompts.length, 2);
        expect(
          runtime.recordedPrompts.last,
          contains('Dijkstra shortest path'),
        );
        expect(runtime.recordedPrompts.last, contains('[Page 2]'));

        // Isolation check: Companion Mode must NOT have AI Chat's activeDocument
        expect(
          container
              .read(companionChatProvider)
              .activeConversation
              ?.activeDocument,
          isNull,
        );
        await companionNotifier.sendMessage('Hey Aria!');
        await Future<void>.delayed(const Duration(milliseconds: 40));
        expect(runtime.recordedPrompts.last, isNot(contains('Dijkstra')));
      },
    );

    test(
      '3. Staged whole-document processing executes bounded batches under token cap',
      () async {
        // Create 8 pages each with ~1,000 chars so total > 1,500 tokens -> triggers >1 batch
        final longParagraph = List.filled(140, 'thermodynamics').join(' ');
        final pdfFile = createMultiPagePdf(
          'staged_notes.pdf',
          List.generate(6, (i) => 'Page ${i + 1}: $longParagraph'),
        );

        final service = DefaultDocumentProcessingService(
          overrideCacheDir: tempDir,
        );
        final runtime = MockDocumentPrompt3Runtime();

        final container = ProviderContainer(
          overrides: [
            documentProcessingServiceProvider.overrideWithValue(service),
            aiRuntimeServiceProvider.overrideWithValue(runtime),
            conversationRepositoryProvider.overrideWithValue(
              LocalConversationRepository(),
            ),
          ],
        );
        addTearDown(container.dispose);

        final aiNotifier = container.read(aiChatProvider.notifier);
        await aiNotifier.attachMedia(
          MediaInput(
            sourcePath: pdfFile.path,
            type: MediaType.documentPdf,
            sourceType: MediaSourceType.fileSystem,
            rawFileSizeBytes: pdfFile.lengthSync(),
            capturedAt: DateTime.now(),
            originalFileName: 'staged_notes.pdf',
          ),
        );

        await aiNotifier.sendMessage('Summarize this complete document');
        await Future<void>.delayed(const Duration(milliseconds: 80));

        expect(runtime.stagedGenerateCalls, greaterThanOrEqualTo(2));
        expect(
          runtime.recordedPrompts.last,
          contains('<staged_document_summaries'),
        );
        for (final p in runtime.recordedPrompts) {
          expect(
            ContextBudgetManager.estimateTokens(p),
            lessThanOrEqualTo(ContextBudgetManager.maxEffectiveInputTokens),
          );
        }
      },
    );
  });

  group('Phase 6 Prompt 3: TXT & Extracted Text Preview Widget Tests', () {
    testWidgets(
      '1. AppAttachmentPreview renders TXT badge and opens preview sheet on tap',
      (tester) async {
        MediaAttachment? tapped;
        final txtAttachment = MediaAttachment(
          id: 'txt_ui_1',
          type: MediaType.documentText,
          normalizedPath: '${tempDir.path}/notes.txt',
          fileSizeBytes: 2048,
          fileName: 'notes.txt',
          pageCount: 2,
          estimatedVisionTokens: 0,
          extractedText: 'Sample extracted notes text.',
          documentPages: const [
            DocumentPage(pageNumber: 1, text: 'Page 1 extracted notes text.'),
            DocumentPage(pageNumber: 2, text: 'Page 2 extracted notes text.'),
          ],
        );

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: Builder(
                builder: (context) => AppAttachmentPreview(
                  attachments: [txtAttachment],
                  onRemove: (_) {},
                  onTapAttachment: (att) {
                    tapped = att;
                    showDocumentPreviewSheet(context: context, attachment: att);
                  },
                ),
              ),
            ),
          ),
        );

        expect(find.text('notes.txt'), findsOneWidget);
        expect(find.text('2 section(s) • 2 KB'), findsOneWidget);
        expect(find.byIcon(Icons.description_rounded), findsOneWidget);

        await tester.tap(find.text('notes.txt'));
        await tester.pumpAndSettle();

        expect(tapped?.id, 'txt_ui_1');
        expect(find.text('Extracted Text Preview'), findsOneWidget);
        expect(
          find.textContaining('Page 1 extracted notes text.'),
          findsOneWidget,
        );
      },
    );
  });
}
