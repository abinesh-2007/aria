import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ai_companion/app/app.dart';
import 'package:ai_companion/app/theme/theme_provider.dart';
import 'package:ai_companion/core/constants/app_constants.dart';
import 'package:ai_companion/core/services/gemma_engine.dart';
import 'package:ai_companion/features/ai_models/domain/ai_response.dart';
import 'package:ai_companion/features/ai_models/domain/model_metadata.dart';
import 'package:ai_companion/features/ai_chat/presentation/screens/ai_chat_screen.dart';
import 'package:ai_companion/features/ai_models/presentation/screens/model_manager_screen.dart';
import 'package:ai_companion/features/ai_tools/presentation/screens/ai_tools_screen.dart';
import 'package:ai_companion/features/companion/presentation/screens/companion_screen.dart';
import 'package:ai_companion/features/contacts/presentation/screens/contacts_screen.dart';
import 'package:ai_companion/features/home/presentation/screens/home_screen.dart';
import 'package:ai_companion/features/settings/presentation/screens/settings_screen.dart';
import 'package:ai_companion/shared/widgets/app_button.dart';
import 'package:ai_companion/shared/widgets/app_card.dart';

void main() {
  group('Phase 2 UI and Navigation Tests', () {
    testWidgets('Splash screen renders logo and title', (
      WidgetTester tester,
    ) async {
      await tester.pumpWidget(const ProviderScope(child: AICompanionApp()));

      expect(find.text(AppConstants.appName), findsOneWidget);
      expect(find.text(AppConstants.appTagline), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsOneWidget);

      await tester.pump(const Duration(milliseconds: 2500));
      await tester.pumpAndSettle();
    });

    testWidgets(
      'Home Dashboard renders status, quick actions, and recent chats',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(1080, 2400);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        await tester.pumpWidget(
          const ProviderScope(child: MaterialApp(home: HomeScreen())),
        );
        await tester.pumpAndSettle();

        expect(find.text(AppConstants.appName), findsOneWidget);
        expect(find.text('Aria (Companion)'), findsOneWidget);
        expect(find.text('AI Chat'), findsOneWidget);
        expect(find.text('Gemma 4 E2B Mobile'), findsOneWidget);
        expect(find.text('AI Tools'), findsOneWidget);
        expect(find.text('Recent Conversations'), findsOneWidget);
      },
    );

    testWidgets('Companion Mode allows sending messages and displays bubbles', (
      WidgetTester tester,
    ) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(
        const ProviderScope(child: MaterialApp(home: CompanionScreen())),
      );
      await tester.pumpAndSettle();

      expect(find.text('Aria'), findsWidgets);
      expect(find.byIcon(Icons.mic_none_rounded), findsOneWidget);

      // Enter a new message
      await tester.enterText(find.byType(TextField), 'Testing companion wave');
      await tester.tap(find.byIcon(Icons.send_rounded));
      await tester.pump();

      expect(find.text('Testing companion wave'), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 1000));
      await tester.pumpAndSettle();
    });

    testWidgets('AI Chat Screen renders attachment and send controls', (
      WidgetTester tester,
    ) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(
        const ProviderScope(child: MaterialApp(home: AIChatScreen())),
      );
      await tester.pumpAndSettle();

      expect(find.text('AI Assistant'), findsOneWidget);
      expect(find.byIcon(Icons.attach_file_rounded), findsOneWidget);
      expect(find.byIcon(Icons.arrow_upward_rounded), findsOneWidget);
    });

    testWidgets('Contacts Screen filters contacts in real-time', (
      WidgetTester tester,
    ) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(
        const ProviderScope(child: MaterialApp(home: ContactsScreen())),
      );
      await tester.pumpAndSettle();

      expect(find.text('Luna Bot'), findsOneWidget);
      expect(find.text('Sarah Jenkins'), findsOneWidget);

      // Filter by "Luna"
      await tester.enterText(find.byType(TextField), 'Luna');
      await tester.pump();

      expect(find.text('Luna Bot'), findsOneWidget);
      expect(find.text('Sarah Jenkins'), findsNothing);
    });

    testWidgets('AI Tools Screen displays all modular tool cards', (
      WidgetTester tester,
    ) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(
        const ProviderScope(child: MaterialApp(home: AIToolsScreen())),
      );
      await tester.pumpAndSettle();

      expect(find.text('AI Tools Suite'), findsOneWidget);
      expect(find.text('Web Search (SearchMob)'), findsOneWidget);
      expect(find.text('Image Understanding'), findsOneWidget);
      expect(find.text('Scientific Calculator & Logic'), findsOneWidget);
    });

    testWidgets(
      'AI Model Manager demonstrates model selection and storage gauge',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(1080, 2400);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        await tester.pumpWidget(
          const ProviderScope(child: MaterialApp(home: ModelManagerScreen())),
        );
        await tester.pumpAndSettle();

        expect(find.text('AI Model Manager'), findsOneWidget);
        expect(find.text('Gemma 4 E2B Mobile'), findsWidgets);
        expect(find.text('On-Device Storage Allocation'), findsOneWidget);
      },
    );

    testWidgets('Settings Screen enables theme mode switching', (
      WidgetTester tester,
    ) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      late WidgetRef capturedRef;
      await tester.pumpWidget(
        ProviderScope(
          child: Consumer(
            builder: (context, ref, child) {
              capturedRef = ref;
              return const MaterialApp(home: SettingsScreen());
            },
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Settings'), findsOneWidget);
      expect(capturedRef.read(themeModeProvider), ThemeMode.dark);

      // Tap Light Theme segment
      await tester.tap(find.text('Light'));
      await tester.pumpAndSettle();

      expect(capturedRef.read(themeModeProvider), ThemeMode.light);
    });

    testWidgets('Reusable AppButton and AppCard work properly', (
      WidgetTester tester,
    ) async {
      bool tapped = false;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: AppCard(
              title: 'Card Title',
              child: AppButton(
                label: 'Click Me',
                onPressed: () => tapped = true,
              ),
            ),
          ),
        ),
      );

      expect(find.text('Card Title'), findsOneWidget);
      await tester.tap(find.text('Click Me'));
      await tester.pump();
      expect(tapped, isTrue);
    });

    test(
      'Phase 3: AiResponse models success and failure responses properly',
      () {
        final success = AiResponse.fromMap({
          'success': true,
          'text': 'Hello! I am Aria.',
          'latencyMs': 240,
          'tokensGenerated': 8,
        });
        expect(success.isSuccess, isTrue);
        expect(success.text, 'Hello! I am Aria.');
        expect(success.latencyMs, 240);

        final failure = AiResponse.failure('Model not loaded');
        expect(failure.isSuccess, isFalse);
        expect(failure.errorMessage, 'Model not loaded');
      },
    );

    test(
      'Phase 3: ModelMetadata formats byte sizes into human readable strings',
      () {
        const metaGb = ModelMetadata(
          id: 'gemma-4-e2b',
          name: 'Gemma 4 E2B',
          version: '4.0',
          fileName: 'gemma.litertlm',
          downloadUrl: 'https://example.com/model',
          sizeBytes: 2576980377,
          quantization: 'Int4',
          description: 'Test model',
          requiredRamMb: 3600,
        );
        expect(metaGb.formattedSize, '2.4 GB');

        const metaMb = ModelMetadata(
          id: 'small-model',
          name: 'Small Model',
          version: '1.0',
          fileName: 'small.litertlm',
          downloadUrl: 'https://example.com/small',
          sizeBytes: 524288000,
          quantization: 'Int4',
          description: 'Small',
          requiredRamMb: 1000,
        );
        expect(metaMb.formattedSize, '500 MB');
      },
    );

    test(
      'Phase 3: GemmaEngine reports unloaded by default and handles lifecycle',
      () async {
        final engine = GemmaEngine();
        expect(engine.isModelLoaded, isFalse);

        final status = await engine.getStatus();
        expect(status['isLoaded'], isFalse);

        await engine.initializeModel(modelPath: '/mock/path.litertlm');
        expect(engine.isModelLoaded, isTrue);

        final gen = await engine.generate(prompt: 'Hello');
        expect(gen.isSuccess, isTrue);
        expect(gen.text, contains('offline on-device response'));

        await engine.unloadModel();
        expect(engine.isModelLoaded, isFalse);
      },
    );
  });
}
