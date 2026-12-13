import 'dart:convert';
import 'package:flutter/services.dart';
import '../domain/nav_models.dart';
import '../../robot/domain/companion_state.dart';

class LocationPermissionStatus {
  final bool hasFineLocation;
  final bool hasCoarseLocation;
  final bool gpsEnabled;

  const LocationPermissionStatus({
    this.hasFineLocation = false,
    this.hasCoarseLocation = false,
    this.gpsEnabled = false,
  });

  factory LocationPermissionStatus.fromMap(Map<Object?, Object?>? map) {
    if (map == null) return const LocationPermissionStatus();
    return LocationPermissionStatus(
      hasFineLocation: (map['hasFineLocation'] as bool?) ?? false,
      hasCoarseLocation: (map['hasCoarseLocation'] as bool?) ?? false,
      gpsEnabled: (map['gpsEnabled'] as bool?) ?? false,
    );
  }
}

class NativeLocationFix {
  final double lat;
  final double lon;
  final double accuracyMeters;
  final double? speedMps;
  final double? bearingDeg;
  final int timestampMs;

  const NativeLocationFix({
    required this.lat,
    required this.lon,
    required this.accuracyMeters,
    this.speedMps,
    this.bearingDeg,
    required this.timestampMs,
  });

  GeoPoint get point => GeoPoint(lat, lon);

  factory NativeLocationFix.fromMap(Map<Object?, Object?> map) {
    return NativeLocationFix(
      lat: (map['lat'] as num).toDouble(),
      lon: (map['lon'] as num).toDouble(),
      accuracyMeters: (map['accuracyMeters'] as num?)?.toDouble() ?? 50.0,
      speedMps: (map['speedMps'] as num?)?.toDouble(),
      bearingDeg: (map['bearingDeg'] as num?)?.toDouble(),
      timestampMs: (map['timestampMs'] as num?)?.toInt() ?? 0,
    );
  }
}

class NativeNavigationSnapshot {
  final bool isNavigating;
  final bool isTestMode;
  final NavigationSourcePreference navigationSource;
  final bool autoDetectGoogleMaps;
  final ActiveNavigationSource activeSource;
  final bool hasRouteGeometry;
  final String roadSourceLabel;
  final int surroundingRoadCount;
  final bool mapDataUnavailable;
  final bool backgroundLocationBlocked;
  final bool isGoogleMapsArmed;
  final bool hasNotificationAccess;
  final GoogleMapsCompanionStatus googleMaps;
  final SharedDestinationPayload? pendingSharedDestination;
  final double? latitude;
  final double? longitude;
  final double? accuracyMeters;
  final double? speedKmh;
  final double? headingDeg;
  final String gpsQuality;
  final double? nextTurnDistanceMeters;
  final double? remainingDistanceMeters;
  final double? remainingDurationSeconds;
  final String upcomingManeuverType;
  final String upcomingInstruction;
  final String upcomingRoadName;
  final int? roundaboutExit;
  final double metersPerPixel;
  final bool isOffRoute;
  final bool isUncertainMatch;
  final bool isArrived;
  final bool requestReroute;
  final bool requestRoadRefresh;
  final Uint8List oledFrameBytes;
  final CompanionMapTransportInfo? transport;

  NativeNavigationSnapshot({
    required this.isNavigating,
    required this.isTestMode,
    this.navigationSource = NavigationSourcePreference.autoGoogleMaps,
    this.autoDetectGoogleMaps = true,
    this.activeSource = ActiveNavigationSource.none,
    this.hasRouteGeometry = false,
    this.roadSourceLabel = 'OpenStreetMap',
    this.surroundingRoadCount = 0,
    this.mapDataUnavailable = false,
    this.backgroundLocationBlocked = false,
    this.isGoogleMapsArmed = false,
    this.hasNotificationAccess = false,
    this.googleMaps = const GoogleMapsCompanionStatus(),
    this.pendingSharedDestination,
    this.latitude,
    this.longitude,
    this.accuracyMeters,
    this.speedKmh,
    this.headingDeg,
    this.gpsQuality = 'lost',
    this.nextTurnDistanceMeters,
    this.remainingDistanceMeters,
    this.remainingDurationSeconds,
    this.upcomingManeuverType = 'straight',
    this.upcomingInstruction = '',
    this.upcomingRoadName = '',
    this.roundaboutExit,
    this.metersPerPixel = 3.5,
    this.isOffRoute = false,
    this.isUncertainMatch = false,
    this.isArrived = false,
    this.requestReroute = false,
    this.requestRoadRefresh = false,
    Uint8List? oledFrameBytes,
    this.transport,
  }) : oledFrameBytes = oledFrameBytes ?? Uint8List(1024);

  factory NativeNavigationSnapshot.fromMap(Map<Object?, Object?> map) {
    final b64 = map['oledFrameBase64'] as String?;
    Uint8List frame;
    if (b64 != null && b64.isNotEmpty) {
      final decoded = base64Decode(b64);
      frame = decoded.length == 1024 ? decoded : Uint8List(1024);
    } else {
      frame = Uint8List(1024);
    }

    final rawTransport = map['transport'];
    final transport = rawTransport is Map<Object?, Object?>
        ? CompanionMapTransportInfo.fromMap(rawTransport)
        : null;

    final rawGmaps = map['googleMaps'];
    final googleMaps = rawGmaps is Map<Object?, Object?>
        ? GoogleMapsCompanionStatus.fromMap(rawGmaps)
        : const GoogleMapsCompanionStatus();

    final rawPendingShare = map['pendingSharedDestination'];
    final pendingShare = rawPendingShare is Map<Object?, Object?>
        ? SharedDestinationPayload.fromMap(rawPendingShare)
        : null;

    return NativeNavigationSnapshot(
      isNavigating: (map['isNavigating'] as bool?) ?? false,
      isTestMode: (map['isTestMode'] as bool?) ?? false,
      navigationSource: NavigationSourcePreference.fromWire(
        map['navigationSource'] as String?,
      ),
      autoDetectGoogleMaps: (map['autoDetectGoogleMaps'] as bool?) ?? true,
      activeSource: ActiveNavigationSource.fromWire(
        map['activeSource'] as String?,
      ),
      hasRouteGeometry: (map['hasRouteGeometry'] as bool?) ?? false,
      roadSourceLabel: (map['roadSourceLabel'] as String?) ?? 'OpenStreetMap',
      surroundingRoadCount: (map['surroundingRoadCount'] as num?)?.toInt() ?? 0,
      mapDataUnavailable: (map['mapDataUnavailable'] as bool?) ?? false,
      backgroundLocationBlocked:
          (map['backgroundLocationBlocked'] as bool?) ?? false,
      isGoogleMapsArmed: (map['isGoogleMapsArmed'] as bool?) ?? false,
      hasNotificationAccess: (map['hasNotificationAccess'] as bool?) ?? false,
      googleMaps: googleMaps,
      pendingSharedDestination: pendingShare,
      latitude: (map['latitude'] as num?)?.toDouble(),
      longitude: (map['longitude'] as num?)?.toDouble(),
      accuracyMeters: (map['accuracyMeters'] as num?)?.toDouble(),
      speedKmh: (map['speedKmh'] as num?)?.toDouble(),
      headingDeg: (map['headingDeg'] as num?)?.toDouble(),
      gpsQuality: (map['gpsQuality'] as String?) ?? 'lost',
      nextTurnDistanceMeters:
          (map['nextTurnDistanceMeters'] as num?)?.toDouble(),
      remainingDistanceMeters:
          (map['remainingDistanceMeters'] as num?)?.toDouble(),
      remainingDurationSeconds:
          (map['remainingDurationSeconds'] as num?)?.toDouble(),
      upcomingManeuverType:
          (map['upcomingManeuverType'] as String?) ?? 'straight',
      upcomingInstruction: (map['upcomingInstruction'] as String?) ?? '',
      upcomingRoadName: (map['upcomingRoadName'] as String?) ?? '',
      roundaboutExit: (map['roundaboutExit'] as num?)?.toInt(),
      metersPerPixel: (map['metersPerPixel'] as num?)?.toDouble() ?? 3.5,
      isOffRoute: (map['isOffRoute'] as bool?) ?? false,
      isUncertainMatch: (map['isUncertainMatch'] as bool?) ?? false,
      isArrived: (map['isArrived'] as bool?) ?? false,
      requestReroute: (map['requestReroute'] as bool?) ?? false,
      requestRoadRefresh: (map['requestRoadRefresh'] as bool?) ?? false,
      oledFrameBytes: frame,
      transport: transport,
    );
  }
}

abstract class NavigationRepository {
  Stream<NativeNavigationSnapshot> watchNavigationStream();
  Future<LocationPermissionStatus> getPermissionAndGpsStatus();
  Future<LocationPermissionStatus> requestLocationPermission();
  Future<void> openLocationSettings();
  Future<NativeLocationFix?> getCurrentLocation();
  Future<NativeNavigationSnapshot> getNavigationState();
  Future<void> startNavigation({
    required NavRoute route,
    required List<RoadSegment> roads,
    required List<BuildingFootprint> buildings,
    required NavigationProviderSettings settings,
  });
  Future<void> updateRoute(NavRoute route);
  Future<void> updateRoadContext(
    List<RoadSegment> roads,
    List<BuildingFootprint> buildings,
  );
  Future<void> updateSettings(NavigationProviderSettings settings);
  Future<void> setNavigationSource(
    NavigationSourcePreference source, {
    required bool autoDetectGoogleMaps,
  });
  Future<void> syncNavigationConfig({
    required String overpassBaseUrl,
    required bool strictOnDeviceOnly,
  });
  Future<bool> armGoogleMapsCompanion();
  Future<SharedDestinationPayload?> consumePendingSharedDestination();
  Future<SharedDestinationPayload?> resolveSharedDestination({
    String? text,
    String? subject,
    String? uri,
  });
  Future<void> stopNavigation();
  Future<void> sendTestFrame(Uint8List frameBytes, {bool corrupted = false});
  Future<void> stopTestFrame();
}

class NativeNavigationRepository implements NavigationRepository {
  static const MethodChannel _method = MethodChannel(
    'com.aicompanion.app/navigation',
  );
  static const EventChannel _events = EventChannel(
    'com.aicompanion.app/navigation_stream',
  );

  @override
  Stream<NativeNavigationSnapshot> watchNavigationStream() {
    return _events
        .receiveBroadcastStream()
        .where((e) => e is Map<Object?, Object?>)
        .map(
          (e) => NativeNavigationSnapshot.fromMap(e as Map<Object?, Object?>),
        );
  }

  @override
  Future<LocationPermissionStatus> getPermissionAndGpsStatus() async {
    final map = await _method.invokeMethod<Map<Object?, Object?>>(
      'getPermissionAndGpsStatus',
    );
    return LocationPermissionStatus.fromMap(map);
  }

  @override
  Future<LocationPermissionStatus> requestLocationPermission() async {
    final map = await _method.invokeMethod<Map<Object?, Object?>>(
      'requestLocationPermission',
    );
    return LocationPermissionStatus.fromMap(map);
  }

  @override
  Future<void> openLocationSettings() async {
    await _method.invokeMethod<void>('openLocationSettings');
  }

  @override
  Future<NativeLocationFix?> getCurrentLocation() async {
    final map = await _method.invokeMethod<Map<Object?, Object?>>(
      'getCurrentLocation',
    );
    if (map == null) return null;
    return NativeLocationFix.fromMap(map);
  }

  @override
  Future<NativeNavigationSnapshot> getNavigationState() async {
    final map = await _method.invokeMethod<Map<Object?, Object?>>(
      'getNavigationState',
    );
    if (map == null) return NativeNavigationSnapshot(isNavigating: false, isTestMode: false);
    return NativeNavigationSnapshot.fromMap(map);
  }

  @override
  Future<void> startNavigation({
    required NavRoute route,
    required List<RoadSegment> roads,
    required List<BuildingFootprint> buildings,
    required NavigationProviderSettings settings,
  }) async {
    await _method.invokeMethod<void>('startNavigation', {
      'route': route.toMap(),
      'roads': roads.map((r) => r.toMap()).toList(),
      'buildings': buildings.map((b) => b.toMap()).toList(),
      'liveNavDisplayEnabled': settings.liveNavDisplayEnabled,
      'autoSwitchNavDisplay': settings.autoSwitchNavDisplay,
      'targetFps': settings.targetFps,
      'showBuildingsOnOled': settings.showBuildingsOnOled,
    });
  }

  @override
  Future<void> updateRoute(NavRoute route) async {
    await _method.invokeMethod<void>('updateRoute', {
      'route': route.toMap(),
    });
  }

  @override
  Future<void> updateRoadContext(
    List<RoadSegment> roads,
    List<BuildingFootprint> buildings,
  ) async {
    await _method.invokeMethod<void>('updateRoadContext', {
      'roads': roads.map((r) => r.toMap()).toList(),
      'buildings': buildings.map((b) => b.toMap()).toList(),
    });
  }

  @override
  Future<void> updateSettings(NavigationProviderSettings settings) async {
    await _method.invokeMethod<void>('updateSettings', {
      'liveNavDisplayEnabled': settings.liveNavDisplayEnabled,
      'autoSwitchNavDisplay': settings.autoSwitchNavDisplay,
      'targetFps': settings.targetFps,
      'showBuildingsOnOled': settings.showBuildingsOnOled,
    });
  }

  @override
  Future<void> setNavigationSource(
    NavigationSourcePreference source, {
    required bool autoDetectGoogleMaps,
  }) async {
    await _method.invokeMethod<void>('setNavigationSource', {
      'source': source.wireCode,
      'autoDetectGoogleMaps': autoDetectGoogleMaps,
    });
  }

  @override
  Future<void> syncNavigationConfig({
    required String overpassBaseUrl,
    required bool strictOnDeviceOnly,
  }) async {
    await _method.invokeMethod<void>('syncNavigationConfig', {
      'overpassBaseUrl': overpassBaseUrl,
      'strictOnDeviceOnly': strictOnDeviceOnly,
    });
  }

  @override
  Future<bool> armGoogleMapsCompanion() async {
    return await _method.invokeMethod<bool>('armGoogleMapsCompanion') ?? false;
  }

  @override
  Future<SharedDestinationPayload?> consumePendingSharedDestination() async {
    final map = await _method.invokeMethod<Map<Object?, Object?>>(
      'consumePendingSharedDestination',
    );
    if (map == null) return null;
    return SharedDestinationPayload.fromMap(map);
  }

  @override
  Future<SharedDestinationPayload?> resolveSharedDestination({
    String? text,
    String? subject,
    String? uri,
  }) async {
    final map = await _method.invokeMethod<Map<Object?, Object?>>(
      'resolveSharedDestination',
      {'text': text, 'subject': subject, 'uri': uri},
    );
    if (map == null) return null;
    return SharedDestinationPayload.fromMap(map);
  }

  @override
  Future<void> stopNavigation() async {
    await _method.invokeMethod<void>('stopNavigation');
  }

  @override
  Future<void> sendTestFrame(Uint8List frameBytes, {bool corrupted = false}) async {
    await _method.invokeMethod<void>('sendTestFrame', {
      'frameBytes': frameBytes,
      'corrupted': corrupted,
    });
  }

  @override
  Future<void> stopTestFrame() async {
    await _method.invokeMethod<void>('stopTestFrame');
  }
}
