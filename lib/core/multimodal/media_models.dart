/// Enumerations and data models representing multimodal media inputs,
/// validated attachments, and inference requests.
library;

/// Sources where media can be acquired from.
enum MediaSourceType { camera, gallery, fileSystem }

/// Supported multimodal media categories.
enum MediaType { image, documentText, documentPdf, video }

/// Represents a single page inside an extracted document.
class DocumentPage {
  final int pageNumber;
  final String text;
  final bool isScanned;
  final String? scannedImagePath;
  final int characterCount;

  const DocumentPage({
    required this.pageNumber,
    required this.text,
    this.isScanned = false,
    this.scannedImagePath,
  }) : characterCount = text.length;

  Map<String, dynamic> toJson() => {
    'pageNumber': pageNumber,
    'text': text,
    'isScanned': isScanned,
    'scannedImagePath': scannedImagePath,
    'characterCount': characterCount,
  };

  factory DocumentPage.fromJson(Map<String, dynamic> json) => DocumentPage(
    pageNumber: json['pageNumber'] as int? ?? 1,
    text: json['text'] as String? ?? '',
    isScanned: json['isScanned'] as bool? ?? false,
    scannedImagePath: json['scannedImagePath'] as String?,
  );

  @override
  String toString() =>
      'DocumentPage(p$pageNumber, chars: $characterCount, scanned: $isScanned)';
}

/// Structured page-level text chunk with page reference, heading, and token estimate.
class DocumentChunk {
  final String id;
  final int pageNumber;
  final int chunkIndex;
  final String text;
  final int characterCount;
  final int estimatedTokens;
  final String? heading;

  const DocumentChunk({
    required this.id,
    required this.pageNumber,
    required this.chunkIndex,
    required this.text,
    required this.estimatedTokens,
    this.heading,
  }) : characterCount = text.length;

  Map<String, dynamic> toJson() => {
    'id': id,
    'pageNumber': pageNumber,
    'chunkIndex': chunkIndex,
    'text': text,
    'characterCount': characterCount,
    'estimatedTokens': estimatedTokens,
    'heading': heading,
  };

  factory DocumentChunk.fromJson(Map<String, dynamic> json) => DocumentChunk(
    id: json['id'] as String? ?? '',
    pageNumber: json['pageNumber'] as int? ?? 1,
    chunkIndex: json['chunkIndex'] as int? ?? 0,
    text: json['text'] as String? ?? '',
    estimatedTokens: json['estimatedTokens'] as int? ?? 0,
    heading: json['heading'] as String?,
  );

  @override
  String toString() =>
      'DocumentChunk($id, p$pageNumber, tokens: $estimatedTokens, heading: $heading)';
}

/// Outline entry mapping document units, chapters, or major sections to page numbers.
class DocumentOutlineEntry {
  final String title;
  final int startPage;
  final int? endPage;

  const DocumentOutlineEntry({
    required this.title,
    required this.startPage,
    this.endPage,
  });

  Map<String, dynamic> toJson() => {
    'title': title,
    'startPage': startPage,
    'endPage': endPage,
  };

  factory DocumentOutlineEntry.fromJson(Map<String, dynamic> json) =>
      DocumentOutlineEntry(
        title: json['title'] as String? ?? '',
        startPage: json['startPage'] as int? ?? 1,
        endPage: json['endPage'] as int?,
      );

  @override
  String toString() => 'DocumentOutlineEntry($title: p$startPage-$endPage)';
}

/// Searchable document index containing chunks and structural outline.
class DocumentIndex {
  final String fileName;
  final int totalPages;
  final List<DocumentChunk> chunks;
  final List<DocumentOutlineEntry> outline;

  const DocumentIndex({
    required this.fileName,
    required this.totalPages,
    required this.chunks,
    this.outline = const [],
  });

  Map<String, dynamic> toJson() => {
    'fileName': fileName,
    'totalPages': totalPages,
    'chunks': chunks.map((c) => c.toJson()).toList(),
    'outline': outline.map((o) => o.toJson()).toList(),
  };

  factory DocumentIndex.fromJson(Map<String, dynamic> json) => DocumentIndex(
    fileName: json['fileName'] as String? ?? 'document.pdf',
    totalPages: json['totalPages'] as int? ?? 0,
    chunks:
        (json['chunks'] as List<dynamic>?)
            ?.map((c) => DocumentChunk.fromJson(c as Map<String, dynamic>))
            .toList() ??
        const [],
    outline:
        (json['outline'] as List<dynamic>?)
            ?.map(
              (o) => DocumentOutlineEntry.fromJson(o as Map<String, dynamic>),
            )
            .toList() ??
        const [],
  );
}

/// Structured document context tracking extracted pages, index, and metadata.
class DocumentContext {
  final String fileName;
  final int fileSizeBytes;
  final int pageCount;
  final List<DocumentPage> pages;
  final bool isEncrypted;
  final DocumentIndex? documentIndex;
  final int? selectedStartPage;
  final int? selectedEndPage;

  const DocumentContext({
    required this.fileName,
    required this.fileSizeBytes,
    required this.pageCount,
    required this.pages,
    this.isEncrypted = false,
    this.documentIndex,
    this.selectedStartPage,
    this.selectedEndPage,
  });

  /// All extracted non-scanned text combined.
  String get extractedFullText =>
      pages.map((p) => p.text).where((t) => t.isNotEmpty).join('\n\n');

  /// Count of pages detected as scanned images.
  int get scannedPageCount => pages.where((p) => p.isScanned).length;

  /// Count of pages with extracted text.
  int get textPageCount =>
      pages.where((p) => !p.isScanned && p.text.isNotEmpty).length;

  /// Rendered scanned image paths, if any.
  List<String> get scannedImagePaths =>
      pages.map((p) => p.scannedImagePath).whereType<String>().toList();

  Map<String, dynamic> toJson() => {
    'fileName': fileName,
    'fileSizeBytes': fileSizeBytes,
    'pageCount': pageCount,
    'pages': pages.map((p) => p.toJson()).toList(),
    'isEncrypted': isEncrypted,
    'documentIndex': documentIndex?.toJson(),
    'selectedStartPage': selectedStartPage,
    'selectedEndPage': selectedEndPage,
  };

  factory DocumentContext.fromJson(Map<String, dynamic> json) =>
      DocumentContext(
        fileName: json['fileName'] as String? ?? 'document.pdf',
        fileSizeBytes: json['fileSizeBytes'] as int? ?? 0,
        pageCount: json['pageCount'] as int? ?? 0,
        pages:
            (json['pages'] as List<dynamic>?)
                ?.map((p) => DocumentPage.fromJson(p as Map<String, dynamic>))
                .toList() ??
            const [],
        isEncrypted: json['isEncrypted'] as bool? ?? false,
        documentIndex: json['documentIndex'] != null
            ? DocumentIndex.fromJson(
                json['documentIndex'] as Map<String, dynamic>,
              )
            : null,
        selectedStartPage: json['selectedStartPage'] as int?,
        selectedEndPage: json['selectedEndPage'] as int?,
      );
}

/// Processing stages for local document extraction.
enum DocumentProcessingStage {
  validating,
  extractingText,
  indexing,
  renderingScannedPages,
  completed,
  failed,
}

/// Progress notification emitted during document processing.
class DocumentProcessingProgress {
  final DocumentProcessingStage stage;
  final int currentPage;
  final int totalPages;
  final String message;

  const DocumentProcessingProgress({
    required this.stage,
    this.currentPage = 0,
    this.totalPages = 0,
    required this.message,
  });

  double get fraction =>
      totalPages > 0 ? (currentPage / totalPages).clamp(0.0, 1.0) : 0.0;
}

/// Chronological keyframe extracted from a local video file.
class VideoKeyframe {
  final int index;
  final int timestampMs;
  final String formattedTimestamp;
  final String framePath;
  final int width;
  final int height;
  final int fileSizeBytes;

  const VideoKeyframe({
    required this.index,
    required this.timestampMs,
    required this.formattedTimestamp,
    required this.framePath,
    required this.width,
    required this.height,
    required this.fileSizeBytes,
  });

  Map<String, dynamic> toJson() => {
    'index': index,
    'timestampMs': timestampMs,
    'formattedTimestamp': formattedTimestamp,
    'framePath': framePath,
    'width': width,
    'height': height,
    'fileSizeBytes': fileSizeBytes,
  };

  factory VideoKeyframe.fromJson(Map<String, dynamic> json) => VideoKeyframe(
    index: json['index'] as int? ?? 1,
    timestampMs: json['timestampMs'] as int? ?? 0,
    formattedTimestamp: json['formattedTimestamp'] as String? ?? '00:00',
    framePath: json['framePath'] as String? ?? '',
    width: json['width'] as int? ?? 0,
    height: json['height'] as int? ?? 0,
    fileSizeBytes: json['fileSizeBytes'] as int? ?? 0,
  );

  @override
  String toString() =>
      'VideoKeyframe(#$index at $formattedTimestamp, ${width}x$height)';
}

/// Processing stages for local video validation and keyframe extraction.
enum VideoProcessingStage {
  validating,
  extractingMetadata,
  samplingKeyframes,
  completed,
  cancelled,
  failed,
}

/// Represents the raw user-selected media before validation, resizing, or preprocessing.
class MediaInput {
  final String sourcePath;
  final MediaType type;
  final MediaSourceType sourceType;
  final String? mimeType;
  final int rawFileSizeBytes;
  final DateTime capturedAt;
  final String? originalFileName;

  const MediaInput({
    required this.sourcePath,
    required this.type,
    required this.sourceType,
    this.mimeType,
    required this.rawFileSizeBytes,
    required this.capturedAt,
    this.originalFileName,
  });

  @override
  String toString() =>
      'MediaInput(path: $sourcePath, type: ${type.name}, size: $rawFileSizeBytes)';
}

/// A sanitized, verified media asset ready for inference or UI rendering.
class MediaAttachment {
  final String id;
  final MediaType type;
  final String normalizedPath;
  final int fileSizeBytes;
  final int? width;
  final int? height;
  final Duration? duration;
  final double? timestampSeconds;
  final String? extractedText;
  final int estimatedVisionTokens;
  final String? fileName;
  final int? pageCount;
  final bool isScannedPdf;
  final List<DocumentPage>? documentPages;
  final DocumentIndex? documentIndex;
  final List<VideoKeyframe>? videoKeyframes;
  final String? sourceVideoPath;
  final int? selectedStartPage;
  final int? selectedEndPage;

  const MediaAttachment({
    required this.id,
    required this.type,
    required this.normalizedPath,
    required this.fileSizeBytes,
    this.width,
    this.height,
    this.duration,
    this.timestampSeconds,
    this.extractedText,
    required this.estimatedVisionTokens,
    this.fileName,
    this.pageCount,
    this.isScannedPdf = false,
    this.documentPages,
    this.documentIndex,
    this.videoKeyframes,
    this.sourceVideoPath,
    this.selectedStartPage,
    this.selectedEndPage,
  });

  MediaAttachment copyWith({
    int? selectedStartPage,
    int? selectedEndPage,
    bool clearPageRange = false,
  }) {
    return MediaAttachment(
      id: id,
      type: type,
      normalizedPath: normalizedPath,
      fileSizeBytes: fileSizeBytes,
      width: width,
      height: height,
      duration: duration,
      timestampSeconds: timestampSeconds,
      extractedText: extractedText,
      estimatedVisionTokens: estimatedVisionTokens,
      fileName: fileName,
      pageCount: pageCount,
      isScannedPdf: isScannedPdf,
      documentPages: documentPages,
      documentIndex: documentIndex,
      videoKeyframes: videoKeyframes,
      sourceVideoPath: sourceVideoPath,
      selectedStartPage: clearPageRange
          ? null
          : (selectedStartPage ?? this.selectedStartPage),
      selectedEndPage: clearPageRange
          ? null
          : (selectedEndPage ?? this.selectedEndPage),
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'type': type.name,
    'normalizedPath': normalizedPath,
    'fileSizeBytes': fileSizeBytes,
    'width': width,
    'height': height,
    'durationMs': duration?.inMilliseconds,
    'timestampSeconds': timestampSeconds,
    'extractedText': extractedText,
    'estimatedVisionTokens': estimatedVisionTokens,
    'fileName': fileName,
    'pageCount': pageCount,
    'isScannedPdf': isScannedPdf,
    'documentPages': documentPages?.map((p) => p.toJson()).toList(),
    'documentIndex': documentIndex?.toJson(),
    'videoKeyframes': videoKeyframes?.map((k) => k.toJson()).toList(),
    'sourceVideoPath': sourceVideoPath,
    'selectedStartPage': selectedStartPage,
    'selectedEndPage': selectedEndPage,
  };

  factory MediaAttachment.fromJson(Map<String, dynamic> json) {
    final typeStr = json['type'] as String? ?? 'image';
    final type = MediaType.values.firstWhere(
      (e) => e.name == typeStr,
      orElse: () => MediaType.image,
    );

    return MediaAttachment(
      id: json['id'] as String? ?? '',
      type: type,
      normalizedPath: json['normalizedPath'] as String? ?? '',
      fileSizeBytes: json['fileSizeBytes'] as int? ?? 0,
      width: json['width'] as int?,
      height: json['height'] as int?,
      duration: json['durationMs'] != null
          ? Duration(milliseconds: json['durationMs'] as int)
          : null,
      timestampSeconds: (json['timestampSeconds'] as num?)?.toDouble(),
      extractedText: json['extractedText'] as String?,
      estimatedVisionTokens: json['estimatedVisionTokens'] as int? ?? 256,
      fileName: json['fileName'] as String?,
      pageCount: json['pageCount'] as int?,
      isScannedPdf: json['isScannedPdf'] as bool? ?? false,
      documentPages: (json['documentPages'] as List<dynamic>?)
          ?.map((p) => DocumentPage.fromJson(p as Map<String, dynamic>))
          .toList(),
      documentIndex: json['documentIndex'] != null
          ? DocumentIndex.fromJson(
              json['documentIndex'] as Map<String, dynamic>,
            )
          : null,
      videoKeyframes: (json['videoKeyframes'] as List<dynamic>?)
          ?.map((k) => VideoKeyframe.fromJson(k as Map<String, dynamic>))
          .toList(),
      sourceVideoPath: json['sourceVideoPath'] as String?,
      selectedStartPage: json['selectedStartPage'] as int?,
      selectedEndPage: json['selectedEndPage'] as int?,
    );
  }

  @override
  String toString() =>
      'MediaAttachment(id: $id, type: ${type.name}, path: $normalizedPath, pages: ${pageCount ?? 0}, tokens: $estimatedVisionTokens)';
}

/// Unified turn container bundling user prompt, attachments, and context.
class MultimodalRequest {
  final String requestId;
  final String userTextPrompt;
  final List<MediaAttachment> attachments;
  final String? systemPromptOverride;
  final String? sessionKey;
  final int maxGenerationTokens;

  const MultimodalRequest({
    required this.requestId,
    required this.userTextPrompt,
    this.attachments = const [],
    this.systemPromptOverride,
    this.sessionKey,
    this.maxGenerationTokens = 1024,
  });

  /// List of absolute file paths for vision attachments.
  List<String> get imagePaths {
    final paths = <String>[];
    for (final a in attachments) {
      if (a.type == MediaType.image) {
        paths.add(a.normalizedPath);
      } else if (a.type == MediaType.documentPdf && a.documentPages != null) {
        for (final p in a.documentPages!) {
          if (p.scannedImagePath != null && p.scannedImagePath!.isNotEmpty) {
            paths.add(p.scannedImagePath!);
          }
        }
      } else if (a.type == MediaType.video && a.videoKeyframes != null) {
        for (final k in a.videoKeyframes!) {
          if (k.framePath.isNotEmpty) {
            paths.add(k.framePath);
          }
        }
      }
    }
    return paths;
  }

  /// List of PDF document attachments.
  List<MediaAttachment> get documentAttachments =>
      attachments.where((a) => a.type == MediaType.documentPdf).toList();

  /// List of video attachments.
  List<MediaAttachment> get videoAttachments =>
      attachments.where((a) => a.type == MediaType.video).toList();
}
