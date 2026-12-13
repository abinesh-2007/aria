import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ai_companion/core/ai/ai_mode.dart';
import 'package:ai_companion/core/ai/conversation_session.dart';
import 'package:ai_companion/core/ai/mode_chat_state.dart';
import 'package:ai_companion/shared/models/chat_message.dart';

class _TestChatNotifier extends Notifier<ModeChatState> {
  final ModeChatState initial;
  _TestChatNotifier(this.initial);

  @override
  ModeChatState build() => initial;

  void pushToken(String text) {
    final msgs = List<ChatMessage>.of(state.messages);
    msgs[msgs.length - 1] = msgs.last.copyWith(text: text);
    final convs = List.of(state.conversations);
    convs[0] = convs[0].copyWith(messages: msgs);
    state = state.copyWith(conversations: convs);
  }
}

void main() {
  group('P1.2 streaming optimization regressions', () {
    test('ModeChatState metadata selector is invariant across token ticks', () {
      final t0 = DateTime(2026, 1, 1, 12, 0);
      final userMsg = ChatMessage(
        id: 'u1',
        text: 'Hello',
        sender: ChatSender.user,
        timestamp: t0,
      );
      final aiMsg = ChatMessage(
        id: 'a1',
        text: 'Hi',
        sender: ChatSender.companion,
        timestamp: t0,
      );

      final s1 = ModeChatState(
        mode: AiMode.companion,
        activeConversationId: 'c1',
        conversations: [
          ConversationSession(
            id: 'c1',
            mode: AiMode.companion,
            title: 'Chat 1',
            messages: [userMsg, aiMsg],
            createdAt: t0,
            updatedAt: t0,
          ),
        ],
        isGenerating: true,
      );

      // Simulate an incremental token tick updating only the last message text.
      final updatedMessages = List<ChatMessage>.of(s1.messages);
      updatedMessages[1] = aiMsg.copyWith(text: 'Hi there!');
      final updatedConversations = List.of(s1.conversations);
      updatedConversations[0] = s1.conversations[0].copyWith(
        messages: updatedMessages,
        updatedAt: t0.add(const Duration(milliseconds: 48)),
      );
      final s2 = s1.copyWith(conversations: updatedConversations);

      ({String activeId, bool isGenerating}) selectMeta(ModeChatState s) => (
        activeId: s.activeConversationId,
        isGenerating: s.isGenerating,
      );

      expect(selectMeta(s1), equals(selectMeta(s2)));
      expect(s2.messages.map((m) => m.id).toList(), equals(['u1', 'a1']));
      expect(s2.messages.last.text, equals('Hi there!'));
    });

    testWidgets(
      'scoped select + isolated Consumer avoids outer rebuilds and respects manual scroll',
      (tester) async {
        final t0 = DateTime(2026, 1, 1, 12, 0);
        final initialMessages = <ChatMessage>[
          for (var i = 0; i < 20; i++)
            ChatMessage(
              id: 'm$i',
              text: 'Message line $i\nDetail line $i',
              sender: i.isEven ? ChatSender.user : ChatSender.assistant,
              timestamp: t0,
            ),
          ChatMessage(
            id: 'streaming',
            text: 'Token 1',
            sender: ChatSender.assistant,
            timestamp: t0,
          ),
        ];

        final initialState = ModeChatState(
          mode: AiMode.aiChat,
          activeConversationId: 'c1',
          conversations: [
            ConversationSession(
              id: 'c1',
              mode: AiMode.aiChat,
              title: 'Test',
              messages: initialMessages,
              createdAt: t0,
              updatedAt: t0,
            ),
          ],
          isGenerating: true,
        );

        final stateProvider = NotifierProvider<_TestChatNotifier, ModeChatState>(
          () => _TestChatNotifier(initialState),
        );

        final scrollController = ScrollController();
        addTearDown(scrollController.dispose);

        var outerBuilds = 0;
        var innerBuilds = 0;

        bool isNearBottom() {
          if (!scrollController.hasClients) return true;
          final maxScroll = scrollController.position.maxScrollExtent;
          return (maxScroll - scrollController.offset) <= 120.0;
        }

        void scrollToBottom({bool immediate = false, bool force = false}) {
          if (!scrollController.hasClients) return;
          if (!force && !isNearBottom()) return;
          final target = scrollController.position.maxScrollExtent;
          if (immediate) {
            scrollController.jumpTo(target);
          }
        }

        await tester.pumpWidget(
          ProviderScope(
            child: MaterialApp(
              home: Scaffold(
                body: Consumer(
                  builder: (context, ref, _) {
                    outerBuilds++;
                    final meta = ref.watch(
                      stateProvider.select(
                        (s) => (
                          activeId: s.activeConversationId,
                          isGenerating: s.isGenerating,
                        ),
                      ),
                    );
                    return Column(
                      children: [
                        Text('active:${meta.activeId}:${meta.isGenerating}'),
                        Expanded(
                          child: Consumer(
                            builder: (context, listRef, _) {
                              innerBuilds++;
                              listRef.listen<String>(
                                stateProvider.select(
                                  (s) => s.messages.isEmpty
                                      ? ''
                                      : s.messages.last.text,
                                ),
                                (prev, next) {
                                  if (prev != next && next.isNotEmpty) {
                                    WidgetsBinding.instance
                                        .addPostFrameCallback((_) {
                                          scrollToBottom(immediate: true);
                                        });
                                  }
                                },
                              );
                              final messages = listRef.watch(
                                stateProvider.select((s) => s.messages),
                              );
                              return ListView.builder(
                                controller: scrollController,
                                itemCount: messages.length,
                                itemBuilder: (context, index) {
                                  final msg = messages[index];
                                  return ListTile(
                                    key: ValueKey(msg.id),
                                    title: Text(msg.text),
                                  );
                                },
                              );
                            },
                          ),
                        ),
                      ],
                    );
                  },
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(outerBuilds, 1);
        expect(innerBuilds, 1);

        // Move near the bottom so auto-scroll is active.
        scrollController.jumpTo(scrollController.position.maxScrollExtent);
        await tester.pump();

        final container = ProviderScope.containerOf(
          tester.element(find.byType(Scaffold)),
        );

        // First token tick: outer widget must NOT rebuild; inner updates text.
        container
            .read(stateProvider.notifier)
            .pushToken('Token 1 Token 2\nLine 2\nLine 3');
        await tester.pump();

        expect(outerBuilds, 1);
        expect(innerBuilds, 2);
        expect(find.text('Token 1 Token 2\nLine 2\nLine 3'), findsOneWidget);
        expect(
          scrollController.offset,
          closeTo(scrollController.position.maxScrollExtent, 1.0),
        );

        // User scrolls upward away from the bottom (> 120 px).
        scrollController.jumpTo(0.0);
        await tester.pump();
        expect(scrollController.offset, 0.0);

        // Subsequent token tick must NOT force-scroll back to bottom.
        container
            .read(stateProvider.notifier)
            .pushToken('Token 1 Token 2\nLine 2\nLine 3\nLine 4\nLine 5');
        await tester.pump();

        expect(outerBuilds, 1);
        expect(innerBuilds, 3);
        expect(scrollController.offset, 0.0);
      },
    );
  });
}
