import 'dart:convert';

/// Immutable WGS84 geographic coordinate.
class GeoPoint {
  final double lat;
  final double lon;

  const GeoPoint(this.lat, this.lon);

  Map<String, dynamic> toMap() => {'lat': lat, 'lon': lon};

  factory GeoPoint.fromMap(Map<Object?, Object?> map) {
    return GeoPoint(
      (map['lat'] as num).toDouble(),
      (map['lon'] as num).toDouble(),
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is GeoPoint && lat == other.lat && lon == other.lon;

  @override
  int get hashCode => Object.hash(lat, lon);
}

class PlaceSearchResult {
  final String displayName;
  final String shortName;
  final String subtitle;
  final double lat;
  final double lon;
  final String category;

  const PlaceSearchResult({
    required this.displayName,
    required this.shortName,
    required this.subtitle,
    required this.lat,
    required this.lon,
    this.category = '',
  });

  GeoPoint get point => GeoPoint(lat, lon);
}

enum NavManeuverType {
  straight('straight'),
  slightLeft('slight_left'),
  left('left'),
  sharpLeft('sharp_left'),
  slightRight('slight_right'),
  right('right'),
  sharpRight('sharp_right'),
  uTurn('uturn'),
  roundabout('roundabout'),
  exit('exit'),
  depart('depart'),
  arrive('arrive'),
  merge('merge'),
  fork('fork');

  final String wireCode;
  const NavManeuverType(this.wireCode);

  static NavManeuverType fromWire(String? code) {
    return NavManeuverType.values.firstWhere(
      (e) => e.wireCode == code?.toLowerCase(),
      orElse: () => NavManeuverType.straight,
    );
  }

  static NavManeuverType fromOsrm(String? type, String? modifier) {
    final t = (type ?? '').toLowerCase();
    final m = (modifier ?? '').toLowerCase();
    if (t == 'depart') return NavManeuverType.depart;
    if (t == 'arrive') return NavManeuverType.arrive;
    if (t == 'roundabout' || t == 'rotary' || t == 'roundabout turn') {
      return NavManeuverType.roundabout;
    }
    if (t == 'exit roundabout' || t == 'exit rotary' || t == 'off ramp') {
      return NavManeuverType.exit;
    }
    if (t == 'merge') return NavManeuverType.merge;
    if (t == 'fork') {
      if (m.contains('left')) return NavManeuverType.slightLeft;
      if (m.contains('right')) return NavManeuverType.slightRight;
      return NavManeuverType.fork;
    }
    if (m == 'uturn') return NavManeuverType.uTurn;
    if (m == 'sharp left') return NavManeuverType.sharpLeft;
    if (m == 'slight left') return NavManeuverType.slightLeft;
    if (m == 'left') return NavManeuverType.left;
    if (m == 'sharp right') return NavManeuverType.sharpRight;
    if (m == 'slight right') return NavManeuverType.slightRight;
    if (m == 'right') return NavManeuverType.right;
    return NavManeuverType.straight;
  }

  String get displayLabel => switch (this) {
    NavManeuverType.straight => 'Continue straight',
    NavManeuverType.slightLeft => 'Keep left',
    NavManeuverType.left => 'Turn left',
    NavManeuverType.sharpLeft => 'Sharp left',
    NavManeuverType.slightRight => 'Keep right',
    NavManeuverType.right => 'Turn right',
    NavManeuverType.sharpRight => 'Sharp right',
    NavManeuverType.uTurn => 'Make a U-turn',
    NavManeuverType.roundabout => 'Enter roundabout',
    NavManeuverType.exit => 'Take exit',
    NavManeuverType.depart => 'Depart',
    NavManeuverType.arrive => 'Arrive at destination',
    NavManeuverType.merge => 'Merge',
    NavManeuverType.fork => 'Take fork',
  };
}

class NavStep {
  final NavManeuverType maneuverType;
  final GeoPoint maneuverLocation;
  final double distanceMeters;
  final double durationSeconds;
  final String instruction;
  final String roadName;
  final int? roundaboutExit;
  final int geometryIndexStart;
  final int geometryIndexEnd;

  const NavStep({
    required this.maneuverType,
    required this.maneuverLocation,
    required this.distanceMeters,
    required this.durationSeconds,
    required this.instruction,
    required this.roadName,
    this.roundaboutExit,
    required this.geometryIndexStart,
    required this.geometryIndexEnd,
  });

  Map<String, dynamic> toMap() => {
    'maneuverType': maneuverType.wireCode,
    'lat': maneuverLocation.lat,
    'lon': maneuverLocation.lon,
    'distanceMeters': distanceMeters,
    'durationSeconds': durationSeconds,
    'instruction': instruction,
    'roadName': roadName,
    'roundaboutExit': roundaboutExit,
    'geometryIndexStart': geometryIndexStart,
    'geometryIndexEnd': geometryIndexEnd,
  };

  factory NavStep.fromMap(Map<Object?, Object?> map) {
    return NavStep(
      maneuverType: NavManeuverType.fromWire(map['maneuverType'] as String?),
      maneuverLocation: GeoPoint(
        (map['lat'] as num).toDouble(),
        (map['lon'] as num).toDouble(),
      ),
      distanceMeters: (map['distanceMeters'] as num).toDouble(),
      durationSeconds: (map['durationSeconds'] as num).toDouble(),
      instruction: (map['instruction'] as String?) ?? '',
      roadName: (map['roadName'] as String?) ?? '',
      roundaboutExit: (map['roundaboutExit'] as num?)?.toInt(),
      geometryIndexStart: (map['geometryIndexStart'] as num?)?.toInt() ?? 0,
      geometryIndexEnd: (map['geometryIndexEnd'] as num?)?.toInt() ?? 0,
    );
  }
}

enum RoadClass {
  highway(0),
  primary(1),
  secondary(2),
  residential(3),
  service(4);

  final int wirePriority;
  const RoadClass(this.wirePriority);

  static RoadClass fromOsmTag(String? tag) {
    return switch ((tag ?? '').toLowerCase()) {
      'motorway' || 'motorway_link' || 'trunk' || 'trunk_link' => RoadClass.highway,
      'primary' || 'primary_link' => RoadClass.primary,
      'secondary' || 'secondary_link' || 'tertiary' || 'tertiary_link' => RoadClass.secondary,
      'service' || 'track' || 'path' => RoadClass.service,
      _ => RoadClass.residential,
    };
  }
}

class RoadSegment {
  final List<GeoPoint> points;
  final RoadClass roadClass;
  final bool isRoundabout;
  final String name;

  const RoadSegment({
    required this.points,
    this.roadClass = RoadClass.residential,
    this.isRoundabout = false,
    this.name = '',
  });

  Map<String, dynamic> toMap() => {
    'points': points.map((p) => [p.lat, p.lon]).toList(),
    'roadClass': roadClass.name,
    'isRoundabout': isRoundabout,
    'name': name,
  };

  factory RoadSegment.fromMap(Map<Object?, Object?> map) {
    final rawPts = map['points'] as List<Object?>? ?? const [];
    final pts = rawPts
        .whereType<List<Object?>>()
        .where((pair) => pair.length >= 2)
        .map(
          (pair) => GeoPoint(
            (pair[0] as num).toDouble(),
            (pair[1] as num).toDouble(),
          ),
        )
        .toList();
    final rcName = (map['roadClass'] as String?) ?? 'residential';
    final rc = RoadClass.values.firstWhere(
      (e) => e.name == rcName,
      orElse: () => RoadClass.residential,
    );
    return RoadSegment(
      points: pts,
      roadClass: rc,
      isRoundabout: (map['isRoundabout'] as bool?) ?? false,
      name: (map['name'] as String?) ?? '',
    );
  }
}

class BuildingFootprint {
  final List<GeoPoint> points;

  const BuildingFootprint({required this.points});

  Map<String, dynamic> toMap() => {
    'points': points.map((p) => [p.lat, p.lon]).toList(),
  };

  factory BuildingFootprint.fromMap(Map<Object?, Object?> map) {
    final rawPts = map['points'] as List<Object?>? ?? const [];
    final pts = rawPts
        .whereType<List<Object?>>()
        .where((pair) => pair.length >= 2)
        .map(
          (pair) => GeoPoint(
            (pair[0] as num).toDouble(),
            (pair[1] as num).toDouble(),
          ),
        )
        .toList();
    return BuildingFootprint(points: pts);
  }
}

class NavRoute {
  final List<GeoPoint> polyline;
  final List<NavStep> steps;
  final List<RoadSegment> intersectionBranches;
  final double totalDistanceMeters;
  final double totalDurationSeconds;
  final String destinationName;
  final GeoPoint destination;
  final String profileLabel;
  final int cachedAtMs;

  const NavRoute({
    required this.polyline,
    required this.steps,
    this.intersectionBranches = const [],
    required this.totalDistanceMeters,
    required this.totalDurationSeconds,
    required this.destinationName,
    required this.destination,
    this.profileLabel = 'OSM Driving Route (OSRM)',
    required this.cachedAtMs,
  });

  Map<String, dynamic> toMap() => {
    'polyline': polyline.map((p) => [p.lat, p.lon]).toList(),
    'steps': steps.map((s) => s.toMap()).toList(),
    'intersectionBranches': intersectionBranches.map((b) => b.toMap()).toList(),
    'totalDistanceMeters': totalDistanceMeters,
    'totalDurationSeconds': totalDurationSeconds,
    'destinationName': destinationName,
    'destination': destination.toMap(),
    'profileLabel': profileLabel,
    'cachedAtMs': cachedAtMs,
  };

  String toJsonString() => jsonEncode(toMap());

  factory NavRoute.fromMap(Map<Object?, Object?> map) {
    final rawPoly = map['polyline'] as List<Object?>? ?? const [];
    final polyline = rawPoly
        .whereType<List<Object?>>()
        .where((pair) => pair.length >= 2)
        .map(
          (pair) => GeoPoint(
            (pair[0] as num).toDouble(),
            (pair[1] as num).toDouble(),
          ),
        )
        .toList();

    final rawSteps = map['steps'] as List<Object?>? ?? const [];
    final steps = rawSteps
        .whereType<Map<Object?, Object?>>()
        .map(NavStep.fromMap)
        .toList();

    final rawBranches =
        map['intersectionBranches'] as List<Object?>? ?? const [];
    final branches = rawBranches
        .whereType<Map<Object?, Object?>>()
        .map(RoadSegment.fromMap)
        .toList();

    final rawDest = map['destination'] as Map<Object?, Object?>?;
    final dest = rawDest != null
        ? GeoPoint.fromMap(rawDest)
        : (polyline.isNotEmpty ? polyline.last : const GeoPoint(0, 0));

    return NavRoute(
      polyline: polyline,
      steps: steps,
      intersectionBranches: branches,
      totalDistanceMeters: (map['totalDistanceMeters'] as num).toDouble(),
      totalDurationSeconds: (map['totalDurationSeconds'] as num).toDouble(),
      destinationName: (map['destinationName'] as String?) ?? 'Destination',
      destination: dest,
      profileLabel:
          (map['profileLabel'] as String?) ?? 'OSM Driving Route (OSRM)',
      cachedAtMs: (map['cachedAtMs'] as num?)?.toInt() ?? 0,
    );
  }
}

enum NavigationSourcePreference {
  autoGoogleMaps('auto_gmaps', 'Automatic Google Maps Companion'),
  ariaNavigation('aria_osm', 'ARIA Navigation'),
  disabled('disabled', 'Navigation Disabled');

  final String wireCode;
  final String label;

  const NavigationSourcePreference(this.wireCode, this.label);

  static NavigationSourcePreference fromWire(String? raw) {
    return NavigationSourcePreference.values.firstWhere(
      (e) => e.wireCode == raw?.toLowerCase(),
      orElse: () => NavigationSourcePreference.autoGoogleMaps,
    );
  }
}

enum ActiveNavigationSource {
  none('none', 'Idle'),
  ariaOsm('aria_osm', 'ARIA OSM Route'),
  googleMaps('google_maps', 'Google Maps Companion');

  final String wireCode;
  final String label;

  const ActiveNavigationSource(this.wireCode, this.label);

  static ActiveNavigationSource fromWire(String? raw) {
    return ActiveNavigationSource.values.firstWhere(
      (e) => e.wireCode == raw?.toLowerCase(),
      orElse: () => ActiveNavigationSource.none,
    );
  }
}

class GoogleMapsCompanionStatus {
  final bool isActive;
  final bool isRerouting;
  final bool isArrived;
  final bool isInstructionStale;
  final String maneuverType;
  final bool maneuverDetected;
  final String instruction;
  final String roadName;
  final String? destinationName;
  final double? nextTurnDistanceMeters;
  final double? remainingDistanceMeters;
  final String? remainingDistanceText;
  final double? remainingDurationSeconds;
  final String? remainingDurationText;
  final String? etaText;
  final int lastUpdateMs;
  final int? lastUpdateAgeMs;

  const GoogleMapsCompanionStatus({
    this.isActive = false,
    this.isRerouting = false,
    this.isArrived = false,
    this.isInstructionStale = false,
    this.maneuverType = 'straight',
    this.maneuverDetected = false,
    this.instruction = '',
    this.roadName = '',
    this.destinationName,
    this.nextTurnDistanceMeters,
    this.remainingDistanceMeters,
    this.remainingDistanceText,
    this.remainingDurationSeconds,
    this.remainingDurationText,
    this.etaText,
    this.lastUpdateMs = 0,
    this.lastUpdateAgeMs,
  });

  factory GoogleMapsCompanionStatus.fromMap(Map<Object?, Object?>? map) {
    if (map == null) return const GoogleMapsCompanionStatus();
    return GoogleMapsCompanionStatus(
      isActive: (map['isActive'] as bool?) ?? false,
      isRerouting: (map['isRerouting'] as bool?) ?? false,
      isArrived: (map['isArrived'] as bool?) ?? false,
      isInstructionStale: (map['isInstructionStale'] as bool?) ?? false,
      maneuverType: (map['maneuverType'] as String?) ?? 'straight',
      maneuverDetected: (map['maneuverDetected'] as bool?) ?? false,
      instruction: (map['instruction'] as String?) ?? '',
      roadName: (map['roadName'] as String?) ?? '',
      destinationName: map['destinationName'] as String?,
      nextTurnDistanceMeters:
          (map['nextTurnDistanceMeters'] as num?)?.toDouble(),
      remainingDistanceMeters:
          (map['remainingDistanceMeters'] as num?)?.toDouble(),
      remainingDistanceText: map['remainingDistanceText'] as String?,
      remainingDurationSeconds:
          (map['remainingDurationSeconds'] as num?)?.toDouble(),
      remainingDurationText: map['remainingDurationText'] as String?,
      etaText: map['etaText'] as String?,
      lastUpdateMs: (map['lastUpdateMs'] as num?)?.toInt() ?? 0,
      lastUpdateAgeMs: (map['lastUpdateAgeMs'] as num?)?.toInt(),
    );
  }
}

class SharedDestinationPayload {
  final String status; // 'resolved_coordinates', 'query_only', 'ambiguous', 'unsupported'
  final double? latitude;
  final double? longitude;
  final String? placeName;
  final String? queryText;
  final String? sourceUrl;
  final String rawText;
  final String? message;

  const SharedDestinationPayload({
    required this.status,
    this.latitude,
    this.longitude,
    this.placeName,
    this.queryText,
    this.sourceUrl,
    this.rawText = '',
    this.message,
  });

  bool get hasCoordinates =>
      status == 'resolved_coordinates' && latitude != null && longitude != null;

  factory SharedDestinationPayload.fromMap(Map<Object?, Object?> map) {
    return SharedDestinationPayload(
      status: (map['status'] as String?) ?? 'unsupported',
      latitude: (map['latitude'] as num?)?.toDouble(),
      longitude: (map['longitude'] as num?)?.toDouble(),
      placeName: map['placeName'] as String?,
      queryText: map['queryText'] as String?,
      sourceUrl: map['sourceUrl'] as String?,
      rawText: (map['rawText'] as String?) ?? '',
      message: map['message'] as String?,
    );
  }
}

class NavigationProviderSettings {
  static const String defaultTileUrlTemplate =
      'https://tile.openstreetmap.org/{z}/{x}/{y}.png';
  static const String defaultNominatimBaseUrl =
      'https://nominatim.openstreetmap.org';
  static const String defaultOsrmBaseUrl = 'https://router.project-osrm.org';
  static const String defaultOverpassBaseUrl =
      'https://overpass-api.de/api/interpreter';

  final String tileUrlTemplate;
  final String nominatimBaseUrl;
  final String osrmBaseUrl;
  final String overpassBaseUrl;
  final bool liveNavDisplayEnabled;
  final bool autoSwitchNavDisplay;
  final double targetFps;
  final bool showBuildingsOnOled;
  final NavigationSourcePreference navigationSource;
  final bool autoDetectGoogleMaps;

  const NavigationProviderSettings({
    this.tileUrlTemplate = defaultTileUrlTemplate,
    this.nominatimBaseUrl = defaultNominatimBaseUrl,
    this.osrmBaseUrl = defaultOsrmBaseUrl,
    this.overpassBaseUrl = defaultOverpassBaseUrl,
    this.liveNavDisplayEnabled = true,
    this.autoSwitchNavDisplay = true,
    this.targetFps = 1.5,
    this.showBuildingsOnOled = false,
    this.navigationSource = NavigationSourcePreference.autoGoogleMaps,
    this.autoDetectGoogleMaps = true,
  });

  NavigationProviderSettings copyWith({
    String? tileUrlTemplate,
    String? nominatimBaseUrl,
    String? osrmBaseUrl,
    String? overpassBaseUrl,
    bool? liveNavDisplayEnabled,
    bool? autoSwitchNavDisplay,
    double? targetFps,
    bool? showBuildingsOnOled,
    NavigationSourcePreference? navigationSource,
    bool? autoDetectGoogleMaps,
  }) {
    return NavigationProviderSettings(
      tileUrlTemplate: tileUrlTemplate ?? this.tileUrlTemplate,
      nominatimBaseUrl: nominatimBaseUrl ?? this.nominatimBaseUrl,
      osrmBaseUrl: osrmBaseUrl ?? this.osrmBaseUrl,
      overpassBaseUrl: overpassBaseUrl ?? this.overpassBaseUrl,
      liveNavDisplayEnabled:
          liveNavDisplayEnabled ?? this.liveNavDisplayEnabled,
      autoSwitchNavDisplay: autoSwitchNavDisplay ?? this.autoSwitchNavDisplay,
      targetFps: targetFps ?? this.targetFps,
      showBuildingsOnOled: showBuildingsOnOled ?? this.showBuildingsOnOled,
      navigationSource: navigationSource ?? this.navigationSource,
      autoDetectGoogleMaps: autoDetectGoogleMaps ?? this.autoDetectGoogleMaps,
    );
  }

  Map<String, dynamic> toJson() => {
    'tileUrlTemplate': tileUrlTemplate,
    'nominatimBaseUrl': nominatimBaseUrl,
    'osrmBaseUrl': osrmBaseUrl,
    'overpassBaseUrl': overpassBaseUrl,
    'liveNavDisplayEnabled': liveNavDisplayEnabled,
    'autoSwitchNavDisplay': autoSwitchNavDisplay,
    'targetFps': targetFps,
    'showBuildingsOnOled': showBuildingsOnOled,
    'navigationSource': navigationSource.wireCode,
    'autoDetectGoogleMaps': autoDetectGoogleMaps,
  };

  factory NavigationProviderSettings.fromJson(Map<String, dynamic> json) {
    return NavigationProviderSettings(
      tileUrlTemplate:
          (json['tileUrlTemplate'] as String?) ?? defaultTileUrlTemplate,
      nominatimBaseUrl:
          (json['nominatimBaseUrl'] as String?) ?? defaultNominatimBaseUrl,
      osrmBaseUrl: (json['osrmBaseUrl'] as String?) ?? defaultOsrmBaseUrl,
      overpassBaseUrl:
          (json['overpassBaseUrl'] as String?) ?? defaultOverpassBaseUrl,
      liveNavDisplayEnabled: json['liveNavDisplayEnabled'] as bool? ?? true,
      autoSwitchNavDisplay: json['autoSwitchNavDisplay'] as bool? ?? true,
      targetFps: (json['targetFps'] as num?)?.toDouble().clamp(0.5, 2.0) ?? 1.5,
      showBuildingsOnOled: json['showBuildingsOnOled'] as bool? ?? false,
      navigationSource: NavigationSourcePreference.fromWire(
        json['navigationSource'] as String?,
      ),
      autoDetectGoogleMaps: json['autoDetectGoogleMaps'] as bool? ?? true,
    );
  }
}
