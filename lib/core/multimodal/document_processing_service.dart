import 'dart:io';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';
import 'package:syncfusion_flutter_pdf/pdf.dart';
import '../ai/context_budget_manager.dart';
import '../logging/app_logger.dart';
import 'media_models.dart';

/// Exception thrown when local document processing encounters an unrecoverable state.
class DocumentProcessingException implements Exception {
  final String message;
  final String code;

  const DocumentProcessingException(
    this.message, {
    this.code = 'PROCESSING_ERROR',
  });

  factory DocumentProcessingException.passwordProtected() =>
      const DocumentProcessingException(
        'This PDF is password protected. Please provide an unencrypted document.',
        code: 'PASSWORD_PROTECTED',
      );

  factory DocumentProcessingException.malformed() =>
      const DocumentProcessingException(
        'The document is corrupt or not a valid PDF file.',
        code: 'MALFORMED',
      );

  factory DocumentProcessingException.empty() =>
      const DocumentProcessingException(
        'The PDF document contains 0 readable pages.',
        code: 'EMPTY',
      );

  factory DocumentProcessingException.cancelled() =>
      const DocumentProcessingException(
        'Document processing was cancelled.',
        code: 'CANCELLED',
      );

  factory DocumentProcessingException.unsupportedFormat([
    String? ext,
  ]) => DocumentProcessingException(
    ext != null && ext.isNotEmpty
        ? 'Unsupported document format (.$ext). Only PDF and plain text (.txt, .md, .csv, .json) files are supported.'
        : 'Unsupported document format. Only PDF and plain text (.txt, .md, .csv, .json) files are supported.',
    code: 'UNSUPPORTED_FORMAT',
  );

  @override
  String toString() => 'DocumentProcessingException($code): $message';
}

/// Callback for reporting live document processing progress.
typedef DocumentProgressCallback =
    void Function(DocumentProcessingProgress progress);

/// Contract for on-device PDF text extraction, scanned page rasterization,
/// and document context extraction.
abstract class DocumentProcessingService {
  /// Validate whether the given file path is a readable, valid PDF document.
  Future<bool> validatePdf(String filePath);

  /// Process, extract text page-by-page, detect scanned pages, and package document context.
  Future<MediaAttachment> processDocument(
    MediaInput input, {
    DocumentProgressCallback? onProgress,
    int maxScannedPagesToRender = 3,
  });

  /// Dispose and safely remove any rasterized scanned page images.
  Future<void> disposeDocument(MediaAttachment attachment);

  /// Clear all cached temporary document files and images.
  Future<void> clearCache();
}

/// Production implementation of [DocumentProcessingService] utilizing pure-Dart
/// `syncfusion_flutter_pdf` for text extraction and Android `PdfRenderer` for scanned pages.
class DefaultDocumentProcessingService implements DocumentProcessingService {
  static const String _tag = 'DocumentProcessingService';
  static const int maxAllowedPdfBytes = 50 * 1024 * 1024; // 50 MB safety limit
  static const int scannedTextThreshold =
      40; // chars per page below which a page is deemed scanned

  static const MethodChannel _documentChannel = MethodChannel(
    'com.aicompanion.app/document_engine',
  );

  final Directory? overrideCacheDir;
  bool _isCancelled = false;

  DefaultDocumentProcessingService({this.overrideCacheDir});

  void cancel() {
    _isCancelled = true;
  }

  Future<Directory> _getCacheDirectory() async {
    if (overrideCacheDir != null) return overrideCacheDir!;
    final baseCache = await getTemporaryDirectory();
    final docCache = Directory('${baseCache.path}/documents');
    if (!await docCache.exists()) {
      await docCache.create(recursive: true);
    }
    return docCache;
  }

  @override
  Future<bool> validatePdf(String filePath) async {
    try {
      final file = File(filePath);
      if (!await file.exists()) return false;
      final size = await file.length();
      if (size < 10 || size > maxAllowedPdfBytes) return false;

      // Verify PDF magic header bytes: %PDF-
      final raf = await file.open(mode: FileMode.read);
      final headerBytes = await raf.read(5);
      await raf.close();

      final headerStr = String.fromCharCodes(headerBytes);
      return headerStr.startsWith('%PDF');
    } catch (e) {
      AppLogger.e('Error validating PDF file $filePath: $e', tag: _tag);
      return false;
    }
  }

  static const int maxAllowedTextBytes =
      10 * 1024 * 1024; // 10 MB limit for text files
  static const Set<String> supportedTextExtensions = {
    'txt',
    'md',
    'csv',
    'json',
    'log',
  };

  @override
  Future<MediaAttachment> processDocument(
    MediaInput input, {
    DocumentProgressCallback? onProgress,
    int maxScannedPagesToRender = 3,
  }) async {
    _isCancelled = false;
    final file = File(input.sourcePath);
    if (!await file.exists()) {
      throw DocumentProcessingException(
        'Document file not found at ${input.sourcePath}',
        code: 'NOT_FOUND',
      );
    }

    if (input.type == MediaType.documentText) {
      return _processTextFile(input, file, onProgress: onProgress);
    }

    final fileName =
        input.originalFileName ?? input.sourcePath.split(RegExp(r'[/\\]')).last;
    final ext = fileName.contains('.')
        ? fileName.split('.').last.toLowerCase()
        : '';
    if (ext.isNotEmpty && ext != 'pdf') {
      if (supportedTextExtensions.contains(ext)) {
        return _processTextFile(input, file, onProgress: onProgress);
      }
      throw DocumentProcessingException.unsupportedFormat(ext);
    }

    final isValid = await validatePdf(input.sourcePath);
    if (!isValid) {
      throw DocumentProcessingException.malformed();
    }

    onProgress?.call(
      const DocumentProcessingProgress(
        stage: DocumentProcessingStage.validating,
        currentPage: 0,
        totalPages: 0,
        message: 'Validating document structure...',
      ),
    );

    final bytes = await file.readAsBytes();
    if (bytes.isEmpty) {
      throw DocumentProcessingException.empty();
    }

    PdfDocument? loadedDocument;
    try {
      loadedDocument = PdfDocument(inputBytes: bytes);
    } catch (e) {
      final msg = e.toString().toLowerCase();
      if (msg.contains('password') ||
          msg.contains('encrypt') ||
          msg.contains('security')) {
        throw DocumentProcessingException.passwordProtected();
      }
      throw DocumentProcessingException.malformed();
    }

    try {
      final pageCount = loadedDocument.pages.count;
      if (pageCount == 0) {
        throw DocumentProcessingException.empty();
      }

      onProgress?.call(
        DocumentProcessingProgress(
          stage: DocumentProcessingStage.extractingText,
          currentPage: 0,
          totalPages: pageCount,
          message: 'Extracting text from $pageCount pages...',
        ),
      );

      final pages = <DocumentPage>[];
      var scannedRenderedCount = 0;
      final fullTextBuffer = StringBuffer();

      for (var i = 0; i < pageCount; i++) {
        if (_isCancelled) {
          throw DocumentProcessingException.cancelled();
        }

        // Extract page text
        String pageText = '';
        try {
          pageText = PdfTextExtractor(
            loadedDocument,
          ).extractText(startPageIndex: i, endPageIndex: i);
        } catch (extError) {
          AppLogger.w(
            'Non-fatal text extraction error on page ${i + 1}: $extError',
            tag: _tag,
          );
        }

        final trimmed = pageText.trim();
        final isScanned = trimmed.length < scannedTextThreshold;
        String? scannedImagePath;

        if (isScanned && scannedRenderedCount < maxScannedPagesToRender) {
          onProgress?.call(
            DocumentProcessingProgress(
              stage: DocumentProcessingStage.renderingScannedPages,
              currentPage: i + 1,
              totalPages: pageCount,
              message: 'Rendering scanned page ${i + 1} of $pageCount...',
            ),
          );

          scannedImagePath = await _renderScannedPage(file.path, i);
          if (scannedImagePath != null) {
            scannedRenderedCount++;
          }
        }

        final docPage = DocumentPage(
          pageNumber: i + 1,
          text: trimmed,
          isScanned: isScanned,
          scannedImagePath: scannedImagePath,
        );

        pages.add(docPage);
        if (trimmed.isNotEmpty) {
          if (fullTextBuffer.isNotEmpty) fullTextBuffer.writeln('\n');
          fullTextBuffer.writeln('[Page ${i + 1}]\n$trimmed');
        }

        onProgress?.call(
          DocumentProcessingProgress(
            stage: DocumentProcessingStage.extractingText,
            currentPage: i + 1,
            totalPages: pageCount,
            message: 'Processed page ${i + 1} of $pageCount',
          ),
        );
      }

      // Indexing stage: page-aware chunks and outline extraction
      onProgress?.call(
        DocumentProcessingProgress(
          stage: DocumentProcessingStage.indexing,
          currentPage: pageCount,
          totalPages: pageCount,
          message: 'Indexing document units & pages...',
        ),
      );

      final chunks = <DocumentChunk>[];
      final outline = <DocumentOutlineEntry>[];
      String? activeHeading;

      for (final page in pages) {
        if (page.text.trim().isEmpty) continue;
        final pageChunks = _chunkPage(
          page,
          chunks.length,
          activeHeading: activeHeading,
        );
        for (final chunk in pageChunks) {
          if (chunk.heading != null && chunk.heading != activeHeading) {
            activeHeading = chunk.heading;
            outline.add(
              DocumentOutlineEntry(
                title: activeHeading!,
                startPage: chunk.pageNumber,
              ),
            );
          }
          chunks.add(chunk);
        }
      }

      final docIndex = DocumentIndex(
        fileName: input.originalFileName ?? file.uri.pathSegments.last,
        totalPages: pageCount,
        chunks: chunks,
        outline: outline,
      );

      final isEntirelyScanned = pages.every((p) => p.isScanned);
      final rawName = input.originalFileName ?? file.uri.pathSegments.last;
      final safeName = rawName.isNotEmpty ? rawName : 'document.pdf';

      onProgress?.call(
        DocumentProcessingProgress(
          stage: DocumentProcessingStage.completed,
          currentPage: pageCount,
          totalPages: pageCount,
          message: 'Document processing completed ($pageCount pages)',
        ),
      );

      final attachmentId = 'doc_${DateTime.now().microsecondsSinceEpoch}';

      return MediaAttachment(
        id: attachmentId,
        type: MediaType.documentPdf,
        normalizedPath: file.path,
        fileSizeBytes: await file.length(),
        fileName: safeName,
        pageCount: pageCount,
        isScannedPdf: isEntirelyScanned,
        documentPages: pages,
        documentIndex: docIndex,
        extractedText: fullTextBuffer.toString(),
        estimatedVisionTokens: scannedRenderedCount * 256,
      );
    } finally {
      try {
        loadedDocument.dispose();
      } catch (e) {
        AppLogger.w(
          'Non-fatal error disposing PdfLoadedDocument: $e',
          tag: _tag,
        );
      }
    }
  }

  /// Processes a plain text file (.txt, .md, .csv, .json, .log), splitting it
  /// into virtual pages and indexed chunks for token-safe retrieval.
  Future<MediaAttachment> _processTextFile(
    MediaInput input,
    File file, {
    DocumentProgressCallback? onProgress,
  }) async {
    onProgress?.call(
      const DocumentProcessingProgress(
        stage: DocumentProcessingStage.validating,
        currentPage: 0,
        totalPages: 0,
        message: 'Validating text document...',
      ),
    );

    final sizeBytes = await file.length();
    if (sizeBytes <= 0) {
      throw const DocumentProcessingException(
        'The selected text file is empty (0 bytes).',
        code: 'EMPTY',
      );
    }
    if (sizeBytes > maxAllowedTextBytes) {
      throw const DocumentProcessingException(
        'Text file exceeds the 10 MB size limit.',
        code: 'OVERSIZED',
      );
    }

    final rawName = input.originalFileName ?? file.uri.pathSegments.last;
    final ext = rawName.contains('.')
        ? rawName.split('.').last.toLowerCase()
        : '';
    if (ext.isNotEmpty && !supportedTextExtensions.contains(ext)) {
      throw DocumentProcessingException.unsupportedFormat(ext);
    }

    String content;
    try {
      content = await file.readAsString();
    } catch (e) {
      throw DocumentProcessingException.unsupportedFormat(ext);
    }

    final trimmed = content.trim();
    if (trimmed.isEmpty) {
      throw const DocumentProcessingException(
        'The selected text file contains no readable text.',
        code: 'EMPTY',
      );
    }

    onProgress?.call(
      const DocumentProcessingProgress(
        stage: DocumentProcessingStage.extractingText,
        currentPage: 1,
        totalPages: 1,
        message: 'Reading and sectioning text file...',
      ),
    );

    // Split large text files into ~2,400-character virtual pages on paragraph boundaries
    const virtualPageTargetChars = 2400;
    final paragraphs = trimmed.split(RegExp(r'\r?\n\s*\r?\n'));
    final pages = <DocumentPage>[];
    final currentPageBuf = StringBuffer();

    for (final para in paragraphs) {
      final p = para.trim();
      if (p.isEmpty) continue;
      if (currentPageBuf.isNotEmpty &&
          currentPageBuf.length + p.length + 2 > virtualPageTargetChars) {
        pages.add(
          DocumentPage(
            pageNumber: pages.length + 1,
            text: currentPageBuf.toString().trim(),
          ),
        );
        currentPageBuf.clear();
      }
      if (currentPageBuf.isNotEmpty) currentPageBuf.writeln('\n');
      currentPageBuf.write(p);
    }
    if (currentPageBuf.isNotEmpty) {
      pages.add(
        DocumentPage(
          pageNumber: pages.length + 1,
          text: currentPageBuf.toString().trim(),
        ),
      );
    }

    onProgress?.call(
      DocumentProcessingProgress(
        stage: DocumentProcessingStage.indexing,
        currentPage: pages.length,
        totalPages: pages.length,
        message: 'Indexing ${pages.length} text section(s)...',
      ),
    );

    final chunks = <DocumentChunk>[];
    final outline = <DocumentOutlineEntry>[];
    String? activeHeading;

    for (final page in pages) {
      if (page.text.trim().isEmpty) continue;
      final pageChunks = _chunkPage(
        page,
        chunks.length,
        activeHeading: activeHeading,
      );
      for (final chunk in pageChunks) {
        if (chunk.heading != null && chunk.heading != activeHeading) {
          activeHeading = chunk.heading;
          outline.add(
            DocumentOutlineEntry(
              title: activeHeading!,
              startPage: chunk.pageNumber,
            ),
          );
        }
        chunks.add(chunk);
      }
    }

    final safeName = rawName.isNotEmpty ? rawName : 'notes.txt';
    final docIndex = DocumentIndex(
      fileName: safeName,
      totalPages: pages.length,
      chunks: chunks,
      outline: outline,
    );

    onProgress?.call(
      DocumentProcessingProgress(
        stage: DocumentProcessingStage.completed,
        currentPage: pages.length,
        totalPages: pages.length,
        message: 'Text file ready (${pages.length} section(s))',
      ),
    );

    return MediaAttachment(
      id: 'txt_${DateTime.now().microsecondsSinceEpoch}',
      type: MediaType.documentText,
      normalizedPath: file.path,
      fileSizeBytes: sizeBytes,
      fileName: safeName,
      pageCount: pages.length,
      isScannedPdf: false,
      documentPages: pages,
      documentIndex: docIndex,
      extractedText: trimmed,
      estimatedVisionTokens: 0,
    );
  }

  List<DocumentChunk> _chunkPage(
    DocumentPage page,
    int startingChunkIndex, {
    String? activeHeading,
  }) {
    final text = page.text.trim();
    if (text.isEmpty) return const [];

    final chunks = <DocumentChunk>[];
    final headingRegex = RegExp(
      r'\b(unit\s+[0-9ivx]+|chapter\s+[0-9ivx]+|module\s+[0-9ivx]+|part\s+[0-9ivx]+)[^\n]*',
      caseSensitive: false,
    );

    // Look for a heading on this page
    String? pageHeading = activeHeading;
    final headingMatch = headingRegex.firstMatch(text);
    if (headingMatch != null) {
      pageHeading = headingMatch.group(0)?.trim();
    }

    if (text.length <= 1500) {
      chunks.add(
        DocumentChunk(
          id: 'chunk_p${page.pageNumber}_c0',
          pageNumber: page.pageNumber,
          chunkIndex: startingChunkIndex,
          text: text,
          estimatedTokens: ContextBudgetManager.estimateTokens(text),
          heading: pageHeading,
        ),
      );
      return chunks;
    }

    // Paragraph-aware splitting
    final paragraphs = text.split(RegExp(r'\n\s*\n'));
    final buffer = StringBuffer();
    var subIndex = 0;

    for (final para in paragraphs) {
      final trimmedPara = para.trim();
      if (trimmedPara.isEmpty) continue;

      if (buffer.isNotEmpty && buffer.length + trimmedPara.length > 1400) {
        final chunkText = buffer.toString().trim();
        chunks.add(
          DocumentChunk(
            id: 'chunk_p${page.pageNumber}_c$subIndex',
            pageNumber: page.pageNumber,
            chunkIndex: startingChunkIndex + subIndex,
            text: chunkText,
            estimatedTokens: ContextBudgetManager.estimateTokens(chunkText),
            heading: pageHeading,
          ),
        );
        subIndex++;
        buffer.clear();
      }

      if (buffer.isNotEmpty) buffer.writeln('\n');
      buffer.write(trimmedPara);
    }

    if (buffer.isNotEmpty) {
      final chunkText = buffer.toString().trim();
      chunks.add(
        DocumentChunk(
          id: 'chunk_p${page.pageNumber}_c$subIndex',
          pageNumber: page.pageNumber,
          chunkIndex: startingChunkIndex + subIndex,
          text: chunkText,
          estimatedTokens: ContextBudgetManager.estimateTokens(chunkText),
          heading: pageHeading,
        ),
      );
    }

    return chunks;
  }

  Future<String?> _renderScannedPage(String pdfPath, int pageIndex) async {
    if (!Platform.isAndroid) {
      return null;
    }

    try {
      final res = await _documentChannel.invokeMapMethod<String, dynamic>(
        'renderPdfPage',
        {'pdfPath': pdfPath, 'pageIndex': pageIndex, 'maxDimension': 1024},
      );
      return res?['imagePath'] as String?;
    } catch (e) {
      AppLogger.w(
        'Failed to render scanned PDF page $pageIndex via native channel: $e',
        tag: _tag,
      );
      return null;
    }
  }

  @override
  Future<void> disposeDocument(MediaAttachment attachment) async {
    try {
      if (attachment.documentPages != null) {
        for (final p in attachment.documentPages!) {
          if (p.scannedImagePath != null) {
            final f = File(p.scannedImagePath!);
            if (await f.exists()) {
              await f.delete();
            }
          }
        }
      }
    } catch (e) {
      AppLogger.w(
        'Non-fatal error disposing document attachment ${attachment.id}: $e',
        tag: _tag,
      );
    }
  }

  @override
  Future<void> clearCache() async {
    try {
      final dir = await _getCacheDirectory();
      if (await dir.exists()) {
        await dir.delete(recursive: true);
        await dir.create(recursive: true);
      }

      if (Platform.isAndroid) {
        await _documentChannel.invokeMethod('clearDocumentCache');
      }
    } catch (e) {
      AppLogger.w('Non-fatal error clearing document cache: $e', tag: _tag);
    }
  }
}

/// Riverpod provider for [DocumentProcessingService].
final documentProcessingServiceProvider = Provider<DocumentProcessingService>((
  ref,
) {
  return DefaultDocumentProcessingService();
});
