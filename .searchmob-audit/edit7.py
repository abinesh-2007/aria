from pathlib import Path
def edit(name, fn):
 p=Path(name);p.write_text(fn(p.read_text(encoding='utf8')),encoding='utf8')
edit('test/aria_d3_search_integration_test.dart',lambda s:s.replace("expect(prompt, isNot(contains('[3]')));", "expect(prompt, isNot(contains('[2] Title:')));"))
edit('test/aria_conversation_intelligence_and_ui_test.dart',lambda s:s.replace("contains('recommend ~5 specific')", "contains('no required count')"))
edit('lib/core/search/domain/search_evidence_builder.dart',lambda s:s.replace("'Answer the actual question naturally", "'SYNTHESIS OVER SNIPPET REPETITION: Answer the actual question naturally").replace("    buffer.writeln('\\n--- EVIDENCE SOURCES ---');", """    buffer.writeln('NAVIGATION & DIRECT LINKS: Use only exact source URLs. '
        'STRICT CITATION MATCHING: Each cited source must support that claim. '
        'Include platform compatibility and pricing only if supported. '
        'NO FORCED CLOSING QUESTIONS: End naturally.');
    buffer.writeln('\\n--- EVIDENCE SOURCES ---');"""))
edit('lib/core/search/data/search_mob_client.dart',lambda s:s.replace("          _preferredEndpoint = alternateEndpoint;\n", '').replace('succeeded; updated preferred endpoint.', 'returned HTTP 200; validating payload.').replace('      final results = SearchResult.parseList', '      _preferredEndpoint = effectiveEndpoint;\n      final results = SearchResult.parseList'))
edit('lib/core/search/presentation/search_settings_controller.dart',lambda s:s.replace('      status == SearchConnectionStatus.searchAvailable ||\n      status == SearchConnectionStatus.connected;', '      status == SearchConnectionStatus.searchAvailable;'))
