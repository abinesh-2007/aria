import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ai_companion/core/theme/aria_theme.dart';
import 'package:ai_companion/features/robot/data/companion_repository.dart';
import 'package:ai_companion/features/robot/domain/companion_state.dart';
import 'package:ai_companion/features/robot/domain/sentient_catalog.dart';
import 'package:ai_companion/features/robot/presentation/controllers/companion_controller.dart';
import 'package:ai_companion/features/robot/presentation/screens/sentient_expression_studio_screen.dart';
import 'package:ai_companion/features/robot/presentation/widgets/sentient_circular_preview.dart';

class _FakeV3Repo extends CompanionRepository {
  final List<String> log = [];

  @override
  Stream<CompanionState> watchState() => const Stream.empty();

  @override
  Future<CompanionState> getState() async => CompanionState(
        connectionState: CompanionConnectionState.connected,
        connectedDeviceName: 'ARIA-Orbit',
        mapTransport: const CompanionMapTransportInfo(
          compatibility: 'compatible',
          firmwareProtocolVersion: 3,
          displayWidth: 240,
          displayHeight: 240,
          displayType: 'gc9a01',
          isColor565: true,
          supportsVectorNavV3: true,
          expressionCount: 76,
          themeCount: 10,
          conceptCount: 8,
          sequenceCount: 13,
          firmwareVersion: '3.0.0',
          micPinReserved: true,
          spkPinReserved: true,
        ),
      );

  @override
  Future<bool> requestBluetoothPermissions() async => true;
  @override
  Future<void> openBluetoothSettings() async {}
  @override
  Future<void> openNotificationAccessSettings() async {}
  @override
  Future<void> openAppInfoSettings() async {}
  @override
  Future<bool> startScan() async => true;
  @override
  Future<void> stopScan() async {}
  @override
  Future<void> connect(String address, {String? name}) async {}
  @override
  Future<void> disconnect() async {}
  @override
  Future<void> setAutoReconnect(bool enabled) async {}
  @override
  Future<void> setBatterySyncEnabled(bool enabled) async {}
  @override
  Future<void> setMusicSyncEnabled(bool enabled) async {}
  @override
  Future<bool> setDisplayMode(CompanionDisplayMode mode) async => true;
  @override
  Future<bool> sendExpression(String expression) async {
    log.add('F|$expression');
    return true;
  }
  @override
  Future<bool> sendExpressionWithIntensity(String expression, int intensity) async {
    log.add('E|$expression|$intensity');
    return true;
  }
  @override
  Future<bool> setTheme(String themeId) async {
    log.add('T|$themeId');
    return true;
  }
  @override
  Future<bool> setConcept(String conceptId) async {
    log.add('C|$conceptId');
    return true;
  }
  @override
  Future<bool> playSequence(String sequenceId) async {
    log.add('S|$sequenceId');
    return true;
  }
  @override
  Future<bool> autoConnectIfSaved() async => false;
}

void main() {
  test('SENTIENT catalog matches firmware counts and IDs', () {
    expect(kSentientExpressions.length, 76);
    expect(kSentientExpressions.map((e) => e.id).toSet().length, 76);
    expect(kSentientThemes.length, 10);
    expect(kSentientConcepts.length, 8);
    expect(kSentientSequences.length, 13);
  });

  test('CompanionState parses V3 GC9A01 hardware capabilities', () {
    final parsed = CompanionState.fromMap({
      'connectionState': 'connected',
      'displayMode': 'K',
      'themeId': 'aurora_mint',
      'conceptId': 'celestial_orbit',
      'haloIntensity': 80,
      'brightnessPct': 90,
      'reducedMotion': true,
      'mapTransport': {
        'compatibility': 'compatible',
        'firmwareProtocolVersion': 3,
        'displayWidth': 240,
        'displayHeight': 240,
        'displayType': 'gc9a01',
        'isColor565': true,
        'supportsVectorNavV3': true,
        'expressionCount': 76,
        'themeCount': 10,
        'conceptCount': 8,
        'sequenceCount': 13,
        'firmwareVersion': '3.0.0',
        'micPinReserved': true,
        'spkPinReserved': true,
        'micReady': false,
        'spkReady': false,
      },
    });

    expect(parsed.displayMode, CompanionDisplayMode.clock);
    expect(parsed.themeId, 'aurora_mint');
    expect(parsed.conceptId, 'celestial_orbit');
    expect(parsed.haloIntensity, 80);
    expect(parsed.brightnessPct, 90);
    expect(parsed.reducedMotion, isTrue);
    expect(parsed.mapTransport.isCircularTft, isTrue);
    expect(parsed.mapTransport.expressionCount, 76);
    expect(parsed.mapTransport.micPinReserved, isTrue);
    expect(parsed.mapTransport.micReady, isFalse);
  });

  testWidgets('SentientExpressionStudioScreen renders preview, filters expressions, and sends V3 commands',
      (tester) async {
    final repo = _FakeV3Repo();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [companionRepositoryProvider.overrideWithValue(repo)],
        child: MaterialApp(
          theme: AriaTheme.darkTheme,
          home: const SentientExpressionStudioScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byType(SentientCircularPreview), findsOneWidget);
    expect(find.text('Arctic Cyan'), findsOneWidget);
    expect(find.text('Pure Orbit'), findsOneWidget);

    await tester.tap(find.text('Aurora Mint'));
    await tester.pump();
    expect(repo.log, contains('T|aurora_mint'));

    final searchField = find.byType(TextField);
    await tester.scrollUntilVisible(
      searchField,
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.enterText(searchField, 'heart');
    await tester.pump();
    expect(find.text('Heart Burst'), findsOneWidget);
  });
}
