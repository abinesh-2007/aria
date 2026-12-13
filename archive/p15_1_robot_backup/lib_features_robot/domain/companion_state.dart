import 'companion_device.dart';

enum CompanionConnectionState {
  disconnected,
  scanning,
  connecting,
  connected,
  reconnecting,
  error;

  static CompanionConnectionState fromWire(String? value) {
    return switch (value?.toLowerCase()) {
      'scanning' => CompanionConnectionState.scanning,
      'connecting' => CompanionConnectionState.connecting,
      'connected' => CompanionConnectionState.connected,
      'reconnecting' => CompanionConnectionState.reconnecting,
      'error' => CompanionConnectionState.error,
      _ => CompanionConnectionState.disconnected,
    };
  }
}

enum CompanionDisplayMode {
  auto('A', 'Auto'),
  face('F', 'Face Only'),
  musicDashboard('M', 'Music Dashboard'),
  musicCompanion('C', 'Music Companion'),
  navigation('N', 'Navigation'),
  clock('K', 'Ambient Clock'),
  battery('B', 'Battery Dial');

  final String code;
  final String label;

  const CompanionDisplayMode(this.code, this.label);

  static CompanionDisplayMode fromCode(String? code) {
    return CompanionDisplayMode.values.firstWhere(
      (m) => m.code.toUpperCase() == code?.toUpperCase(),
      orElse: () => CompanionDisplayMode.auto,
    );
  }
}

class CompanionMapTransportInfo {
  final String compatibility; // 'compatible', 'outdated_firmware', 'unknown', 'disconnected'
  final int? firmwareProtocolVersion;
  final int negotiatedMtu;
  final int maxAttPayload;
  final int lastFrameId;
  final int lastAckFrameId;
  final int? lastAckStatus;
  final int lastAckTimestampMs;
  final int lastSentTimestampMs;
  final int lastTransferDurationMs;
  final double measuredFps;
  final int framesSent;
  final int framesAcked;
  final int framesRejected;
  final int framesSkipped;
  final String transmissionStatus;
  final int displayWidth;
  final int displayHeight;
  final String displayType;
  final bool isColor565;
  final bool supportsVectorNavV3;
  final int expressionCount;
  final int themeCount;
  final int conceptCount;
  final int sequenceCount;
  final String firmwareVersion;
  final bool micPinReserved;
  final bool spkPinReserved;
  final bool micReady;
  final bool spkReady;

  const CompanionMapTransportInfo({
    this.compatibility = 'disconnected',
    this.firmwareProtocolVersion,
    this.negotiatedMtu = 23,
    this.maxAttPayload = 20,
    this.lastFrameId = 0,
    this.lastAckFrameId = 0,
    this.lastAckStatus,
    this.lastAckTimestampMs = 0,
    this.lastSentTimestampMs = 0,
    this.lastTransferDurationMs = 0,
    this.measuredFps = 0.0,
    this.framesSent = 0,
    this.framesAcked = 0,
    this.framesRejected = 0,
    this.framesSkipped = 0,
    this.transmissionStatus = 'BLE disconnected',
    this.displayWidth = 128,
    this.displayHeight = 64,
    this.displayType = 'ssd1306',
    this.isColor565 = false,
    this.supportsVectorNavV3 = false,
    this.expressionCount = 16,
    this.themeCount = 1,
    this.conceptCount = 1,
    this.sequenceCount = 0,
    this.firmwareVersion = '2.0.0',
    this.micPinReserved = false,
    this.spkPinReserved = false,
    this.micReady = false,
    this.spkReady = false,
  });

  bool get isFirmwareCompatible => compatibility == 'compatible';
  bool get isOutdatedFirmware => compatibility == 'outdated_firmware';
  bool get isCircularTft => displayType == 'gc9a01' || (displayWidth == 240 && displayHeight == 240);

  factory CompanionMapTransportInfo.fromMap(Map<Object?, Object?> map) {
    return CompanionMapTransportInfo(
      compatibility: (map['compatibility'] as String?) ?? 'disconnected',
      firmwareProtocolVersion:
          (map['firmwareProtocolVersion'] as num?)?.toInt(),
      negotiatedMtu: (map['negotiatedMtu'] as num?)?.toInt() ?? 23,
      maxAttPayload: (map['maxAttPayload'] as num?)?.toInt() ?? 20,
      lastFrameId: (map['lastFrameId'] as num?)?.toInt() ?? 0,
      lastAckFrameId: (map['lastAckFrameId'] as num?)?.toInt() ?? 0,
      lastAckStatus: (map['lastAckStatus'] as num?)?.toInt(),
      lastAckTimestampMs: (map['lastAckTimestampMs'] as num?)?.toInt() ?? 0,
      lastSentTimestampMs: (map['lastSentTimestampMs'] as num?)?.toInt() ?? 0,
      lastTransferDurationMs:
          (map['lastTransferDurationMs'] as num?)?.toInt() ?? 0,
      measuredFps: (map['measuredFps'] as num?)?.toDouble() ?? 0.0,
      framesSent: (map['framesSent'] as num?)?.toInt() ?? 0,
      framesAcked: (map['framesAcked'] as num?)?.toInt() ?? 0,
      framesRejected: (map['framesRejected'] as num?)?.toInt() ?? 0,
      framesSkipped: (map['framesSkipped'] as num?)?.toInt() ?? 0,
      transmissionStatus:
          (map['transmissionStatus'] as String?) ?? 'BLE disconnected',
      displayWidth: (map['displayWidth'] as num?)?.toInt() ?? 128,
      displayHeight: (map['displayHeight'] as num?)?.toInt() ?? 64,
      displayType: (map['displayType'] as String?) ?? 'ssd1306',
      isColor565: (map['isColor565'] as bool?) ?? false,
      supportsVectorNavV3: (map['supportsVectorNavV3'] as bool?) ?? false,
      expressionCount: (map['expressionCount'] as num?)?.toInt() ?? 16,
      themeCount: (map['themeCount'] as num?)?.toInt() ?? 1,
      conceptCount: (map['conceptCount'] as num?)?.toInt() ?? 1,
      sequenceCount: (map['sequenceCount'] as num?)?.toInt() ?? 0,
      firmwareVersion: (map['firmwareVersion'] as String?) ?? '2.0.0',
      micPinReserved: (map['micPinReserved'] as bool?) ?? false,
      spkPinReserved: (map['spkPinReserved'] as bool?) ?? false,
      micReady: (map['micReady'] as bool?) ?? false,
      spkReady: (map['spkReady'] as bool?) ?? false,
    );
  }
}

class CompanionBatteryInfo {
  final int percentage;
  final bool isCharging;
  final bool isFull;
  final int timestampMs;

  const CompanionBatteryInfo({
    required this.percentage,
    required this.isCharging,
    required this.isFull,
    required this.timestampMs,
  });

  factory CompanionBatteryInfo.fromMap(Map<Object?, Object?> map) {
    return CompanionBatteryInfo(
      percentage: (map['percentage'] as num?)?.toInt() ?? 0,
      isCharging: (map['isCharging'] as bool?) ?? false,
      isFull: (map['isFull'] as bool?) ?? false,
      timestampMs: (map['timestampMs'] as num?)?.toInt() ?? 0,
    );
  }
}

class CompanionMediaInfo {
  final String status; // 'playing', 'paused', 'stopped'
  final String title;
  final String artist;
  final int positionMs;
  final int durationMs;
  final String packageName;

  const CompanionMediaInfo({
    this.status = 'stopped',
    this.title = '',
    this.artist = '',
    this.positionMs = 0,
    this.durationMs = 0,
    this.packageName = '',
  });

  bool get isPlaying => status == 'playing';
  bool get isPaused => status == 'paused';
  bool get isStopped => status == 'stopped';

  factory CompanionMediaInfo.fromMap(Map<Object?, Object?> map) {
    return CompanionMediaInfo(
      status: (map['status'] as String?) ?? 'stopped',
      title: (map['title'] as String?) ?? '',
      artist: (map['artist'] as String?) ?? '',
      positionMs: (map['positionMs'] as num?)?.toInt() ?? 0,
      durationMs: (map['durationMs'] as num?)?.toInt() ?? 0,
      packageName: (map['packageName'] as String?) ?? '',
    );
  }
}

enum AudioRoutePreference {
  auto('auto', 'Automatic'),
  phone('phone', 'Phone'),
  robot('robot', 'Robot');

  final String wire;
  final String label;
  const AudioRoutePreference(this.wire, this.label);

  static AudioRoutePreference fromWire(String? raw) {
    return switch (raw?.toLowerCase()) {
      'phone' => AudioRoutePreference.phone,
      'robot' => AudioRoutePreference.robot,
      _ => AudioRoutePreference.auto,
    };
  }
}

class VoiceLinkInfo {
  final bool enabled;
  final AudioRoutePreference micSource;
  final AudioRoutePreference speakerSource;
  final int robotVolumePct;
  final bool micMuted;
  final bool spkMuted;
  final bool autoFallback;
  final String wifiSsid;
  final String robotIp;
  final int audioPort;
  final int netState; // 0=offline, 1=connecting, 2=sta, 3=softap, 4=authError
  final bool audioWifiConnected;
  final bool audioAuthenticated;
  final bool micPinReserved;
  final bool spkPinReserved;
  final bool micInitialized;
  final bool spkInitialized;
  final double lastMicRms;
  final bool micSpeechDetected;
  final int audioLatencyMs;
  final String? audioWifiError;
  final String? rawAudioWifiError;
  final String wifiConnectionMethod;
  final String directWifiState;
  final String directWifiRoute;
  final String softApSsid;
  final bool bleAuthenticated;
  final bool phoneHotspotActive;
  final int voiceBytesSent;
  final int voiceBytesReceived;
  final int diagFreeHeap;
  final int diagLargestBlock;
  final int diagMicSamples;
  final int diagSpkSamples;
  final int diagSpkUnderruns;
  final int diagMicOverruns;
  final int diagDroppedPackets;
  final int diagAuthFailures;
  final int activeSessionId;

  const VoiceLinkInfo({
    this.enabled = true,
    this.micSource = AudioRoutePreference.auto,
    this.speakerSource = AudioRoutePreference.auto,
    this.robotVolumePct = 25,
    this.micMuted = false,
    this.spkMuted = false,
    this.autoFallback = true,
    this.wifiSsid = '',
    this.robotIp = '',
    this.audioPort = 8765,
    this.netState = 0,
    this.audioWifiConnected = false,
    this.audioAuthenticated = false,
    this.micPinReserved = false,
    this.spkPinReserved = false,
    this.micInitialized = false,
    this.spkInitialized = false,
    this.lastMicRms = 0.0,
    this.micSpeechDetected = false,
    this.audioLatencyMs = 0,
    this.audioWifiError,
    this.rawAudioWifiError,
    this.wifiConnectionMethod = 'direct',
    this.directWifiState = 'idle',
    this.directWifiRoute = '',
    this.softApSsid = '',
    this.bleAuthenticated = false,
    this.phoneHotspotActive = false,
    this.voiceBytesSent = 0,
    this.voiceBytesReceived = 0,
    this.diagFreeHeap = 0,
    this.diagLargestBlock = 0,
    this.diagMicSamples = 0,
    this.diagSpkSamples = 0,
    this.diagSpkUnderruns = 0,
    this.diagMicOverruns = 0,
    this.diagDroppedPackets = 0,
    this.diagAuthFailures = 0,
    this.activeSessionId = 0,
  });

  String get netStateLabel => switch (netState) {
        1 => 'Connecting Wi-Fi',
        2 => 'Wi-Fi Connected',
        3 => 'Robot SoftAP Active',
        4 => 'Auth Error',
        _ => 'Offline',
      };

  factory VoiceLinkInfo.fromMap(Map<Object?, Object?> map) {
    return VoiceLinkInfo(
      enabled: (map['enabled'] as bool?) ?? true,
      micSource: AudioRoutePreference.fromWire(map['micSource'] as String?),
      speakerSource:
          AudioRoutePreference.fromWire(map['speakerSource'] as String?),
      robotVolumePct: (map['robotVolumePct'] as num?)?.toInt() ?? 25,
      micMuted: (map['micMuted'] as bool?) ?? false,
      spkMuted: (map['spkMuted'] as bool?) ?? false,
      autoFallback: (map['autoFallback'] as bool?) ?? true,
      wifiSsid: (map['wifiSsid'] as String?) ?? '',
      robotIp: (map['robotIp'] as String?) ?? '',
      audioPort: (map['audioPort'] as num?)?.toInt() ?? 8765,
      netState: (map['netState'] as num?)?.toInt() ?? 0,
      audioWifiConnected: (map['audioWifiConnected'] as bool?) ?? false,
      audioAuthenticated: (map['audioAuthenticated'] as bool?) ?? false,
      micPinReserved: (map['micPinReserved'] as bool?) ?? false,
      spkPinReserved: (map['spkPinReserved'] as bool?) ?? false,
      micInitialized: (map['micInitialized'] as bool?) ?? false,
      spkInitialized: (map['spkInitialized'] as bool?) ?? false,
      lastMicRms: (map['lastMicRms'] as num?)?.toDouble() ?? 0.0,
      micSpeechDetected: (map['micSpeechDetected'] as bool?) ?? false,
      audioLatencyMs: (map['audioLatencyMs'] as num?)?.toInt() ?? 0,
      audioWifiError: map['audioWifiError'] as String?,
      rawAudioWifiError: map['rawAudioWifiError'] as String?,
      wifiConnectionMethod: (map['wifiConnectionMethod'] as String?) ?? 'direct',
      directWifiState: (map['directWifiState'] as String?) ?? 'idle',
      directWifiRoute: (map['directWifiRoute'] as String?) ?? '',
      softApSsid: (map['softApSsid'] as String?) ?? '',
      bleAuthenticated: (map['bleAuthenticated'] as bool?) ?? false,
      phoneHotspotActive: (map['phoneHotspotActive'] as bool?) ?? false,
      voiceBytesSent: (map['voiceBytesSent'] as num?)?.toInt() ?? 0,
      voiceBytesReceived: (map['voiceBytesReceived'] as num?)?.toInt() ?? 0,
      diagFreeHeap: (map['diagFreeHeap'] as num?)?.toInt() ?? 0,
      diagLargestBlock: (map['diagLargestBlock'] as num?)?.toInt() ?? 0,
      diagMicSamples: (map['diagMicSamples'] as num?)?.toInt() ?? 0,
      diagSpkSamples: (map['diagSpkSamples'] as num?)?.toInt() ?? 0,
      diagSpkUnderruns: (map['diagSpkUnderruns'] as num?)?.toInt() ?? 0,
      diagMicOverruns: (map['diagMicOverruns'] as num?)?.toInt() ?? 0,
      diagDroppedPackets: (map['diagDroppedPackets'] as num?)?.toInt() ?? 0,
      diagAuthFailures: (map['diagAuthFailures'] as num?)?.toInt() ?? 0,
      activeSessionId: (map['activeSessionId'] as num?)?.toInt() ?? 0,
    );
  }
}

class CompanionState {
  final CompanionConnectionState connectionState;
  final String? errorMessage;
  final bool bluetoothSupported;
  final bool bluetoothEnabled;
  final bool hasBluetoothPermissions;
  final bool hasNotificationAccess;
  final bool mediaSyncAvailable;
  final String? connectedDeviceAddress;
  final String? connectedDeviceName;
  final String? lastDeviceAddress;
  final String? lastDeviceName;
  final bool autoReconnect;
  final bool batterySyncEnabled;
  final bool musicSyncEnabled;
  final CompanionDisplayMode displayMode;
  final int lastSyncTimestampMs;
  final List<CompanionDevice> discoveredDevices;
  final CompanionBatteryInfo? battery;
  final CompanionMediaInfo media;
  final CompanionMapTransportInfo mapTransport;
  final String themeId;
  final String conceptId;
  final int haloIntensity;
  final int brightnessPct;
  final bool reducedMotion;
  final int expressionIntensity;
  final String currentExpression;
  final VoiceLinkInfo voiceLink;

  const CompanionState({
    this.connectionState = CompanionConnectionState.disconnected,
    this.errorMessage,
    this.bluetoothSupported = true,
    this.bluetoothEnabled = false,
    this.hasBluetoothPermissions = false,
    this.hasNotificationAccess = false,
    this.mediaSyncAvailable = true,
    this.connectedDeviceAddress,
    this.connectedDeviceName,
    this.lastDeviceAddress,
    this.lastDeviceName,
    this.autoReconnect = true,
    this.batterySyncEnabled = true,
    this.musicSyncEnabled = true,
    this.displayMode = CompanionDisplayMode.auto,
    this.lastSyncTimestampMs = 0,
    this.discoveredDevices = const [],
    this.battery,
    this.media = const CompanionMediaInfo(),
    this.mapTransport = const CompanionMapTransportInfo(),
    this.themeId = 'arctic_cyan',
    this.conceptId = 'pure_orbit',
    this.haloIntensity = 65,
    this.brightnessPct = 100,
    this.reducedMotion = false,
    this.expressionIntensity = 78,
    this.currentExpression = 'neutral',
    this.voiceLink = const VoiceLinkInfo(),
  });

  bool get isConnected => connectionState == CompanionConnectionState.connected;
  bool get isBusy =>
      connectionState == CompanionConnectionState.scanning ||
      connectionState == CompanionConnectionState.connecting ||
      connectionState == CompanionConnectionState.reconnecting;

  CompanionState copyWith({
    CompanionConnectionState? connectionState,
    String? errorMessage,
    bool clearError = false,
    bool? bluetoothSupported,
    bool? bluetoothEnabled,
    bool? hasBluetoothPermissions,
    bool? hasNotificationAccess,
    bool? mediaSyncAvailable,
    String? connectedDeviceAddress,
    String? connectedDeviceName,
    String? lastDeviceAddress,
    String? lastDeviceName,
    bool? autoReconnect,
    bool? batterySyncEnabled,
    bool? musicSyncEnabled,
    CompanionDisplayMode? displayMode,
    int? lastSyncTimestampMs,
    List<CompanionDevice>? discoveredDevices,
    CompanionBatteryInfo? battery,
    CompanionMediaInfo? media,
    CompanionMapTransportInfo? mapTransport,
    String? themeId,
    String? conceptId,
    int? haloIntensity,
    int? brightnessPct,
    bool? reducedMotion,
    int? expressionIntensity,
    String? currentExpression,
    VoiceLinkInfo? voiceLink,
  }) {
    return CompanionState(
      connectionState: connectionState ?? this.connectionState,
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
      bluetoothSupported: bluetoothSupported ?? this.bluetoothSupported,
      bluetoothEnabled: bluetoothEnabled ?? this.bluetoothEnabled,
      hasBluetoothPermissions:
          hasBluetoothPermissions ?? this.hasBluetoothPermissions,
      hasNotificationAccess:
          hasNotificationAccess ?? this.hasNotificationAccess,
      mediaSyncAvailable: mediaSyncAvailable ?? this.mediaSyncAvailable,
      connectedDeviceAddress:
          connectedDeviceAddress ?? this.connectedDeviceAddress,
      connectedDeviceName: connectedDeviceName ?? this.connectedDeviceName,
      lastDeviceAddress: lastDeviceAddress ?? this.lastDeviceAddress,
      lastDeviceName: lastDeviceName ?? this.lastDeviceName,
      autoReconnect: autoReconnect ?? this.autoReconnect,
      batterySyncEnabled: batterySyncEnabled ?? this.batterySyncEnabled,
      musicSyncEnabled: musicSyncEnabled ?? this.musicSyncEnabled,
      displayMode: displayMode ?? this.displayMode,
      lastSyncTimestampMs: lastSyncTimestampMs ?? this.lastSyncTimestampMs,
      discoveredDevices: discoveredDevices ?? this.discoveredDevices,
      battery: battery ?? this.battery,
      media: media ?? this.media,
      mapTransport: mapTransport ?? this.mapTransport,
      themeId: themeId ?? this.themeId,
      conceptId: conceptId ?? this.conceptId,
      haloIntensity: haloIntensity ?? this.haloIntensity,
      brightnessPct: brightnessPct ?? this.brightnessPct,
      reducedMotion: reducedMotion ?? this.reducedMotion,
      expressionIntensity: expressionIntensity ?? this.expressionIntensity,
      currentExpression: currentExpression ?? this.currentExpression,
      voiceLink: voiceLink ?? this.voiceLink,
    );
  }

  factory CompanionState.fromMap(Map<Object?, Object?> map) {
    final rawDevices = map['discoveredDevices'] as List<Object?>? ?? const [];
    final devices = rawDevices
        .whereType<Map<Object?, Object?>>()
        .map(CompanionDevice.fromMap)
        .toList();

    final rawBattery = map['battery'];
    final battery = rawBattery is Map<Object?, Object?>
        ? CompanionBatteryInfo.fromMap(rawBattery)
        : null;

    final rawMedia = map['media'];
    final media = rawMedia is Map<Object?, Object?>
        ? CompanionMediaInfo.fromMap(rawMedia)
        : const CompanionMediaInfo();

    final rawTransport = map['mapTransport'];
    final mapTransport = rawTransport is Map<Object?, Object?>
        ? CompanionMapTransportInfo.fromMap(rawTransport)
        : const CompanionMapTransportInfo();

    final rawVoiceLink = map['voiceLink'];
    final voiceLink = rawVoiceLink is Map<Object?, Object?>
        ? VoiceLinkInfo.fromMap(rawVoiceLink)
        : const VoiceLinkInfo();

    return CompanionState(
      connectionState:
          CompanionConnectionState.fromWire(map['connectionState'] as String?),
      errorMessage: map['errorMessage'] as String?,
      bluetoothSupported: (map['bluetoothSupported'] as bool?) ?? true,
      bluetoothEnabled: (map['bluetoothEnabled'] as bool?) ?? false,
      hasBluetoothPermissions:
          (map['hasBluetoothPermissions'] as bool?) ?? false,
      hasNotificationAccess: (map['hasNotificationAccess'] as bool?) ?? false,
      mediaSyncAvailable: (map['mediaSyncAvailable'] as bool?) ?? true,
      connectedDeviceAddress: map['connectedDeviceAddress'] as String?,
      connectedDeviceName: map['connectedDeviceName'] as String?,
      lastDeviceAddress: map['lastDeviceAddress'] as String?,
      lastDeviceName: map['lastDeviceName'] as String?,
      autoReconnect: (map['autoReconnect'] as bool?) ?? true,
      batterySyncEnabled: (map['batterySyncEnabled'] as bool?) ?? true,
      musicSyncEnabled: (map['musicSyncEnabled'] as bool?) ?? true,
      displayMode: CompanionDisplayMode.fromCode(map['displayMode'] as String?),
      lastSyncTimestampMs: (map['lastSyncTimestampMs'] as num?)?.toInt() ?? 0,
      discoveredDevices: devices,
      battery: battery,
      media: media,
      mapTransport: mapTransport,
      themeId: (map['themeId'] as String?) ?? 'arctic_cyan',
      conceptId: (map['conceptId'] as String?) ?? 'pure_orbit',
      haloIntensity: (map['haloIntensity'] as num?)?.toInt() ?? 65,
      brightnessPct: (map['brightnessPct'] as num?)?.toInt() ?? 100,
      reducedMotion: (map['reducedMotion'] as bool?) ?? false,
      expressionIntensity: (map['expressionIntensity'] as num?)?.toInt() ?? 78,
      voiceLink: voiceLink,
    );
  }
}
