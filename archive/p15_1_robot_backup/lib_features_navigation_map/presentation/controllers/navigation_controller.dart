import 'dart:async';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/search/presentation/search_settings_controller.dart';
import '../../../robot/presentation/controllers/companion_controller.dart';
import '../../data/destination_search_service.dart';
import '../../data/map_data_provider.dart';
import '../../data/navigation_provider_config.dart';
import '../../data/navigation_repository.dart';
import '../../data/routing_provider.dart';
import '../../domain/nav_models.dart';
import '../../domain/navigation_state.dart';
import '../../engine/oled_renderer.dart';

final navigationSettingsRepositoryProvider =
    Provider<NavigationSettingsRepository>((ref) {
      return LocalNavigationSettingsRepository();
    });

final destinationSearchServiceProvider = Provider<DestinationSearchService>((
  ref,
) {
  return NominatimDestinationSearchService();
});

final routingProvider = Provider<RoutingProvider>((ref) {
  return OsrmRoutingProvider();
});

final mapDataProvider = Provider<MapDataProvider>((ref) {
  return OverpassRoadDataProvider();
});

final navigationRepositoryProvider = Provider<NavigationRepository>((ref) {
  return NativeNavigationRepository();
});

final navigationControllerProvider =
    NotifierProvider<NavigationController, NavigationUiState>(() {
      return NavigationController();
    });

class NavigationController extends Notifier<NavigationUiState> {
  StreamSubscription<NativeNavigationSnapshot>? _sub;
  bool _initialized = false;
  bool _rerouteInFlight = false;
  bool _roadRefreshInFlight = false;

  NavigationRepository get _repo => ref.read(navigationRepositoryProvider);
  NavigationSettingsRepository get _settingsRepo =>
      ref.read(navigationSettingsRepositoryProvider);
  DestinationSearchService get _searchService =>
      ref.read(destinationSearchServiceProvider);
  RoutingProvider get _routing => ref.read(routingProvider);
  MapDataProvider get _mapData => ref.read(mapDataProvider);

  @override
  NavigationUiState build() {
    ref.onDispose(() {
      _sub?.cancel();
      _sub = null;
    });

    ref.listen<bool>(
      searchSettingsProvider.select((s) => s.strictOnDeviceOnly),
      (prev, next) {
        if (prev != next) {
          unawaited(
            _syncNativeProviderConfig(
              overpassUrl: state.providerSettings.overpassBaseUrl,
              strictOffline: next,
            ),
          );
        }
      },
    );

    if (!_initialized) {
      _initialized = true;
      Future.microtask(_init);
    }

    return NavigationUiState();
  }

  Future<void> _init() async {
    try {
      final settings = await _settingsRepo.loadSettings();
      final cachedRoute = await _settingsRepo.loadCachedActiveRoute();
      final strictOffline = ref.read(searchSettingsProvider).strictOnDeviceOnly;
      if (!ref.mounted) return;
      state = state.copyWith(
        providerSettings: settings,
        previewRoute: cachedRoute,
      );

      _sub?.cancel();
      _sub = _repo.watchNavigationStream().listen(
        (snap) {
          if (!ref.mounted) return;
          _onNativeSnapshot(snap);
        },
        onError: (_) {},
      );

      try {
        await _repo.setNavigationSource(
          settings.navigationSource,
          autoDetectGoogleMaps: settings.autoDetectGoogleMaps,
        );
        await _syncNativeProviderConfig(
          overpassUrl: settings.overpassBaseUrl,
          strictOffline: strictOffline,
        );
      } catch (_) {}

      await refreshPermissionAndLocation();
      if (!ref.mounted) return;
      final nativeSnap = await _repo.getNavigationState();
      if (!ref.mounted) return;
      _onNativeSnapshot(nativeSnap);

      final pendingShare =
          nativeSnap.pendingSharedDestination ??
          await _repo.consumePendingSharedDestination();
      if (!ref.mounted) return;
      if (pendingShare != null) {
        state = state.copyWith(pendingSharedDestination: pendingShare);
      }
    } catch (_) {
      // Safe fallback in headless widget tests without Android platform channel
    }
  }

  Future<void> _syncNativeProviderConfig({
    required String overpassUrl,
    required bool strictOffline,
  }) async {
    try {
      await _repo.syncNavigationConfig(
        overpassBaseUrl: overpassUrl,
        strictOnDeviceOnly: strictOffline,
      );
    } catch (_) {}
  }

  Future<void> refreshPermissionAndLocation() async {
    if (!ref.mounted) return;
    state = state.copyWith(isLoadingLocation: true, clearError: true);
    try {
      final perm = await _repo.getPermissionAndGpsStatus();
      NativeLocationFix? fix;
      if (perm.hasFineLocation || perm.hasCoarseLocation) {
        fix = await _repo.getCurrentLocation();
      }
      if (!ref.mounted) return;
      state = state.copyWith(
        hasFineLocation: perm.hasFineLocation,
        hasCoarseLocation: perm.hasCoarseLocation,
        gpsEnabled: perm.gpsEnabled,
        isLoadingLocation: false,
        currentLocation: fix?.point ?? state.currentLocation,
        accuracyMeters: fix?.accuracyMeters ?? state.accuracyMeters,
        gpsQuality: fix == null
            ? (perm.gpsEnabled ? 'approximate' : 'lost')
            : (fix.accuracyMeters <= 25 ? 'good' : 'approximate'),
      );
    } catch (_) {
      if (!ref.mounted) return;
      state = state.copyWith(isLoadingLocation: false);
    }
  }

  Future<bool> requestLocationPermission() async {
    final status = await _repo.requestLocationPermission();
    state = state.copyWith(
      hasFineLocation: status.hasFineLocation,
      hasCoarseLocation: status.hasCoarseLocation,
      gpsEnabled: status.gpsEnabled,
      clearError: true,
    );
    if (status.hasFineLocation || status.hasCoarseLocation) {
      await refreshPermissionAndLocation();
      return true;
    }
    return false;
  }

  Future<void> openLocationSettings() async {
    await _repo.openLocationSettings();
  }

  Future<void> searchDestinations(
    String query, {
    bool strictOnDeviceOnly = false,
  }) async {
    if (strictOnDeviceOnly) {
      state = state.copyWith(
        errorMessage:
            'Strict On-Device Only Mode is enabled. Disable it in Settings to search OpenStreetMap destinations.',
      );
      return;
    }

    state = state.copyWith(
      searchQuery: query,
      isSearching: true,
      clearError: true,
    );

    try {
      final results = await _searchService.search(
        query,
        biasLocation: state.currentLocation,
        baseUrl: state.providerSettings.nominatimBaseUrl,
      );
      state = state.copyWith(
        isSearching: false,
        searchResults: results,
        statusBanner: results.isEmpty
            ? 'No matching places found for "$query".'
            : null,
      );
    } on GeocodingException catch (e) {
      state = state.copyWith(isSearching: false, errorMessage: e.message);
    } catch (e) {
      state = state.copyWith(
        isSearching: false,
        errorMessage: 'Search error: $e',
      );
    }
  }

  Future<void> selectDestinationAndCalculateRoute(
    PlaceSearchResult destination, {
    bool strictOnDeviceOnly = false,
    String? profileLabelOverride,
  }) async {
    if (strictOnDeviceOnly) {
      state = state.copyWith(
        errorMessage:
            'Strict On-Device Only Mode is enabled. Disable it in Settings to calculate online routes.',
      );
      return;
    }

    var origin = state.currentLocation;
    if (origin == null && state.hasAnyLocationPermission) {
      final fix = await _repo.getCurrentLocation();
      origin = fix?.point;
      if (origin != null) {
        state = state.copyWith(currentLocation: origin);
      }
    }

    if (origin == null) {
      state = state.copyWith(
        selectedDestination: destination,
        errorMessage:
            'Current GPS location unavailable. Enable GPS and grant location permission before routing.',
      );
      return;
    }

    state = state.copyWith(
      selectedDestination: destination,
      searchResults: const [],
      isRouting: true,
      clearError: true,
      clearStatusBanner: true,
    );

    try {
      var route = await _routing.calculateRoute(
        origin: origin,
        destination: destination.point,
        destinationName: destination.shortName,
        baseUrl: state.providerSettings.osrmBaseUrl,
      );
      if (profileLabelOverride != null && profileLabelOverride.isNotEmpty) {
        route = NavRoute(
          polyline: route.polyline,
          steps: route.steps,
          intersectionBranches: route.intersectionBranches,
          totalDistanceMeters: route.totalDistanceMeters,
          totalDurationSeconds: route.totalDurationSeconds,
          destinationName: route.destinationName,
          destination: route.destination,
          profileLabel: profileLabelOverride,
          cachedAtMs: route.cachedAtMs,
        );
      }
      await _settingsRepo.saveCachedActiveRoute(route);

      final roadData = await _mapData.fetchSurroundingRoads(
        center: origin,
        activeRoute: route,
        overpassUrl: state.providerSettings.overpassBaseUrl,
        includeBuildings: state.providerSettings.showBuildingsOnOled,
      );

      state = state.copyWith(
        isRouting: false,
        previewRoute: route,
        surroundingRoads: roadData.roads,
        buildings: roadData.buildings,
        roadSourceLabel: roadData.sourceLabel,
        isRouteOnlyFallback: roadData.isRouteOnlyFallback,
        statusBanner:
            '${route.profileLabel} ready (${_formatDistance(route.totalDistanceMeters)})',
      );
    } on RoutingException catch (e) {
      state = state.copyWith(isRouting: false, errorMessage: e.message);
    } catch (e) {
      state = state.copyWith(
        isRouting: false,
        errorMessage: 'Route calculation failed: $e',
      );
    }
  }

  Future<void> startNavigation() async {
    final route = state.previewRoute ?? state.activeRoute;
    if (route == null) {
      state = state.copyWith(
        errorMessage: 'Select a destination and calculate a route first.',
      );
      return;
    }

    if (!state.hasAnyLocationPermission) {
      final granted = await requestLocationPermission();
      if (!granted) {
        state = state.copyWith(
          errorMessage:
              'Precise location permission is required to start live navigation.',
        );
        return;
      }
    }

    if (state.isTestMode) {
      await stopTestMode();
    }

    await _repo.startNavigation(
      route: route,
      roads: state.surroundingRoads,
      buildings: state.buildings,
      settings: state.providerSettings,
    );

    state = state.copyWith(
      isNavigating: true,
      isTestMode: false,
      activeRoute: route,
      clearTestScenario: true,
      clearError: true,
      statusBanner: 'Live navigation started',
    );
  }

  Future<void> stopNavigation() async {
    await _repo.stopNavigation();
    state = state.copyWith(
      isNavigating: false,
      clearSpeed: true,
      isOffRoute: false,
      isUncertainMatch: false,
      isArrived: false,
      statusBanner: 'Navigation stopped',
    );
  }

  Future<void> clearPreviewRoute() async {
    if (state.isNavigating) {
      await stopNavigation();
    }
    await _settingsRepo.saveCachedActiveRoute(null);
    state = state.copyWith(
      clearPreviewRoute: true,
      clearActiveRoute: true,
      clearDestination: true,
      searchResults: const [],
      clearStatusBanner: true,
      clearError: true,
    );
  }

  Future<void> updateProviderSettings(
    NavigationProviderSettings updated,
  ) async {
    state = state.copyWith(providerSettings: updated);
    await _settingsRepo.saveSettings(updated);
    final strictOffline = ref.read(searchSettingsProvider).strictOnDeviceOnly;
    try {
      await _repo.updateSettings(updated);
      await _repo.setNavigationSource(
        updated.navigationSource,
        autoDetectGoogleMaps: updated.autoDetectGoogleMaps,
      );
      await _syncNativeProviderConfig(
        overpassUrl: updated.overpassBaseUrl,
        strictOffline: strictOffline,
      );
    } catch (_) {}
  }

  Future<void> setNavigationSource(NavigationSourcePreference source) async {
    final updated = state.providerSettings.copyWith(navigationSource: source);
    await updateProviderSettings(updated);
  }

  Future<void> setAutoDetectGoogleMaps(bool enabled) async {
    final updated = state.providerSettings.copyWith(
      autoDetectGoogleMaps: enabled,
    );
    await updateProviderSettings(updated);
  }

  Future<bool> armGoogleMapsCompanion() async {
    if (!state.hasAnyLocationPermission) {
      final granted = await requestLocationPermission();
      if (!granted) {
        state = state.copyWith(
          errorMessage:
              'Precise location permission is required for Google Maps live MiniMap.',
        );
        return false;
      }
    }
    try {
      final armed = await _repo.armGoogleMapsCompanion();
      state = state.copyWith(
        isGoogleMapsArmed: armed,
        backgroundLocationBlocked: !armed,
        clearError: armed,
        statusBanner: armed
            ? 'Google Maps Companion activated — start navigation in Google Maps whenever ready.'
            : 'Unable to activate location tracking.',
      );
      return armed;
    } catch (e) {
      state = state.copyWith(
        errorMessage: 'Failed activating Google Maps Companion: $e',
      );
      return false;
    }
  }

  Future<void> consumeAndImportSharedDestination(
    SharedDestinationPayload payload, {
    bool? strictOnDeviceOnly,
  }) async {
    try {
      await _repo.consumePendingSharedDestination();
    } catch (_) {}
    state = state.copyWith(clearPendingShare: true);

    final strictOffline =
        strictOnDeviceOnly ??
        ref.read(searchSettingsProvider).strictOnDeviceOnly;

    if (payload.hasCoordinates) {
      final label =
          payload.placeName?.trim().isNotEmpty == true
              ? payload.placeName!.trim()
              : 'Shared Google Maps Pin';
      final place = PlaceSearchResult(
        displayName: label,
        shortName: label,
        subtitle:
            '${payload.latitude!.toStringAsFixed(5)}, ${payload.longitude!.toStringAsFixed(5)}',
        lat: payload.latitude!,
        lon: payload.longitude!,
      );
      state = state.copyWith(
        searchQuery: label,
        selectedDestination: place,
        statusBanner: 'Imported destination from Google Maps Share',
      );
      await selectDestinationAndCalculateRoute(
        place,
        strictOnDeviceOnly: strictOffline,
        profileLabelOverride: 'ARIA-Calculated Route (OSRM from Google Maps Share)',
      );
      return;
    }

    if (payload.status == 'query_only' &&
        payload.queryText != null &&
        payload.queryText!.trim().isNotEmpty) {
      final q = payload.queryText!.trim();
      state = state.copyWith(
        searchQuery: q,
        statusBanner:
            payload.message ??
            'Shared destination "$q" — select a verified OpenStreetMap match below.',
      );
      if (!strictOffline) {
        await searchDestinations(q, strictOnDeviceOnly: strictOffline);
      }
      return;
    }

    state = state.copyWith(
      errorMessage:
          payload.message ??
          'Shared Google Maps destination was ambiguous and was not started automatically.',
    );
  }

  /// Developer Test Mode: strictly isolated simulated scenarios that NEVER mix
  /// with active GPS journeys.
  Future<void> runTestScenario(NavTestScenario scenario) async {
    if (state.isNavigating) {
      await stopNavigation();
    }

    final companion = ref.read(companionControllerProvider);
    final frame = OledMiniMapRenderer.buildTestScenarioFrame(
      scenario,
      batteryPercent: companion.battery?.percentage ?? 84,
      isCharging: companion.battery?.isCharging ?? false,
      isBleConnected: companion.isConnected,
    );

    final isCorrupted = scenario == NavTestScenario.corruptedFrame;
    try {
      await _repo.sendTestFrame(frame, corrupted: isCorrupted);
    } catch (_) {}

    state = state.copyWith(
      isTestMode: true,
      activeTestScenario: scenario,
      oledFrameBytes: frame,
      clearError: true,
      statusBanner: isCorrupted
          ? 'Test Mode: sent corrupted frame (expect firmware CRC NACK)'
          : 'Test Mode: ${scenario.label}',
    );
  }

  Future<void> stopTestMode() async {
    try {
      await _repo.stopTestFrame();
    } catch (_) {}
    state = state.copyWith(
      isTestMode: false,
      clearTestScenario: true,
      statusBanner: 'Test Mode stopped',
    );
  }

  void _onNativeSnapshot(NativeNavigationSnapshot snap) {
    final pos = (snap.latitude != null && snap.longitude != null)
        ? GeoPoint(snap.latitude!, snap.longitude!)
        : state.currentLocation;

    final updatedSettings = state.providerSettings.copyWith(
      navigationSource: snap.navigationSource,
      autoDetectGoogleMaps: snap.autoDetectGoogleMaps,
    );

    state = state.copyWith(
      isNavigating: snap.isNavigating,
      isTestMode: snap.isTestMode,
      providerSettings: updatedSettings,
      activeSource: snap.activeSource,
      hasRouteGeometry: snap.hasRouteGeometry,
      roadSourceLabel: snap.activeSource == ActiveNavigationSource.googleMaps
          ? snap.roadSourceLabel
          : state.roadSourceLabel,
      surroundingRoadCount: snap.surroundingRoadCount,
      mapDataUnavailable: snap.mapDataUnavailable,
      backgroundLocationBlocked: snap.backgroundLocationBlocked,
      isGoogleMapsArmed: snap.isGoogleMapsArmed,
      hasNotificationAccess: snap.hasNotificationAccess,
      googleMapsStatus: snap.googleMaps,
      pendingSharedDestination:
          snap.pendingSharedDestination ?? state.pendingSharedDestination,
      currentLocation: pos,
      accuracyMeters: snap.accuracyMeters ?? state.accuracyMeters,
      speedKmh: snap.speedKmh,
      clearSpeed: snap.speedKmh == null,
      headingDeg: snap.headingDeg ?? state.headingDeg,
      gpsQuality: snap.gpsQuality,
      nextTurnDistanceMeters: snap.nextTurnDistanceMeters,
      remainingDistanceMeters: snap.remainingDistanceMeters,
      remainingDurationSeconds: snap.remainingDurationSeconds,
      upcomingManeuver: NavManeuverType.fromWire(snap.upcomingManeuverType),
      upcomingInstruction: snap.upcomingInstruction,
      upcomingRoadName: snap.upcomingRoadName,
      roundaboutExit: snap.roundaboutExit,
      metersPerPixel: snap.metersPerPixel,
      isOffRoute: snap.isOffRoute,
      isUncertainMatch: snap.isUncertainMatch,
      isArrived: snap.isArrived,
      oledFrameBytes: snap.isTestMode
          ? state.oledFrameBytes
          : snap.oledFrameBytes,
      transport: snap.transport ?? state.transport,
    );

    if (snap.requestReroute &&
        !_rerouteInFlight &&
        snap.isNavigating &&
        snap.activeSource == ActiveNavigationSource.ariaOsm) {
      unawaited(_handleRerouteRequest());
    }
    if (snap.requestRoadRefresh &&
        !_roadRefreshInFlight &&
        snap.isNavigating &&
        snap.activeSource == ActiveNavigationSource.ariaOsm) {
      unawaited(_handleRoadRefreshRequest());
    }
  }

  Future<void> _handleRerouteRequest() async {
    final origin = state.currentLocation;
    final route = state.activeRoute ?? state.previewRoute;
    if (origin == null || route == null) return;
    _rerouteInFlight = true;
    try {
      final newRoute = await _routing.calculateRoute(
        origin: origin,
        destination: route.destination,
        destinationName: route.destinationName,
        baseUrl: state.providerSettings.osrmBaseUrl,
      );
      await _settingsRepo.saveCachedActiveRoute(newRoute);
      await _repo.updateRoute(newRoute);
      state = state.copyWith(
        activeRoute: newRoute,
        previewRoute: newRoute,
        statusBanner: 'Route recalculated',
      );
    } catch (_) {
      // Keep existing cached route if reroute fails temporarily
    } finally {
      _rerouteInFlight = false;
    }
  }

  Future<void> _handleRoadRefreshRequest() async {
    final center = state.currentLocation;
    if (center == null) return;
    _roadRefreshInFlight = true;
    try {
      final roadData = await _mapData.fetchSurroundingRoads(
        center: center,
        activeRoute: state.activeRoute ?? state.previewRoute,
        overpassUrl: state.providerSettings.overpassBaseUrl,
        includeBuildings: state.providerSettings.showBuildingsOnOled,
      );
      await _repo.updateRoadContext(roadData.roads, roadData.buildings);
      state = state.copyWith(
        surroundingRoads: roadData.roads,
        buildings: roadData.buildings,
        roadSourceLabel: roadData.sourceLabel,
        isRouteOnlyFallback: roadData.isRouteOnlyFallback,
      );
    } finally {
      _roadRefreshInFlight = false;
    }
  }

  String _formatDistance(double meters) {
    if (meters < 1000) return '${meters.round()} m';
    return '${(meters / 1000).toStringAsFixed(1)} km';
  }
}
