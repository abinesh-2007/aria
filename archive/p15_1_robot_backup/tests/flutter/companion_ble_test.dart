import 'dart:async';

import 'package:ai_companion/features/navigation_map/domain/nav_models.dart';
import 'package:ai_companion/features/navigation_map/data/navigation_repository.dart';
import 'package:ai_companion/features/navigation_map/presentation/controllers/navigation_controller.dart';
import 'package:ai_companion/features/robot/data/companion_repository.dart';
import 'package:ai_companion/features/robot/domain/companion_state.dart';
import 'package:ai_companion/features/robot/presentation/controllers/companion_controller.dart';
import 'package:ai_companion/features/robot/presentation/screens/bluetooth_companion_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class _TestNavRepository implements NavigationRepository {
  final StreamController<NativeNavigationSnapshot> _stream =
      StreamController<NativeNavigationSnapshot>.broadcast();
  NavigationSourcePreference selectedSource =
      NavigationSourcePreference.autoGoogleMaps;
  bool autoDetect = true;

  @override
  Stream<NativeNavigationSnapshot> watchNavigationStream() => _stream.stream;

  @override
  Future<LocationPermissionStatus> getPermissionAndGpsStatus() async =>
      const LocationPermissionStatus(
        hasFineLocation: true,
        hasCoarseLocation: true,
        gpsEnabled: true,
      );

  @override
  Future<LocationPermissionStatus> requestLocationPermission() async =>
      getPermissionAndGpsStatus();

  @override
  Future<void> openLocationSettings() async {}

  @override
  Future<NativeLocationFix?> getCurrentLocation() async => null;

  @override
  Future<NativeNavigationSnapshot> getNavigationState() async =>
      NativeNavigationSnapshot(
        isNavigating: true,
        isTestMode: false,
        activeSource: ActiveNavigationSource.googleMaps,
        surroundingRoadCount: 9,
        upcomingManeuverType: 'right',
        upcomingInstruction: 'Turn right onto Anna Salai',
        upcomingRoadName: 'Anna Salai',
        speedKmh: 36,
        gpsQuality: 'good',
        hasRouteGeometry: false,
        googleMaps: const GoogleMapsCompanionStatus(
          isActive: true,
          maneuverType: 'right',
          instruction: 'Turn right onto Anna Salai',
          roadName: 'Anna Salai',
          remainingDurationText: '12 min',
          remainingDistanceText: '4.5 km',
        ),
      );

  @override
  Future<void> startNavigation({
    required NavRoute route,
    required List<RoadSegment> roads,
    required List<BuildingFootprint> buildings,
    required NavigationProviderSettings settings,
  }) async {}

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
    selectedSource = source;
    autoDetect = autoDetectGoogleMaps;
  }

  @override
  Future<void> syncNavigationConfig({
    required String overpassBaseUrl,
    required bool strictOnDeviceOnly,
  }) async {}

  @override
  Future<bool> armGoogleMapsCompanion() async => true;

  @override
  Future<SharedDestinationPayload?> consumePendingSharedDestination() async =>
      null;

  @override
  Future<SharedDestinationPayload?> resolveSharedDestination({
    String? text,
    String? subject,
    String? uri,
  }) async => null;

  @override
  Future<void> stopNavigation() async {}

  @override
  Future<void> sendTestFrame(frameBytes, {bool corrupted = false}) async {}

  @override
  Future<void> stopTestFrame() async {}

  void dispose() {
    _stream.close();
  }
}

class FakeCompanionRepository extends CompanionRepository {
  final StreamController<CompanionState> _controller =
      StreamController<CompanionState>.broadcast();

  CompanionState current = const CompanionState(
    bluetoothSupported: true,
    bluetoothEnabled: true,
    hasBluetoothPermissions: true,
    hasNotificationAccess: true,
    battery: CompanionBatteryInfo(
      percentage: 82,
      isCharging: false,
      isFull: false,
      timestampMs: 1000,
    ),
  );

  bool scanStarted = false;
  String? lastConnectedAddress;
  bool disconnectedCalled = false;

  void emit(CompanionState next) {
    current = next;
    _controller.add(next);
  }

  @override
  Stream<CompanionState> watchState() => _controller.stream;

  @override
  Future<CompanionState> getState() async => current;

  @override
  Future<bool> requestBluetoothPermissions() async => true;

  @override
  Future<void> openBluetoothSettings() async {}

  @override
  Future<void> openNotificationAccessSettings() async {}

  @override
  Future<void> openAppInfoSettings() async {}

  @override
  Future<bool> startScan() async {
    scanStarted = true;
    emit(current.copyWith(connectionState: CompanionConnectionState.scanning));
    return true;
  }

  @override
  Future<void> stopScan() async {
    scanStarted = false;
    emit(current.copyWith(connectionState: CompanionConnectionState.disconnected));
  }

  @override
  Future<void> connect(String address, {String? name}) async {
    lastConnectedAddress = address;
    emit(
      current.copyWith(
        connectionState: CompanionConnectionState.connected,
        connectedDeviceAddress: address,
        connectedDeviceName: name ?? 'ARIA-Orbit',
        lastDeviceAddress: address,
        lastDeviceName: name ?? 'ARIA-Orbit',
      ),
    );
  }

  @override
  Future<void> disconnect() async {
    disconnectedCalled = true;
    emit(
      CompanionState(
        bluetoothSupported: current.bluetoothSupported,
        bluetoothEnabled: current.bluetoothEnabled,
        hasBluetoothPermissions: current.hasBluetoothPermissions,
        hasNotificationAccess: current.hasNotificationAccess,
        lastDeviceAddress: current.lastDeviceAddress,
        lastDeviceName: current.lastDeviceName,
        autoReconnect: current.autoReconnect,
        batterySyncEnabled: current.batterySyncEnabled,
        musicSyncEnabled: current.musicSyncEnabled,
        displayMode: current.displayMode,
        battery: current.battery,
        media: current.media,
      ),
    );
  }

  @override
  Future<void> setAutoReconnect(bool enabled) async {
    emit(current.copyWith(autoReconnect: enabled));
  }

  @override
  Future<void> setBatterySyncEnabled(bool enabled) async {
    emit(current.copyWith(batterySyncEnabled: enabled));
  }

  @override
  Future<void> setMusicSyncEnabled(bool enabled) async {
    emit(current.copyWith(musicSyncEnabled: enabled));
  }

  @override
  Future<bool> setDisplayMode(CompanionDisplayMode mode) async {
    emit(current.copyWith(displayMode: mode));
    return true;
  }

  @override
  Future<bool> sendExpression(String expression) async => true;

  @override
  Future<bool> autoConnectIfSaved() async => true;

  void dispose() {
    _controller.close();
  }
}

void main() {
  group('Companion domain models', () {
    test('parses CompanionState and CompanionDevice from native map', () {
      final state = CompanionState.fromMap({
        'connectionState': 'connected',
        'bluetoothSupported': true,
        'bluetoothEnabled': true,
        'hasBluetoothPermissions': true,
        'hasNotificationAccess': true,
        'connectedDeviceAddress': 'AA:BB:CC:DD:EE:FF',
        'connectedDeviceName': 'ARIA-Orbit',
        'autoReconnect': true,
        'batterySyncEnabled': true,
        'musicSyncEnabled': true,
        'displayMode': 'M',
        'lastSyncTimestampMs': 1700000000000,
        'discoveredDevices': [
          {
            'address': 'AA:BB:CC:DD:EE:FF',
            'name': 'ARIA-Orbit',
            'rssi': -54,
            'isCompatible': true,
          },
        ],
        'battery': {
          'percentage': 82,
          'isCharging': true,
          'isFull': false,
          'timestampMs': 1700000000000,
        },
        'media': {
          'status': 'playing',
          'title': 'Munbe Vaa',
          'artist': 'A.R. Rahman',
          'positionMs': 84000,
          'durationMs': 240000,
          'packageName': 'com.spotify.music',
        },
      });

      expect(state.connectionState, CompanionConnectionState.connected);
      expect(state.isConnected, isTrue);
      expect(state.displayMode, CompanionDisplayMode.musicDashboard);
      expect(state.discoveredDevices.length, 1);
      expect(state.discoveredDevices.first.name, 'ARIA-Orbit');
      expect(state.battery?.percentage, 82);
      expect(state.battery?.isCharging, isTrue);
      expect(state.media.isPlaying, isTrue);
      expect(state.media.title, 'Munbe Vaa');
      expect(state.media.artist, 'A.R. Rahman');
    });

    test('parses reconnecting and error states', () {
      expect(
        CompanionConnectionState.fromWire('reconnecting'),
        CompanionConnectionState.reconnecting,
      );
      expect(
        CompanionConnectionState.fromWire('error'),
        CompanionConnectionState.error,
      );
    });
  });

  group('CompanionController', () {
    test('handles scan, connect, toggle, and disconnect lifecycle', () async {
      final repo = FakeCompanionRepository();
      addTearDown(repo.dispose);

      final container = ProviderContainer(
        overrides: [
          companionRepositoryProvider.overrideWithValue(repo),
        ],
      );
      addTearDown(container.dispose);

      final controller = container.read(companionControllerProvider.notifier);
      await controller.refreshState();

      expect(container.read(companionControllerProvider).battery?.percentage, 82);

      await controller.startScan();
      expect(repo.scanStarted, isTrue);
      expect(
        container.read(companionControllerProvider).connectionState,
        CompanionConnectionState.scanning,
      );

      await controller.connect('11:22:33:44:55:66', name: 'ARIA-Orbit');
      expect(repo.lastConnectedAddress, '11:22:33:44:55:66');
      expect(container.read(companionControllerProvider).isConnected, isTrue);

      await controller.setDisplayMode(CompanionDisplayMode.musicCompanion);
      expect(
        container.read(companionControllerProvider).displayMode,
        CompanionDisplayMode.musicCompanion,
      );

      await controller.disconnect();
      expect(repo.disconnectedCalled, isTrue);
      expect(container.read(companionControllerProvider).isConnected, isFalse);
    });
  });

  group('BluetoothCompanionScreen', () {
    testWidgets('renders battery, media, scan button, and toggles', (
      tester,
    ) async {
      final repo = FakeCompanionRepository();
      final navRepo = _TestNavRepository();
      addTearDown(navRepo.dispose);
      repo.current = const CompanionState(
        connectionState: CompanionConnectionState.connected,
        bluetoothSupported: true,
        bluetoothEnabled: true,
        hasBluetoothPermissions: true,
        hasNotificationAccess: true,
        connectedDeviceAddress: 'AA:BB:CC:DD:EE:FF',
        connectedDeviceName: 'ARIA-Orbit',
        battery: CompanionBatteryInfo(
          percentage: 82,
          isCharging: true,
          isFull: false,
          timestampMs: 1700000000000,
        ),
        media: CompanionMediaInfo(
          status: 'playing',
          title: 'Munbe Vaa',
          artist: 'A.R. Rahman',
          positionMs: 84000,
          durationMs: 240000,
        ),
      );
      addTearDown(repo.dispose);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            companionRepositoryProvider.overrideWithValue(repo),
            navigationRepositoryProvider.overrideWithValue(navRepo),
          ],
          child: const MaterialApp(
            home: BluetoothCompanionScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Bluetooth Companion'), findsOneWidget);
      expect(find.text('ARIA-Orbit'), findsOneWidget);
      expect(find.text('Connected'), findsOneWidget);
      expect(find.text('Phone Battery: 82%'), findsOneWidget);
      expect(find.text('Charging'), findsOneWidget);
      expect(find.text('Munbe Vaa'), findsOneWidget);
      expect(find.text('A.R. Rahman'), findsOneWidget);
      expect(find.text('Automatic Reconnection'), findsOneWidget);
      expect(find.text('Battery Synchronization'), findsOneWidget);
      expect(find.text('Music Synchronization'), findsOneWidget);
      expect(find.text('Automatic Google Maps Companion'), findsOneWidget);
      expect(find.text('ARIA Navigation'), findsOneWidget);
      expect(find.text('Navigation Disabled'), findsOneWidget);
      expect(find.text('Turn right onto Anna Salai'), findsOneWidget);
      expect(find.text('GMAPS LIVE'), findsOneWidget);
    });
  });
}
