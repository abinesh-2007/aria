import 'dart:async';
import 'dart:convert';
import 'package:http/http.dart' as http;

import '../domain/nav_models.dart';

class GeocodingException implements Exception {
  final String message;
  final bool isRateLimited;
  final bool isNetworkError;

  const GeocodingException(
    this.message, {
    this.isRateLimited = false,
    this.isNetworkError = false,
  });

  @override
  String toString() => message;
}

abstract class DestinationSearchService {
  Future<List<PlaceSearchResult>> search(
    String query, {
    GeoPoint? biasLocation,
    String baseUrl = NavigationProviderSettings.defaultNominatimBaseUrl,
  });

  Future<String?> reverseGeocode(
    GeoPoint location, {
    String baseUrl = NavigationProviderSettings.defaultNominatimBaseUrl,
  });
}

/// OpenStreetMap Nominatim-compliant destination geocoding service.
///
/// Enforces explicit-submit usage (never keystroke autocomplete), >=1.1s request spacing,
/// a descriptive User-Agent header, and transient response caching without persisting history.
class NominatimDestinationSearchService implements DestinationSearchService {
  static const String userAgent =
      'ARIA-Companion/1.0 (OpenStreetMap Navigation; offline-ai-companion)';
  static const Duration _minRequestInterval = Duration(milliseconds: 1100);
  static const Duration _requestTimeout = Duration(seconds: 10);

  final http.Client _client;
  final DateTime Function() _now;
  final Map<String, List<PlaceSearchResult>> _searchCache = {};
  DateTime? _lastRequestAt;

  NominatimDestinationSearchService({
    http.Client? client,
    DateTime Function()? now,
  }) : _client = client ?? http.Client(),
       _now = now ?? DateTime.now;

  @override
  Future<List<PlaceSearchResult>> search(
    String query, {
    GeoPoint? biasLocation,
    String baseUrl = NavigationProviderSettings.defaultNominatimBaseUrl,
  }) async {
    final trimmed = query.trim();
    if (trimmed.length < 2) {
      throw const GeocodingException('Enter at least 2 characters to search.');
    }

    final cacheKey =
        '${baseUrl.toLowerCase()}|${trimmed.toLowerCase()}|${biasLocation?.lat.toStringAsFixed(2) ?? ''},${biasLocation?.lon.toStringAsFixed(2) ?? ''}';
    final cached = _searchCache[cacheKey];
    if (cached != null) return cached;

    await _respectRateLimit();

    final normalizedBase = baseUrl.endsWith('/')
        ? baseUrl.substring(0, baseUrl.length - 1)
        : baseUrl;

    final params = <String, String>{
      'q': trimmed,
      'format': 'jsonv2',
      'addressdetails': '1',
      'limit': '8',
    };
    if (biasLocation != null) {
      final dLat = 0.35;
      final dLon = 0.35;
      params['viewbox'] =
          '${biasLocation.lon - dLon},${biasLocation.lat + dLat},${biasLocation.lon + dLon},${biasLocation.lat - dLat}';
    }

    final uri = Uri.parse(
      '$normalizedBase/search',
    ).replace(queryParameters: params);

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
        throw const GeocodingException(
          'Destination search rate-limited by provider. Wait a moment and retry.',
          isRateLimited: true,
        );
      }
      if (response.statusCode != 200) {
        throw GeocodingException(
          'Destination search failed (HTTP ${response.statusCode}).',
        );
      }

      final decoded = jsonDecode(response.body);
      if (decoded is! List) {
        throw const GeocodingException('Unexpected geocoding response format.');
      }

      final results = <PlaceSearchResult>[];
      for (final item in decoded) {
        if (item is! Map<String, dynamic>) continue;
        final lat = double.tryParse(item['lat']?.toString() ?? '');
        final lon = double.tryParse(item['lon']?.toString() ?? '');
        if (lat == null || lon == null) continue;
        final displayName = (item['display_name'] as String?) ?? '';
        final shortName =
            (item['name'] as String?)?.trim().isNotEmpty == true
                ? (item['name'] as String).trim()
                : displayName.split(',').first.trim();
        final subtitle = _buildSubtitle(item, displayName, shortName);
        results.add(
          PlaceSearchResult(
            displayName: displayName,
            shortName: shortName.isEmpty ? 'Destination' : shortName,
            subtitle: subtitle,
            lat: lat,
            lon: lon,
            category: (item['type'] as String?) ?? '',
          ),
        );
      }

      if (_searchCache.length >= 24) {
        _searchCache.remove(_searchCache.keys.first);
      }
      _searchCache[cacheKey] = results;
      return results;
    } on TimeoutException {
      throw const GeocodingException(
        'Destination search timed out.',
        isNetworkError: true,
      );
    } on GeocodingException {
      rethrow;
    } catch (e) {
      throw GeocodingException(
        'Unable to reach geocoding provider: $e',
        isNetworkError: true,
      );
    }
  }

  @override
  Future<String?> reverseGeocode(
    GeoPoint location, {
    String baseUrl = NavigationProviderSettings.defaultNominatimBaseUrl,
  }) async {
    await _respectRateLimit();
    final normalizedBase = baseUrl.endsWith('/')
        ? baseUrl.substring(0, baseUrl.length - 1)
        : baseUrl;
    final uri = Uri.parse('$normalizedBase/reverse').replace(
      queryParameters: {
        'lat': location.lat.toStringAsFixed(6),
        'lon': location.lon.toStringAsFixed(6),
        'format': 'jsonv2',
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
      if (response.statusCode != 200) return null;
      final decoded = jsonDecode(response.body);
      if (decoded is! Map<String, dynamic>) return null;
      return (decoded['name'] as String?) ??
          (decoded['display_name'] as String?);
    } catch (_) {
      return null;
    }
  }

  Future<void> _respectRateLimit() async {
    final last = _lastRequestAt;
    if (last != null) {
      final elapsed = _now().difference(last);
      if (elapsed < _minRequestInterval) {
        await Future<void>.delayed(_minRequestInterval - elapsed);
      }
    }
    _lastRequestAt = _now();
  }

  String _buildSubtitle(
    Map<String, dynamic> item,
    String displayName,
    String shortName,
  ) {
    final address = item['address'];
    if (address is Map<String, dynamic>) {
      final parts = <String>[
        for (final key in const [
          'road',
          'suburb',
          'city',
          'town',
          'village',
          'state',
        ])
          if (address[key] is String &&
              (address[key] as String).trim().isNotEmpty &&
              (address[key] as String).trim() != shortName)
            (address[key] as String).trim(),
      ];
      if (parts.isNotEmpty) {
        return parts.take(3).join(', ');
      }
    }
    final pieces = displayName
        .split(',')
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty && e != shortName)
        .take(3)
        .toList();
    return pieces.join(', ');
  }
}
