import 'package:flutter/material.dart';

class SentientExpressionMeta {
  final String id;
  final String name;
  final String category;
  const SentientExpressionMeta(this.id, this.name, this.category);
}

class SentientThemeMeta {
  final String id;
  final String name;
  final Color primary;
  final Color secondary;
  final Color background;
  final Color highlight;

  const SentientThemeMeta({
    required this.id,
    required this.name,
    required this.primary,
    required this.secondary,
    required this.background,
    required this.highlight,
  });
}

class SentientConceptMeta {
  final String id;
  final String name;
  final String description;
  const SentientConceptMeta(this.id, this.name, this.description);
}

class SentientSequenceMeta {
  final String id;
  final String name;
  const SentientSequenceMeta(this.id, this.name);
}

const List<String> kSentientCategories = [
  'All',
  'Positive',
  'Affection',
  'Negative',
  'Strong',
  'Playful',
  'Intelligence',
  'Physical',
  'Conversation',
  'Special',
];

const List<SentientThemeMeta> kSentientThemes = [
  SentientThemeMeta(id: 'arctic_cyan', name: 'Arctic Cyan', primary: Color(0xFF65EAF2), secondary: Color(0xFF188AA4), background: Color(0xFF071318), highlight: Color(0xFFDCFFFF)),
  SentientThemeMeta(id: 'aurora_mint', name: 'Aurora Mint', primary: Color(0xFF67E8B9), secondary: Color(0xFF289B87), background: Color(0xFF081611), highlight: Color(0xFFD9FFEA)),
  SentientThemeMeta(id: 'cosmic_violet', name: 'Cosmic Violet', primary: Color(0xFFBB9BF8), secondary: Color(0xFF7965C9), background: Color(0xFF100E1B), highlight: Color(0xFFF4EBFF)),
  SentientThemeMeta(id: 'solar_gold', name: 'Solar Gold', primary: Color(0xFFF5C36A), secondary: Color(0xFFBB7A3B), background: Color(0xFF17120C), highlight: Color(0xFFFFF0CB)),
  SentientThemeMeta(id: 'ocean_blue', name: 'Ocean Blue', primary: Color(0xFF76BEFA), secondary: Color(0xFF367FC3), background: Color(0xFF09121B), highlight: Color(0xFFD7F2FF)),
  SentientThemeMeta(id: 'rose_quartz', name: 'Rose Quartz', primary: Color(0xFFF5B1D6), secondary: Color(0xFFBB709A), background: Color(0xFF190E16), highlight: Color(0xFFFFE4F2)),
  SentientThemeMeta(id: 'crimson_energy', name: 'Crimson Energy', primary: Color(0xFFF88583), secondary: Color(0xFFB84D52), background: Color(0xFF190D10), highlight: Color(0xFFFFE5D8)),
  SentientThemeMeta(id: 'monochrome_white', name: 'Monochrome White', primary: Color(0xFFE7EBED), secondary: Color(0xFF919AA2), background: Color(0xFF111315), highlight: Color(0xFFFFFFFF)),
  SentientThemeMeta(id: 'adaptive_day_night', name: 'Adaptive Day/Night', primary: Color(0xFF8DCECF), secondary: Color(0xFF548A99), background: Color(0xFF0A1218), highlight: Color(0xFFE7FAF4)),
  SentientThemeMeta(id: 'lantern_ember', name: 'Lantern Ember', primary: Color(0xFFFFC69A), secondary: Color(0xFFDA8667), background: Color(0xFF1B110E), highlight: Color(0xFFFFF2DD)),
];

const List<SentientConceptMeta> kSentientConcepts = [
  SentientConceptMeta('pure_orbit', 'Pure Orbit', 'Split luminous rings with suspended optical cores.'),
  SentientConceptMeta('living_orbit', 'Living Orbit', 'Soft asymmetric crescents in organic tension.'),
  SentientConceptMeta('celestial_orbit', 'Celestial Orbit', 'Twin eclipses with inclined satellite tracks.'),
  SentientConceptMeta('liquid_intelligence', 'Liquid Intelligence', 'Fluid apertures with moving meniscus.'),
  SentientConceptMeta('quantum_companion', 'Quantum Companion', 'Segmented hexagonal brackets and faceted iris.'),
  SentientConceptMeta('dream_spirit', 'Dream Spirit', 'Petal eyelids with four-point star cores.'),
  SentientConceptMeta('kinetic_halo', 'Kinetic Halo', 'Rotating broken iris rings synced with gaze.'),
  SentientConceptMeta('paper_lantern', 'Paper Lantern', 'Faceted folded eyelids cradling a warm seed.'),
];

const List<SentientSequenceMeta> kSentientSequences = [
  SentientSequenceMeta('birth_of_intelligence', 'Birth of Intelligence'),
  SentientSequenceMeta('neural_awakening', 'Neural Awakening'),
  SentientSequenceMeta('discovery', 'Discovery'),
  SentientSequenceMeta('stardust_love', 'Stardust Love'),
  SentientSequenceMeta('emotional_rain', 'Emotional Rain'),
  SentientSequenceMeta('dream_journey', 'Dream Journey'),
  SentientSequenceMeta('joy_explosion', 'Joy Explosion'),
  SentientSequenceMeta('connection_ritual', 'Connection Ritual'),
  SentientSequenceMeta('farewell', 'Farewell'),
  SentientSequenceMeta('birthday_celebration', 'Birthday Celebration'),
  SentientSequenceMeta('surprise_reaction', 'Surprise Reaction'),
  SentientSequenceMeta('wake_up_ritual', 'Wake-Up Ritual'),
  SentientSequenceMeta('firefly_encounter', 'Firefly Encounter'),
];

const List<SentientExpressionMeta> kSentientExpressions = [
  // Positive
  SentientExpressionMeta('neutral', 'Neutral', 'Positive'),
  SentientExpressionMeta('happy', 'Happy', 'Positive'),
  SentientExpressionMeta('joyful', 'Joyful', 'Positive'),
  SentientExpressionMeta('delighted', 'Delighted', 'Positive'),
  SentientExpressionMeta('excited', 'Excited', 'Positive'),
  SentientExpressionMeta('cheerful', 'Cheerful', 'Positive'),
  SentientExpressionMeta('proud', 'Proud', 'Positive'),
  SentientExpressionMeta('satisfied', 'Satisfied', 'Positive'),
  SentientExpressionMeta('relieved', 'Relieved', 'Positive'),
  SentientExpressionMeta('grateful', 'Grateful', 'Positive'),
  // Affection
  SentientExpressionMeta('love', 'Love', 'Affection'),
  SentientExpressionMeta('caring', 'Caring', 'Affection'),
  SentientExpressionMeta('affectionate', 'Affectionate', 'Affection'),
  SentientExpressionMeta('shy', 'Shy', 'Affection'),
  SentientExpressionMeta('blushing', 'Blushing', 'Affection'),
  SentientExpressionMeta('romantic', 'Romantic', 'Affection'),
  SentientExpressionMeta('empathetic', 'Empathetic', 'Affection'),
  // Negative
  SentientExpressionMeta('sad', 'Sad', 'Negative'),
  SentientExpressionMeta('crying', 'Crying', 'Negative'),
  SentientExpressionMeta('disappointed', 'Disappointed', 'Negative'),
  SentientExpressionMeta('lonely', 'Lonely', 'Negative'),
  SentientExpressionMeta('heartbroken', 'Heartbroken', 'Negative'),
  SentientExpressionMeta('worried', 'Worried', 'Negative'),
  SentientExpressionMeta('embarrassed', 'Embarrassed', 'Negative'),
  SentientExpressionMeta('guilty', 'Guilty', 'Negative'),
  // Strong
  SentientExpressionMeta('angry', 'Angry', 'Strong'),
  SentientExpressionMeta('annoyed', 'Annoyed', 'Strong'),
  SentientExpressionMeta('frustrated', 'Frustrated', 'Strong'),
  SentientExpressionMeta('jealous', 'Jealous', 'Strong'),
  SentientExpressionMeta('shocked', 'Shocked', 'Strong'),
  SentientExpressionMeta('scared', 'Scared', 'Strong'),
  SentientExpressionMeta('disgusted', 'Disgusted', 'Strong'),
  SentientExpressionMeta('panic', 'Panic', 'Strong'),
  // Playful
  SentientExpressionMeta('playful', 'Playful', 'Playful'),
  SentientExpressionMeta('mischievous', 'Mischievous', 'Playful'),
  SentientExpressionMeta('teasing', 'Teasing', 'Playful'),
  SentientExpressionMeta('laughing', 'Laughing', 'Playful'),
  SentientExpressionMeta('giggling', 'Giggling', 'Playful'),
  SentientExpressionMeta('winking', 'Winking', 'Playful'),
  SentientExpressionMeta('silly', 'Silly', 'Playful'),
  SentientExpressionMeta('smug', 'Smug', 'Playful'),
  // Intelligence
  SentientExpressionMeta('thinking', 'Thinking', 'Intelligence'),
  SentientExpressionMeta('deep_thinking', 'Deep Thinking', 'Intelligence'),
  SentientExpressionMeta('confused', 'Confused', 'Intelligence'),
  SentientExpressionMeta('curious', 'Curious', 'Intelligence'),
  SentientExpressionMeta('suspicious', 'Suspicious', 'Intelligence'),
  SentientExpressionMeta('focused', 'Focused', 'Intelligence'),
  SentientExpressionMeta('skeptical', 'Skeptical', 'Intelligence'),
  SentientExpressionMeta('realizing', 'Realizing', 'Intelligence'),
  // Physical
  SentientExpressionMeta('blinking', 'Blinking', 'Physical'),
  SentientExpressionMeta('sleepy', 'Sleepy', 'Physical'),
  SentientExpressionMeta('sleeping', 'Sleeping', 'Physical'),
  SentientExpressionMeta('yawning', 'Yawning', 'Physical'),
  SentientExpressionMeta('waking_up', 'Waking Up', 'Physical'),
  SentientExpressionMeta('sneezing', 'Sneezing', 'Physical'),
  SentientExpressionMeta('stretching', 'Stretching', 'Physical'),
  SentientExpressionMeta('dizzy', 'Dizzy', 'Physical'),
  SentientExpressionMeta('exhausted', 'Exhausted', 'Physical'),
  SentientExpressionMeta('bored', 'Bored', 'Physical'),
  // Conversation
  SentientExpressionMeta('listening', 'Listening', 'Conversation'),
  SentientExpressionMeta('attentive_listening', 'Attentive Listening', 'Conversation'),
  SentientExpressionMeta('speech_detected', 'Speech Detected', 'Conversation'),
  SentientExpressionMeta('processing', 'Processing', 'Conversation'),
  SentientExpressionMeta('searching', 'Searching', 'Conversation'),
  SentientExpressionMeta('talking', 'Talking', 'Conversation'),
  SentientExpressionMeta('whispering', 'Whispering', 'Conversation'),
  SentientExpressionMeta('singing', 'Singing', 'Conversation'),
  SentientExpressionMeta('interrupted', 'Interrupted', 'Conversation'),
  // Special
  SentientExpressionMeta('celebration', 'Celebration', 'Special'),
  SentientExpressionMeta('birthday', 'Birthday', 'Special'),
  SentientExpressionMeta('greeting', 'Greeting', 'Special'),
  SentientExpressionMeta('goodbye', 'Goodbye', 'Special'),
  SentientExpressionMeta('heart_burst', 'Heart Burst', 'Special'),
  SentientExpressionMeta('magical_wonder', 'Magical Wonder', 'Special'),
  SentientExpressionMeta('dancing', 'Dancing', 'Special'),
  SentientExpressionMeta('surprised', 'Surprised', 'Special'),
];

SentientThemeMeta findSentientTheme(String id) {
  return kSentientThemes.firstWhere(
    (t) => t.id == id,
    orElse: () => kSentientThemes.first,
  );
}
