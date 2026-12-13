from pathlib import Path
p=Path('lib/core/ai/mode_chat_state.dart');s=p.read_text(encoding='utf8');s=s.replace("import '../search/domain/search_cancellation.dart';", "import '../search/domain/search_cancellation.dart';\nimport '../search/domain/search_settings.dart';")
s=s.replace('      settings: searchSettings,','''      // Detect freshness even when disabled so offline facts are not passed off as current.
      settings: searchSettings.copyWith(isEnabled: true,
        routingMode: searchSettings.routingMode == SearchRoutingMode.disabled
            ? SearchRoutingMode.automatic : searchSettings.routingMode),''')
s=s.replace('''      } else {
        state = state.copyWith(
          searchState: SearchExecutionState.searchDisabled,''','''      } else {
        searchEvidencePrompt = 'Web search is disabled. Tell the user that current facts '
            'cannot be verified. Do not guess live facts or claim a search was performed.';
        state = state.copyWith(
          searchState: SearchExecutionState.searchDisabled,''')
s=s.replace('(state.searchState == SearchExecutionState.searchUnavailable ||','(state.searchState == SearchExecutionState.searchDisabled ||\n            state.searchState == SearchExecutionState.searchUnavailable ||');p.write_text(s,encoding='utf8')
