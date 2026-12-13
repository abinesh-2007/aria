from pathlib import Path
p=Path('test/aria_d3_search_integration_test.dart');s=p.read_text(encoding='utf8').replace("contains('[2] Title: Distinct Article')", "contains('[3] Title: Distinct Article')");p.write_text(s,encoding='utf8')
p=Path('lib/core/ai/mode_chat_state.dart');s=p.read_text(encoding='utf8').replace('if (turnSearchFailed) {', 'if (turnSearchFailed || searchEvidencePrompt != null) {').replace('// Search failed on this turn: do not prime native session.\n              // Invalidate session so search failure instructions never contaminate future turns.', '// Search evidence and failure instructions are scoped to this turn.\n              // Do not retain either in the next native-session context.');p.write_text(s,encoding='utf8')
p=Path('test/aria_p0_native_session_and_search_loop_test.dart');s=p.read_text(encoding='utf8');s=s.replace('  int callCount = 0;', '  int callCount = 0;\n  Completer<SearchMobResult>? pendingResponse;\n  SearchCancellation? lastCancellation;');s=s.replace('    callCount++;','    callCount++;\n    lastCancellation = cancellation;\n    if (pendingResponse != null) return pendingResponse!.future;');pos=s.index("  group(",s.index('void main()'))
s=s[:pos]+'''  test('late cancelled search cannot enter a new generation', () async {
    final runtime = _P0RecordingAiRuntime();
    final search = _P0FakeSearchMobClient()..pendingResponse = Completer<SearchMobResult>();
    final container = ProviderContainer(overrides: [
      aiRuntimeServiceProvider.overrideWithValue(runtime),
      searchMobClientProvider.overrideWithValue(search),
    ]);
    addTearDown(container.dispose);
    final notifier = container.read(companionChatProvider.notifier);
    final oldTurn = notifier.sendMessage('Current weather in Chennai?');
    await Future<void>.delayed(const Duration(milliseconds: 60));
    expect(search.callCount, 1);
    notifier.cancelGeneration();
    expect(search.lastCancellation!.isCancelled, isTrue);
    expect(container.read(companionChatProvider).searchState, SearchExecutionState.searchCancelled);
    await notifier.sendMessage('Hello buddy');
    await Future<void>.delayed(const Duration(milliseconds: 60));
    search.pendingResponse!.complete(SearchMobResult.success(const [
      SearchResult(index: 1, title: 'STALE', url: 'https://example.com', snippet: 'STALE WEATHER'),
    ]));
    await oldTurn;
    expect(runtime.recordedPrompts.length, 1);
    expect(runtime.recordedPrompts.single, isNot(contains('STALE WEATHER')));
    expect(container.read(companionChatProvider).searchState, SearchExecutionState.idle);
    expect(container.read(companionChatProvider).lastSearchSources, isNull);
  });

'''+s[pos:];p.write_text(s,encoding='utf8')
