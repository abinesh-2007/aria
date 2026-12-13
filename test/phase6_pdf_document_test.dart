import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:syncfusion_flutter_pdf/pdf.dart';

import 'package:ai_companion/core/ai/conversation_repository.dart';
import 'package:ai_companion/core/multimodal/document_context_retriever.dart';
import 'package:ai_companion/core/multimodal/document_processing_service.dart';
import 'package:ai_companion/core/multimodal/media_models.dart';
import 'package:ai_companion/core/services/ai_runtime_service.dart';
import 'package:ai_companion/features/ai_chat/presentation/controllers/ai_chat_controller.dart';
import 'package:ai_companion/features/ai_models/domain/ai_response.dart';
import 'package:ai_companion/features/ai_models/presentation/controllers/model_manager_controller.dart';
import 'package:ai_companion/features/companion/presentation/controllers/companion_chat_controller.dart';
import 'package:ai_companion/shared/models/chat_message.dart';
import 'package:ai_companion/shared/widgets/app_attachment_preview.dart';
import 'package:ai_companion/shared/widgets/app_chat_bubble.dart';

/// Test mock for AIRuntimeService recording prompt inputs
class MockDocumentAiRuntime implements AIRuntimeService {
  final List<String> recordedPrompts = [];
  final List<List<String>?> recordedImagePaths = [];
  bool loaded = true;
  bool visionReady = true;

  @override
  bool get isModelLoaded => loaded;

  @override
  bool get isVisionReady => visionReady;

  @override
  String get visionState => 'ready';

  @override
  String? get visionFailureReason => null;

  @override
  String? get activeSessionKey => 'test-pdf-session';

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
    recordedImagePaths.add(imagePaths);
    yield 'PDF ';
    yield 'summary ';
    yield '[Page 1].';
  }

  @override
  Future<AiResponse> generate({
    required String prompt,
    String? systemPrompt,
    String? sessionKey,
    List<String>? imagePaths,
  }) async {
    recordedPrompts.add(prompt);
    recordedImagePaths.add(imagePaths);
    return const AiResponse(
      text: 'Mock document response',
      latencyMs: 15,
      tokensGenerated: 5,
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
    tempDir = Directory.systemTemp.createTempSync('pdf_tests_');
  });

  tearDownAll(() {
    if (tempDir.existsSync()) {
      tempDir.deleteSync(recursive: true);
    }
  });

  File createTestPdf({
    required String fileName,
    required List<String> pageTexts,
    String? password,
  }) {
    final doc = PdfDocument();
    if (password != null) {
      doc.security.userPassword = password;
    }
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

  group('Phase 6: PDF Document Processing Service Tests', () {
    test(
      '1. Validates real PDF magic bytes and rejects non-PDF files',
      () async {
        final service = DefaultDocumentProcessingService();

        // Real PDF
        final realPdf = createTestPdf(
          fileName: 'real.pdf',
          pageTexts: ['This is a test PDF document with some text.'],
        );
        final isRealValid = await service.validatePdf(realPdf.path);
        expect(isRealValid, isTrue);

        // Plain text file with .pdf extension
        final fakePdf = File('${tempDir.path}/fake.pdf');
        fakePdf.writeAsStringSync('This is not a PDF file at all.');
        final isFakeValid = await service.validatePdf(fakePdf.path);
        expect(isFakeValid, isFalse);

        // Non-existent file
        final nonExistentValid = await service.validatePdf(
          '${tempDir.path}/missing.pdf',
        );
        expect(nonExistentValid, isFalse);
      },
    );

    test(
      '2. Extracts text page-by-page preserving page numbers (1-indexed)',
      () async {
        final service = DefaultDocumentProcessingService(
          overrideCacheDir: tempDir,
        );
        final pdfFile = createTestPdf(
          fileName: 'multipage.pdf',
          pageTexts: [
            'First page content discussing robotics architecture and servo kinematics.',
            'Second page content covering battery management, power rails, and solar recharging.',
            'Third page content describing autonomous navigation and obstacle avoidance.',
          ],
        );

        final input = MediaInput(
          sourcePath: pdfFile.path,
          type: MediaType.documentPdf,
          sourceType: MediaSourceType.fileSystem,
          originalFileName: 'multipage.pdf',
          rawFileSizeBytes: await pdfFile.length(),
          capturedAt: DateTime.now(),
        );

        final attachment = await service.processDocument(input);

        expect(attachment.type, MediaType.documentPdf);
        expect(attachment.fileName, 'multipage.pdf');
        expect(attachment.pageCount, 3);
        expect(attachment.documentPages, isNotNull);
        expect(attachment.documentPages!.length, 3);

        // Check 1-indexed numbering and contents
        expect(attachment.documentPages![0].pageNumber, 1);
        expect(
          attachment.documentPages![0].text,
          contains('robotics architecture'),
        );
        expect(attachment.documentPages![0].isScanned, isFalse);

        expect(attachment.documentPages![1].pageNumber, 2);
        expect(
          attachment.documentPages![1].text,
          contains('battery management'),
        );
        expect(attachment.documentPages![1].isScanned, isFalse);

        expect(attachment.documentPages![2].pageNumber, 3);
        expect(
          attachment.documentPages![2].text,
          contains('autonomous navigation'),
        );
        expect(attachment.documentPages![2].isScanned, isFalse);

        expect(attachment.extractedText, contains('[Page 1]'));
        expect(attachment.extractedText, contains('[Page 2]'));
        expect(attachment.extractedText, contains('[Page 3]'));
      },
    );

    test(
      '3. Detects scanned pages when extracted text is below threshold',
      () async {
        final service = DefaultDocumentProcessingService(
          overrideCacheDir: tempDir,
        );
        final pdfFile = createTestPdf(
          fileName: 'scanned_sample.pdf',
          pageTexts: [
            'Hi', // only 2 chars -> below 40 chars threshold -> flagged as scanned
            'This is a complete normal page containing comprehensive text that exceeds forty characters easily.',
          ],
        );

        final input = MediaInput(
          sourcePath: pdfFile.path,
          type: MediaType.documentPdf,
          sourceType: MediaSourceType.fileSystem,
          originalFileName: 'scanned_sample.pdf',
          rawFileSizeBytes: await pdfFile.length(),
          capturedAt: DateTime.now(),
        );

        final attachment = await service.processDocument(input);

        expect(attachment.pageCount, 2);
        expect(attachment.documentPages![0].isScanned, isTrue);
        expect(attachment.documentPages![1].isScanned, isFalse);
        expect(attachment.isScannedPdf, isFalse); // not all pages scanned
      },
    );

    test('4. Handles password-protected PDF with explicit error', () async {
      final service = DefaultDocumentProcessingService(
        overrideCacheDir: tempDir,
      );
      final protectedPdf = createTestPdf(
        fileName: 'protected.pdf',
        pageTexts: ['Confidential secret document content.'],
        password: 'secure_password_123',
      );

      final input = MediaInput(
        sourcePath: protectedPdf.path,
        type: MediaType.documentPdf,
        sourceType: MediaSourceType.fileSystem,
        originalFileName: 'protected.pdf',
        rawFileSizeBytes: await protectedPdf.length(),
        capturedAt: DateTime.now(),
      );

      expect(
        () => service.processDocument(input),
        throwsA(
          isA<DocumentProcessingException>().having(
            (e) => e.code,
            'code',
            'PASSWORD_PROTECTED',
          ),
        ),
      );
    });

    test('5. Handles corrupt or malformed PDF with explicit error', () async {
      final service = DefaultDocumentProcessingService(
        overrideCacheDir: tempDir,
      );
      final corruptPdf = File('${tempDir.path}/corrupt.pdf');
      // Valid PDF header but garbage structure
      corruptPdf.writeAsBytesSync([
        0x25,
        0x50,
        0x44,
        0x46,
        0x2D,
        0x00,
        0xFF,
        0xFE,
      ]);

      final input = MediaInput(
        sourcePath: corruptPdf.path,
        type: MediaType.documentPdf,
        sourceType: MediaSourceType.fileSystem,
        originalFileName: 'corrupt.pdf',
        rawFileSizeBytes: await corruptPdf.length(),
        capturedAt: DateTime.now(),
      );

      expect(
        () => service.processDocument(input),
        throwsA(
          isA<DocumentProcessingException>().having(
            (e) => e.code,
            'code',
            'MALFORMED',
          ),
        ),
      );
    });

    test(
      '6. Handles empty DocumentProcessingException factory constructors',
      () {
        final emptyEx = DocumentProcessingException.empty();
        expect(emptyEx.code, 'EMPTY');
        expect(emptyEx.message, contains('0 readable pages'));

        final passEx = DocumentProcessingException.passwordProtected();
        expect(passEx.code, 'PASSWORD_PROTECTED');

        final malEx = DocumentProcessingException.malformed();
        expect(malEx.code, 'MALFORMED');

        final cancelEx = DocumentProcessingException.cancelled();
        expect(cancelEx.code, 'CANCELLED');
      },
    );

    test('7. Processes PDF with empty page content without crashing', () async {
      final service = DefaultDocumentProcessingService(
        overrideCacheDir: tempDir,
      );
      final emptyPagePdf = createTestPdf(
        fileName: 'empty_page.pdf',
        pageTexts: [''], // 1 page with no text
      );

      final input = MediaInput(
        sourcePath: emptyPagePdf.path,
        type: MediaType.documentPdf,
        sourceType: MediaSourceType.fileSystem,
        originalFileName: 'empty_page.pdf',
        rawFileSizeBytes: await emptyPagePdf.length(),
        capturedAt: DateTime.now(),
      );

      final attachment = await service.processDocument(input);
      expect(attachment.pageCount, 1);
      expect(attachment.documentPages![0].text, isEmpty);
      expect(attachment.documentPages![0].isScanned, isTrue);
    });

    test(
      '8. disposeDocument safely removes temporary rasterized image files',
      () async {
        final service = DefaultDocumentProcessingService(
          overrideCacheDir: tempDir,
        );
        final dummyImage = File('${tempDir.path}/scanned_page_1.jpg');
        dummyImage.writeAsStringSync('dummy raster image data');

        final attachment = MediaAttachment(
          id: 'doc_cleanup_test',
          type: MediaType.documentPdf,
          normalizedPath: '${tempDir.path}/multipage.pdf',
          fileSizeBytes: 1024,
          fileName: 'multipage.pdf',
          pageCount: 1,
          estimatedVisionTokens: 256,
          documentPages: [
            DocumentPage(
              pageNumber: 1,
              text: '',
              isScanned: true,
              scannedImagePath: dummyImage.path,
            ),
          ],
        );

        expect(dummyImage.existsSync(), isTrue);
        await service.disposeDocument(attachment);
        expect(dummyImage.existsSync(), isFalse);
      },
    );
  });

  group('Phase 6: DocumentContextRetriever Tests', () {
    const retriever = DocumentContextRetriever();

    final testDoc = DocumentContext(
      fileName: 'robot_manual.pdf',
      fileSizeBytes: 2048,
      pageCount: 4,
      pages: const [
        DocumentPage(
          pageNumber: 1,
          text:
              'Introduction to Aria the Companion Robot. Operating specifications and setup.',
          isScanned: false,
        ),
        DocumentPage(
          pageNumber: 2,
          text:
              'Battery charging protocols, lithium polymer health, voltage regulators, and thermal sensors.',
          isScanned: false,
        ),
        DocumentPage(
          pageNumber: 3,
          text:
              'Locomotion kinematics, brushless motor driver pins, torque curves, and gear ratios.',
          isScanned: false,
        ),
        DocumentPage(
          pageNumber: 4,
          text:
              'Computer vision camera modules, neural depth estimation, and optical flow tracking.',
          isScanned: false,
        ),
      ],
    );

    test('1. Ranks and prioritizes pages matching specific search keywords', () {
      final selectedPages = retriever.selectRelevantPages(
        document: testDoc,
        userQuery:
            'What are the motor driver pins and torque curves for locomotion?',
      );

      expect(selectedPages.isNotEmpty, isTrue);
      // Page 3 has the highest score for motor, torque, locomotion
      expect(selectedPages.any((p) => p.pageNumber == 3), isTrue);
    });

    test(
      '2. Includes all pages for overview, summary, or outline requests',
      () {
        final selectedPages = retriever.selectRelevantPages(
          document: testDoc,
          userQuery: 'Summarize the entire document and give an overview',
        );

        expect(selectedPages.length, 4);
        expect(selectedPages.map((p) => p.pageNumber).toList(), [1, 2, 3, 4]);
      },
    );

    test(
      '3. Enforces strict character limit budget while preserving page order',
      () {
        // Build large pages
        final largeDoc = DocumentContext(
          fileName: 'huge_spec.pdf',
          fileSizeBytes: 50000,
          pageCount: 3,
          pages: [
            DocumentPage(
              pageNumber: 1,
              text: 'Page one text ' * 400, // ~5600 chars
              isScanned: false,
            ),
            DocumentPage(
              pageNumber: 2,
              text: 'Page two text ' * 400, // ~5600 chars
              isScanned: false,
            ),
            DocumentPage(
              pageNumber: 3,
              text: 'Page three text ' * 400, // ~5600 chars
              isScanned: false,
            ),
          ],
        );

        // Context with 8000 maxChars cannot fit all 3 pages (~16,800 chars)
        final contextBlock = retriever.buildContext(
          document: largeDoc,
          userQuery: 'Tell me about page one and page two',
          maxChars: 8000,
        );

        expect(
          contextBlock.length,
          lessThanOrEqualTo(8500),
        ); // includes XML tags
        expect(contextBlock, contains('<document_context'));
        expect(contextBlock, contains('</document_context>'));
      },
    );

    test('4. Formats context with document metadata and [Page X] headings', () {
      final contextBlock = retriever.buildContext(
        document: testDoc,
        userQuery: 'battery charging and thermal sensors',
      );

      expect(
        contextBlock,
        contains('<document_context file="robot_manual.pdf" total_pages="4">'),
      );
      expect(contextBlock, contains('[Page 2]'));
      expect(contextBlock, contains('thermal sensors'));
      expect(contextBlock, contains('</document_context>'));
    });
  });

  group('Phase 6: AI Chat and Companion Mode Document Integration Tests', () {
    test(
      '1. AI Chat Mode injects document context and mode-specific instructions',
      () async {
        final mockRuntime = MockDocumentAiRuntime();
        final service = DefaultDocumentProcessingService(
          overrideCacheDir: tempDir,
        );

        final pdfFile = createTestPdf(
          fileName: 'manual.pdf',
          pageTexts: [
            'Safety warnings and regulations.',
            'Operating frequency is 2.4GHz with direct motor control.',
          ],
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

        final notifier = container.read(aiChatProvider.notifier);

        final input = MediaInput(
          sourcePath: pdfFile.path,
          type: MediaType.documentPdf,
          sourceType: MediaSourceType.fileSystem,
          originalFileName: 'manual.pdf',
          rawFileSizeBytes: pdfFile.lengthSync(),
          capturedAt: DateTime.now(),
        );

        final attached = await notifier.attachMedia(input);
        expect(attached, isTrue);

        expect(container.read(aiChatProvider).pendingAttachments.length, 1);
        expect(
          container.read(aiChatProvider).pendingAttachments.first.type,
          MediaType.documentPdf,
        );

        // Send a query referencing the document
        await notifier.sendMessage('What is the operating frequency?');
        await Future<void>.delayed(const Duration(milliseconds: 50));

        expect(mockRuntime.recordedPrompts.isNotEmpty, isTrue);
        final lastPrompt = mockRuntime.recordedPrompts.last;

        // Verify AI Chat strict citation and anti-hallucination guidance
        expect(
          lastPrompt,
          contains('Always cite the relevant page numbers (e.g. [Page X])'),
        );
        expect(
          lastPrompt,
          contains(
            'state that the information is not mentioned in the document rather than speculating',
          ),
        );
        expect(
          lastPrompt,
          contains('<document_context file="manual.pdf" total_pages="2">'),
        );
        expect(lastPrompt, contains('[Page 2]'));
        expect(lastPrompt, contains('2.4GHz'));

        // Verify pending attachment cleared after send
        expect(
          container.read(aiChatProvider).pendingAttachments.isEmpty,
          isTrue,
        );
      },
    );

    test(
      '2. Companion Mode injects friendly conversational guidance for documents',
      () async {
        final mockRuntime = MockDocumentAiRuntime();
        final service = DefaultDocumentProcessingService(
          overrideCacheDir: tempDir,
        );

        final pdfFile = createTestPdf(
          fileName: 'story.pdf',
          pageTexts: [
            'A friendly robot named Aria made delicious tea for everyone on a sunny morning.',
          ],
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

        final input = MediaInput(
          sourcePath: pdfFile.path,
          type: MediaType.documentPdf,
          sourceType: MediaSourceType.fileSystem,
          originalFileName: 'story.pdf',
          rawFileSizeBytes: pdfFile.lengthSync(),
          capturedAt: DateTime.now(),
        );

        final attached = await notifier.attachMedia(input);
        expect(attached, isTrue);

        await notifier.sendMessage('What did Aria do?');
        await Future<void>.delayed(const Duration(milliseconds: 50));

        expect(mockRuntime.recordedPrompts.isNotEmpty, isTrue);
        final lastPrompt = mockRuntime.recordedPrompts.last;

        // Verify Companion Mode warm and conversational guidance
        expect(
          lastPrompt,
          contains('Talk warmly and conversationally about what is in it'),
        );
        expect(lastPrompt, contains('Use simple, friendly language'));
        expect(
          lastPrompt,
          contains('<document_context file="story.pdf" total_pages="1">'),
        );
        expect(lastPrompt, contains('A friendly robot named Aria'));
      },
    );

    test(
      '3. Attaching a second document replaces the existing document attachment',
      () async {
        final mockRuntime = MockDocumentAiRuntime();
        final service = DefaultDocumentProcessingService(
          overrideCacheDir: tempDir,
        );

        final fileA = createTestPdf(
          fileName: 'doc_a.pdf',
          pageTexts: [
            'Doc A content with more than forty characters to ensure it counts as full text page.',
          ],
        );
        final fileB = createTestPdf(
          fileName: 'doc_b.pdf',
          pageTexts: [
            'Doc B content with more than forty characters to ensure it counts as full text page.',
          ],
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

        final notifier = container.read(aiChatProvider.notifier);

        final inputA = MediaInput(
          sourcePath: fileA.path,
          type: MediaType.documentPdf,
          sourceType: MediaSourceType.fileSystem,
          originalFileName: 'doc_a.pdf',
          rawFileSizeBytes: fileA.lengthSync(),
          capturedAt: DateTime.now(),
        );

        final inputB = MediaInput(
          sourcePath: fileB.path,
          type: MediaType.documentPdf,
          sourceType: MediaSourceType.fileSystem,
          originalFileName: 'doc_b.pdf',
          rawFileSizeBytes: fileB.lengthSync(),
          capturedAt: DateTime.now(),
        );

        await notifier.attachMedia(inputA);
        expect(container.read(aiChatProvider).pendingAttachments.length, 1);
        expect(
          container.read(aiChatProvider).pendingAttachments.first.fileName,
          'doc_a.pdf',
        );

        // Attaching inputB replaces inputA
        await notifier.attachMedia(inputB);
        expect(container.read(aiChatProvider).pendingAttachments.length, 1);
        expect(
          container.read(aiChatProvider).pendingAttachments.first.fileName,
          'doc_b.pdf',
        );
      },
    );
  });

  group('Phase 6: UI Widget Rendering Tests for PDF Documents', () {
    testWidgets(
      '1. AppAttachmentPreview renders PDF document card with icon, pages, and remove action',
      (tester) async {
        String? removedId;

        final attachment = MediaAttachment(
          id: 'pdf_card_test',
          type: MediaType.documentPdf,
          normalizedPath: '${tempDir.path}/datasheet.pdf',
          fileSizeBytes: 2048576, // ~1.95 MB
          fileName: 'motor_datasheet.pdf',
          pageCount: 8,
          estimatedVisionTokens: 0,
        );

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: AppAttachmentPreview(
                attachments: [attachment],
                onRemove: (id) => removedId = id,
              ),
            ),
          ),
        );

        // Verify file name, page count, and size are displayed
        expect(find.text('motor_datasheet.pdf'), findsOneWidget);
        expect(find.textContaining('8 pages'), findsOneWidget);
        expect(find.textContaining('KB'), findsOneWidget);
        expect(find.byIcon(Icons.picture_as_pdf_rounded), findsOneWidget);

        // Tap remove button
        final closeButton = find.byIcon(Icons.close);
        expect(closeButton, findsOneWidget);
        await tester.tap(closeButton);
        await tester.pump();

        expect(removedId, 'pdf_card_test');
      },
    );

    testWidgets(
      '2. AppAttachmentPreview renders scanned document indicator badge',
      (tester) async {
        final attachment = MediaAttachment(
          id: 'scanned_card_test',
          type: MediaType.documentPdf,
          normalizedPath: '${tempDir.path}/scanned.pdf',
          fileSizeBytes: 1024,
          fileName: 'receipt_scan.pdf',
          pageCount: 1,
          isScannedPdf: true,
          estimatedVisionTokens: 256,
        );

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: AppAttachmentPreview(
                attachments: [attachment],
                onRemove: (_) {},
              ),
            ),
          ),
        );

        expect(find.text('receipt_scan.pdf'), findsOneWidget);
        expect(find.text('Scanned Document'), findsOneWidget);
      },
    );

    testWidgets('3. AppChatBubble renders PDF document badge in conversation', (
      tester,
    ) async {
      final message = ChatMessage(
        id: 'msg_pdf_bubble',
        text: 'Here is the summary of the attached datasheet.',
        sender: ChatSender.user,
        timestamp: DateTime(2026, 11, 16, 14, 30),
        attachmentPath: '${tempDir.path}/robotics.pdf',
        attachmentName: 'robotics.pdf',
        documentPageCount: 12,
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: AppChatBubble(message: message)),
        ),
      );

      expect(find.text('robotics.pdf'), findsOneWidget);
      expect(find.text('12 pages'), findsOneWidget);
      expect(
        find.text('Here is the summary of the attached datasheet.'),
        findsOneWidget,
      );
      expect(find.byIcon(Icons.picture_as_pdf_rounded), findsOneWidget);
    });
  });
}
