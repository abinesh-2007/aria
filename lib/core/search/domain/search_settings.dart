/// Selects which transport backend ARIA uses for live web search.
enum SearchProviderMode {
  searchMobFallback(
    'SearchMob (Dev Fallback)',
    'Uses the local SearchMob service on 127.0.0.1:8787',
  ),
  builtInExperimental(
    'Built-in Search (Experimental)',
    'Uses ARIA built-in Wikipedia and GDELT providers directly over HTTPS',
  ),
  embeddedSearchMobExperimental(
    'Embedded SearchMob (Dev)',
    'Runs the SearchMob engine internally inside ARIA (private dev AGPL build)',
  );

  final String displayName;
  final String description;

  const SearchProviderMode(this.displayName, this.description);
}

/// Mode governing when web search should be executed.
enum SearchRoutingMode {
  /// Aria automatically detects when questions require current or live online information.
  automatic(
    'Automatic',
    'Searches automatically when current information is required',
  ),

  /// Aria only searches when the user explicitly triggers "Search Web".
  manualOnly(
    'Manual Only',
    'Aria searches only when explicitly requested by user',
  ),

  /// No SearchMob requests are executed.
  disabled('Disabled', 'No SearchMob requests are executed');

  final String displayName;
  final String description;

  const SearchRoutingMode(this.displayName, this.description);

  String get label => displayName;
}

/// User-controlled configuration for the optional local SearchMob service.
class SearchSettings {
  /// Master toggle for web search capabilities. Default is disabled.
  final bool isEnabled;

  /// Local loopback port where the SearchMob service is listening (e.g. 8787).
  /// Must be between [minPort] and [maxPort].
  final int port;

  /// Routing behavior for search triggers.
  final SearchRoutingMode routingMode;

  /// Maximum number of search result snippets passed to Gemma (1 to 5, default 3).
  final int maxResults;

  /// Whether Strict On-Device Only Mode is active, preventing external web queries.
  final bool strictOnDeviceOnly;

  /// Optional explicitly configured default city for location-dependent queries (e.g. weather).
  final String? defaultCity;

  /// Selected search provider transport (defaults to SearchMob dev fallback until P5.3).
  final SearchProviderMode providerMode;

  /// Optional identified User-Agent for live Wikimedia API requests (e.g. `Aria/1.0 (https://...)`).
  /// Live Wikimedia requests remain disabled until a valid User-Agent is configured.
  final String? wikimediaUserAgent;

  const SearchSettings({
    this.isEnabled = true,
    this.port = defaultPort,
    this.routingMode = SearchRoutingMode.automatic,
    this.maxResults = defaultMaxResults,
    this.strictOnDeviceOnly = false,
    this.defaultCity,
    this.providerMode = SearchProviderMode.searchMobFallback,
    this.wikimediaUserAgent,
  });

  static const int defaultPort = 8787;
  static const int minPort = 1024;
  static const int maxPort = 65535;

  static const int defaultMaxResults = 3;
  static const int minMaxResults = 1;
  static const int absoluteMaxResults = 5;

  /// Returns true if [candidatePort] is a valid user-space TCP port.
  static bool isValidPort(int candidatePort) {
    return candidatePort >= minPort && candidatePort <= maxPort;
  }

  /// Returns a validated port, clamping or falling back to [defaultPort].
  static int sanitizePort(int? candidatePort) {
    if (candidatePort == null || !isValidPort(candidatePort)) {
      return defaultPort;
    }
    return candidatePort;
  }

  /// Returns a validated max results count between [minMaxResults] and [absoluteMaxResults].
  static int sanitizeMaxResults(int? candidate) {
    if (candidate == null) return defaultMaxResults;
    return candidate.clamp(minMaxResults, absoluteMaxResults);
  }

  SearchSettings copyWith({
    bool? isEnabled,
    int? port,
    SearchRoutingMode? routingMode,
    int? maxResults,
    bool? strictOnDeviceOnly,
    String? defaultCity,
    bool clearDefaultCity = false,
    SearchProviderMode? providerMode,
    String? wikimediaUserAgent,
    bool clearWikimediaUserAgent = false,
  }) {
    return SearchSettings(
      isEnabled: isEnabled ?? this.isEnabled,
      port: sanitizePort(port ?? this.port),
      routingMode: routingMode ?? this.routingMode,
      maxResults: sanitizeMaxResults(maxResults ?? this.maxResults),
      strictOnDeviceOnly: strictOnDeviceOnly ?? this.strictOnDeviceOnly,
      defaultCity: clearDefaultCity ? null : (defaultCity ?? this.defaultCity),
      providerMode: providerMode ?? this.providerMode,
      wikimediaUserAgent: clearWikimediaUserAgent
          ? null
          : (wikimediaUserAgent ?? this.wikimediaUserAgent),
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'isEnabled': isEnabled,
      'port': port,
      'routingMode': routingMode.name,
      'maxResults': maxResults,
      'strictOnDeviceOnly': strictOnDeviceOnly,
      if (defaultCity != null) 'defaultCity': defaultCity,
      'providerMode': providerMode.name,
      if (wikimediaUserAgent != null && wikimediaUserAgent!.trim().isNotEmpty)
        'wikimediaUserAgent': wikimediaUserAgent!.trim(),
    };
  }

  factory SearchSettings.fromJson(Map<String, dynamic> json) {
    final rawMode = json['routingMode'] as String?;
    final mode = SearchRoutingMode.values.firstWhere(
      (m) => m.name == rawMode,
      orElse: () => SearchRoutingMode.automatic,
    );
    final rawProviderMode = json['providerMode'] as String?;
    final providerMode = SearchProviderMode.values.firstWhere(
      (p) => p.name == rawProviderMode,
      orElse: () => SearchProviderMode.searchMobFallback,
    );

    return SearchSettings(
      isEnabled: json['isEnabled'] as bool? ?? true,
      port: sanitizePort(json['port'] as int?),
      routingMode: mode,
      maxResults: sanitizeMaxResults(json['maxResults'] as int?),
      strictOnDeviceOnly: json['strictOnDeviceOnly'] as bool? ?? false,
      defaultCity: json['defaultCity'] as String?,
      providerMode: providerMode,
      wikimediaUserAgent: json['wikimediaUserAgent'] as String?,
    );
  }
}
