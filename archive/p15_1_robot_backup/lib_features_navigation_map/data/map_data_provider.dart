import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'package:http/http.dart' as http;

import '../domain/nav_models.dart';

class RoadDataResult {
  final List<RoadSegment> roads;
  final List<BuildingFootprint> buildings;
  final bool fromCache;
  final bool isRouteOnlyFallback;
  final String sourceLabel;

  const RoadDataResult({
    required this.roads,
    this.buildings = const [],
    this.fromCache = false,
    this.isRouteOnlyFallback = false,
    this.sourceLabel = 'OpenStreetMap',
  });
}

abstract class MapDataProvider {
  Future<RoadDataResult> fetchSurroundingRoads({
    required GeoPoint center,
    required NavRoute? activeRoute,
    String overpassUrl = NavigationProviderSettings.defaultOverpassBaseUrl,
    bool includeBuildings = false,
  });

  RoadDataResult parseGeoJsonExtract(String geoJsonRaw);
}

/// Real surrounding road geometry provider backed by regional Overpass/OSM grid caching.
///
/// Design safeguards:
/// - Queries at most one 0.012 deg (~1.3 km) grid cell at a time and caches by cell key.
/// - Enforces a strict 15s minimum cooldown so GPS updates never spam Overpass.
/// - Falls back to legitimate OSRM intersection geometry / route-only mode when offline
///   or throttled — never fabricates synthetic streets.
class OverpassRoadDataProvider implements MapDataProvider {
  static const String userAgent =
      'ARIA-Companion/1.0 (OpenStreetMap Overpass Regional Cache)';
  static const Duration _cooldown = Duration(seconds: 15);
  static const Duration _timeout = Duration(seconds: 10);
  static const double _cellDegrees = 0.012;
  static const double _fetchRadiusDeg = 0.010; // ~1.1 km around cell center

  final http.Client _client;
  final DateTime Function() _now;
  final Map<String, RoadDataResult> _cellCache = {};
  DateTime? _lastNetworkAttempt;
  bool _inFlight = false;

  OverpassRoadDataProvider({
    http.Client? client,
    DateTime Function()? now,
  }) : _client = client ?? http.Client(),
       _now = now ?? DateTime.now;

  String cellKeyFor(GeoPoint p) {
    final latIdx = (p.lat / _cellDegrees).floor();
    final lonIdx = (p.lon / _cellDegrees).floor();
    return '$latIdx:$lonIdx';
  }

  @override
  Future<RoadDataResult> fetchSurroundingRoads({
    required GeoPoint center,
    required NavRoute? activeRoute,
    String overpassUrl = NavigationProviderSettings.defaultOverpassBaseUrl,
    bool includeBuildings = false,
  }) async {
    final key = cellKeyFor(center);
    final cached = _cellCache[key];
    if (cached != null) {
      return RoadDataResult(
        roads: cached.roads,
        buildings: includeBuildings ? cached.buildings : const [],
        fromCache: true,
        isRouteOnlyFallback: false,
        sourceLabel: cached.sourceLabel,
      );
    }

    final now = _now();
    final cooledDown = _lastNetworkAttempt == null ||
        now.difference(_lastNetworkAttempt!) >= _cooldown;

    if (_inFlight || !cooledDown) {
      return _routeFallback(activeRoute);
    }

    _inFlight = true;
    _lastNetworkAttempt = now;

    try {
      final minLat = (center.lat - _fetchRadiusDeg).toStringAsFixed(5);
      final maxLat = (center.lat + _fetchRadiusDeg).toStringAsFixed(5);
      final minLon = (center.lon - _fetchRadiusDeg).toStringAsFixed(5);
      final maxLon = (center.lon + _fetchRadiusDeg).toStringAsFixed(5);

      final buildingClause = includeBuildings
          ? 'way["building"]($minLat,$minLon,$maxLat,$maxLon);'
          : '';

      final query =
          '[out:json][timeout:8];('
          'way["highway"~"motorway|trunk|primary|secondary|tertiary|unclassified|residential|service|motorway_link|trunk_link|primary_link|secondary_link|tertiary_link"]'
          '($minLat,$minLon,$maxLat,$maxLon);'
          '$buildingClause'
          ');out body geom;';

      final response = await _client
          .post(
            Uri.parse(overpassUrl),
            headers: const {
              'User-Agent': userAgent,
              'Content-Type': 'application/x-www-form-urlencoded',
              'Accept': 'application/json',
            },
            body: {'data': query},
          )
          .timeout(_timeout);

      if (response.statusCode != 200) {
        return _routeFallback(activeRoute);
      }

      final parsed = _parseOverpassJson(response.body);
      if (_cellCache.length >= 16) {
        _cellCache.remove(_cellCache.keys.first);
      }
      _cellCache[key] = parsed;
      return parsed;
    } catch (_) {
      return _routeFallback(activeRoute);
    } finally {
      _inFlight = false;
    }
  }

  RoadDataResult _routeFallback(NavRoute? activeRoute) {
    final branches = activeRoute?.intersectionBranches ?? const <RoadSegment>[];
    return RoadDataResult(
      roads: branches,
      buildings: const [],
      fromCache: false,
      isRouteOnlyFallback: true,
      sourceLabel: branches.isEmpty
          ? 'Route-only fallback (no road tile cache)'
          : 'OSRM route intersections (fallback)',
    );
  }

  RoadDataResult _parseOverpassJson(String rawJson) {
    final decoded = jsonDecode(rawJson);
    if (decoded is! Map<String, dynamic>) {
      return const RoadDataResult(roads: [], isRouteOnlyFallback: true);
    }
    final elements = decoded['elements'] as List<Object?>? ?? const [];
    final roads = <RoadSegment>[];
    final buildings = <BuildingFootprint>[];

    for (final el in elements) {
      if (el is! Map<String, dynamic>) continue;
      if (el['type'] != 'way') continue;
      final tags = el['tags'] as Map<String, dynamic>? ?? const {};
      final geom = el['geometry'] as List<Object?>? ?? const [];
      final pts = <GeoPoint>[];
      for (final node in geom) {
        if (node is! Map<String, dynamic>) continue;
        final lat = (node['lat'] as num?)?.toDouble();
        final lon = (node['lon'] as num?)?.toDouble();
        if (lat != null && lon != null) {
          pts.add(GeoPoint(lat, lon));
        }
      }
      if (pts.length < 2) continue;

      final highway = tags['highway'] as String?;
      if (highway != null) {
        roads.add(
          RoadSegment(
            points: _simplifyDouglasPeucker(pts, 0.00003),
            roadClass: RoadClass.fromOsmTag(highway),
            isRoundabout: (tags['junction'] as String?) == 'roundabout',
            name: (tags['name'] as String?) ?? '',
          ),
        );
      } else if (tags['building'] != null && pts.length >= 3) {
        buildings.add(
          BuildingFootprint(points: _simplifyDouglasPeucker(pts, 0.00004)),
        );
      }
    }

    return RoadDataResult(
      roads: roads,
      buildings: buildings,
      fromCache: false,
      isRouteOnlyFallback: false,
      sourceLabel: 'OpenStreetMap (Overpass)',
    );
  }

  @override
  RoadDataResult parseGeoJsonExtract(String geoJsonRaw) {
    final decoded = jsonDecode(geoJsonRaw);
    if (decoded is! Map<String, dynamic>) {
      return const RoadDataResult(roads: [], isRouteOnlyFallback: true);
    }
    final features = decoded['features'] as List<Object?>? ?? const [];
    final roads = <RoadSegment>[];
    final buildings = <BuildingFootprint>[];

    for (final f in features) {
      if (f is! Map<String, dynamic>) continue;
      final props = f['properties'] as Map<String, dynamic>? ?? const {};
      final geom = f['geometry'] as Map<String, dynamic>? ?? const {};
      final type = geom['type'] as String?;
      final coords = geom['coordinates'] as List<Object?>? ?? const [];

      if (type == 'LineString') {
        final pts = _parseGeoJsonCoords(coords);
        if (pts.length >= 2) {
          roads.add(
            RoadSegment(
              points: pts,
              roadClass: RoadClass.fromOsmTag(props['highway'] as String?),
              isRoundabout: (props['junction'] as String?) == 'roundabout',
              name: (props['name'] as String?) ?? '',
            ),
          );
        }
      } else if (type == 'Polygon' && coords.isNotEmpty) {
        final outer = coords.first;
        if (outer is List<Object?>) {
          final pts = _parseGeoJsonCoords(outer);
          if (pts.length >= 3) {
            buildings.add(BuildingFootprint(points: pts));
          }
        }
      }
    }

    return RoadDataResult(
      roads: roads,
      buildings: buildings,
      fromCache: true,
      isRouteOnlyFallback: false,
      sourceLabel: 'Local GeoJSON Extract',
    );
  }

  List<GeoPoint> _parseGeoJsonCoords(List<Object?> raw) {
    final out = <GeoPoint>[];
    for (final c in raw) {
      if (c is List && c.length >= 2) {
        out.add(
          GeoPoint((c[1] as num).toDouble(), (c[0] as num).toDouble()),
        );
      }
    }
    return out;
  }

  List<GeoPoint> _simplifyDouglasPeucker(List<GeoPoint> points, double eps) {
    if (points.length <= 2) return points;
    var maxDist = 0.0;
    var index = 0;
    final start = points.first;
    final end = points.last;

    for (var i = 1; i < points.length - 1; i++) {
      final d = _perpDistance(points[i], start, end);
      if (d > maxDist) {
        maxDist = d;
        index = i;
      }
    }

    if (maxDist > eps) {
      final left = _simplifyDouglasPeucker(points.sublist(0, index + 1), eps);
      final right = _simplifyDouglasPeucker(points.sublist(index), eps);
      return [...left.sublist(0, left.length - 1), ...right];
    }
    return [start, end];
  }

  double _perpDistance(GeoPoint p, GeoPoint a, GeoPoint b) {
    final dx = b.lon - a.lon;
    final dy = b.lat - a.lat;
    if (dx == 0 && dy == 0) {
      final px = p.lon - a.lon;
      final py = p.lat - a.lat;
      return math.sqrt(px * px + py * py);
    }
    final num = ((dy * p.lon) - (dx * p.lat) + (b.lon * a.lat) - (b.lat * a.lon))
        .abs();
    return num / math.sqrt(dx * dx + dy * dy);
  }
}
