from pathlib import Path
p=Path('lib/core/search/domain/search_answer_guard.dart');s=p.read_text(encoding='utf8').replace(".replaceAll(RegExp(r' +([.,!?])'), r'$1')", ".replaceAllMapped(RegExp(r' +([.,!?])'), (m) => m.group(1)!)");p.write_text(s,encoding='utf8')
p=Path('lib/core/search/domain/search_evidence_builder.dart');s=p.read_text(encoding='utf8').replace('    String? userQuery,','    String? userQuery,\n    DateTime? asOf,');s=s.replace("    buffer.writeln('CRITICAL SAFETY & GROUNDING INSTRUCTIONS:');", "    buffer.writeln('CRITICAL SAFETY & GROUNDING INSTRUCTIONS:');\n    final date = (asOf ?? DateTime.now()).toIso8601String().split('T').first;\n    buffer.writeln('Current calendar date: $date. Source publication dates appear below.');");p.write_text(s,encoding='utf8')
s=Path('test/aria_d3_search_integration_test.dart').read_text(encoding='utf8');a=s.index('class _MockGemmaRuntimeService');b=s.index('/// Fake SearchMob client',a);runtime=s[a:b].replace('_MockGemmaRuntimeService','_FixtureRuntime').replace("  final List<String> submittedPrompts = [];", "  String answer = 'Fixture answer [1].';\n  StreamController<String>? controlledStream;\n  final List<String> submittedPrompts = [];").replace("    yield 'According to verified sources [1], here is the factual answer.';", "    if (controlledStream != null) {\n      yield* controlledStream!.stream;\n    } else {\n      yield answer;\n    }")
imports='''import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ai_companion/core/search/domain/search_answer_guard.dart';
import 'package:ai_companion/core/search/domain/search_evidence_builder.dart';
import 'package:ai_companion/core/search/domain/search_mob_result.dart';
import 'package:ai_companion/core/search/domain/search_result.dart';
import 'package:ai_companion/core/search/domain/search_settings.dart';
import 'package:ai_companion/core/search/presentation/search_settings_controller.dart';
import 'package:ai_companion/core/services/ai_runtime_service.dart';
import 'package:ai_companion/features/ai_models/domain/ai_response.dart';
import 'package:ai_companion/features/ai_models/presentation/controllers/model_manager_controller.dart';
import 'package:ai_companion/features/companion/presentation/controllers/companion_chat_controller.dart';
import 'package:ai_companion/shared/models/chat_message.dart';
import 'package:ai_companion/shared/widgets/app_chat_bubble.dart';

'''
Path('test/searchmob_answer_quality_test.dart').write_text(imports+runtime,encoding='utf8')
