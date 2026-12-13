import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:latlong2/latlong.dart';

import '../../../../core/constants/app_constants.dart';
import '../../../../core/search/presentation/search_settings_controller.dart';
import '../../../../core/theme/design_system.dart';
import '../../../../shared/widgets/shared_widgets.dart';
import '../../../robot/domain/companion_state.dart';
import '../../../robot/presentation/controllers/companion_controller.dart';
import '../../domain/nav_models.dart';
import '../../domain/navigation_state.dart';
import '../controllers/navigation_controller.dart';
import '../widgets/oled_preview.dart';

/// Live P12 MiniMap Navigation screen supporting destination search, OSM route preview,
/// live GPS tracking, heading-up 128x64 OLED preview, and ESP32-C3 BLE streaming.
class NavigationScreen extends ConsumerStatefulWidget {
  final TileProvider? tileProviderOverride;
  final bool enableNetworkTiles;

  const NavigationScreen({
    super.key,
    this.tileProviderOverride,
    this.enableNetworkTiles = true,
  });

  @override
  ConsumerState<NavigationScreen> createState() => _NavigationScreenState();
}

class _NavigationScreenState extends ConsumerState<NavigationScreen>
    with WidgetsBindingObserver {
  final TextEditingController _searchController = TextEditingController();
  final MapController _mapController = MapController();
  double _mapZoom = 15.5;
  bool _followLocation = true;
  bool _mapReady = false;
  MapOptions? _cachedMapOptions;

  MapOptions _getMapOptions(GeoPoint initialCenterPt) {
    return _cachedMapOptions ??= MapOptions(
      initialCenter: LatLng(initialCenterPt.lat, initialCenterPt.lon),
      initialZoom: _mapZoom,
      onMapReady: _handleMapReady,
      onPositionChanged: _handleMapPositionChanged,
    );
  }

  void _handleMapReady() {
    _mapReady = true;
  }

  void _handleMapPositionChanged(MapCamera camera, bool hasGesture) {
    if (hasGesture && _followLocation && mounted) {
      setState(() => _followLocation = false);
    }
    _mapZoom = camera.zoom;
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    Future.microtask(() async {
      final ctrl = ref.read(navigationControllerProvider.notifier);
      await ctrl.refreshPermissionAndLocation();
      if (!mounted) return;
      final pending = ref
          .read(navigationControllerProvider)
          .pendingSharedDestination;
      if (pending != null) {
        final label = pending.placeName ?? pending.queryText;
        if (label != null && label.isNotEmpty) {
          _searchController.text = label;
        }
        await ctrl.consumeAndImportSharedDestination(pending);
      }
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _searchController.dispose();
    _mapController.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      ref
          .read(navigationControllerProvider.notifier)
          .refreshPermissionAndLocation();
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final state = ref.watch(navigationControllerProvider);
    final controller = ref.read(navigationControllerProvider.notifier);
    final btState = ref.watch(companionControllerProvider);
    final strictOffline = ref.watch(
      searchSettingsProvider.select((s) => s.strictOnDeviceOnly),
    );

    ref.listen<NavigationUiState>(navigationControllerProvider, (prev, next) {
      if (_followLocation && _mapReady && next.currentLocation != null) {
        final loc = next.currentLocation!;
        if (prev?.currentLocation != loc) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (!mounted || !_mapReady) return;
            try {
              _mapController.move(LatLng(loc.lat, loc.lon), _mapZoom);
            } catch (_) {}
          });
        }
      }
      final share = next.pendingSharedDestination;
      if (share != null && prev?.pendingSharedDestination != share) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted) return;
          final label = share.placeName ?? share.queryText;
          if (label != null && label.isNotEmpty) {
            _searchController.text = label;
          }
          controller.consumeAndImportSharedDestination(
            share,
            strictOnDeviceOnly: strictOffline,
          );
        });
      }
    });

    return Scaffold(
      appBar: AppBar(
        title: const Text('MiniMap Navigation'),
        actions: [
          AppIconButton(
            icon: Icons.science_outlined,
            tooltip: 'Navigation Test Mode',
            onPressed: () => _showTestModeSheet(context, controller),
          ),
          AppIconButton(
            icon: Icons.tune_rounded,
            tooltip: 'Navigation Settings',
            onPressed: () => _showNavigationSettingsSheet(context, controller),
          ),
          AppIconButton(
            icon: Icons.bluetooth_connected_rounded,
            tooltip: 'Bluetooth Companion',
            onPressed: () => context.push(AppConstants.routeBluetoothCompanion),
          ),
        ],
      ),
      body: AriaSafeContent(
        maxWidth: 820,
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(vertical: AriaSpacing.md),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              KeyedSubtree(
                key: const ValueKey('nav_search_section'),
                child: _buildSearchSection(
                  context,
                  theme,
                  state,
                  controller,
                  strictOffline: strictOffline,
                ),
              ),
              if (state.errorMessage != null)
                Padding(
                  key: const ValueKey('nav_banner_section'),
                  padding: const EdgeInsets.only(top: AriaSpacing.sm),
                  child: _buildBanner(
                    theme,
                    state.errorMessage!,
                    isError: true,
                  ),
                )
              else if (state.statusBanner != null)
                Padding(
                  key: const ValueKey('nav_banner_section'),
                  padding: const EdgeInsets.only(top: AriaSpacing.sm),
                  child: _buildBanner(
                    theme,
                    state.statusBanner!,
                    isError: false,
                  ),
                ),
              if (!state.hasFineLocation || !state.gpsEnabled)
                Padding(
                  key: const ValueKey('nav_permission_section'),
                  padding: const EdgeInsets.only(top: AriaSpacing.md),
                  child: _buildLocationPermissionCard(
                    context,
                    theme,
                    state,
                    controller,
                  ),
                ),
              Padding(
                key: const ValueKey('nav_map_section'),
                padding: const EdgeInsets.only(top: AriaSpacing.md),
                child: _buildMapCard(
                  context,
                  theme,
                  colors,
                  state,
                  strictOffline: strictOffline,
                ),
              ),
              Padding(
                key: const ValueKey('nav_journey_section'),
                padding: const EdgeInsets.only(top: AriaSpacing.md),
                child: _buildJourneyStatusCard(
                  context,
                  theme,
                  colors,
                  state,
                  controller,
                ),
              ),
              Padding(
                key: const ValueKey('nav_hardware_section'),
                padding: const EdgeInsets.only(top: AriaSpacing.md),
                child: _buildHardwareAndOledCard(
                  context,
                  theme,
                  colors,
                  state,
                  btState,
                ),
              ),
              const SizedBox(height: AriaSpacing.xl),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildSearchSection(
    BuildContext context,
    ThemeData theme,
    NavigationUiState state,
    NavigationController controller, {
    required bool strictOffline,
  }) {
    return AppCard(
      padding: const EdgeInsets.all(AriaSpacing.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _searchController,
                  textInputAction: TextInputAction.search,
                  onSubmitted: (val) => controller.searchDestinations(
                    val,
                    strictOnDeviceOnly: strictOffline,
                  ),
                  decoration: InputDecoration(
                    hintText: 'Search destination (OpenStreetMap)...',
                    prefixIcon: const Icon(Icons.search_rounded),
                    isDense: true,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(AriaRadius.md),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: AriaSpacing.sm),
              AppButton(
                label: 'Go',
                icon: Icons.directions_rounded,
                isLoading: state.isSearching || state.isRouting,
                compact: true,
                onPressed: (state.isSearching || state.isRouting)
                    ? null
                    : () => controller.searchDestinations(
                        _searchController.text,
                        strictOnDeviceOnly: strictOffline,
                      ),
              ),
            ],
          ),
          if (state.searchResults.isNotEmpty) ...[
            const SizedBox(height: AriaSpacing.sm),
            const Divider(height: 1),
            ...state.searchResults.take(5).map((place) {
              return ListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.place_outlined),
                title: Text(
                  place.shortName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                subtitle: place.subtitle.isNotEmpty
                    ? Text(
                        place.subtitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      )
                    : null,
                trailing: const Icon(Icons.turn_right_rounded, size: 18),
                onTap: () => controller.selectDestinationAndCalculateRoute(
                  place,
                  strictOnDeviceOnly: strictOffline,
                ),
              );
            }),
          ],
        ],
      ),
    );
  }

  Widget _buildLocationPermissionCard(
    BuildContext context,
    ThemeData theme,
    NavigationUiState state,
    NavigationController controller,
  ) {
    final tokens = context.ariaTokens;
    return AppCard(
      leading: Icon(
        Icons.location_on_outlined,
        color: tokens.warning.color,
      ),
      title: !state.hasAnyLocationPermission
          ? 'Location Access Needed for Navigation'
          : state.hasApproximateOnly
          ? 'Precise GPS Recommended'
          : 'GPS Location Services Disabled',
      subtitle:
          'Precise location is requested only for live MiniMap navigation. Your coordinates and destination are sent only to your configured OpenStreetMap/OSRM providers and are never stored as history.',
      child: Wrap(
        spacing: AriaSpacing.sm,
        runSpacing: AriaSpacing.sm,
        children: [
          if (!state.hasFineLocation)
            AppButton(
              label: 'Allow Precise Location',
              icon: Icons.my_location_rounded,
              compact: true,
              onPressed: controller.requestLocationPermission,
            ),
          if (!state.gpsEnabled)
            AppButton(
              label: 'Open GPS Settings',
              icon: Icons.settings_outlined,
              variant: AppButtonVariant.outlined,
              compact: true,
              onPressed: controller.openLocationSettings,
            ),
        ],
      ),
    );
  }

  Widget _buildMapCard(
    BuildContext context,
    ThemeData theme,
    ColorScheme colors,
    NavigationUiState state, {
    required bool strictOffline,
  }) {
    final centerPt =
        state.currentLocation ??
        state.previewRoute?.polyline.firstOrNull ??
        const GeoPoint(13.0827, 80.2707);
    final routePoints =
        (state.activeRoute ?? state.previewRoute)?.polyline
            .map((p) => LatLng(p.lat, p.lon))
            .toList() ??
        const <LatLng>[];

    final showNetworkTiles = widget.enableNetworkTiles && !strictOffline;

    return AppCard(
      padding: const EdgeInsets.all(AriaSpacing.sm),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(AriaRadius.md),
            child: SizedBox(
              height: 245,
              child: Stack(
                children: [
                  FlutterMap(
                    key: const ValueKey('aria_osm_map'),
                    mapController: _mapController,
                    options: _getMapOptions(centerPt),
                    children: [
                      if (showNetworkTiles)
                        TileLayer(
                          urlTemplate: state.providerSettings.tileUrlTemplate,
                          userAgentPackageName:
                              'com.aicompanion.app.ai_companion',
                          tileProvider: widget.tileProviderOverride,
                          evictErrorTileStrategy:
                              EvictErrorTileStrategy.notVisible,
                        ),
                      if (routePoints.length >= 2)
                        PolylineLayer(
                          polylines: [
                            Polyline(
                              points: routePoints,
                              strokeWidth: 5.0,
                              color: colors.primary,
                            ),
                          ],
                        ),
                      if (state.currentLocation != null)
                        MarkerLayer(
                          markers: [
                            Marker(
                              point: LatLng(
                                state.currentLocation!.lat,
                                state.currentLocation!.lon,
                              ),
                              width: 34,
                              height: 34,
                              child: Container(
                                decoration: BoxDecoration(
                                  color: colors.primary,
                                  shape: BoxShape.circle,
                                  border: Border.all(
                                    color: colors.onPrimary,
                                    width: 2.5,
                                  ),
                                ),
                                child: Icon(
                                  Icons.navigation_rounded,
                                  size: 18,
                                  color: colors.onPrimary,
                                ),
                              ),
                            ),
                            if (state.selectedDestination != null)
                              Marker(
                                point: LatLng(
                                  state.selectedDestination!.lat,
                                  state.selectedDestination!.lon,
                                ),
                                width: 32,
                                height: 32,
                                child: Icon(
                                  Icons.flag_circle_rounded,
                                  size: 30,
                                  color: colors.error,
                                ),
                              ),
                          ],
                        ),
                      RichAttributionWidget(
                        attributions: [
                          TextSourceAttribution(
                            'OpenStreetMap contributors (ODbL)',
                            onTap: () {},
                          ),
                        ],
                      ),
                    ],
                  ),
                  Positioned(
                    right: 10,
                    top: 10,
                    child: Column(
                      children: [
                        _MapControlFab(
                          icon: Icons.add_rounded,
                          tooltip: 'Zoom in',
                          onPressed: () => _adjustZoom(1.0),
                        ),
                        const SizedBox(height: 6),
                        _MapControlFab(
                          icon: Icons.remove_rounded,
                          tooltip: 'Zoom out',
                          onPressed: () => _adjustZoom(-1.0),
                        ),
                        const SizedBox(height: 6),
                        _MapControlFab(
                          icon: Icons.my_location_rounded,
                          tooltip: 'Recenter map',
                          onPressed: () {
                            setState(() => _followLocation = true);
                            final p = state.currentLocation;
                            if (p != null) {
                              try {
                                _mapController.move(
                                  LatLng(p.lat, p.lon),
                                  _mapZoom,
                                );
                              } catch (_) {}
                            }
                          },
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: AriaSpacing.xs),
          Wrap(
            spacing: AriaSpacing.sm,
            runSpacing: AriaSpacing.xs,
            alignment: WrapAlignment.spaceBetween,
            children: [
              Text(
                'Roads: ${state.roadSourceLabel}',
                style: theme.textTheme.labelSmall?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              ),
              Text(
                'Zoom: ${state.metersPerPixel.toStringAsFixed(1)} m/px',
                style: theme.textTheme.labelSmall?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildJourneyStatusCard(
    BuildContext context,
    ThemeData theme,
    ColorScheme colors,
    NavigationUiState state,
    NavigationController controller,
  ) {
    final route = state.activeRoute ?? state.previewRoute;
    final gmaps = state.googleMapsStatus;
    final isGmapsActive =
        state.activeSource == ActiveNavigationSource.googleMaps;
    final remDist =
        state.isNavigating
            ? (state.remainingDistanceMeters ?? route?.totalDistanceMeters)
            : route?.totalDistanceMeters;
    final remDur =
        state.isNavigating
            ? (state.remainingDurationSeconds ?? route?.totalDurationSeconds)
            : route?.totalDurationSeconds;
    final speedLabel = state.speedKmh != null
        ? '${state.speedKmh!.round()} km/h'
        : '-- km/h';

    final (gpsLabel, gpsBadge) = switch (state.gpsQuality) {
      'good' => ('GPS Good', StatusType.success),
      'approximate' => ('GPS Approx', StatusType.warning),
      _ => ('No GPS', StatusType.offline),
    };

    final titleText = isGmapsActive
        ? (gmaps.destinationName ?? 'Google Maps Companion Mode')
        : (route?.destinationName ?? 'No Active Route');

    final subtitleText = isGmapsActive
        ? [
            'Google Maps Notifications + OSM Roads (No Google Polyline)',
            if (gmaps.remainingDistanceText != null) gmaps.remainingDistanceText!,
            if (gmaps.remainingDurationText != null) gmaps.remainingDurationText!,
            if (gmaps.etaText != null) 'ETA ${gmaps.etaText}',
          ].join(' • ')
        : route != null
        ? '${route.profileLabel} • ${_formatDistance(remDist)} • ${_formatDurationSeconds(remDur)}'
        : 'Search OpenStreetMap above, or open Google Maps to sync automatically.';

    return AppCard(
      leading: Icon(
        state.isNavigating
            ? Icons.navigation_rounded
            : Icons.route_rounded,
        color: colors.primary,
      ),
      title: titleText,
      subtitle: subtitleText,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: AriaSpacing.sm,
            runSpacing: AriaSpacing.xs,
            children: [
              AppStatusBadge(label: gpsLabel, type: gpsBadge),
              AppStatusBadge(
                label: state.activeSource.label,
                type: isGmapsActive
                    ? StatusType.info
                    : (state.isNavigating ? StatusType.success : StatusType.offline),
              ),
              if (state.isOffRoute)
                AppStatusBadge(
                  label: isGmapsActive ? 'Rerouting' : 'Off Route',
                  type: StatusType.warning,
                ),
              if (state.isArrived)
                const AppStatusBadge(label: 'Arrived', type: StatusType.success),
            ],
          ),
          const SizedBox(height: AriaSpacing.sm),
          if (state.isNavigating) ...[
            Container(
              padding: const EdgeInsets.all(AriaSpacing.sm),
              decoration: BoxDecoration(
                color: colors.primaryContainer.withValues(alpha: 0.45),
                borderRadius: BorderRadius.circular(AriaRadius.md),
              ),
              child: Row(
                children: [
                  Icon(_maneuverIcon(state.upcomingManeuver), color: colors.primary),
                  const SizedBox(width: AriaSpacing.sm),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          state.upcomingInstruction.isNotEmpty
                              ? state.upcomingInstruction
                              : state.upcomingManeuver.displayLabel,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.titleSmall?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        Text(
                          'Next turn: ${_formatDistance(state.nextTurnDistanceMeters)} • Speed: $speedLabel',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: colors.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: AriaSpacing.md),
          ],
          Wrap(
            spacing: AriaSpacing.sm,
            runSpacing: AriaSpacing.sm,
            children: [
              if (state.backgroundLocationBlocked)
                AppButton(
                  label: 'Activate Live GPS Map',
                  icon: Icons.my_location_rounded,
                  compact: true,
                  onPressed: controller.armGoogleMapsCompanion,
                ),
              if (!state.isNavigating)
                AppButton(
                  label: 'Start Navigation',
                  icon: Icons.play_arrow_rounded,
                  compact: true,
                  onPressed: route == null ? null : controller.startNavigation,
                )
              else
                AppButton(
                  label: isGmapsActive ? 'Stop Google Maps Sync' : 'Stop Navigation',
                  icon: Icons.stop_rounded,
                  variant: AppButtonVariant.danger,
                  compact: true,
                  onPressed: controller.stopNavigation,
                ),
              if (route != null && !state.isNavigating)
                AppButton(
                  label: 'Clear Route',
                  icon: Icons.close_rounded,
                  variant: AppButtonVariant.outlined,
                  compact: true,
                  onPressed: controller.clearPreviewRoute,
                ),
              if (state.isTestMode)
                AppButton(
                  label: 'Stop Test Mode',
                  icon: Icons.science_outlined,
                  variant: AppButtonVariant.outlined,
                  compact: true,
                  onPressed: controller.stopTestMode,
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildHardwareAndOledCard(
    BuildContext context,
    ThemeData theme,
    ColorScheme colors,
    NavigationUiState state,
    CompanionState btState,
  ) {
    final transport = state.transport ?? btState.mapTransport;
    final (hwLabel, hwType) = !btState.isConnected
        ? ('ESP32-C3 Disconnected', StatusType.offline)
        : transport.isOutdatedFirmware
        ? ('Outdated Firmware', StatusType.warning)
        : transport.isFirmwareCompatible
        ? ('MiniMap Ready', StatusType.success)
        : ('Connected (Checking)', StatusType.info);

    final ackText = transport.lastAckFrameId > 0
        ? 'ACK #${transport.lastAckFrameId} (${transport.lastAckStatus == 0 ? "OK" : "Err ${transport.lastAckStatus}"})'
        : 'No ACK yet';

    return AppCard(
      leading: Icon(Icons.developer_board_rounded, color: colors.secondary),
      title: 'ARIA-Orbit Hardware & OLED Preview',
      subtitle:
          '${transport.transmissionStatus} • ${transport.measuredFps.toStringAsFixed(1)} FPS • $ackText',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Align(
            alignment: Alignment.centerLeft,
            child: AppStatusBadge(label: hwLabel, type: hwType),
          ),
          const SizedBox(height: AriaSpacing.sm),
          OledPreview(
            frameBytes: state.oledFrameBytes,
            badgeLabel: state.isTestMode
                ? 'TEST: ${state.activeTestScenario?.label ?? "Sim"}'
                : state.activeSource == ActiveNavigationSource.googleMaps
                ? 'GMAPS LIVE'
                : (state.isNavigating ? 'LIVE' : 'STANDBY'),
          ),
          const SizedBox(height: AriaSpacing.sm),
          Wrap(
            spacing: AriaSpacing.sm,
            runSpacing: AriaSpacing.xs,
            alignment: WrapAlignment.spaceBetween,
            children: [
              Text(
                'MTU ${transport.negotiatedMtu} • Sent ${transport.framesSent} • Ack ${transport.framesAcked} • Skip ${transport.framesSkipped}',
                style: theme.textTheme.labelSmall?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              ),
              TextButton.icon(
                onPressed: () =>
                    context.push(AppConstants.routeBluetoothCompanion),
                icon: const Icon(Icons.bluetooth_rounded, size: 16),
                label: const Text('Companion Settings'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildBanner(ThemeData theme, String message, {required bool isError}) {
    final tokens = context.ariaTokens;
    final color = isError ? tokens.error.color : tokens.info.color;
    return Container(
      padding: const EdgeInsets.all(AriaSpacing.md),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(AriaRadius.md),
        border: Border.all(color: color.withValues(alpha: 0.45)),
      ),
      child: Text(
        message,
        style: theme.textTheme.bodySmall?.copyWith(color: color),
      ),
    );
  }

  void _adjustZoom(double delta) {
    _mapZoom = (_mapZoom + delta).clamp(4.0, 19.0);
    try {
      _mapController.move(_mapController.camera.center, _mapZoom);
    } catch (_) {}
  }

  Future<void> _showTestModeSheet(
    BuildContext context,
    NavigationController controller,
  ) async {
    await showAppBottomSheet<void>(
      context: context,
      builder: (ctx) => AppBottomSheet(
        title: 'Navigation Developer Test Mode',
        subtitle:
            'Simulated OLED fixtures strictly isolated from real GPS journeys',
        icon: Icons.science_outlined,
        child: Wrap(
          spacing: AriaSpacing.sm,
          runSpacing: AriaSpacing.sm,
          children: [
            for (final scenario in NavTestScenario.values)
              AppButton(
                label: scenario.label,
                variant: AppButtonVariant.tonal,
                compact: true,
                onPressed: () {
                  controller.runTestScenario(scenario);
                  Navigator.of(ctx).pop();
                },
              ),
            AppButton(
              label: 'Exit Test Mode',
              variant: AppButtonVariant.outlined,
              compact: true,
              onPressed: () {
                controller.stopTestMode();
                Navigator.of(ctx).pop();
              },
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _showNavigationSettingsSheet(
    BuildContext context,
    NavigationController controller,
  ) async {
    var draft = ref.read(navigationControllerProvider).providerSettings;
    final tileCtrl = TextEditingController(text: draft.tileUrlTemplate);
    final nomCtrl = TextEditingController(text: draft.nominatimBaseUrl);
    final osrmCtrl = TextEditingController(text: draft.osrmBaseUrl);
    final ovpCtrl = TextEditingController(text: draft.overpassBaseUrl);

    await showAppBottomSheet<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) => AppBottomSheet(
          title: 'Navigation Settings & Providers',
          subtitle: 'Configure OLED MiniMap behavior & OpenStreetMap endpoints',
          icon: Icons.tune_rounded,
          footer: Wrap(
            spacing: AriaSpacing.sm,
            children: [
              AppButton(
                label: 'Defaults',
                variant: AppButtonVariant.ghost,
                compact: true,
                onPressed: () {
                  setModalState(() {
                    draft = const NavigationProviderSettings();
                    tileCtrl.text = draft.tileUrlTemplate;
                    nomCtrl.text = draft.nominatimBaseUrl;
                    osrmCtrl.text = draft.osrmBaseUrl;
                    ovpCtrl.text = draft.overpassBaseUrl;
                  });
                },
              ),
              AppButton(
                label: 'Save',
                compact: true,
                onPressed: () {
                  controller.updateProviderSettings(
                    draft.copyWith(
                      tileUrlTemplate: tileCtrl.text.trim(),
                      nominatimBaseUrl: nomCtrl.text.trim(),
                      osrmBaseUrl: osrmCtrl.text.trim(),
                      overpassBaseUrl: ovpCtrl.text.trim(),
                    ),
                  );
                  Navigator.of(ctx).pop();
                },
              ),
            ],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Enable Live Navigation Display'),
                value: draft.liveNavDisplayEnabled,
                onChanged: (v) => setModalState(
                  () => draft = draft.copyWith(liveNavDisplayEnabled: v),
                ),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Auto-Switch OLED to Navigation'),
                value: draft.autoSwitchNavDisplay,
                onChanged: (v) => setModalState(
                  () => draft = draft.copyWith(autoSwitchNavDisplay: v),
                ),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Show Building Footprints on OLED'),
                value: draft.showBuildingsOnOled,
                onChanged: (v) => setModalState(
                  () => draft = draft.copyWith(showBuildingsOnOled: v),
                ),
              ),
              Text(
                'Target Frame Rate: ${draft.targetFps.toStringAsFixed(1)} FPS',
              ),
              Slider(
                value: draft.targetFps,
                min: 0.5,
                max: 2.0,
                divisions: 3,
                onChanged: (v) =>
                    setModalState(() => draft = draft.copyWith(targetFps: v)),
              ),
              const SizedBox(height: AriaSpacing.sm),
              TextField(
                controller: tileCtrl,
                decoration: const InputDecoration(
                  labelText: 'OSM Tile URL Template',
                  isDense: true,
                ),
              ),
              const SizedBox(height: AriaSpacing.sm),
              TextField(
                controller: nomCtrl,
                decoration: const InputDecoration(
                  labelText: 'Nominatim Geocoding Base URL',
                  isDense: true,
                ),
              ),
              const SizedBox(height: AriaSpacing.sm),
              TextField(
                controller: osrmCtrl,
                decoration: const InputDecoration(
                  labelText: 'OSRM Routing Base URL',
                  isDense: true,
                ),
              ),
              const SizedBox(height: AriaSpacing.sm),
              TextField(
                controller: ovpCtrl,
                decoration: const InputDecoration(
                  labelText: 'Overpass Road Vector URL',
                  isDense: true,
                ),
              ),
            ],
          ),
        ),
      ),
    );

    tileCtrl.dispose();
    nomCtrl.dispose();
    osrmCtrl.dispose();
    ovpCtrl.dispose();
  }

  IconData _maneuverIcon(NavManeuverType type) {
    return switch (type) {
      NavManeuverType.left ||
      NavManeuverType.slightLeft ||
      NavManeuverType.sharpLeft => Icons.turn_left_rounded,
      NavManeuverType.right ||
      NavManeuverType.slightRight ||
      NavManeuverType.sharpRight => Icons.turn_right_rounded,
      NavManeuverType.uTurn => Icons.u_turn_left_rounded,
      NavManeuverType.roundabout => Icons.roundabout_right_rounded,
      NavManeuverType.exit => Icons.ramp_right_rounded,
      NavManeuverType.arrive => Icons.flag_rounded,
      _ => Icons.straight_rounded,
    };
  }

  String _formatDistance(double? meters) {
    if (meters == null || !meters.isFinite) return '--';
    if (meters < 1000) return '${meters.round()} m';
    return '${(meters / 1000).toStringAsFixed(1)} km';
  }

  String _formatDurationSeconds(double? seconds) {
    if (seconds == null || !seconds.isFinite) return '--';
    final totalMin = (seconds / 60).round().clamp(0, 9999);
    if (totalMin < 60) return '$totalMin min';
    return '${totalMin ~/ 60}h ${totalMin % 60}m';
  }
}

class _MapControlFab extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final VoidCallback onPressed;

  const _MapControlFab({
    required this.icon,
    required this.tooltip,
    required this.onPressed,
  });

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Material(
      color: colors.surface.withValues(alpha: 0.92),
      shape: const CircleBorder(),
      elevation: 2,
      child: IconButton(
        icon: Icon(icon, size: 18),
        tooltip: tooltip,
        constraints: const BoxConstraints.tightFor(width: 34, height: 34),
        padding: EdgeInsets.zero,
        onPressed: onPressed,
      ),
    );
  }
}
