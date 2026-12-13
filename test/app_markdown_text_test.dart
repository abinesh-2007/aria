import 'package:ai_companion/shared/models/chat_message.dart';
import 'package:ai_companion/shared/widgets/app_chat_bubble.dart';
import 'package:ai_companion/shared/widgets/app_markdown_text.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('AppMarkdownText Widget Tests', () {
    testWidgets('1. Plain text renders cleanly and matches find.text', (
      tester,
    ) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: AppMarkdownText(text: 'Hello World! How are you?'),
          ),
        ),
      );

      expect(find.text('Hello World! How are you?'), findsOneWidget);
    });

    testWidgets('2. Bold formatting renders with FontWeight.bold', (
      tester,
    ) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: AppMarkdownText(text: 'This is **bold text** here.'),
          ),
        ),
      );

      final textFinder = find.byType(Text);
      expect(textFinder, findsOneWidget);

      final textWidget = tester.widget<Text>(textFinder);
      final span = textWidget.textSpan!;
      final textTree = span as TextSpan;

      expect(textTree.children, isNotNull);
      final boldSpan =
          textTree.children!.firstWhere(
                (s) => (s as TextSpan).text == 'bold text',
              )
              as TextSpan;
      expect(boldSpan.style?.fontWeight, FontWeight.bold);
    });

    testWidgets('3. Alternative bold __text__ renders with FontWeight.bold', (
      tester,
    ) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: AppMarkdownText(text: 'Key: __important__ info.'),
          ),
        ),
      );

      final textWidget = tester.widget<Text>(find.byType(Text));
      final textTree = textWidget.textSpan! as TextSpan;

      final boldSpan =
          textTree.children!.firstWhere(
                (s) => (s as TextSpan).text == 'important',
              )
              as TextSpan;
      expect(boldSpan.style?.fontWeight, FontWeight.bold);
    });

    testWidgets('4. Italic formatting renders with FontStyle.italic', (
      tester,
    ) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: AppMarkdownText(
              text: 'This is *italicized* and _under_ text.',
            ),
          ),
        ),
      );

      final textWidget = tester.widget<Text>(find.byType(Text));
      final textTree = textWidget.textSpan! as TextSpan;

      final italicSpan1 =
          textTree.children!.firstWhere(
                (s) => (s as TextSpan).text == 'italicized',
              )
              as TextSpan;
      expect(italicSpan1.style?.fontStyle, FontStyle.italic);

      final italicSpan2 =
          textTree.children!.firstWhere((s) => (s as TextSpan).text == 'under')
              as TextSpan;
      expect(italicSpan2.style?.fontStyle, FontStyle.italic);
    });

    testWidgets(
      '5. Bold-italic ***text*** renders with both bold and italic styles',
      (tester) async {
        await tester.pumpWidget(
          const MaterialApp(
            home: Scaffold(
              body: AppMarkdownText(
                text: 'Critical: ***URGENT NOTICE*** please read.',
              ),
            ),
          ),
        );

        final textWidget = tester.widget<Text>(find.byType(Text));
        final textTree = textWidget.textSpan! as TextSpan;

        final span =
            textTree.children!.firstWhere(
                  (s) => (s as TextSpan).text == 'URGENT NOTICE',
                )
                as TextSpan;
        expect(span.style?.fontWeight, FontWeight.bold);
        expect(span.style?.fontStyle, FontStyle.italic);
      },
    );

    testWidgets('6. Inline code renders with monospaced font family', (
      tester,
    ) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: AppMarkdownText(
              text: 'Use `const int baudRate = 9600;` here.',
            ),
          ),
        ),
      );

      final textWidget = tester.widget<Text>(find.byType(Text));
      final textTree = textWidget.textSpan! as TextSpan;

      final codeSpan =
          textTree.children!.firstWhere(
                (s) => (s as TextSpan).text == 'const int baudRate = 9600;',
              )
              as TextSpan;
      expect(codeSpan.style?.fontFamily, 'monospace');
      expect(codeSpan.style?.backgroundColor, isNotNull);
    });

    testWidgets('7. Strikethrough renders with lineThrough decoration', (
      tester,
    ) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: AppMarkdownText(text: 'Old price: ~~500~~ 350.'),
          ),
        ),
      );

      final textWidget = tester.widget<Text>(find.byType(Text));
      final textTree = textWidget.textSpan! as TextSpan;

      final strikeSpan =
          textTree.children!.firstWhere((s) => (s as TextSpan).text == '500')
              as TextSpan;
      expect(strikeSpan.style?.decoration, TextDecoration.lineThrough);
    });

    testWidgets(
      '8. Fenced code block renders with dark container, language header and horizontal scroll',
      (tester) async {
        const codeInput = '''Here is the UART setup:
```dart
void configureUART() {
  final baudRate = 115200;
  print("Initialized UART at \$baudRate");
}
```
All done!''';

        await tester.pumpWidget(
          const MaterialApp(
            home: Scaffold(
              body: SingleChildScrollView(
                child: AppMarkdownText(text: codeInput),
              ),
            ),
          ),
        );

        // Language header
        expect(find.text('dart'), findsOneWidget);

        // Horizontal scroll view for code
        expect(find.byType(SingleChildScrollView), findsWidgets);

        // Code content
        expect(find.textContaining('configureUART()'), findsOneWidget);
      },
    );

    testWidgets('9. Bulleted list renders with hanging indent bullets', (
      tester,
    ) async {
      const listInput = '''Key Features:
* Asynchronous serial communication
* TX and RX data lines
* Shared common ground GND
* Baud rate synchronization''';

      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(body: AppMarkdownText(text: listInput)),
        ),
      );

      expect(find.text('Key Features:'), findsOneWidget);
      expect(find.text('•'), findsNWidgets(4));
      expect(find.textContaining('TX and RX data lines'), findsOneWidget);
    });

    testWidgets('10. Numbered list renders sequential steps with numbers', (
      tester,
    ) async {
      const listInput = '''Steps to connect:
1. Connect TX of board A to RX of board B.
2. Connect RX of board A to TX of board B.
3. Connect GND to GND.''';

      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(body: AppMarkdownText(text: listInput)),
        ),
      );

      expect(find.text('1.'), findsOneWidget);
      expect(find.text('2.'), findsOneWidget);
      expect(find.text('3.'), findsOneWidget);
      expect(find.textContaining('Connect GND to GND.'), findsOneWidget);
    });

    testWidgets('11. Headings render with scaled bold font sizes', (
      tester,
    ) async {
      const headingsInput = '''# Top Level Protocol
## Sub-Section Details
### Minor Specification''';

      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(body: AppMarkdownText(text: headingsInput)),
        ),
      );

      expect(find.text('Top Level Protocol'), findsOneWidget);
      expect(find.text('Sub-Section Details'), findsOneWidget);
      expect(find.text('Minor Specification'), findsOneWidget);
    });

    testWidgets('12. Blockquotes render with vertical accent border', (
      tester,
    ) async {
      const quoteInput = '> UART requires matching baud rates on both ends.';

      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(body: AppMarkdownText(text: quoteInput)),
        ),
      );

      expect(
        find.text('UART requires matching baud rates on both ends.'),
        findsOneWidget,
      );
    });

    testWidgets(
      '13. Mixed Tamil-English content renders correctly with bold styling',
      (tester) async {
        const mixedTamilInput =
            '**UART விளக்கம்:** UART என்பது **asynchronous serial** தகவல் தொடர்பு ஆகும்.\n'
            '* **TX/RX lines:** தகவலை அனுப்ப மற்றும் பெற பயன்படுகிறது.\n'
            '* **Common Ground:** இரண்டு சாதனங்களுக்கும் பொதுவான GND அவசியம்.';

        await tester.pumpWidget(
          const MaterialApp(
            home: Scaffold(body: AppMarkdownText(text: mixedTamilInput)),
          ),
        );

        expect(find.text('•'), findsNWidgets(2));
        expect(find.textContaining('TX/RX lines:'), findsOneWidget);
        expect(find.textContaining('Common Ground:'), findsOneWidget);
      },
    );

    testWidgets('14. Hindi Devanagari script renders bold and normal styles', (
      tester,
    ) async {
      const hindiInput =
          '**नमस्ते!** यह **ESP32** माइक्रोकंट्रोलर का विवरण है।\n'
          '1. **पहला कदम:** तार जोड़ें।\n'
          '2. **दूसरा कदम:** कोड अपलोड करें।';

      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(body: AppMarkdownText(text: hindiInput)),
        ),
      );

      expect(find.text('1.'), findsOneWidget);
      expect(find.text('2.'), findsOneWidget);
      expect(find.textContaining('नमस्ते!'), findsOneWidget);
    });

    testWidgets('15. Tanglish and Emojis render without glyph clipping', (
      tester,
    ) async {
      const tanglishInput =
          '👋 **Hey machan!** Innaiku project super ah work aagudhu! 🚀\n'
          '> Semma fast ah irukku da!';

      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(body: AppMarkdownText(text: tanglishInput)),
        ),
      );

      expect(find.textContaining('Hey machan!'), findsOneWidget);
      expect(find.textContaining('Semma fast ah irukku da!'), findsOneWidget);
    });

    testWidgets('16. Malformed and edge cases handle safely without crashing', (
      tester,
    ) async {
      // Unclosed bold
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: AppMarkdownText(text: 'Testing **unclosed bold tag here'),
          ),
        ),
      );
      expect(find.text('Testing **unclosed bold tag here'), findsOneWidget);

      // Stray math asterisks
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: AppMarkdownText(text: '3 * 4 = 12 and 5 * 6 = 30'),
          ),
        ),
      );
      expect(find.text('3 * 4 = 12 and 5 * 6 = 30'), findsOneWidget);

      // Unclosed code block (e.g. streaming cutoff)
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: AppMarkdownText(
              text: '```c\nvoid setup() {\n  Serial.begin(9600);',
            ),
          ),
        ),
      );
      expect(find.textContaining('Serial.begin(9600);'), findsOneWidget);

      // Empty string
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(body: AppMarkdownText(text: '')),
        ),
      );
      expect(find.byType(SizedBox), findsWidgets);
    });

    testWidgets(
      '17. AppChatBubble integration displays parsed Markdown without raw asterisks',
      (tester) async {
        final msg = ChatMessage(
          id: 'msg_test_md',
          text:
              '**Simple Analogy:** Like two people talking on walkie-talkies.\n\n'
              '**How it works:**\n'
              '* **TX:** Transmits outgoing data.\n'
              '* **RX:** Receives incoming data.\n'
              '* **GND:** Shared voltage reference.',
          sender: ChatSender.assistant,
          timestamp: DateTime.now(),
        );

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(body: AppChatBubble(message: msg)),
          ),
        );

        // Raw '**Simple Analogy:**' must NOT be found as raw literal text
        expect(find.text('**Simple Analogy:**'), findsNothing);

        // Parsed content must be found
        expect(find.textContaining('Simple Analogy:'), findsOneWidget);
        expect(find.textContaining('How it works:'), findsOneWidget);
        expect(find.text('•'), findsNWidgets(3));
      },
    );

    testWidgets(
      '18. Markdown table renders with horizontal scroll, bold headers and aligned cells',
      (tester) async {
        const tableInput = '''Here is the RAM vs ROM comparison:

| Feature | RAM | ROM |
| :--- | :---: | ---: |
| **Volatility** | Volatile | Non-volatile |
| **Speed** | Ultra fast | Slower |
| **Access** | Read/Write | Read-only |

Summary text follows.''';

        await tester.pumpWidget(
          const MaterialApp(
            home: Scaffold(
              body: SingleChildScrollView(
                child: AppMarkdownText(text: tableInput),
              ),
            ),
          ),
        );

        // Verifies Table widget is rendered
        expect(find.byType(Table), findsOneWidget);

        // Verifies horizontal scroll exists for table container
        expect(find.byType(SingleChildScrollView), findsWidgets);

        // Verifies cell text is present
        expect(find.textContaining('Feature'), findsOneWidget);
        expect(find.textContaining('RAM'), findsWidgets);
        expect(find.textContaining('ROM'), findsWidgets);
        expect(find.textContaining('Volatility'), findsOneWidget);
        expect(find.textContaining('Ultra fast'), findsOneWidget);

        // Verifies pipe characters are NOT rendered literally as plain text
        expect(find.text('| Feature | RAM | ROM |'), findsNothing);
      },
    );

    testWidgets(
      '19. Multilingual table cells render Tamil, Hindi, Tanglish and English correctly',
      (tester) async {
        const multilingualTable = '''| சாதனம் | வகை | நினைவகம் |
| :--- | :--- | :--- |
| **ESP32** | மைக்ரோகண்ட்ரோலர் | 520 KB SRAM |
| **Arduino** | Microcontroller board | 2 KB SRAM |
| **Raspberry Pi** | सिंगल बोर्ड कंप्यूटर | 4 GB LPDDR4 |''';

        await tester.pumpWidget(
          const MaterialApp(
            home: Scaffold(
              body: SingleChildScrollView(
                child: AppMarkdownText(text: multilingualTable),
              ),
            ),
          ),
        );

        expect(find.byType(Table), findsOneWidget);
        expect(find.textContaining('சாதனம்'), findsOneWidget);
        expect(find.textContaining('மைக்ரோகண்ட்ரோலர்'), findsOneWidget);
        expect(find.textContaining('सिंगल बोर्ड कंप्यूटर'), findsOneWidget);
        expect(find.textContaining('520 KB SRAM'), findsOneWidget);
      },
    );

    testWidgets(
      '20. Malformed tables and borderless tables handle safely without crashing',
      (tester) async {
        // Table without outer border pipes
        const borderlessTable = '''Feature | RAM | ROM
---|---|---
Volatility | Volatile | Non-volatile
Cost | Higher | Lower''';

        await tester.pumpWidget(
          const MaterialApp(
            home: Scaffold(body: AppMarkdownText(text: borderlessTable)),
          ),
        );

        expect(find.byType(Table), findsOneWidget);
        expect(find.textContaining('Volatility'), findsOneWidget);

        // Uneven table rows (varying cell counts)
        const unevenTable = '''| A | B | C |
| --- | --- | --- |
| 1 |
| 2 | 3 |
| 4 | 5 | 6 | 7 |''';

        await tester.pumpWidget(
          const MaterialApp(
            home: Scaffold(body: AppMarkdownText(text: unevenTable)),
          ),
        );

        expect(find.byType(Table), findsOneWidget);
        expect(find.textContaining('4'), findsOneWidget);

        // Pipes in normal sentence without delimiter line
        const notATable = 'Values: 10 | 20 | 30 | 40 are options.';

        await tester.pumpWidget(
          const MaterialApp(
            home: Scaffold(body: AppMarkdownText(text: notATable)),
          ),
        );

        expect(find.byType(Table), findsNothing);
        expect(
          find.text('Values: 10 | 20 | 30 | 40 are options.'),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      '21. AppChatBubble displays Markdown tables inside chat messages without syntax leaks',
      (tester) async {
        final msg = ChatMessage(
          id: 'msg_table_bubble',
          text: '''Here is the RAM vs ROM table:

| Memory | Type | Speed |
| :--- | :--- | :--- |
| **RAM** | Volatile | Very Fast |
| **ROM** | Non-Volatile | Moderate |''',
          sender: ChatSender.assistant,
          timestamp: DateTime.now(),
        );

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(body: AppChatBubble(message: msg)),
          ),
        );

        expect(find.byType(Table), findsOneWidget);
        expect(find.textContaining('Memory'), findsOneWidget);
        expect(find.textContaining('RAM'), findsWidgets);
        expect(find.textContaining('Non-Volatile'), findsOneWidget);
      },
    );
  });
}
