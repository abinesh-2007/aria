import 'package:ai_companion/features/navigation_map/domain/navigation_state.dart';
import 'package:ai_companion/features/navigation_map/engine/oled_renderer.dart';
import 'package:ai_companion/features/navigation_map/presentation/widgets/oled_preview.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('P12 OLED MiniMap Golden Tests', () {
    final scenarios = <(NavTestScenario, String)>[
      (NavTestScenario.straightRoad, 'goldens/oled_straight_road.png'),
      (NavTestScenario.rightTurn, 'goldens/oled_right_turn.png'),
      (NavTestScenario.roundabout, 'goldens/oled_roundabout.png'),
      (NavTestScenario.gpsLoss, 'goldens/oled_gps_loss.png'),
      (NavTestScenario.navComplete, 'goldens/oled_nav_complete.png'),
    ];

    for (final (scenario, goldenPath) in scenarios) {
      testWidgets('renders deterministic golden for ${scenario.label}', (
        tester,
      ) async {
        final frame = OledMiniMapRenderer.buildTestScenarioFrame(
          scenario,
          batteryPercent: 84,
          isCharging: scenario == NavTestScenario.rightTurn,
          isBleConnected: scenario != NavTestScenario.gpsLoss,
        );

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              backgroundColor: Colors.black,
              body: Center(
                child: SizedBox(
                  width: 320,
                  child: OledPreview(
                    frameBytes: frame,
                    badgeLabel: scenario.label.toUpperCase(),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await expectLater(
          find.byType(OledPreview),
          matchesGoldenFile(goldenPath),
        );
      });
    }
  });
}
