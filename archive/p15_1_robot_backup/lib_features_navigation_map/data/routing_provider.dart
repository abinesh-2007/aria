import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'package:http/http.dart' as http;

import '../domain/nav_models.dart';

class RoutingException implements Exception {
  final String message;
  final bool isRateLimited;
  final bool isNetworkError;
  final bool isNoRoute;

  const RoutingException(
    this.message, {
    this.isRateLimited = false,
    this.isNetworkError = false,
    this.isNoRoute = false,
  });

  @override
  String toString() => message;
}

abstract class RoutingProvider {
  Future<NavRoute> calculateRoute({
    required GeoPoint origin,
    required GeoPoint destination,
    required String destinationName,
    String baseUrl = NavigationProviderSettings.defaultOsrmBaseUrl,
  });
}

/// OSRM-compatible routing provider returning full GeoJSON geometry, step-by-step
/// maneuvers, roundabout exits, and intersection branches.
///
/// Explicitly reports the OSRM driving profile rather than claiming motorcycle-only
/// restrictions unless a dedicated motorcycle OSRM endpoint is configured.
class OsrmRoutingProvider implements RoutingProvider {
  static const String userAgent =
      'ARIA-Companion/1.0 (OpenStreetMap OSRM Routing)';
  static const Duration _requestTimeout = Duration(seconds: 12);

  final http.Client _client;

  OsrmRoutingProvider({http.Client? client})
    : _client = client ?? http.Client();

  @override
  Future<NavRoute> calculateRoute({
    required GeoPoint origin,
    required GeoPoint destination,
    required String destinationName,
    String baseUrl = NavigationProviderSettings.defaultOsrmBaseUrl,
  }) async {
    if (!_isValidCoordinate(origin) || !_isValidCoordinate(destination)) {
      throw const RoutingException('Invalid origin or destination coordinate.');
    }

    final normalizedBase = baseUrl.endsWith('/')
        ? baseUrl.substring(0, baseUrl.length - 1)
        : baseUrl;

    final coords =
        '${origin.lon.toStringAsFixed(6)},${origin.lat.toStringAsFixed(6)};'
        '${destination.lon.toStringAsFixed(6)},${destination.lat.toStringAsFixed(6)}';

    final uri = Uri.parse('$normalizedBase/route/v1/driving/$coords').replace(
      queryParameters: const {
        'steps': 'true',
        'geometries': 'geojson',
        'overview': 'full',
      },
    );

    try {
      final response = await _client
          .get(
            uri,
            headers: const {
              'User-Agent': userAgent,
              'Accept': 'application/json',
            },
          )
          .timeout(_requestTimeout);

      if (response.statusCode == 429) {
        throw const RoutingException(
          'Routing server rate-limited. Please try again shortly.',
          isRateLimited: true,
        );
      }
      if (response.statusCode != 200) {
        throw RoutingException(
          'Routing request failed (HTTP ${response.statusCode}).',
        );
      }

      final decoded = jsonDecode(response.body);
      if (decoded is! Map<String, dynamic>) {
        throw const RoutingException('Invalid routing JSON payload.');
      }

      final code = (decoded['code'] as String?) ?? '';
      if (code != 'Ok') {
        final msg = (decoded['message'] as String?) ?? 'No drivable route found.';
        throw RoutingException(
          msg,
          isNoRoute: code == 'NoRoute' || code == 'NoSegment',
        );
      }

      final routes = decoded['routes'] as List<Object?>? ?? const [];
      if (routes.isEmpty || routes.first is! Map<String, dynamic>) {
        throw const RoutingException(
          'No route returned for this destination.',
          isNoRoute: true,
        );
      }

      return _parseOsrmRoute(
        routes.first as Map<String, dynamic>,
        destination: destination,
        destinationName: destinationName,
      );
    } on TimeoutException {
      throw const RoutingException(
        'Route calculation timed out.',
        isNetworkError: true,
      );
    } on RoutingException {
      rethrow;
    } catch (e) {
      throw RoutingException(
        'Routing provider error: $e',
        isNetworkError: true,
      );
    }
  }

  NavRoute _parseOsrmRoute(
    Map<String, dynamic> routeJson, {
    required GeoPoint destination,
    required String destinationName,
  }) {
    final geometryMap = routeJson['geometry'] as Map<String, dynamic>?;
    final rawCoords = geometryMap?['coordinates'] as List<Object?>? ?? const [];
    final polyline = <GeoPoint>[];
    for (final c in rawCoords) {
      if (c is List && c.length >= 2) {
        final lon = (c[0] as num).toDouble();
        final lat = (c[1] as num).toDouble();
        polyline.add(GeoPoint(lat, lon));
      }
    }
    if (polyline.length < 2) {
      throw const RoutingException(
        'Route geometry is empty.',
        isNoRoute: true,
      );
    }

    final totalDistance = (routeJson['distance'] as num?)?.toDouble() ?? 0.0;
    final totalDuration = (routeJson['duration'] as num?)?.toDouble() ?? 0.0;
    final legs = routeJson['legs'] as List<Object?>? ?? const [];

    final steps = <NavStep>[];
    final branches = <RoadSegment>[];
    var searchCursor = 0;

    for (final legObj in legs) {
      if (legObj is! Map<String, dynamic>) continue;
      final rawSteps = legObj['steps'] as List<Object?>? ?? const [];
      for (final stepObj in rawSteps) {
        if (stepObj is! Map<String, dynamic>) continue;
        final maneuver = stepObj['maneuver'] as Map<String, dynamic>? ?? const {};
        final mLocRaw = maneuver['location'] as List<Object?>? ?? const [];
        final mPoint = mLocRaw.length >= 2
            ? GeoPoint(
                (mLocRaw[1] as num).toDouble(),
                (mLocRaw[0] as num).toDouble(),
              )
            : polyline[searchCursor];

        final mType = NavManeuverType.fromOsrm(
          maneuver['type'] as String?,
          maneuver['modifier'] as String?,
        );
        final roundaboutExit = (maneuver['exit'] as num?)?.toInt();
        final roadName = (stepObj['name'] as String?)?.trim() ?? '';
        final stepDist = (stepObj['distance'] as num?)?.toDouble() ?? 0.0;
        final stepDur = (stepObj['duration'] as num?)?.toDouble() ?? 0.0;

        final startIndex = _findNearestPolylineIndex(
          polyline,
          mPoint,
          minIndex: searchCursor,
        );
        searchCursor = startIndex;

        // Extract real OSRM intersection stubs for road-intersection context fallback
        final intersections =
            stepObj['intersections'] as List<Object?>? ?? const [];
        for (final interObj in intersections) {
          if (interObj is! Map<String, dynamic>) continue;
          final iLocRaw = interObj['location'] as List<Object?>? ?? const [];
          if (iLocRaw.length < 2) continue;
          final iPoint = GeoPoint(
            (iLocRaw[1] as num).toDouble(),
            (iLocRaw[0] as num).toDouble(),
          );
          final bearings = interObj['bearings'] as List<Object?>? ?? const [];
          final entry = interObj['entry'] as List<Object?>? ?? const [];
          final inIdx = (interObj['in'] as num?)?.toInt();
          final outIdx = (interObj['out'] as num?)?.toInt();

          for (var b = 0; b < bearings.length; b++) {
            if (b == inIdx || b == outIdx) continue;
            final deg = (bearings[b] as num?)?.toDouble();
            if (deg == null) continue;
            final isAllowed = b < entry.length && entry[b] == true;
            if (!isAllowed && bearings.length <= 2) continue;
            final stubEnd = _projectMeters(iPoint, deg, 35.0);
            branches.add(
              RoadSegment(
                points: [iPoint, stubEnd],
                roadClass: RoadClass.secondary,
              ),
            );
          }
        }

        final instruction = _buildStepInstruction(
          mType,
          roadName,
          roundaboutExit,
        );

        steps.add(
          NavStep(
            maneuverType: mType,
            maneuverLocation: mPoint,
            distanceMeters: stepDist,
            durationSeconds: stepDur,
            instruction: instruction,
            roadName: roadName,
            roundaboutExit: roundaboutExit,
            geometryIndexStart: startIndex,
            geometryIndexEnd: startIndex,
          ),
        );
      }
    }

    // Backfill geometryIndexEnd for each step from the next step's start
    final finalizedSteps = <NavStep>[];
    for (var i = 0; i < steps.length; i++) {
      final s = steps[i];
      final endIdx = i + 1 < steps.length
          ? math.max(s.geometryIndexStart, steps[i + 1].geometryIndexStart)
          : polyline.length - 1;
      finalizedSteps.add(
        NavStep(
          maneuverType: s.maneuverType,
          maneuverLocation: s.maneuverLocation,
          distanceMeters: s.distanceMeters,
          durationSeconds: s.durationSeconds,
          instruction: s.instruction,
          roadName: s.roadName,
          roundaboutExit: s.roundaboutExit,
          geometryIndexStart: s.geometryIndexStart,
          geometryIndexEnd: endIdx,
        ),
      );
    }

    return NavRoute(
      polyline: polyline,
      steps: finalizedSteps,
      intersectionBranches: branches,
      totalDistanceMeters: totalDistance,
      totalDurationSeconds: totalDuration,
      destinationName: destinationName,
      destination: destination,
      profileLabel: 'OSM Driving Route (OSRM)',
      cachedAtMs: DateTime.now().millisecondsSinceEpoch,
    );
  }

  int _findNearestPolylineIndex(
    List<GeoPoint> polyline,
    GeoPoint target, {
    required int minIndex,
  }) {
    var bestIdx = minIndex.clamp(0, polyline.length - 1);
    var bestDist = double.infinity;
    final maxWindow = math.min(polyline.length, bestIdx + 250);
    for (var i = bestIdx; i < maxWindow; i++) {
      final dLat = polyline[i].lat - target.lat;
      final dLon = polyline[i].lon - target.lon;
      final d2 = dLat * dLat + dLon * dLon;
      if (d2 < bestDist) {
        bestDist = d2;
        bestIdx = i;
      }
    }
    return bestIdx;
  }

  GeoPoint _projectMeters(GeoPoint origin, double bearingDeg, double meters) {
    final rad = bearingDeg * math.pi / 180.0;
    final dLat = (meters * math.cos(rad)) / 111320.0;
    final cosLat = math.cos(origin.lat * math.pi / 180.0).abs().clamp(0.1, 1.0);
    final dLon = (meters * math.sin(rad)) / (111320.0 * cosLat);
    return GeoPoint(origin.lat + dLat, origin.lon + dLon);
  }

  String _buildStepInstruction(
    NavManeuverType type,
    String roadName,
    int? roundaboutExit,
  ) {
    if (type == NavManeuverType.roundabout && roundaboutExit != null) {
      return roadName.isEmpty
          ? 'Roundabout exit $roundaboutExit'
          : 'Exit $roundaboutExit onto $roadName';
    }
    if (roadName.isEmpty) return type.displayLabel;
    if (type == NavManeuverType.arrive) return 'Arrive: $roadName';
    return '${type.displayLabel} onto $roadName';
  }

  bool _isValidCoordinate(GeoPoint p) {
    return p.lat.isFinite &&
        p.lon.isFinite &&
        p.lat >= -90.0 &&
        p.lat <= 90.0 &&
        p.lon >= -180.0 &&
        p.lon <= 180.0;
  }
}
