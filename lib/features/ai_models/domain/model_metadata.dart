/// Metadata describing on-device models supported by the AI Companion.
class ModelMetadata {
  final String id;
  final String name;
  final String version;
  final String fileName;
  final String downloadUrl;
  final int sizeBytes;
  final String quantization;
  final String description;
  final int requiredRamMb;
  final bool isDownloaded;
  final bool isLoaded;
  final String? localPath;

  const ModelMetadata({
    required this.id,
    required this.name,
    required this.version,
    required this.fileName,
    required this.downloadUrl,
    required this.sizeBytes,
    required this.quantization,
    required this.description,
    required this.requiredRamMb,
    this.isDownloaded = false,
    this.isLoaded = false,
    this.localPath,
  });

  String get formattedSize {
    if (sizeBytes <= 0) return '0 MB';
    final gb = sizeBytes / (1024 * 1024 * 1024);
    if (gb >= 1.0) {
      return '${gb.toStringAsFixed(1)} GB';
    }
    final mb = sizeBytes / (1024 * 1024);
    return '${mb.toStringAsFixed(0)} MB';
  }

  ModelMetadata copyWith({
    String? id,
    String? name,
    String? version,
    String? fileName,
    String? downloadUrl,
    int? sizeBytes,
    String? quantization,
    String? description,
    int? requiredRamMb,
    bool? isDownloaded,
    bool? isLoaded,
    String? localPath,
  }) {
    return ModelMetadata(
      id: id ?? this.id,
      name: name ?? this.name,
      version: version ?? this.version,
      fileName: fileName ?? this.fileName,
      downloadUrl: downloadUrl ?? this.downloadUrl,
      sizeBytes: sizeBytes ?? this.sizeBytes,
      quantization: quantization ?? this.quantization,
      description: description ?? this.description,
      requiredRamMb: requiredRamMb ?? this.requiredRamMb,
      isDownloaded: isDownloaded ?? this.isDownloaded,
      isLoaded: isLoaded ?? this.isLoaded,
      localPath: localPath ?? this.localPath,
    );
  }
}
