from pathlib import Path
p=Path('lib/core/ai/mode_chat_state.dart');s=p.read_text(encoding='utf8').replace('conversationHistory: state.activeConversation?.messages,', 'conversationHistory: historyBeforeSend,');p.write_text(s,encoding='utf8')
p=Path('lib/core/search/domain/search_answer_guard.dart');s=p.read_text(encoding='utf8').replace("RegExp(r'\\[(\\d+(?:\\s*,\\s*\\d+)*)\\]')", "RegExp(r'\\[([0-9][0-9,\\s;\\-]*)\\]')",1).replace('!ids.contains(int.parse(id.trim()))','!ids.contains(int.tryParse(id.trim()))');p.write_text(s,encoding='utf8')
