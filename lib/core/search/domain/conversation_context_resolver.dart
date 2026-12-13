import '../../../../shared/models/chat_message.dart';
import 'search_answer_guard.dart';
import 'search_result.dart';

/// Resolved conversational context snapshot from multi-turn history.
class ConversationContextSnapshot {
  /// The focal entity/subject under discussion (e.g. "Chief Minister of Tamil Nadu", "M.K. Stalin", "SearchMob").
  final String? activeEntity;

  /// The broader topic of discussion (e.g. "politics", "multiplayer games", "weather").
  final String? activeTopic;

  /// The most recent user query.
  final String? lastUserQuery;

  /// The most recent assistant response text.
  final String? lastAssistantText;

  /// The most recent search query that was executed or attempted.
  final String? lastSearchQuery;

  /// Whether the preceding turn experienced a search failure or live search unavailable notice.
  final bool previousSearchFailed;

  /// The pending subject or query that could not be retrieved.
  final String? pendingSearchSubject;

  /// Previously retrieved search sources.
  final List<SearchResult>? previousSources;

  /// Whether the preceding turn left an unfinished task (search promise, failure, or awaiting clarification).
  final bool hasUnfinishedTask;

  /// Whether the assistant is currently awaiting a location clarification for weather.
  final bool isAwaitingWeatherLocation;

  const ConversationContextSnapshot({
    this.activeEntity,
    this.activeTopic,
    this.lastUserQuery,
    this.lastAssistantText,
    this.lastSearchQuery,
    this.previousSearchFailed = false,
    this.pendingSearchSubject,
    this.previousSources,
    this.hasUnfinishedTask = false,
    this.isAwaitingWeatherLocation = false,
  });

  bool get hasContext =>
      activeEntity != null ||
      lastUserQuery != null ||
      lastAssistantText != null ||
      pendingSearchSubject != null;
}

/// Dedicated, deterministic conversation context resolver.
///
/// Traces conversation history across turns to resolve:
/// - Active focal entities and topics
/// - Anaphoric pronoun references ("he", "she", "his", "that", "those", "avar", "avan", "adhu", "woh")
/// - Extraction vs. new factual follow-ups
/// - Explicit search retry requests ("yeah search for that", "check online")
/// - Direct link and official source requests
/// - Topic change boundaries preventing context leakage
class ConversationContextResolver {
  const ConversationContextResolver();

  /// Analyzes up to 10 recent conversation turns to construct a [ConversationContextSnapshot].
  ConversationContextSnapshot resolve(List<ChatMessage>? history) {
    if (history == null || history.isEmpty) {
      return const ConversationContextSnapshot();
    }

    String? userSubject;
    String? assistantEntity;
    String? activeTopic;
    String? lastUserQuery;
    String? lastAssistantText;
    String? lastSearchQuery;
    bool previousSearchFailed = false;
    bool hasUnfinishedTask = false;
    bool isAwaitingWeatherLocation = false;
    String? pendingSearchSubject;
    List<SearchResult>? previousSources;

    // Scan backwards from most recent message
    for (var i = history.length - 1; i >= 0; i--) {
      final msg = history[i];

      if (msg.sender == ChatSender.user) {
        lastUserQuery ??= msg.text.trim();
        // If we haven't found a user subject yet, attempt extraction from user query
        if (userSubject == null) {
          final candidate = _extractEntityFromQuery(msg.text.trim());
          if (candidate != null && candidate.isNotEmpty) {
            userSubject = candidate;
          }
        }
      } else {
        final isMostRecentAssistant = lastAssistantText == null;
        lastAssistantText ??= msg.text.trim();

        // Check if this message had search sources
        if (previousSources == null &&
            msg.searchSources != null &&
            msg.searchSources!.isNotEmpty) {
          previousSources = msg.searchSources;
        }

        // On the immediately preceding assistant turn, check for unfinished task state:
        // 1. Weather location clarification question
        // 2. Unfulfilled "promise to search"
        // 3. Search failure / unverified notice
        if (isMostRecentAssistant) {
          final lowerText = msg.text.toLowerCase();
          if (isWeatherClarification(msg.text)) {
            isAwaitingWeatherLocation = true;
            hasUnfinishedTask = true;
            pendingSearchSubject = 'weather';
          } else if (SearchAnswerGuard.isSearchPromiseOnly(msg.text)) {
            hasUnfinishedTask = true;
          } else if (lowerText.contains('search is unavailable') ||
              lowerText.contains('search failure') ||
              lowerText.contains('could not be verified') ||
              lowerText.contains('couldn’t verify') ||
              lowerText.contains('couldn\'t verify') ||
              lowerText.contains('offline fallback')) {
            previousSearchFailed = true;
            hasUnfinishedTask = true;
          }
        }

        // If assistant mentioned a prominent entity name, extract as candidate
        if (assistantEntity == null && msg.text.isNotEmpty) {
          final candidate = _extractProminentEntityFromAssistantText(msg.text);
          if (candidate != null && candidate.isNotEmpty) {
            assistantEntity = candidate;
          }
        }
      }

      // Stop once we have captured the relevant context from the last 6 turns
      if (history.length - i >= 6 &&
          (userSubject != null || assistantEntity != null)) {
        break;
      }
    }

    final activeEntity = userSubject ?? assistantEntity;

    // Determine pending search subject if last turn had an unfinished task
    if (hasUnfinishedTask &&
        pendingSearchSubject == null &&
        lastUserQuery != null) {
      pendingSearchSubject = activeEntity ?? lastUserQuery;
    }

    // If activeEntity was found, derive topic
    if (activeEntity != null) {
      activeTopic = _inferTopic(activeEntity);
    }

    return ConversationContextSnapshot(
      activeEntity: activeEntity,
      activeTopic: activeTopic,
      lastUserQuery: lastUserQuery,
      lastAssistantText: lastAssistantText,
      lastSearchQuery: lastSearchQuery,
      previousSearchFailed: previousSearchFailed,
      pendingSearchSubject: pendingSearchSubject,
      previousSources: previousSources,
      hasUnfinishedTask: hasUnfinishedTask,
      isAwaitingWeatherLocation: isAwaitingWeatherLocation,
    );
  }

  /// Determines whether [query] is an extraction/formatting request on existing context.
  /// (e.g. "Just tell his name.", "Summarize it.", "Give me the date" when date is already answered).
  bool isExtractionFollowUp(
    String query,
    ConversationContextSnapshot snapshot,
  ) {
    final lower = query.trim().toLowerCase();

    // Direct name extraction requests
    if (RegExp(
          r'^\s*(just\s+)?(tell\s+|give\s+|say\s+)?(me\s+)?(his|her|their|its|the)?\s*name(\s+please)?\s*[.?]?$',
          caseSensitive: false,
        ).hasMatch(lower) ||
        lower == 'just his name' ||
        lower == 'just the name' ||
        lower == 'name only' ||
        lower == 'his name' ||
        lower == 'his name?' ||
        lower == 'what is his name' ||
        lower == 'what is his name?' ||
        lower == 'who is he' ||
        lower == 'who is he?' ||
        // Tanglish
        lower == 'name mattum sollu' ||
        lower == 'avan name enna' ||
        lower == 'avar name enna' ||
        lower == 'avaroda name mattum sollu' ||
        lower == 'per mattum sollu' ||
        // Hindi / Hinglish
        lower == 'sirf naam batao' ||
        lower == 'naam batao' ||
        lower == 'uska naam kya hai') {
      return true;
    }

    // Formatting & summarization instructions
    if (lower == 'summarize it' ||
        lower == 'summarise it' ||
        lower == 'explain more' ||
        lower == 'tell me more' ||
        lower == 'elaborate' ||
        lower == 'in short' ||
        lower == 'briefly' ||
        lower == 'surukkama sollu' ||
        lower == 'sankshipt mein batao') {
      return true;
    }

    return false;
  }

  /// Returns true if [text] is an assistant clarification question asking which city/region the user wants weather for.
  static bool isWeatherClarification(String text) {
    final lower = text.toLowerCase();
    return lower.contains('which city') ||
        lower.contains('which region') ||
        lower.contains('weather for') ||
        lower.contains('வானிலை வேண்டும்') ||
        lower.contains('weather paakanum') ||
        lower.contains('kis shehar ka mausam');
  }

  /// Determines whether [query] provides a location answer to a pending weather clarification.
  bool isWeatherLocationReply(
    String query,
    ConversationContextSnapshot snapshot,
  ) {
    if (!snapshot.isAwaitingWeatherLocation) return false;
    final trimmed = query.trim();
    if (trimmed.isEmpty) return false;
    // An elaborate sentence with question marks is likely a topic switch, not a city reply.
    if (trimmed.contains('?') || trimmed.split(RegExp(r'\s+')).length > 4) {
      return false;
    }
    final lower = trimmed.toLowerCase();
    if (lower == 'no' ||
        lower == 'cancel' ||
        lower == 'stop' ||
        lower == 'nevermind' ||
        lower == 'exit') {
      return false;
    }
    return true;
  }

  /// Cleans a user location reply into a canonical city/region name.
  String cleanLocationReply(String reply) {
    return reply
        .trim()
        .replaceAll(
          RegExp(r'^(?:in|for|at|around|to)\s+', caseSensitive: false),
          '',
        )
        .replaceAll(RegExp(r'[.!?,]+$'), '')
        .trim();
  }

  /// Determines whether [query] is a short continuation prompt ("ok tell",
  /// "okay tell", "tell me", "go ahead", "sollu", "batao") resuming an
  /// unfinished or promised search from the immediately preceding turn.
  ///
  /// Returns false when the preceding task already completed normally.
  bool isPendingTaskContinuation(
    String query,
    ConversationContextSnapshot snapshot,
  ) {
    if (!snapshot.hasUnfinishedTask ||
        snapshot.pendingSearchSubject == null ||
        snapshot.pendingSearchSubject!.trim().isEmpty) {
      return false;
    }

    final clean = query
        .trim()
        .toLowerCase()
        .replaceAll(RegExp(r'[.!?,]+'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();

    const continuationPhrases = {
      'ok tell',
      'okay tell',
      'ok tell me',
      'okay tell me',
      'tell',
      'tell me',
      'yes tell',
      'yeah tell',
      'yes tell me',
      'go ahead',
      'please tell',
      'sollu',
      'sollunga',
      'ok sollu',
      'seri sollu',
      'batao',
      'haan batao',
      'ok batao',
      'bolo',
    };

    return continuationPhrases.contains(clean);
  }

  /// Determines whether [query] is an explicit instruction to perform web search.
  /// (e.g. "yeah search for that", "search for that", "check online", "google this").
  bool isExplicitSearchRequest(String query) {
    final lower = query.trim().toLowerCase();

    final explicitPatterns = [
      RegExp(
        r'\b(yeah\s+)?search\s+(for\s+)?(that|it|this|online|the\s+web)\b',
        caseSensitive: false,
      ),
      RegExp(r'\b(please\s+)?check\s+(it\s+)?online\b', caseSensitive: false),
      RegExp(
        r'\b(find|look\s+up)\s+(the\s+)?latest\s+information\b',
        caseSensitive: false,
      ),
      RegExp(
        r'\bgoogle\s+(this|that|it)(\s+for\s+me)?\b',
        caseSensitive: false,
      ),
      RegExp(
        r'\bsearch\s+(the\s+)?(exact\s+)?(date|name|score|details|link)\b',
        caseSensitive: false,
      ),
      // Tanglish
      RegExp(r'\b(ippo\s+)?search\s+pannu\b', caseSensitive: false),
      RegExp(
        r'\b(idha\s+|adhu\s+)?internet(-|\s+)la\s+(paaru|search\s+pannu)\b',
        caseSensitive: false,
      ),
      RegExp(r'\bonline-la\s+(check\s+pannu|paaru)\b', caseSensitive: false),
      // Hindi / Hinglish
      RegExp(
        r'\binternet\s+pe\s+(dekho|search\s+karo)\b',
        caseSensitive: false,
      ),
      RegExp(r'\bonline\s+search\s+karo\b', caseSensitive: false),
    ];

    for (final pattern in explicitPatterns) {
      if (pattern.hasMatch(lower)) return true;
    }

    return false;
  }

  /// Determines whether [query] is a new factual follow-up that requires fresh web search.
  /// (e.g. "When did he become CM?", "How old is he?", "Where did he study?").
  bool isNewFactualFollowUp(
    String query,
    ConversationContextSnapshot snapshot,
  ) {
    final lower = query.trim().toLowerCase();

    // Must have an active entity from context
    if (snapshot.activeEntity == null || snapshot.activeEntity!.isEmpty) {
      return false;
    }

    // Must not be a pure extraction
    if (isExtractionFollowUp(query, snapshot)) {
      return false;
    }

    // If the conversation context was purely local (no previous search sources, no search failure),
    // follow-ups remain local unless the follow-up query explicitly asks for live/current web data.
    final hadPriorSearch =
        (snapshot.previousSources != null &&
            snapshot.previousSources!.isNotEmpty) ||
        snapshot.previousSearchFailed;
    if (!hadPriorSearch) {
      return false;
    }

    // Must contain a follow-up pronoun or question indicator
    final hasPronoun = RegExp(
      r'\b(he|she|they|it|his|her|their|this|that|him)\b',
      caseSensitive: false,
    ).hasMatch(lower);

    final hasTamilPronoun =
        lower.contains('avar') ||
        lower.contains('avaru') ||
        lower.contains('ivan') ||
        lower.contains('adhu') ||
        lower.contains('idhu') ||
        query.contains('அவர்') ||
        query.contains('இவர்');

    final hasHindiPronoun =
        lower.contains('woh') ||
        lower.contains('wo') ||
        lower.contains('unhone') ||
        query.contains('वो') ||
        query.contains('वह');

    final isInterrogativeFollowUp =
        lower.startsWith('when did ') ||
        lower.startsWith('when was ') ||
        lower.startsWith('when is ') ||
        lower.startsWith('how old ') ||
        lower.startsWith('where did ') ||
        lower.startsWith('where is ') ||
        lower.startsWith('what about his ') ||
        lower.startsWith('what about her ') ||
        lower.startsWith('which party ') ||
        lower.startsWith('how many ') ||
        lower.contains('eppo') ||
        query.contains('எப்போது') ||
        lower.contains('kab') ||
        query.contains('कब');

    return (hasPronoun ||
        hasTamilPronoun ||
        hasHindiPronoun ||
        isInterrogativeFollowUp);
  }

  /// Resolves the enriched search query for a new factual follow-up or explicit search retry.
  String resolveEnrichedSearchQuery({
    required String query,
    required ConversationContextSnapshot snapshot,
  }) {
    final entity = snapshot.activeEntity ?? snapshot.pendingSearchSubject ?? '';
    final trimmed = query.trim();

    if (entity.isEmpty) return trimmed;

    // If query is an explicit retry ("yeah search for that", "check online"),
    // search directly for the pending entity/topic.
    if (isExplicitSearchRequest(trimmed)) {
      return entity;
    }

    // Always preserve original query string and append resolved context entity in parentheses
    if (!trimmed.toLowerCase().contains(entity.toLowerCase())) {
      return '$trimmed ($entity)';
    }

    return trimmed;
  }

  /// Extracts candidate focal entity from a user question.
  String? _extractEntityFromQuery(String query) {
    final lower = query.trim().toLowerCase();

    // Ignore extraction/follow-up requests and conversational instructions
    if (RegExp(
          r'^\s*(just\s+)?(tell\s+|give\s+|say\s+)?(me\s+)?(his|her|their|its|the)?\s*name',
          caseSensitive: false,
        ).hasMatch(lower) ||
        lower.contains('tell his name') ||
        lower.contains('tell me his name') ||
        lower.contains('just his name') ||
        lower.contains('explain more') ||
        lower.contains('tell me more') ||
        lower.contains('summarize it') ||
        lower.contains('summarise it')) {
      return null;
    }

    // Strip common question prefixes
    var cleaned = query.replaceAll(
      RegExp(
        r'^(who is the current|who is current|who is the|who is|what is the current|what is the|what is|tell me about|when did|give me the|find the)\s+',
        caseSensitive: false,
      ),
      '',
    );

    cleaned = cleaned.replaceAll(RegExp(r'[?.,!]+$'), '').trim();

    if (cleaned.isNotEmpty && cleaned.length > 2) {
      if (RegExp(
        r'^(he|she|it|they|this|that|him|her)\b',
        caseSensitive: false,
      ).hasMatch(cleaned)) {
        return null;
      }
      return cleaned;
    }

    return null;
  }

  /// Extracts prominent candidate entity name from assistant text.
  String? _extractProminentEntityFromAssistantText(String text) {
    // Look for capitalized names e.g. "M.K. Stalin", "Narendra Modi", "Sundar Pichai"
    final nameRegex = RegExp(
      r'\b([A-Z]\.?[A-Z]?\.?\s+[A-Z][a-z]+(\s+[A-Z][a-z]+)?)\b',
    );
    final match = nameRegex.firstMatch(text);
    if (match != null) {
      return match.group(0)?.trim();
    }
    return null;
  }

  String _inferTopic(String entity) {
    final lower = entity.toLowerCase();
    if (lower.contains('minister') ||
        lower.contains('cm') ||
        lower.contains('pm') ||
        lower.contains('president')) {
      return 'politics';
    }
    if (lower.contains('game') || lower.contains('multiplayer')) {
      return 'gaming';
    }
    if (lower.contains('weather') || lower.contains('temperature')) {
      return 'weather';
    }
    return 'general';
  }
}
