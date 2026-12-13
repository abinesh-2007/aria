from pathlib import Path
p=Path('lib/core/ai/mode_chat_state.dart');s=p.read_text(encoding='utf8')
s="import '../search/domain/search_answer_guard.dart';\n"+s
s=s.replace('    List<SearchResult>? turnSearchSources;', '    List<SearchResult>? turnSearchSources;\n    String? searchNotice;\n    String? correctionFallback;')
s=s.replace('final searchMobResult = await searchClient.search(', 'var searchMobResult = await searchClient.search(')
pos=s.index('        const evidenceBuilder = SearchEvidenceBuilder();')
s=s[:pos]+'''        if (searchMobResult.needsQueryConfirmation(intentResult.query)) {
          final corrected = searchMobResult.showingResultsFor ?? searchMobResult.query!;
          searchNotice = 'Results were returned for “$corrected” instead of “${intentResult.query}”.';
          correctionFallback = 'The search used different wording, so I can’t verify an answer to your original question. '
              'Please send the intended search wording again.';
          searchMobResult = SearchMobResult.empty();
        } else if (searchMobResult.didYouMean != null) {
          searchNotice = 'Suggested search: “${searchMobResult.didYouMean}”. Your original query was used.';
        }

'''+s[pos:]
s=s.replace('            userQuery: userText,\n          );\n          turnSearchSources', '            userQuery: intentResult.query,\n          );\n          turnSearchSources')
pos=s.index('    const repetitionGuard =',s.index('final bool turnSearchFailed'))
s=s[:pos]+'''    final String? searchFallback = correctionFallback ?? (turnSearchFailed
        ? switch (state.searchState) {
            SearchExecutionState.blockedByStrictPrivacy =>
              'Web search is blocked by Strict On-Device Only mode, so I can’t verify current information.',
            SearchExecutionState.searchDisabled =>
              'Web search is disabled, so I can’t verify current information.',
            SearchExecutionState.noUsefulResults =>
              'I couldn’t find useful results to verify that. Please try a more specific search.',
            _ => 'Live search is unavailable, so I can’t verify current information right now.',
          }
        : null);

'''+s[pos:]
s=s.replace('''    final isContinuingNativeSession =
        !isRecall &&''','''    final isContinuingNativeSession =
        searchEvidencePrompt == null &&
        !isRecall &&''')
s=s.replace('''    final budgetResult = budgetManager.enforceBudget(
      mode: aiMode,
      systemPrompt: baseSystemPrompt,''','''    final searchSystemPrompt = searchEvidencePrompt == null ? baseSystemPrompt
        : '$baseSystemPrompt\\n${SearchAnswerGuard.groundingInstructions}';
    final budgetResult = budgetManager.enforceBudget(
      mode: aiMode,
      systemPrompt: searchSystemPrompt,''')
s=s.replace('''      searchSources: turnSearchSources,
    );''','''      searchSources: turnSearchSources,
      searchNotice: searchNotice,
    );''',1)
s=s.replace('''          tokenBuffer.write(tokenChunk);
          if (!hasDisplayedFirstToken)''','''          tokenBuffer.write(tokenChunk);
          // Search output is published only after citation/failure checks.
          if (searchEvidencePrompt != null) return;
          if (!hasDisplayedFirstToken)''')
s=s.replace('''          _updateMessageText(assistantMsgId, userFacingError);''','''          _updateMessageText(assistantMsgId, searchEvidencePrompt != null
              ? (searchFallback ?? SearchAnswerGuard.unverified) : userFacingError);''')
a=s.index('        onDone: () {',s.index('final stream = runtime.generateStream('));b=s.index('          if (tokenBuffer.isNotEmpty) {',a)
s=s[:b]+'''          if (searchEvidencePrompt != null) {
            final checked = const SearchAnswerGuard().validate(
              _cleanLeadingBotPrefix(tokenBuffer.toString()),
              turnSearchSources ?? const [], fallback: searchFallback);
            tokenBuffer..clear()..write(checked);
          }
'''+s[b:]
s=s.replace('''                  cleanedResponse,
                  hintStyle: detectedLanguageStyle,''','''                  searchEvidencePrompt != null
                      ? const SearchAnswerGuard().speechText(cleanedResponse)
                      : cleanedResponse,
                  hintStyle: detectedLanguageStyle,''')
p.write_text(s,encoding='utf8')
