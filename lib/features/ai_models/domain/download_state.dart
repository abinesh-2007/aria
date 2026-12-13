/// Lifecycle statuses for persistent on-device model downloads.
enum DownloadStatus {
  notStarted('not_started', 'Not Started'),
  queued('queued', 'Queued'),
  downloading('downloading', 'Downloading'),
  paused('paused', 'Paused'),
  waitingForNetwork('waiting_for_network', 'Waiting for Wi-Fi'),
  retrying('retrying', 'Retrying'),
  completed('completed', 'Completed'),
  failed('failed', 'Failed'),
  cancelled('cancelled', 'Cancelled'),
  validating('validating', 'Validating');

  final String id;
  final String label;

  const DownloadStatus(this.id, this.label);

  static DownloadStatus fromId(String? id) {
    for (final status in DownloadStatus.values) {
      if (status.id == id) return status;
    }
    return DownloadStatus.notStarted;
  }
}

/// Immutable state snapshot of an ongoing, paused, or completed model download.
class ModelDownloadState {
  final String modelId;
  final String downloadUrl;
  final String destinationFile;
  final int downloadedBytes;
  final int totalBytes;
  final DownloadStatus status;
  final String? lastError;
  final int lastUpdateTimestamp;
  final bool wifiOnly;
  final int speedBytesPerSec;
  final int etaSeconds;

  const ModelDownloadState({
    this.modelId = '',
    this.downloadUrl = '',
    this.destinationFile = '',
    this.downloadedBytes = 0,
    this.totalBytes = 0,
    this.status = DownloadStatus.notStarted,
    this.lastError,
    this.lastUpdateTimestamp = 0,
    this.wifiOnly = true,
    this.speedBytesPerSec = 0,
    this.etaSeconds = 0,
  });

  bool get isActive =>
      status == DownloadStatus.downloading ||
      status == DownloadStatus.queued ||
      status == DownloadStatus.retrying ||
      status == DownloadStatus.validating;

  bool get isPaused => status == DownloadStatus.paused;
  bool get isWaitingForNetwork => status == DownloadStatus.waitingForNetwork;
  bool get isCompleted => status == DownloadStatus.completed;
  bool get isFailed => status == DownloadStatus.failed;

  double get progress {
    if (totalBytes <= 0) return 0.0;
    return (downloadedBytes / totalBytes).clamp(0.0, 1.0);
  }

  String get formattedProgressPercentage {
    return '${(progress * 100).toStringAsFixed(1)}%';
  }

  String get formattedDownloadedSize {
    return _formatBytes(downloadedBytes);
  }

  String get formattedTotalSize {
    return _formatBytes(totalBytes);
  }

  String get formattedSpeed {
    if (speedBytesPerSec <= 0) return '0.0 MB/s';
    final mbps = speedBytesPerSec / (1024.0 * 1024.0);
    return '${mbps.toStringAsFixed(1)} MB/s';
  }

  String get formattedEta {
    if (etaSeconds <= 0) return 'Calculating...';
    final minutes = etaSeconds ~/ 60;
    final seconds = etaSeconds % 60;
    if (minutes > 0) {
      return '${minutes}m ${seconds}s remaining';
    }
    return '${seconds}s remaining';
  }

  static String _formatBytes(int bytes) {
    if (bytes <= 0) return '0 B';
    final mb = bytes / (1024.0 * 1024.0);
    if (mb < 1000) {
      return '${mb.toStringAsFixed(1)} MB';
    }
    final gb = mb / 1024.0;
    return '${gb.toStringAsFixed(2)} GB';
  }

  ModelDownloadState copyWith({
    String? modelId,
    String? downloadUrl,
    String? destinationFile,
    int? downloadedBytes,
    int? totalBytes,
    DownloadStatus? status,
    String? lastError,
    int? lastUpdateTimestamp,
    bool? wifiOnly,
    int? speedBytesPerSec,
    int? etaSeconds,
  }) {
    return ModelDownloadState(
      modelId: modelId ?? this.modelId,
      downloadUrl: downloadUrl ?? this.downloadUrl,
      destinationFile: destinationFile ?? this.destinationFile,
      downloadedBytes: downloadedBytes ?? this.downloadedBytes,
      totalBytes: totalBytes ?? this.totalBytes,
      status: status ?? this.status,
      lastError: lastError ?? this.lastError,
      lastUpdateTimestamp: lastUpdateTimestamp ?? this.lastUpdateTimestamp,
      wifiOnly: wifiOnly ?? this.wifiOnly,
      speedBytesPerSec: speedBytesPerSec ?? this.speedBytesPerSec,
      etaSeconds: etaSeconds ?? this.etaSeconds,
    );
  }

  factory ModelDownloadState.fromMap(Map<dynamic, dynamic> map) {
    return ModelDownloadState(
      modelId: (map['modelId'] as String?) ?? '',
      downloadUrl: (map['downloadUrl'] as String?) ?? '',
      destinationFile: (map['destinationFile'] as String?) ?? '',
      downloadedBytes: (map['downloadedBytes'] as num?)?.toInt() ?? 0,
      totalBytes: (map['totalBytes'] as num?)?.toInt() ?? 0,
      status: DownloadStatus.fromId(map['status'] as String?),
      lastError: map['lastError'] as String?,
      lastUpdateTimestamp: (map['lastUpdateTimestamp'] as num?)?.toInt() ?? 0,
      wifiOnly: (map['wifiOnly'] as bool?) ?? true,
      speedBytesPerSec: (map['speedBytesPerSec'] as num?)?.toInt() ?? 0,
      etaSeconds: (map['etaSeconds'] as num?)?.toInt() ?? 0,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'modelId': modelId,
      'downloadUrl': downloadUrl,
      'destinationFile': destinationFile,
      'downloadedBytes': downloadedBytes,
      'totalBytes': totalBytes,
      'status': status.id,
      'lastError': lastError,
      'lastUpdateTimestamp': lastUpdateTimestamp,
      'wifiOnly': wifiOnly,
      'speedBytesPerSec': speedBytesPerSec,
      'etaSeconds': etaSeconds,
    };
  }
}
