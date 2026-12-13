import 'dart:async';
import 'dart:convert';
import 'package:ai_companion/core/theme/design_system.dart';
import 'package:ai_companion/features/navigation_map/data/destination_search_service.dart';
import 'package:ai_companion/features/navigation_map/data/map_data_provider.dart';
import 'package:ai_companion/features/navigation_map/data/navigation_provider_config.dart';
import 'package:ai_companion/features/navigation_map/data/navigation_repository.dart';
import 'package:ai_companion/features/navigation_map/data/routing_provider.dart';
import 'package:ai_companion/features/navigation_map/domain/nav_models.dart';
import 'package:ai_companion/features/navigation_map/domain/navigation_state.dart';
import 'package:ai_companion/features/navigation_map/engine/oled_renderer.dart';
import 'package:ai_companion/features/navigation_map/presentation/controllers/navigation_controller.dart';
import 'package:ai_companion/features/navigation_map/presentation/screens/navigation_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

class FakeNavigationRepository implements NavigationRepository {
  final StreamController<NativeNavigationSnapshot> _stream =
      StreamController<NativeNavigationSnapshot>.broadcast();
  bool started = false;
  bool stopped = false;
  bool testSent = false;
  bool testCorrupted = false;
  bool armed = false;
  NavigationSourcePreference? lastSourceSet;
  bool? lastAutoDetectSet;
  SharedDestinationPayload? pendingShare;

  void emitSnapshot(NativeNavigationSnapshot snap) {
    _stream.add(snap);
  }

  @override
  Stream<NativeNavigationSnapshot> watchNavigationStream() => _stream.stream;

  void dispose() {
    _stream.close();
  }

  @override
  Future<LocationPermissionStatus> getPermissionAndGpsStatus() async =>
      const LocationPermissionStatus(
        hasFineLocation: true,
        hasCoarseLocation: true,
        gpsEnabled: true,
      );

  @override
  Future<LocationPermissionStatus> requestLocationPermission() async =>
      const LocationPermissionStatus(
        hasFineLocation: true,
        hasCoarseLocation: true,
        gpsEnabled: true,
      );

  @override
  Future<void> openLocationSettings() async {}

  @override
  Future<NativeLocationFix?> getCurrentLocation() async =>
      const NativeLocationFix(
        lat: 13.0827,
        lon: 80.2707,
        accuracyMeters: 5.0,
        speedMps: 0.0,
        bearingDeg: 0.0,
        timestampMs: 1000,
      );

  @override
  Future<NativeNavigationSnapshot> getNavigationState() async =>
      NativeNavigationSnapshot(isNavigating: false, isTestMode: false);

  @override
  Future<void> startNavigation({
    required NavRoute route,
    required List<RoadSegment> roads,
    required List<BuildingFootprint> buildings,
    required NavigationProviderSettings settings,
  }) async {
    started = true;
  }

  @override
  Future<void> updateRoute(NavRoute route) async {}

  @override
  Future<void> updateRoadContext(
    List<RoadSegment> roads,
    List<BuildingFootprint> buildings,
  ) async {}

  @override
  Future<void> updateSettings(NavigationProviderSettings settings) async {}

  @override
  Future<void> setNavigationSource(
    NavigationSourcePreference source, {
    required bool autoDetectGoogleMaps,
  }) async {
    lastSourceSet = source;
    lastAutoDetectSet = autoDetectGoogleMaps;
  }

  @override
  Future<void> syncNavigationConfig({
    required String overpassBaseUrl,
    required bool strictOnDeviceOnly,
  }) async {}

  @override
  Future<bool> armGoogleMapsCompanion() async {
    armed = true;
    return true;
  }

  @override
  Future<SharedDestinationPayload?> consumePendingSharedDestination() async {
    final p = pendingShare;
    pendingShare = null;
    return p;
  }

  @override
  Future<SharedDestinationPayload?> resolveSharedDestination({
    String? text,
    String? subject,
    String? uri,
  }) async => pendingShare;

  @override
  Future<void> stopNavigation() async {
    stopped = true;
    started = false;
  }

  @override
  Future<void> sendTestFrame(frameBytes, {bool corrupted = false}) async {
    testSent = true;
    testCorrupted = corrupted;
  }

  @override
  Future<void> stopTestFrame() async {
    testSent = false;
  }
}

void main() {
  group('DestinationSearchService (Nominatim)', () {
    test('parses valid place results and sends User-Agent', () async {
      late http.Request captured;
      final client = MockClient((req) async {
        captured = req;
        return http.Response(
          jsonEncode([
            {
              'name': 'Marina Beach',
              'display_name': 'Marina Beach, Chennai, Tamil Nadu, India',
              'lat': '13.0500',
              'lon': '80.2824',
              'type': 'beach',
              'address': {'city': 'Chennai', 'state': 'Tamil Nadu'},
            },
          ]),
          200,
        );
      });

      final service = NominatimDestinationSearchService(client: client);
      final results = await service.search('Marina Beach');
      expect(results.length, 1);
      expect(results.first.shortName, 'Marina Beach');
      expect(results.first.lat, closeTo(13.05, 0.001));
      expect(
        captured.headers['User-Agent'],
        NominatimDestinationSearchService.userAgent,
      );
    });

    test('handles rate limiting (HTTP 429) cleanly', () async {
      final client = MockClient((_) async => http.Response('rate limit', 429));
      final service = NominatimDestinationSearchService(client: client);
      await expectLater(
        () => service.search('Chennai Central'),
        throwsA(
          isA<GeocodingException>().having(
            (e) => e.isRateLimited,
            'isRateLimited',
            isTrue,
          ),
        ),
      );
    });
  });

  group('OsrmRoutingProvider', () {
    test('parses steps, GeoJSON polyline, roundabout exit, and intersections', () async {
      final osrmJson = {
        'code': 'Ok',
        'routes': [
          {
            'distance': 450.0,
            'duration': 42.0,
            'geometry': {
              'type': 'LineString',
              'coordinates': [
                [80.2700, 13.0800],
                [80.2700, 13.0820],
                [80.2720, 13.0820],
              ],
            },
            'legs': [
              {
                'steps': [
                  {
                    'distance': 222.0,
                    'duration': 20.0,
                    'name': 'Anna Salai',
                    'maneuver': {
                      'type': 'depart',
                      'location': [80.2700, 13.0800],
                    },
                    'intersections': [
                      {
                        'location': [80.2700, 13.0820],
                        'bearings': [0, 90, 180, 270],
                        'entry': [true, true, false, true],
                        'in': 2,
                        'out': 1,
                      },
                    ],
                  },
                  {
                    'distance': 228.0,
                    'duration': 22.0,
                    'name': 'Wallajah Rd',
                    'maneuver': {
                      'type': 'roundabout',
                      'modifier': 'right',
                      'exit': 2,
                      'location': [80.2700, 13.0820],
                    },
                  },
                ],
              },
            ],
          },
        ],
      };

      final provider = OsrmRoutingProvider(
        client: MockClient((req) async {
          expect(req.url.queryParameters['steps'], 'true');
          expect(req.url.queryParameters['geometries'], 'geojson');
          expect(req.url.queryParameters['overview'], 'full');
          return http.Response(jsonEncode(osrmJson), 200);
        }),
      );

      final route = await provider.calculateRoute(
        origin: const GeoPoint(13.0800, 80.2700),
        destination: const GeoPoint(13.0820, 80.2720),
        destinationName: 'Marina',
      );

      expect(route.polyline.length, 3);
      expect(route.steps.length, 2);
      expect(route.steps[1].maneuverType, NavManeuverType.roundabout);
      expect(route.steps[1].roundaboutExit, 2);
      expect(route.intersectionBranches, isNotEmpty);
      expect(route.profileLabel, contains('OSRM'));
    });

    test('handles NoRoute cleanly', () async {
      final provider = OsrmRoutingProvider(
        client: MockClient(
          (_) async => http.Response(jsonEncode({'code': 'NoRoute'}), 200),
        ),
      );
      await expectLater(
        () => provider.calculateRoute(
          origin: const GeoPoint(13.0, 80.0),
          destination: const GeoPoint(14.0, 81.0),
          destinationName: 'Remote',
        ),
        throwsA(isA<RoutingException>().having((e) => e.isNoRoute, 'noRoute', isTrue)),
      );
    });
  });

  group('OverpassRoadDataProvider', () {
    test('caches grid cell and falls back cleanly without inventing roads', () async {
      var hits = 0;
      final provider = OverpassRoadDataProvider(
        client: MockClient((_) async {
          hits++;
          return http.Response(
            jsonEncode({
              'elements': [
                {
                  'type': 'way',
                  'tags': {'highway': 'residential', 'name': 'Test St'},
                  'geometry': [
                    {'lat': 13.0820, 'lon': 80.2700},
                    {'lat': 13.0830, 'lon': 80.2710},
                  ],
                },
              ],
            }),
            200,
          );
        }),
      );

      final first = await provider.fetchSurroundingRoads(
        center: const GeoPoint(13.0827, 80.2707),
        activeRoute: null,
      );
      expect(first.roads.length, 1);
      expect(first.fromCache, isFalse);

      final second = await provider.fetchSurroundingRoads(
        center: const GeoPoint(13.0828, 80.2708),
        activeRoute: null,
      );
      expect(second.fromCache, isTrue);
      expect(hits, 1);

      // Move to another cell immediately -> cooldown enforces route-only fallback instead of spamming Overpass
      final throttled = await provider.fetchSurroundingRoads(
        center: const GeoPoint(13.1500, 80.3500),
        activeRoute: null,
      );
      expect(throttled.isRouteOnlyFallback, isTrue);
      expect(throttled.roads, isEmpty);
    });
  });

  group('NavigationController & NavigationScreen UI', () {
    test('search -> route -> startNavigation -> testMode isolation', () async {
      final repo = FakeNavigationRepository();
      final container = ProviderContainer(
        overrides: [
          navigationRepositoryProvider.overrideWithValue(repo),
          navigationSettingsRepositoryProvider.overrideWithValue(
            LocalNavigationSettingsRepository(directoryResolver: () async => ''),
          ),
          destinationSearchServiceProvider.overrideWithValue(
            NominatimDestinationSearchService(
              client: MockClient(
                (_) async => http.Response(
                  jsonEncode([
                    {
                      'name': 'Central Station',
                      'display_name': 'Central Station, Chennai',
                      'lat': '13.0820',
                      'lon': '80.2750',
                    },
                  ]),
                  200,
                ),
              ),
            ),
          ),
          routingProvider.overrideWithValue(
            OsrmRoutingProvider(
              client: MockClient(
                (_) async => http.Response(
                  jsonEncode({
                    'code': 'Ok',
                    'routes': [
                      {
                        'distance': 500.0,
                        'duration': 45.0,
                        'geometry': {
                          'type': 'LineString',
                          'coordinates': [
                            [80.2707, 13.0827],
                            [80.2750, 13.0820],
                          ],
                        },
                        'legs': [
                          {
                            'steps': [
                              {
                                'distance': 500.0,
                                'duration': 45.0,
                                'name': 'EVR Periyar Salai',
                                'maneuver': {
                                  'type': 'depart',
                                  'location': [80.2707, 13.0827],
                                },
                              },
                            ],
                          },
                        ],
                      },
                    ],
                  }),
                  200,
                ),
              ),
            ),
          ),
          mapDataProvider.overrideWithValue(
            OverpassRoadDataProvider(
              client: MockClient((_) async => http.Response('{"elements":[]}', 200)),
            ),
          ),
        ],
      );
      addTearDown(container.dispose);

      final ctrl = container.read(navigationControllerProvider.notifier);
      await ctrl.refreshPermissionAndLocation();
      await ctrl.searchDestinations('Central Station');
      expect(container.read(navigationControllerProvider).searchResults.length, 1);

      final dest = container.read(navigationControllerProvider).searchResults.first;
      await ctrl.selectDestinationAndCalculateRoute(dest);
      expect(container.read(navigationControllerProvider).previewRoute, isNotNull);

      await ctrl.startNavigation();
      expect(repo.started, isTrue);
      expect(container.read(navigationControllerProvider).isNavigating, isTrue);

      // Switching to Developer Test Mode must stop live navigation cleanly
      await ctrl.runTestScenario(NavTestScenario.roundabout);
      expect(repo.stopped, isTrue);
      expect(container.read(navigationControllerProvider).isNavigating, isFalse);
      expect(container.read(navigationControllerProvider).isTestMode, isTrue);
    });

    test(
      'Google Maps Companion lifecycle, source switch, and Destination Share import',
      () async {
        final repo = FakeNavigationRepository();
        addTearDown(repo.dispose);
        final container = ProviderContainer(
          overrides: [
            navigationRepositoryProvider.overrideWithValue(repo),
            navigationSettingsRepositoryProvider.overrideWithValue(
              LocalNavigationSettingsRepository(directoryResolver: () async => ''),
            ),
            destinationSearchServiceProvider.overrideWithValue(
              NominatimDestinationSearchService(
                client: MockClient(
                  (_) async => http.Response(
                    jsonEncode([
                      {
                        'name': 'Marina Beach',
                        'display_name': 'Marina Beach, Chennai',
                        'lat': '13.0500',
                        'lon': '80.2824',
                      },
                    ]),
                    200,
                  ),
                ),
              ),
            ),
            routingProvider.overrideWithValue(
              OsrmRoutingProvider(
                client: MockClient(
                  (_) async => http.Response(
                    jsonEncode({
                      'code': 'Ok',
                      'routes': [
                        {
                          'distance': 1200.0,
                          'duration': 120.0,
                          'geometry': {
                            'type': 'LineString',
                            'coordinates': [
                              [80.2707, 13.0827],
                              [80.2824, 13.0500],
                            ],
                          },
                          'legs': [
                            {
                              'steps': [
                                {
                                  'distance': 1200.0,
                                  'duration': 120.0,
                                  'name': 'Kamarajar Salai',
                                  'maneuver': {
                                    'type': 'depart',
                                    'location': [80.2707, 13.0827],
                                  },
                                },
                              ],
                            },
                          ],
                        },
                      ],
                    }),
                    200,
                  ),
                ),
              ),
            ),
            mapDataProvider.overrideWithValue(
              OverpassRoadDataProvider(
                client: MockClient((_) async => http.Response('{"elements":[]}', 200)),
              ),
            ),
          ],
        );
        addTearDown(container.dispose);

        final ctrl = container.read(navigationControllerProvider.notifier);
        await ctrl.refreshPermissionAndLocation();

        // 1) Navigation source selection
        await ctrl.setNavigationSource(NavigationSourcePreference.ariaNavigation);
        expect(repo.lastSourceSet, NavigationSourcePreference.ariaNavigation);
        await ctrl.setNavigationSource(NavigationSourcePreference.autoGoogleMaps);
        expect(repo.lastSourceSet, NavigationSourcePreference.autoGoogleMaps);

        // 2) Arm Google Maps Companion for Android 14+ compliance
        final armed = await ctrl.armGoogleMapsCompanion();
        expect(armed, isTrue);
        expect(repo.armed, isTrue);
        expect(container.read(navigationControllerProvider).isGoogleMapsArmed, isTrue);

        // 3) Simulate native Google Maps Companion active snapshot without route geometry
        repo.emitSnapshot(
          NativeNavigationSnapshot(
            isNavigating: true,
            isTestMode: false,
            navigationSource: NavigationSourcePreference.autoGoogleMaps,
            autoDetectGoogleMaps: true,
            activeSource: ActiveNavigationSource.googleMaps,
            hasRouteGeometry: false,
            roadSourceLabel: 'OpenStreetMap (Overpass)',
            surroundingRoadCount: 14,
            latitude: 13.0827,
            longitude: 80.2707,
            speedKmh: 38.0,
            headingDeg: 45.0,
            gpsQuality: 'good',
            nextTurnDistanceMeters: 140.0,
            upcomingManeuverType: 'right',
            upcomingInstruction: 'Turn right onto Anna Salai',
            upcomingRoadName: 'Anna Salai',
            googleMaps: const GoogleMapsCompanionStatus(
              isActive: true,
              maneuverType: 'right',
              maneuverDetected: true,
              instruction: 'Turn right onto Anna Salai',
              roadName: 'Anna Salai',
              nextTurnDistanceMeters: 140.0,
              remainingDistanceText: '4.8 km',
              remainingDurationText: '12 min',
              etaText: '21:25',
            ),
          ),
        );
        await Future<void>.delayed(const Duration(milliseconds: 20));
        final gmapsUi = container.read(navigationControllerProvider);
        expect(gmapsUi.isNavigating, isTrue);
        expect(gmapsUi.activeSource, ActiveNavigationSource.googleMaps);
        expect(gmapsUi.hasRouteGeometry, isFalse);
        expect(gmapsUi.surroundingRoadCount, 14);
        expect(gmapsUi.googleMapsStatus.etaText, '21:25');

        // 4) Simulate Google Maps stopping -> returns cleanly to idle
        repo.emitSnapshot(
          NativeNavigationSnapshot(
            isNavigating: false,
            isTestMode: false,
            activeSource: ActiveNavigationSource.none,
          ),
        );
        await Future<void>.delayed(const Duration(milliseconds: 20));
        expect(container.read(navigationControllerProvider).isNavigating, isFalse);
        expect(
          container.read(navigationControllerProvider).activeSource,
          ActiveNavigationSource.none,
        );

        // 5) Shared destination with exact coordinates clearly distinguishes OSRM route
        await ctrl.consumeAndImportSharedDestination(
          const SharedDestinationPayload(
            status: 'resolved_coordinates',
            latitude: 13.0500,
            longitude: 80.2824,
            placeName: 'Marina Beach',
          ),
        );
        final sharedState = container.read(navigationControllerProvider);
        expect(sharedState.previewRoute, isNotNull);
        expect(
          sharedState.previewRoute!.profileLabel,
          contains('ARIA-Calculated Route'),
        );

        // 6) Ambiguous shared destination must NEVER start navigation automatically
        await ctrl.consumeAndImportSharedDestination(
          const SharedDestinationPayload(
            status: 'ambiguous',
            message: 'Ambiguous Google Maps link',
          ),
        );
        expect(container.read(navigationControllerProvider).isNavigating, isFalse);
        expect(
          container.read(navigationControllerProvider).errorMessage,
          contains('Ambiguous'),
        );

        // 7) Render Google Maps no-route real-roads frame and offline fallback frame cleanly
        final gmapsFrame = OledMiniMapRenderer.buildTestScenarioFrame(
          NavTestScenario.googleMapsRoads,
        );
        expect(gmapsFrame.length, 1024);
        final offlineFrame = OledMiniMapRenderer.render(
          const OledRenderInput(
            center: GeoPoint(0, 0),
            headingDeg: 0,
            metersPerPixel: 3.5,
            activeRoute: [],
            upcomingManeuver: NavManeuverType.left,
            gpsLost: false,
            mapDataUnavailable: true,
          ),
        );
        expect(offlineFrame.length, 1024);
      },
    );

    testWidgets(
      'NavigationScreen renders cleanly at 360x640 + 1.3x text scale across all 4 ARIA themes',
      (tester) async {
        tester.view.physicalSize = const Size(360, 640);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        for (final preset in AriaThemePreset.values) {
          await tester.pumpWidget(
            ProviderScope(
              key: ValueKey(preset),
              overrides: [
                navigationRepositoryProvider.overrideWithValue(
                  FakeNavigationRepository(),
                ),
              ],
              child: MaterialApp(
                theme: AriaTheme.forPreset(preset),
                builder: (context, child) {
                  final mq = MediaQuery.of(context);
                  return MediaQuery(
                    data: mq.copyWith(
                      textScaler: const TextScaler.linear(1.3),
                      disableAnimations: true,
                    ),
                    child: child ?? const SizedBox.shrink(),
                  );
                },
                home: const NavigationScreen(enableNetworkTiles: false),
              ),
            ),
          );
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          expect(find.text('MiniMap Navigation'), findsOneWidget);
        }
      },
    );
  });
}
