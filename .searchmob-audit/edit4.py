from pathlib import Path
p=Path('lib/core/ai/mode_chat_state.dart');s=p.read_text(encoding='utf8');s=s.replace('''          if (searchEvidencePrompt == null) {
            searchEvidencePrompt = evidenceBuilder.buildNoResultsNotice(
              query: userText,
            );
          }''','''          searchEvidencePrompt ??= evidenceBuilder.buildNoResultsNotice(
            query: userText,
          );''');p.write_text(s,encoding='utf8')
