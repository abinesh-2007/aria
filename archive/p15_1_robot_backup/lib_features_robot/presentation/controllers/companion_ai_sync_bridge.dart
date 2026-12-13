import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../application/aria_experience_orchestrator.dart';

/// Delegates AI/Voice lifecycle synchronization to the single authoritative
/// [ariaExperienceOrchestratorProvider], preventing duplicate or conflicting
/// BLE expression/activity commands.
final companionAiSyncBridgeProvider = Provider<void>((ref) {
  ref.watch(ariaExperienceOrchestratorProvider);
});
