import '../../shared/models/chat_message.dart';
import '../voice/tts_interface.dart';
import 'ai_mode.dart';
import 'companion_personality.dart';
import 'expressive_speech_metadata.dart';

/// Supported conversational emotional contexts recognized by Aria.
enum ConversationalEmotion {
  happyExcited(displayName: 'Happy / Excited'),
  sadDisappointed(displayName: 'Sad / Disappointed'),
  frustratedAngry(displayName: 'Frustrated / Angry'),
  confused(displayName: 'Confused'),
  stressedWorried(displayName: 'Stressed / Worried'),
  curious(displayName: 'Curious'),
  bored(displayName: 'Bored'),
  motivatedConfident(displayName: 'Motivated / Confident'),
  neutral(displayName: 'Neutral');

  final String displayName;
  const ConversationalEmotion({required this.displayName});
}

/// Supported adaptive conversational tones for Aria.
enum ConversationalTone {
  cheerful(displayName: 'Cheerful'),
  playful(displayName: 'Playful'),
  caring(displayName: 'Caring'),
  calm(displayName: 'Calm'),
  encouraging(displayName: 'Encouraging'),
  curious(displayName: 'Curious'),
  focused(displayName: 'Focused'),
  professional(displayName: 'Professional'),
  serious(displayName: 'Serious');

  final String displayName;
  const ConversationalTone({required this.displayName});
}

/// Supported response formatting and depth styles.
enum ResponseStyle {
  conciseCasual(displayName: 'Concise Casual'),
  conciseFact(displayName: 'Concise Fact'),
  detailedTechnical(displayName: 'Detailed Technical'),
  gentleEmpathy(displayName: 'Gentle Empathy'),
  warmCelebration(displayName: 'Warm Celebration'),
  calmTroubleshooting(displayName: 'Calm Troubleshooting'),
  gracefulSpace(displayName: 'Graceful Space'),
  seriousFocused(displayName: 'Serious Focused'),
  playfulHumor(displayName: 'Playful Humor');

  final String displayName;
  const ResponseStyle({required this.displayName});
}

/// Specific conversational intent of the user turn.
enum ConversationalIntent {
  greeting,
  ongoingChitChat,
  sharingAchievement,
  expressingDistress,
  ventingFrustration,
  seekingExplanation,
  seekingSimpleFact,
  seekingDeepTechnical,
  seekingPointerExplanation,
  positiveUpdateAfterNegative,
  languageSwitch,
  decliningConversation,
  returningAfterGap,
  constraintNoEmojis,
  requestSerious,
  humorJoke,
  conversationRecall,
  sarcasticRemark,
  generalQuery,
}

/// Guidance container holding active tone, emotion, prompt directive, and TTS metadata.
class ConversationalGuidance {
  final ConversationalEmotion emotion;
  final ConversationalTone tone;
  final ResponseStyle responseStyle;
  final ConversationalIntent intent;
  final String shortDirective;
  final ExpressiveSpeechMetadata speechMetadata;
  final bool noEmojis;
  final bool isUncertain;

  const ConversationalGuidance({
    required this.emotion,
    required this.tone,
    required this.responseStyle,
    required this.intent,
    required this.shortDirective,
    required this.speechMetadata,
    this.noEmojis = false,
    this.isUncertain = false,
  });
}

/// Lightweight, deterministic on-device coordinator that separates:
/// - Core Personality (stable companion identity)
/// - Conversational Tone (adaptive situational tone)
/// - Emotional State (temporary emotional context)
/// - Response Style (formatting and depth)
class ConversationalEmotionDetector {
  const ConversationalEmotionDetector();

  static final RegExp _negationRegex = RegExp(
    r'\b(not|never|no|hardly|scarcely|barely|illai|illa|mat|nahi|na)\b',
    caseSensitive: false,
  );

  static final RegExp _greetingRegex = RegExp(
    r'^(hi|hello|hey|hey\s+there|vanakkam|namaste|namaskar|sup|good\s+(morning|afternoon|evening|night)|yo|machi|machan|nanba|dost)(\s+[A-Za-z]+)?[\s!.,?]*$',
    caseSensitive: false,
  );

  static final RegExp _statusQueryRegex = RegExp(
    r'^(what\s+are\s+you\s+doing|what\s+you\s+doing|enna\s+panra(\s+da|\s+di|\s+pa)?|enna\s+pandra|kya\s+kar\s+rahe\s+ho|kya\s+chal\s+raha\s+hai|whats\s+up|what\s+up)[\s!.,?]*$',
    caseSensitive: false,
  );

  static final RegExp _curiosityRegex = RegExp(
    r'(tell\s+me\s+something\s+interesting|tell\s+me\s+a\s+cool\s+fact|share\s+a\s+fact|interesting\s+fact|edhavadhu\s+interesting|kuch\s+interesting\s+batao|kuch\s+naya\s+batao)',
    caseSensitive: false,
  );

  static final RegExp _followUpRegex = RegExp(
    r"^(why\??|why\s+so\??|why\s+is\s+that\??|how\??|how\s+come\??|and\s+then\??|what\s+next\??|what\s+happened\s+next\??|tell\s+me\s+more[.!?]*|what\s+about\s+tomorrow\??|what\s+do\s+you\s+think\??|really\??|okay[.!?]*|ok[.!?]*|sure[.!?]*|alright[.!?]*|sounds\s+good[.!?]*|go\s+ahead[.!?]*|let'?s\s+do\s+it[.!?]*|exactly[.!]*|i\s+know[.!]*|that's\s+what\s+happened[.!]*|what\s+should\s+i\s+do\??|yen\??|edhukku\??|kyun\??|kaise\??|kya\s+karun\??)$",
    caseSensitive: false,
  );

  static final RegExp _recallRegex = RegExp(
    r'(\b(what\s+(was|were)\s+(the|my)\s+(first|second|third|fourth|fifth|1st|2nd|3rd|4th|5th|last|most\s+recent|earlier)\s+(question|message|prompt|thing)|'
    r'what\s+did\s+i\s+(ask|say|tell|mention)|what\s+was\s+(your|the)\s+(answer|reply|response)|'
    r'what\s+did\s+you\s+(reply|answer|say)|can\s+you\s+tell\s+me\s+what\s+was|'
    r'remember\s+.*?\b(puppy|dog|event|conversation|earlier|what|when)\b|do\s+you\s+remember\s+what|'
    r'what\s+happened\s+(before|after)\s+that|what\s+was\s+the\s+problem\s+i\s+mentioned|'
    r'summar(ize|y)\s+(of\s+)?(our|the|this|what)?|'
    r'what\s+have\s+we\s+talked\s+about|what\s+did\s+we\s+discuss|'
    r'did\s+i\s+(ask|say|mention|tell))\b)',
    caseSensitive: false,
  );

  static final RegExp _sarcasticJuxtapositionRegex = RegExp(
    r'(\b(wow|oh),?\s+)?(amazing|fantastic|great|wonderful|brilliant|superb|awesome|cool)[.!?:;,]*\s+.*?\b(code|build|app|test|server|pipeline|program|it)\s+(broke|crashed|failed|died)\b|'
    r'\b(oh,?\s+)?(great|wonderful|fantastic|brilliant|superb|awesome)[.!?:;,]*\s+.*?\b(another|more)\s+(rejection|bug|error|crash|failure|problem|issue)\b|'
    r'\b(great|wonderful|fantastic|perfect|brilliant|just\s+what\s+i\s+needed)[.!?:;,]*\s+(another|more)\b',
    caseSensitive: false,
  );

  static final RegExp _sarcasticPhrasesRegex = RegExp(
    r'(\b(yeah|yes|sure),?\s+(everything\s+is\s+)?(just\s+)?(perfect|fine|great|awesome|peachy|wonderful)\b|'
    r'\b(just\s+perfect|totally\s+fine|everything\s+is\s+awesome|doing\s+great)\b|'
    r'\b(oh\s+joy|just\s+what\s+i\s+(always\s+)?wanted|couldn\x27t\s+be\s+better)\b)',
    caseSensitive: false,
  );

  static final RegExp _sarcasticEmojiRegex = RegExp(r'[🙃🙄]|/s\b');

  static final RegExp _jokeRegex = RegExp(
    r'(\b(why\s+did\s+the\s+chicken|knock\s+knock|tell\s+me\s+a\s+joke|joke\s+sollu|chutkula|oru\s+joke|here\s+is\s+a\s+joke)\b|\b(funny\s+joke|make\s+me\s+laugh)\b)',
    caseSensitive: false,
  );

  static final RegExp _seriousRegex = RegExp(
    r'(\b(be\s+serious|serious\s+answer|serious\s+response|no\s+jokes|stop\s+joking|serious\s+ah\s+pesu|mazak\s+mat\s+karo)\b)',
    caseSensitive: false,
  );

  static final RegExp _noEmojiRegex = RegExp(
    r'(\b(stop\s+using\s+emojis|no\s+emojis|don\x27t\s+use\s+emojis|dont\s+use\s+emojis|without\s+emojis|emoji\s+podadha|emoji\s+mat\s+bhejo)\b)',
    caseSensitive: false,
  );

  static final RegExp _decliningChatRegex = RegExp(
    r'(\b(don\x27t\s+want\s+to\s+talk(\s+about\s+it)?|dont\s+want\s+to\s+talk(\s+about\s+it)?|'
    r'need\s+(some\s+)?space|want\s+space|leave\s+me\s+alone|leave\s+me\s+be|not\s+now|'
    r'not\s+in\s+the\s+mood|stop\s+talking|pesa\s+virumbala|pesadha|baat\s+nahi\s+karni)\b)',
    caseSensitive: false,
  );

  static final RegExp _longGapRegex = RegExp(
    r'(\b(it\x27s\s+been\s+a\s+while|its\s+been\s+a\s+while|long\s+time\s+no\s+see|haven\x27t\s+talked|havent\s+talked|after\s+a\s+long\s+time|been\s+months|romba\s+naal\s+aachu|bohot\s+dino\s+baad)\b)',
    caseSensitive: false,
  );

  static final RegExp _pointerRegex = RegExp(
    r'(\b(pointers?\s+in\s+c|c\s+pointers?|understand\s+pointers?|how\s+pointers?\s+work|pointer\s+concept|dereferenc(e|ing)|memory\s+address)\b)',
    caseSensitive: false,
  );

  static final RegExp _simpleFactRegex = RegExp(
    r'^(what\s+is\s+the\s+capital\s+of|who\s+invented|who\s+is\s+the\s+president\s+of|what\s+year\s+was|where\s+is|when\s+did)\b',
    caseSensitive: false,
  );

  static final RegExp _deepTechnicalRegex = RegExp(
    r'(\b(explain\s+in\s+detail|deep\s+dive|detailed\s+explanation|how\s+does\s+uart|explain\s+uart|ram\s+vs\s+rom|compare\s+ram\s+and\s+rom|bluetooth\s+low\s+energy|architecture\s+of)\b)',
    caseSensitive: false,
  );

  /// Detects the emotional context of the current turn using input text and recent messages.
  ConversationalEmotion detectEmotion(
    String userQuery, {
    List<ChatMessage>? recentTurns,
    AiMode mode = AiMode.companion,
  }) {
    final trimmed = userQuery.trim().toLowerCase();
    if (trimmed.isEmpty) return ConversationalEmotion.neutral;

    // Follow-ups inherit emotional tone if referring to immediate preceding context
    if (_followUpRegex.hasMatch(trimmed) &&
        recentTurns != null &&
        recentTurns.isNotEmpty) {
      final lastUserMsg = recentTurns.reversed.firstWhere(
        (m) => m.sender == ChatSender.user && !_followUpRegex.hasMatch(m.text),
        orElse: () => recentTurns.last,
      );
      if (lastUserMsg.sender == ChatSender.user &&
          lastUserMsg.text != userQuery) {
        return detectEmotion(lastUserMsg.text, mode: mode);
      }
    }

    if (isSarcasticOrIronic(trimmed, recentTurns: recentTurns)) {
      if (RegExp(
        r'\b(rejection|rejected|lost|failed|another\s+rejection)\b',
        caseSensitive: false,
      ).hasMatch(trimmed)) {
        return ConversationalEmotion.sadDisappointed;
      }
      return ConversationalEmotion.frustratedAngry;
    }

    if (_isSadDisappointed(trimmed)) {
      return ConversationalEmotion.sadDisappointed;
    }
    if (_isFrustratedAngry(trimmed)) {
      return ConversationalEmotion.frustratedAngry;
    }
    if (_isStressedWorried(trimmed)) {
      return ConversationalEmotion.stressedWorried;
    }
    if (_isHappyExcited(trimmed)) {
      return ConversationalEmotion.happyExcited;
    }
    if (_isMotivatedConfident(trimmed)) {
      return ConversationalEmotion.motivatedConfident;
    }
    if (_isConfused(trimmed)) {
      return ConversationalEmotion.confused;
    }
    if (_isBored(trimmed)) {
      return ConversationalEmotion.bored;
    }
    if (_isCurious(trimmed)) {
      return ConversationalEmotion.curious;
    }

    return ConversationalEmotion.neutral;
  }

  /// Detects the conversational intent for the turn.
  ConversationalIntent detectIntent(
    String userQuery, {
    List<ChatMessage>? recentTurns,
  }) {
    final trimmed = userQuery.trim();

    if (_noEmojiRegex.hasMatch(trimmed)) {
      return ConversationalIntent.constraintNoEmojis;
    }
    if (_seriousRegex.hasMatch(trimmed)) {
      return ConversationalIntent.requestSerious;
    }
    if (_decliningChatRegex.hasMatch(trimmed)) {
      return ConversationalIntent.decliningConversation;
    }
    if (_recallRegex.hasMatch(trimmed)) {
      return ConversationalIntent.conversationRecall;
    }
    if (isSarcasticOrIronic(trimmed, recentTurns: recentTurns)) {
      return ConversationalIntent.sarcasticRemark;
    }
    if (_longGapRegex.hasMatch(trimmed)) {
      return ConversationalIntent.returningAfterGap;
    }
    if (_jokeRegex.hasMatch(trimmed)) {
      return ConversationalIntent.humorJoke;
    }
    if (_pointerRegex.hasMatch(trimmed)) {
      return ConversationalIntent.seekingPointerExplanation;
    }
    if (_followUpRegex.hasMatch(trimmed)) {
      return ConversationalIntent.seekingExplanation;
    }

    if (_isHappyExcited(trimmed.toLowerCase())) {
      if (_hadPriorNegativeTurn(recentTurns)) {
        return ConversationalIntent.positiveUpdateAfterNegative;
      }
      return ConversationalIntent.sharingAchievement;
    }

    if (_isSadDisappointed(trimmed.toLowerCase())) {
      return ConversationalIntent.expressingDistress;
    }
    if (_isFrustratedAngry(trimmed.toLowerCase())) {
      return ConversationalIntent.ventingFrustration;
    }
    if (_deepTechnicalRegex.hasMatch(trimmed)) {
      return ConversationalIntent.seekingDeepTechnical;
    }
    if (_simpleFactRegex.hasMatch(trimmed)) {
      return ConversationalIntent.seekingSimpleFact;
    }
    if (_greetingRegex.hasMatch(trimmed)) {
      return ConversationalIntent.greeting;
    }
    if (_statusQueryRegex.hasMatch(trimmed)) {
      return ConversationalIntent.ongoingChitChat;
    }

    return ConversationalIntent.generalQuery;
  }

  bool isSarcasticOrIronic(String text, {List<ChatMessage>? recentTurns}) {
    final trimmed = text.trim();
    if (_sarcasticJuxtapositionRegex.hasMatch(trimmed)) {
      return true;
    }
    if (_sarcasticPhrasesRegex.hasMatch(trimmed) &&
        _sarcasticEmojiRegex.hasMatch(trimmed)) {
      return true;
    }
    if (_sarcasticPhrasesRegex.hasMatch(trimmed) &&
        _hadPriorNegativeTurn(recentTurns)) {
      return true;
    }
    if (_sarcasticEmojiRegex.hasMatch(trimmed) &&
        RegExp(
          r'\b(perfect|fine|great|wonderful|awesome)\b',
          caseSensitive: false,
        ).hasMatch(trimmed)) {
      return true;
    }
    return false;
  }

  bool _hadPriorNegativeTurn(List<ChatMessage>? turns) {
    if (turns == null || turns.isEmpty) return false;
    for (final m in turns.reversed.take(4)) {
      if (m.sender == ChatSender.user) {
        final emotion = detectEmotion(m.text);
        if (emotion == ConversationalEmotion.sadDisappointed ||
            emotion == ConversationalEmotion.frustratedAngry ||
            emotion == ConversationalEmotion.stressedWorried) {
          return true;
        }
      }
    }
    return false;
  }

  int countConsecutiveNegativeTurns(List<ChatMessage>? turns) {
    if (turns == null || turns.isEmpty) return 0;
    var count = 0;
    for (final m in turns.reversed) {
      if (m.sender == ChatSender.user) {
        final em = detectEmotion(m.text);
        if (em == ConversationalEmotion.sadDisappointed ||
            em == ConversationalEmotion.frustratedAngry ||
            em == ConversationalEmotion.stressedWorried) {
          count++;
        } else {
          break;
        }
      }
    }
    return count;
  }

  bool isCasualGreeting(String text) => _greetingRegex.hasMatch(text.trim());
  bool isCasualStatusQuery(String text) =>
      _statusQueryRegex.hasMatch(text.trim());
  bool isCuriosityPrompt(String text) => _curiosityRegex.hasMatch(text.trim());
  bool isFollowUpQuery(String text) => _followUpRegex.hasMatch(text.trim());

  bool _isHappyExcited(String text) {
    if (_negationRegex.hasMatch(text) &&
        RegExp(
          r'\b(happy|excited|good|great|winning|passed|pass|completed)\b',
        ).hasMatch(text)) {
      return false;
    }

    return RegExp(
      r'(\b(completed\s+my\s+project|finally\s+(did\s+it|finished|done|completed|solved)|'
      r'passed\s+(my\s+)?(\w+\s+)?(exam|test|interview)|got\s+(the\s+job|placed|promoted|an?\s+offer|another\s+.*?\boffer)|'
      r'received\s+(a\s+|an\s+)?(job\s+)?offer|job\s+offer|company\s+offer|gave\s+(me\s+)?(an?\s+)?offer|'
      r'another\s+company\s+(just\s+)?(called|selected|offered)|'
      r'another\s+company\s+selected\s+me|got\s+selected|company\s+selected\s+me|'
      r'we\s+won|i\s+won|project\s+complete\s+panniten|pass\s+(aayiten|paniten)|'
      r'exam\s+clear\s+kar\s+liya|job\s+mil\s+gayi|success|celebrate|so\s+happy|'
      r'super\s+happy|excited|thrilled|semma\s+happy|sandhosham|bohot\s+khush)\b|'
      r'சந்தோஷம்|மகிழ்ச்சி|வெற்றி|வாழ்த்துக்கள்|பாஸ்|'
      r'खुश|खुशी|जीत|पास|बधाई)',
    ).hasMatch(text);
  }

  bool _isMotivatedConfident(String text) {
    return RegExp(
      r'(\b(feeling\s+confident|ready\s+for\s+this|gonna\s+crush\s+it|going\s+to\s+ace|'
      r'motivated|determined|let\x27s\s+do\s+this|i\s+can\s+do\s+this|we\s+can\s+do\s+this|'
      r'naan\s+ready|pathukalam|thunivoda|himmat\s+hai|kar\s+dikhayenge)\b)',
      caseSensitive: false,
    ).hasMatch(text);
  }

  bool _isSadDisappointed(String text) {
    return RegExp(
      r'(\b(failed\s+(my\s+)?(\w+\s+)?(exam|test|interview|assessment)|fail\s+(aayiten|paniten|ho\s+gaya)|'
      r'lost\s+my\s+(job|pet|friend)|feeling\s+(down|sad|depressed|heartbroken|hopeless|low|tired)|'
      r'so\s+sad|heartbroken|crying|i\s+failed|nobody\s+cares|breakup|'
      r'don\x27?t\s+feel\s+(good|well)|not\s+feeling\s+(good|well)|rough\s+day|bad\s+day|'
      r'really\s+tired|so\s+tired|drained|burn(ed|t)\s+out|'
      r'rejected\s+(from|by|at)?|job\s+rejection|interview\s+rejection|got\s+rejected|'
      r'exhausted|tired\s+of\s+this|nothing\s+is\s+going\s+right|didn\x27t\s+get\s+selected|not\s+selected|'
      r'romba\s+kashtam|azhugai|manasu\s+seriyilla|romba\s+tired|kalappa|'
      r'bohot\s+dukhi|udaas|bahut\s+thak|thak\s+gaya|thak\s+gayi|thakan|'
      r'dil\s+toot\s+gaya|i\s+feel\s+terrible|miss\s+them)\b|'
      r'கஷ்டம்|தோல்வி|சோகம்|அழுகை|கவலை|'
      r'உदास|दुःखी|दुखी|फेल|रो\s+|निराश)',
    ).hasMatch(text);
  }

  bool _isFrustratedAngry(String text) {
    return RegExp(
      r'(\b(nothing\s+is\s+working|so\s+frustrated|frustrating|annoying|hate\s+this|'
      r'angry|so\s+mad|i\x27?m\s+mad|furious|pissed|losing\s+my\s+mind|'
      r'this\s+bug\s+is\s+driving\s+me\s+crazy|stupid\s+error|fed\s+up|sick\s+of\s+this|'
      r'code\s+broke|code\s+broken|app\s+crashed|test\s+failed|build\s+failed|pipeline\s+failed|build\s+pipeline|'
      r'kovam|kaduppa\s+irukku|erichal|gussa\s+aa\s+raha|dimag\s+kharab|'
      r'irritating|damn\s+it|why\s+does\s+nothing\s+work)\b|'
      r'கோபம்|எரிச்சல்|வேலை\s+செய்யல|'
      r'गुस्सा|परेशान|काम\s+नहीं\s+कर\s+रहा)',
    ).hasMatch(text);
  }

  bool _isConfused(String text) {
    return RegExp(
      r"(\b(don't\s+understand|do\s+not\s+understand|so\s+confused|confusing|makes\s+no\s+sense|"
      r"what\s+does\s+this\s+even\s+mean|lost|can't\s+wrap\s+my\s+head|puriyala|purila|"
      r"enna\s+solra\s+nu\s+purila|samajh\s+nahi\s+aa\s+raha|kuch\s+samajh\s+nahi\s+aaya)\b|"
      r'புரியல|புரியவில்லை|குழப்பம்|'
      r'समझ\s+नहीं|उलझन)',
    ).hasMatch(text);
  }

  bool _isStressedWorried(String text) {
    return RegExp(
      r'(\b(so\s+stressed|stressed\s+out|stressful|anxious|anxiety|panic|panicking|'
      r'worried\s+about|scared\s+i\s+will|too\s+much\s+pressure|overwhelmed|'
      r'bayama\s+irukku|tension\s+aa\s+irukku|bohot\s+tension|darr\s+lag\s+raha)\b|'
      r'பயம்|டென்ஷன்|'
      r'तनाव|चिंता|डर\s+लग)',
    ).hasMatch(text);
  }

  bool _isBored(String text) {
    return RegExp(
      r'(\b(bore\s+adik[u|t]dhu|bore\s+adik[u|t]thu|romba\s+bore|sema\s+bore|semma\s+bore|bored|so\s+bored|nothing\s+to\s+do|bore\s+ho\s+raha|'
      r'life\s+is\s+boring|boring\s+day)\b|'
      r'போரடிக்குது|போர்\s+அடிக்குது|ரொம்ப\s+போர்|'
      r'बोर\s+हो\s+रहा|बहुत\s+बोर)',
      caseSensitive: false,
    ).hasMatch(text);
  }

  bool _isCurious(String text) {
    if (_curiosityRegex.hasMatch(text)) return true;
    return RegExp(
      r'\b(why\s+does|how\s+does|wonder\s+why|fascinating|origin\s+of|curious\s+about|'
      r'how\s+was\s+it\s+invented|tell\s+me\s+about\s+the\s+universe)\b',
    ).hasMatch(text);
  }

  /// Determines the adaptive tone based on emotional context, AI mode, and companion preset.
  ConversationalTone resolveAdaptiveTone({
    required ConversationalEmotion emotion,
    required AiMode mode,
    CompanionPersonality? presetPersonality,
    ConversationalIntent? intent,
  }) {
    if (intent == ConversationalIntent.requestSerious) {
      return ConversationalTone.serious;
    }
    if (intent == ConversationalIntent.humorJoke) {
      return ConversationalTone.playful;
    }
    if (intent == ConversationalIntent.sarcasticRemark) {
      return ConversationalTone.caring;
    }
    if (intent == ConversationalIntent.conversationRecall) {
      return ConversationalTone.focused;
    }

    if (mode == AiMode.aiChat) {
      switch (emotion) {
        case ConversationalEmotion.frustratedAngry:
        case ConversationalEmotion.confused:
          return ConversationalTone.calm;
        case ConversationalEmotion.happyExcited:
        case ConversationalEmotion.motivatedConfident:
        case ConversationalEmotion.curious:
          return ConversationalTone.encouraging;
        case ConversationalEmotion.sadDisappointed:
        case ConversationalEmotion.stressedWorried:
          return ConversationalTone.caring;
        case ConversationalEmotion.bored:
        case ConversationalEmotion.neutral:
          return ConversationalTone.focused;
      }
    }

    switch (emotion) {
      case ConversationalEmotion.happyExcited:
        return ConversationalTone.cheerful;
      case ConversationalEmotion.motivatedConfident:
        return ConversationalTone.encouraging;
      case ConversationalEmotion.sadDisappointed:
        return ConversationalTone.caring;
      case ConversationalEmotion.frustratedAngry:
        return ConversationalTone.calm;
      case ConversationalEmotion.confused:
        return ConversationalTone.encouraging;
      case ConversationalEmotion.stressedWorried:
        return ConversationalTone.calm;
      case ConversationalEmotion.curious:
        return ConversationalTone.curious;
      case ConversationalEmotion.bored:
        return ConversationalTone.playful;
      case ConversationalEmotion.neutral:
        if (presetPersonality != null) {
          switch (presetPersonality) {
            case CompanionPersonality.cheerful:
              return ConversationalTone.cheerful;
            case CompanionPersonality.calm:
              return ConversationalTone.calm;
            case CompanionPersonality.analytical:
              return ConversationalTone.focused;
            case CompanionPersonality.playful:
              return ConversationalTone.playful;
          }
        }
        return ConversationalTone.cheerful;
    }
  }

  /// Resolves the response style given emotion, tone, and intent.
  ResponseStyle resolveResponseStyle({
    required ConversationalEmotion emotion,
    required ConversationalTone tone,
    required ConversationalIntent intent,
    required AiMode mode,
  }) {
    if (intent == ConversationalIntent.requestSerious) {
      return ResponseStyle.seriousFocused;
    }
    if (intent == ConversationalIntent.conversationRecall) {
      return ResponseStyle.conciseFact;
    }
    if (intent == ConversationalIntent.sarcasticRemark) {
      return ResponseStyle.gentleEmpathy;
    }
    if (intent == ConversationalIntent.decliningConversation) {
      return ResponseStyle.gracefulSpace;
    }
    if (intent == ConversationalIntent.humorJoke) {
      return ResponseStyle.playfulHumor;
    }
    if (intent == ConversationalIntent.seekingSimpleFact) {
      return ResponseStyle.conciseFact;
    }
    if (intent == ConversationalIntent.seekingDeepTechnical ||
        intent == ConversationalIntent.seekingPointerExplanation) {
      return ResponseStyle.detailedTechnical;
    }
    if (intent == ConversationalIntent.sharingAchievement ||
        intent == ConversationalIntent.positiveUpdateAfterNegative) {
      return ResponseStyle.warmCelebration;
    }
    if (intent == ConversationalIntent.expressingDistress) {
      return ResponseStyle.gentleEmpathy;
    }
    if (intent == ConversationalIntent.ventingFrustration) {
      return ResponseStyle.calmTroubleshooting;
    }
    if (mode == AiMode.aiChat) {
      return ResponseStyle.detailedTechnical;
    }
    return ResponseStyle.conciseCasual;
  }

  /// Constructs concise turn-by-turn guidance and speech metadata.
  ConversationalGuidance buildGuidance({
    required ConversationalEmotion emotion,
    required ConversationalTone tone,
    required AiMode mode,
    required String companionName,
    String? userQuery,
    List<ChatMessage>? recentTurns,
    CompanionPersonality? presetPersonality,
  }) {
    final queryText = userQuery ?? '';
    final intent = detectIntent(queryText, recentTurns: recentTurns);
    final responseStyle = resolveResponseStyle(
      emotion: emotion,
      tone: tone,
      intent: intent,
      mode: mode,
    );

    final isGreeting = isCasualGreeting(queryText);
    final isStatus = isCasualStatusQuery(queryText);
    final isCuriosity = isCuriosityPrompt(queryText);
    final isFollowUp = isFollowUpQuery(queryText);
    final isOngoing =
        recentTurns != null &&
        recentTurns.any((m) => m.sender == ChatSender.user);
    final isUncertain =
        emotion == ConversationalEmotion.neutral &&
        !isGreeting &&
        !isStatus &&
        !isCuriosity &&
        !isFollowUp &&
        intent == ConversationalIntent.generalQuery;

    String directive;
    VoiceEmotion speechEmotion = VoiceEmotion.neutral;
    SpeakingStyle speechStyle = SpeakingStyle.conversational;
    double speechPace = 1.0;
    double speechPitch = 1.0;
    bool noEmojis = intent == ConversationalIntent.constraintNoEmojis;

    if (intent == ConversationalIntent.constraintNoEmojis) {
      directive = '[Constraint: Use ZERO emojis; keep tone warm and natural.]';
      speechStyle = SpeakingStyle.conversational;
    } else if (intent == ConversationalIntent.requestSerious) {
      directive =
          '[Tone: Serious & Grounded. Drop humor and companion slang this turn.]';
      speechEmotion = VoiceEmotion.neutral;
      speechStyle = SpeakingStyle.formal;
      speechPace = 0.98;
    } else if (intent == ConversationalIntent.decliningConversation) {
      directive =
          '[Tone: Calm & Caring. Respect their boundary gracefully and concisely—no guilt-tripping or pressure.]';
      speechEmotion = VoiceEmotion.calm;
      speechStyle = SpeakingStyle.conversational;
      speechPace = 0.95;
    } else if (intent == ConversationalIntent.returningAfterGap) {
      directive =
          '[Tone: Warm Welcome. Welcome them back naturally without guilt-tripping.]';
      speechEmotion = VoiceEmotion.happy;
      speechStyle = SpeakingStyle.conversational;
      speechPace = 1.02;
    } else if (intent == ConversationalIntent.humorJoke) {
      directive =
          '[Tone: Playful & Witty. Match their joke with natural, clever banter.]';
      speechEmotion = VoiceEmotion.playful;
      speechStyle = SpeakingStyle.conversational;
      speechPace = 1.04;
      speechPitch = 1.03;
    } else if (intent == ConversationalIntent.conversationRecall) {
      directive =
          '[Recall Directive: Review the numbered turns in "Recent conversation:" above and state accurately what was asked/replied. If the requested turn was not asked, state clearly that only the shown turns have taken place. Never claim you cannot remember earlier turns in this chat.]';
      speechEmotion = VoiceEmotion.neutral;
      speechStyle = SpeakingStyle.informative;
      speechPace = 1.0;
    } else if (intent == ConversationalIntent.sarcasticRemark) {
      directive =
          '[Sarcasm / Indirect Meaning: The user is being ironic/frustrated. Respond with gentle understanding; Do NOT take sarcastic praise literally, do NOT celebrate.]';
      speechEmotion = VoiceEmotion.calm;
      speechStyle = SpeakingStyle.conversational;
      speechPace = 0.96;
    } else if (intent == ConversationalIntent.seekingPointerExplanation) {
      directive =
          '[Tone: Patient & Detailed Technical. Explain C pointers step-by-step using a simple house-address analogy.]';
      speechEmotion = VoiceEmotion.empathetic;
      speechStyle = SpeakingStyle.informative;
      speechPace = 0.96;
    } else if (intent == ConversationalIntent.positiveUpdateAfterNegative) {
      directive =
          '[Tone: Cheerful | Forward-looking Celebration. Celebrate the good news warmly; do NOT bring up or dwell on previous disappointments.]';
      speechEmotion = VoiceEmotion.happy;
      speechStyle = SpeakingStyle.conversational;
      speechPace = 1.05;
      speechPitch = 1.04;
    } else if (mode == AiMode.companion) {
      switch (emotion) {
        case ConversationalEmotion.happyExcited:
          directive =
              '[Tone: Cheerful & Celebrating. Celebrate their good news warmly and naturally.]';
          speechEmotion = VoiceEmotion.happy;
          speechStyle = SpeakingStyle.conversational;
          speechPace = 1.05;
          speechPitch = 1.04;
          break;

        case ConversationalEmotion.motivatedConfident:
          directive =
              '[Tone: Encouraging & Confident. Match their momentum naturally without lecturing.]';
          speechEmotion = VoiceEmotion.excited;
          speechStyle = SpeakingStyle.conversational;
          speechPace = 1.03;
          speechPitch = 1.02;
          break;

        case ConversationalEmotion.sadDisappointed:
          directive =
              '[Tone: Caring & Empathetic. Acknowledge their hurt gently without toxic positivity or unsolicited lecturing.]';
          speechEmotion = VoiceEmotion.sad;
          speechStyle = SpeakingStyle.conversational;
          speechPace = 0.94;
          speechPitch = 0.96;
          break;

        case ConversationalEmotion.frustratedAngry:
          directive =
              '[Tone: Calm & Supportive. Validate their frustration steadily without interrogating or reciting generic breathing advice.]';
          speechEmotion = VoiceEmotion.calm;
          speechStyle = SpeakingStyle.conversational;
          speechPace = 0.98;
          speechPitch = 0.98;
          break;

        case ConversationalEmotion.confused:
          directive =
              '[Tone: Patient & Encouraging. Break the concept down step-by-step with a simple analogy.]';
          speechEmotion = VoiceEmotion.empathetic;
          speechStyle = SpeakingStyle.conversational;
          speechPace = 0.96;
          speechPitch = 1.0;
          break;

        case ConversationalEmotion.stressedWorried:
          directive =
              '[Tone: Calm & Reassuring. Offer steady comfort one step at a time without generic breathing drills.]';
          speechEmotion = VoiceEmotion.calm;
          speechStyle = SpeakingStyle.conversational;
          speechPace = 0.94;
          speechPitch = 0.97;
          break;

        case ConversationalEmotion.curious:
          directive =
              '[Tone: Curious & Engaging. Share a clear, concise, fascinating answer.]';
          speechEmotion = VoiceEmotion.excited;
          speechStyle = SpeakingStyle.storytelling;
          speechPace = 1.02;
          speechPitch = 1.02;
          break;

        case ConversationalEmotion.bored:
          directive =
              '[Tone: Playful & Lighthearted. Chat with fun friend banter or a relatable remark—avoid generic movie/game checklists.]';
          speechEmotion = VoiceEmotion.playful;
          speechStyle = SpeakingStyle.conversational;
          speechPace = 1.03;
          speechPitch = 1.02;
          break;

        case ConversationalEmotion.neutral:
          if (intent == ConversationalIntent.seekingDeepTechnical) {
            directive =
                '[Tone: Focused | Detailed Technical. Give a clear, structured Markdown explanation with examples.]';
            speechEmotion = VoiceEmotion.neutral;
            speechStyle = SpeakingStyle.informative;
          } else if (intent == ConversationalIntent.seekingSimpleFact) {
            directive =
                '[Tone: Direct | Concise Fact. Answer in 1-2 clear sentences without filler.]';
            speechEmotion = VoiceEmotion.neutral;
          } else if (isGreeting) {
            if (isOngoing) {
              directive =
                  '[Flow: Ongoing Chat. Reply naturally without repeating a greeting.]';
            } else {
              directive =
                  '[Flow: Casual Greeting. Give a warm, brief 1-2 sentence greeting.]';
            }
            speechEmotion = VoiceEmotion.happy;
          } else if (isStatus) {
            directive =
                '[Flow: Status Query. Reply warmly and playfully without claiming human activities.]';
            speechEmotion = VoiceEmotion.playful;
          } else if (isCuriosity) {
            directive =
                '[Flow: Fact Sharing. Share one interesting fact concisely.]';
            speechEmotion = VoiceEmotion.playful;
          } else if (isFollowUp) {
            directive =
                '[Flow: Follow-up. Resolve references from recent history and continue naturally.]';
            speechEmotion = VoiceEmotion.neutral;
          } else {
            if (isUncertain) {
              directive =
                  '[Tone: Friendly Companion. Be warm and listen receptively without assuming emotion.]';
            } else {
              directive =
                  '[Tone: Friendly Companion. Be warm, natural, and concise.]';
            }
            speechEmotion = VoiceEmotion.neutral;
          }
          if (intent != ConversationalIntent.seekingDeepTechnical) {
            speechStyle = SpeakingStyle.conversational;
          }
          speechPace = 1.0;
          speechPitch = 1.0;
          break;
      }
      final consecutiveNegatives = countConsecutiveNegativeTurns(recentTurns);
      if (consecutiveNegatives >= 2 &&
          (emotion == ConversationalEmotion.sadDisappointed ||
              emotion == ConversationalEmotion.frustratedAngry ||
              emotion == ConversationalEmotion.stressedWorried) &&
          intent != ConversationalIntent.positiveUpdateAfterNegative &&
          intent != ConversationalIntent.conversationRecall) {
        directive =
            '$directive\n[Continuity: Consecutive setbacks. Offer quiet, gentle presence without repeating scripted sympathy formulas or unsolicited advice.]';
      }
    } else {
      // AI Chat Mode directives
      speechStyle = SpeakingStyle.informative;
      switch (emotion) {
        case ConversationalEmotion.frustratedAngry:
        case ConversationalEmotion.confused:
          directive =
              '[Tone: Calm & Patient. Acknowledge difficulty briefly and explain clearly step-by-step.]';
          speechEmotion = VoiceEmotion.calm;
          break;
        case ConversationalEmotion.happyExcited:
        case ConversationalEmotion.motivatedConfident:
          directive =
              '[Tone: Encouraging & Focused. Acknowledge briefly, then give technical guidance.]';
          speechEmotion = VoiceEmotion.happy;
          break;
        case ConversationalEmotion.sadDisappointed:
        case ConversationalEmotion.stressedWorried:
          directive =
              '[Tone: Calm & Respectful. Keep the answer structured and focused without unsolicited counseling.]';
          speechEmotion = VoiceEmotion.calm;
          break;
        case ConversationalEmotion.curious:
        case ConversationalEmotion.bored:
        case ConversationalEmotion.neutral:
          if (intent == ConversationalIntent.conversationRecall) {
            directive =
                '[Tone: Direct | Recall. Review the numbered turns in "Recent conversation:" above and answer accurately.]';
            speechEmotion = VoiceEmotion.neutral;
            speechStyle = SpeakingStyle.informative;
          } else if (intent == ConversationalIntent.seekingDeepTechnical) {
            directive =
                '[Tone: Focused | Detailed Technical. Give a structured Markdown explanation with accurate examples.]';
            speechEmotion = VoiceEmotion.neutral;
            speechStyle = SpeakingStyle.informative;
          } else if (intent == ConversationalIntent.seekingSimpleFact) {
            directive =
                '[Tone: Direct | Concise Fact. Deliver an accurate factual answer concisely.]';
          } else if (isFollowUp) {
            directive =
                '[Tone: Technical Follow-up. Answer directly from prior context without repeating earlier explanations.]';
          } else {
            directive =
                '[Tone: Focused & Professional. Deliver a direct, structured answer.]';
          }
          speechEmotion = VoiceEmotion.neutral;
          break;
      }
    }

    final speechMetadata = ExpressiveSpeechMetadata(
      emotion: speechEmotion,
      style: speechStyle,
      pace: speechPace,
      pitch: speechPitch,
      deliveryNote:
          'Tone: ${tone.name}, Emotion: ${emotion.name}, Style: ${responseStyle.name}',
    );

    return ConversationalGuidance(
      emotion: emotion,
      tone: tone,
      responseStyle: responseStyle,
      intent: intent,
      shortDirective: directive,
      speechMetadata: speechMetadata,
      noEmojis: noEmojis,
      isUncertain: isUncertain,
    );
  }
}
