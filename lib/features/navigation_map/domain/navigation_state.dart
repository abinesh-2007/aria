import 'dart:typed_data';
import '../../robot/domain/companion_state.dart';
import 'nav_models.dart';

enum NavTestScenario {
  straightRoad('Straight Road'),
  rightTurn('Right Turn'),
  leftTurn('Left Turn'),
  curvedRoad('Curved Road'),
  roundabout('Roundabout'),
  googleMapsRoads('Google Maps (Roads Only)'),
  gpsLoss('GPS Signal Loss'),
  navComplete('Navigation Completion'),
  corruptedFrame('Corrupted Frame Rejection');

  final String label;
  const NavTestScenario(this.label);
}

class NavigationUiState {
  final bool hasFineLocation;
  final bool hasCoarseLocation;
  final bool gpsEnabled;
  final bool hasNotificationAccess;
  final bool isLoadingLocation;
  final bool isSearching;
  final bool isRouting;
  final bool isNavigating;
  final bool isTestMode;

  final ActiveNavigationSource activeSource;
  final bool hasRouteGeometry;
  final int surroundingRoadCount;
  final bool mapDataUnavailable;
  final bool backgroundLocationBlocked;
  final bool isGoogleMapsArmed;
  final GoogleMapsCompanionStatus googleMapsStatus;
  final SharedDestinationPayload? pendingSharedDestination;

  final String gpsQuality; // 'good', 'approximate', 'lost'
  final GeoPoint? currentLocation;
  final double? speedKmh;
  final double? headingDeg;
  final double? accuracyMeters;

  final String searchQuery;
  final List<PlaceSearchResult> searchResults;
  final PlaceSearchResult? selectedDestination;
  final NavRoute? previewRoute;
  final NavRoute? activeRoute;

  final List<RoadSegment> surroundingRoads;
  final List<BuildingFootprint> buildings;
  final String roadSourceLabel;
  final bool isRouteOnlyFallback;

  final double? nextTurnDistanceMeters;
  final double? remainingDistanceMeters;
  final double? remainingDurationSeconds;
  final NavManeuverType upcomingManeuver;
  final String upcomingInstruction;
  final String upcomingRoadName;
  final int? roundaboutExit;
  final double metersPerPixel;
  final bool isOffRoute;
  final bool isUncertainMatch;
  final bool isArrived;

  final Uint8List oledFrameBytes;
  final CompanionMapTransportInfo? transport;
  final NavigationProviderSettings providerSettings;
  final NavTestScenario? activeTestScenario;
  final String? errorMessage;
  final String? statusBanner;

  NavigationUiState({
    this.hasFineLocation = false,
    this.hasCoarseLocation = false,
    this.gpsEnabled = false,
    this.hasNotificationAccess = false,
    this.isLoadingLocation = false,
    this.isSearching = false,
    this.isRouting = false,
    this.isNavigating = false,
    this.isTestMode = false,
    this.activeSource = ActiveNavigationSource.none,
    this.hasRouteGeometry = false,
    this.surroundingRoadCount = 0,
    this.mapDataUnavailable = false,
    this.backgroundLocationBlocked = false,
    this.isGoogleMapsArmed = false,
    this.googleMapsStatus = const GoogleMapsCompanionStatus(),
    this.pendingSharedDestination,
    this.gpsQuality = 'lost',
    this.currentLocation,
    this.speedKmh,
    this.headingDeg,
    this.accuracyMeters,
    this.searchQuery = '',
    this.searchResults = const [],
    this.selectedDestination,
    this.previewRoute,
    this.activeRoute,
    this.surroundingRoads = const [],
    this.buildings = const [],
    this.roadSourceLabel = 'OpenStreetMap',
    this.isRouteOnlyFallback = false,
    this.nextTurnDistanceMeters,
    this.remainingDistanceMeters,
    this.remainingDurationSeconds,
    this.upcomingManeuver = NavManeuverType.straight,
    this.upcomingInstruction = '',
    this.upcomingRoadName = '',
    this.roundaboutExit,
    this.metersPerPixel = 3.5,
    this.isOffRoute = false,
    this.isUncertainMatch = false,
    this.isArrived = false,
    Uint8List? oledFrameBytes,
    this.transport,
    this.providerSettings = const NavigationProviderSettings(),
    this.activeTestScenario,
    this.errorMessage,
    this.statusBanner,
  }) : oledFrameBytes = oledFrameBytes ?? Uint8List(1024);

  bool get hasAnyLocationPermission => hasFineLocation || hasCoarseLocation;
  bool get hasApproximateOnly => hasCoarseLocation && !hasFineLocation;
  bool get hasRoutePreview => previewRoute != null && !isNavigating;

  NavigationUiState copyWith({
    bool? hasFineLocation,
    bool? hasCoarseLocation,
    bool? gpsEnabled,
    bool? hasNotificationAccess,
    bool? isLoadingLocation,
    bool? isSearching,
    bool? isRouting,
    bool? isNavigating,
    bool? isTestMode,
    ActiveNavigationSource? activeSource,
    bool? hasRouteGeometry,
    int? surroundingRoadCount,
    bool? mapDataUnavailable,
    bool? backgroundLocationBlocked,
    bool? isGoogleMapsArmed,
    GoogleMapsCompanionStatus? googleMapsStatus,
    SharedDestinationPayload? pendingSharedDestination,
    bool clearPendingShare = false,
    String? gpsQuality,
    GeoPoint? currentLocation,
    double? speedKmh,
    bool clearSpeed = false,
    double? headingDeg,
    double? accuracyMeters,
    String? searchQuery,
    List<PlaceSearchResult>? searchResults,
    PlaceSearchResult? selectedDestination,
    bool clearDestination = false,
    NavRoute? previewRoute,
    bool clearPreviewRoute = false,
    NavRoute? activeRoute,
    bool clearActiveRoute = false,
    List<RoadSegment>? surroundingRoads,
    List<BuildingFootprint>? buildings,
    String? roadSourceLabel,
    bool? isRouteOnlyFallback,
    double? nextTurnDistanceMeters,
    double? remainingDistanceMeters,
    double? remainingDurationSeconds,
    NavManeuverType? upcomingManeuver,
    String? upcomingInstruction,
    String? upcomingRoadName,
    int? roundaboutExit,
    double? metersPerPixel,
    bool? isOffRoute,
    bool? isUncertainMatch,
    bool? isArrived,
    Uint8List? oledFrameBytes,
    CompanionMapTransportInfo? transport,
    NavigationProviderSettings? providerSettings,
    NavTestScenario? activeTestScenario,
    bool clearTestScenario = false,
    String? errorMessage,
    bool clearError = false,
    String? statusBanner,
    bool clearStatusBanner = false,
  }) {
    return NavigationUiState(
      hasFineLocation: hasFineLocation ?? this.hasFineLocation,
      hasCoarseLocation: hasCoarseLocation ?? this.hasCoarseLocation,
      gpsEnabled: gpsEnabled ?? this.gpsEnabled,
      hasNotificationAccess:
          hasNotificationAccess ?? this.hasNotificationAccess,
      isLoadingLocation: isLoadingLocation ?? this.isLoadingLocation,
      isSearching: isSearching ?? this.isSearching,
      isRouting: isRouting ?? this.isRouting,
      isNavigating: isNavigating ?? this.isNavigating,
      isTestMode: isTestMode ?? this.isTestMode,
      activeSource: activeSource ?? this.activeSource,
      hasRouteGeometry: hasRouteGeometry ?? this.hasRouteGeometry,
      surroundingRoadCount: surroundingRoadCount ?? this.surroundingRoadCount,
      mapDataUnavailable: mapDataUnavailable ?? this.mapDataUnavailable,
      backgroundLocationBlocked:
          backgroundLocationBlocked ?? this.backgroundLocationBlocked,
      isGoogleMapsArmed: isGoogleMapsArmed ?? this.isGoogleMapsArmed,
      googleMapsStatus: googleMapsStatus ?? this.googleMapsStatus,
      pendingSharedDestination: clearPendingShare
          ? null
          : (pendingSharedDestination ?? this.pendingSharedDestination),
      gpsQuality: gpsQuality ?? this.gpsQuality,
      currentLocation: currentLocation ?? this.currentLocation,
      speedKmh: clearSpeed ? null : (speedKmh ?? this.speedKmh),
      headingDeg: headingDeg ?? this.headingDeg,
      accuracyMeters: accuracyMeters ?? this.accuracyMeters,
      searchQuery: searchQuery ?? this.searchQuery,
      searchResults: searchResults ?? this.searchResults,
      selectedDestination: clearDestination
          ? null
          : (selectedDestination ?? this.selectedDestination),
      previewRoute: clearPreviewRoute
          ? null
          : (previewRoute ?? this.previewRoute),
      activeRoute: clearActiveRoute
          ? null
          : (activeRoute ?? this.activeRoute),
      surroundingRoads: surroundingRoads ?? this.surroundingRoads,
      buildings: buildings ?? this.buildings,
      roadSourceLabel: roadSourceLabel ?? this.roadSourceLabel,
      isRouteOnlyFallback: isRouteOnlyFallback ?? this.isRouteOnlyFallback,
      nextTurnDistanceMeters:
          nextTurnDistanceMeters ?? this.nextTurnDistanceMeters,
      remainingDistanceMeters:
          remainingDistanceMeters ?? this.remainingDistanceMeters,
      remainingDurationSeconds:
          remainingDurationSeconds ?? this.remainingDurationSeconds,
      upcomingManeuver: upcomingManeuver ?? this.upcomingManeuver,
      upcomingInstruction: upcomingInstruction ?? this.upcomingInstruction,
      upcomingRoadName: upcomingRoadName ?? this.upcomingRoadName,
      roundaboutExit: roundaboutExit ?? this.roundaboutExit,
      metersPerPixel: metersPerPixel ?? this.metersPerPixel,
      isOffRoute: isOffRoute ?? this.isOffRoute,
      isUncertainMatch: isUncertainMatch ?? this.isUncertainMatch,
      isArrived: isArrived ?? this.isArrived,
      oledFrameBytes: oledFrameBytes ?? this.oledFrameBytes,
      transport: transport ?? this.transport,
      providerSettings: providerSettings ?? this.providerSettings,
      activeTestScenario: clearTestScenario
          ? null
          : (activeTestScenario ?? this.activeTestScenario),
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
      statusBanner: clearStatusBanner
          ? null
          : (statusBanner ?? this.statusBanner),
    );
  }
}
