import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../data/composite_aria_search_provider.dart';
import '../data/embedded_searchmob_provider.dart';
import '../data/gdelt_news_search_provider.dart';
import '../data/official_news_feed_provider.dart';
import '../data/search_mob_client.dart';
import '../data/searchmob_aria_search_provider.dart';
import '../data/source_page_reader.dart';
import '../data/search_settings_repository.dart';
import '../data/wikimedia_search_provider.dart';
import '../domain/aria_search_provider.dart';
import '../domain/search_mob_result.dart';
import '../domain/search_settings.dart';

/// Connection verification state for SearchMob.
enum SearchConnectionStatus {
  notConfigured('Not tested'),
  disconnected('Disconnected'),
  connecting('Connecting...'),
  connected('Connected'),
  searchAvailable('Search available'),
  noResults('Search returned no results'),
  serviceUnavailable('Search service unavailable'),
  invalidResponse('Invalid response'),
  timedOut('Request timed out');

  final String label;
  const SearchConnectionStatus(this.label);
}

/// Container for the current connection testing status and feedback message.
class SearchConnectionState {
  final SearchConnectionStatus status;
  final String? message;
  final int? testedPort;
  final DateTime? testedAt;
  final DateTime? lastSuccessAt;
  final String? lastError;
  final String? testedEndpoint;

  const SearchConnectionState({
    this.status = SearchConnectionStatus.notConfigured,
    this.message,
    this.testedPort,
    this.testedAt,
    this.lastSuccessAt,
    this.lastError,
    this.testedEndpoint,
  });

  bool get isChecking => status == SearchConnectionStatus.connecting;
  bool get isConnected =>
      status == SearchConnectionStatus.connected ||
      status == SearchConnectionStatus.searchAvailable ||
      status == SearchConnectionStatus.noResults;
  bool get isSearchAvailable =>
      status == SearchConnectionStatus.searchAvailable;
  bool get isUnavailable =>
      status == SearchConnectionStatus.serviceUnavailable ||
      status == SearchConnectionStatus.invalidResponse ||
      status == SearchConnectionStatus.timedOut ||
      status == SearchConnectionStatus.disconnected;

  SearchConnectionState copyWith({
    SearchConnectionStatus? status,
    String? message,
    int? testedPort,
    DateTime? testedAt,
    DateTime? lastSuccessAt,
    String? lastError,
    String? testedEndpoint,
  }) {
    return SearchConnectionState(
      status: status ?? this.status,
      message: message ?? this.message,
      testedPort: testedPort ?? this.testedPort,
      testedAt: testedAt ?? this.testedAt,
      lastSuccessAt: lastSuccessAt ?? this.lastSuccessAt,
      lastError: lastError ?? this.lastError,
      testedEndpoint: testedEndpoint ?? this.testedEndpoint,
    );
  }
}

/// State notifier managing user SearchMob preferences.
class SearchSettingsNotifier extends Notifier<SearchSettings> {
  late final SearchSettingsRepository _repository;
  bool _disposed = false;
  bool _hasLocalUpdate = false;

  @override
  SearchSettings build() {
    _disposed = false;
    _hasLocalUpdate = false;
    ref.onDispose(() => _disposed = true);
    _repository = ref.read(searchSettingsRepositoryProvider);
    _loadFromRepository();
    return const SearchSettings();
  }

  Future<void> _loadFromRepository() async {
    final loaded = await _repository.loadSettings();
    if (!_disposed && !_hasLocalUpdate) {
      state = loaded;
    }
  }

  Future<void> setEnabled(bool enabled) async {
    _hasLocalUpdate = true;
    final updated = state.copyWith(
      isEnabled: enabled,
      routingMode: enabled && state.routingMode == SearchRoutingMode.disabled
          ? SearchRoutingMode.automatic
          : (!enabled ? SearchRoutingMode.disabled : state.routingMode),
    );
    state = updated;
    await _repository.saveSettings(updated);
    ref.read(searchConnectionProvider.notifier).reset();
  }

  Future<bool> setPort(int port, {bool resetConnection = true}) async {
    if (!SearchSettings.isValidPort(port)) return false;
    _hasLocalUpdate = true;
    final updated = state.copyWith(port: port);
    state = updated;
    await _repository.saveSettings(updated);
    if (resetConnection) {
      ref.read(searchConnectionProvider.notifier).reset();
    }
    return true;
  }

  Future<void> setRoutingMode(SearchRoutingMode mode) async {
    _hasLocalUpdate = true;
    final updated = state.copyWith(
      routingMode: mode,
      isEnabled: mode != SearchRoutingMode.disabled,
    );
    state = updated;
    await _repository.saveSettings(updated);
    ref.read(searchConnectionProvider.notifier).reset();
  }

  Future<void> setMaxResults(int count) async {
    final updated = state.copyWith(maxResults: count);
    state = updated;
    await _repository.saveSettings(updated);
  }

  Future<void> setStrictOnDeviceOnly(bool strict) async {
    _hasLocalUpdate = true;
    ref.read(searchConnectionProvider.notifier).reset();
    final updated = state.copyWith(strictOnDeviceOnly: strict);
    state = updated;
    await _repository.saveSettings(updated);
  }

  Future<void> setProviderMode(SearchProviderMode mode) async {
    _hasLocalUpdate = true;
    ref.read(searchConnectionProvider.notifier).reset();
    final updated = state.copyWith(providerMode: mode);
    state = updated;
    await _repository.saveSettings(updated);
  }

  Future<void> setWikimediaUserAgent(String? userAgent) async {
    _hasLocalUpdate = true;
    final trimmed = userAgent?.trim();
    final updated = (trimmed == null || trimmed.isEmpty)
        ? state.copyWith(clearWikimediaUserAgent: true)
        : state.copyWith(wikimediaUserAgent: trimmed);
    state = updated;
    await _repository.saveSettings(updated);
  }

  Future<void> updateSettings(SearchSettings newSettings) async {
    state = newSettings;
    await _repository.saveSettings(newSettings);
  }

  Future<void> resetToDefaults() async {
    const defaults = SearchSettings();
    state = defaults;
    await _repository.resetSettings();
  }
}

/// Riverpod provider for SearchSettings state.
final searchSettingsProvider =
    NotifierProvider<SearchSettingsNotifier, SearchSettings>(() {
      return SearchSettingsNotifier();
    });

/// State notifier for testing loopback SearchMob connection.
class SearchConnectionNotifier extends Notifier<SearchConnectionState> {
  int _checkId = 0;
  SearchMobClient get _client => ref.read(searchMobClientProvider);

  @override
  SearchConnectionState build() {
    ref.onDispose(() {
      _checkId++;
    });
    return const SearchConnectionState();
  }

  /// Verifies connectivity to the configured SearchMob port.
  Future<SearchMobResult> testConnection(int port) async {
    final checkId = ++_checkId;
    final settings = ref.read(searchSettingsProvider);
    if (settings.strictOnDeviceOnly) {
      final now = DateTime.now();
      state = SearchConnectionState(
        status: SearchConnectionStatus.serviceUnavailable,
        testedPort: port,
        testedAt: now,
        message:
            'Search connection test blocked: Strict On-Device Only Mode is active.',
      );
      return SearchMobResult.unavailable(
        'Search connection test blocked: Strict On-Device Only Mode is active.',
      );
    }

    if (settings.providerMode != SearchProviderMode.searchMobFallback) {
      state = state.copyWith(
        status: SearchConnectionStatus.connecting,
        testedPort: port,
        message: 'Checking Built-in Search providers...',
      );
      final provider = ref.read(ariaSearchProvider);
      final available = await provider.checkAvailability();
      if (checkId != _checkId) return SearchMobResult.empty();
      final now = DateTime.now();
      if (available) {
        state = SearchConnectionState(
          status: SearchConnectionStatus.searchAvailable,
          testedAt: now,
          lastSuccessAt: now,
          testedEndpoint: provider.id,
          message: 'Built-in Search ready (SearchMob not required).',
        );
        return SearchMobResult.empty(endpoint: provider.id);
      } else {
        state = SearchConnectionState(
          status: SearchConnectionStatus.serviceUnavailable,
          testedAt: now,
          lastError: 'Built-in Search unavailable.',
          message: 'Built-in Search unavailable.',
        );
        return SearchMobResult.unavailable('Built-in Search unavailable.');
      }
    }

    state = state.copyWith(
      status: SearchConnectionStatus.connecting,
      testedPort: port,
      message: 'Checking SearchMob on 127.0.0.1:$port...',
    );

    final result = await _client.testConnection(port: port);
    if (checkId != _checkId) return result;
    final now = DateTime.now();

    if (result.status == SearchMobStatus.healthy) {
      state = SearchConnectionState(
        status: SearchConnectionStatus.connected,
        testedPort: port,
        testedAt: now,
        lastSuccessAt: now,
        testedEndpoint: '/healthz',
        message:
            'SearchMob is running. Online search availability has not been tested.',
      );
      await ref
          .read(searchSettingsProvider.notifier)
          .setPort(port, resetConnection: false);
    } else if (result.status == SearchMobStatus.success &&
        result.results.isNotEmpty) {
      state = SearchConnectionState(
        status: SearchConnectionStatus.searchAvailable,
        testedPort: port,
        testedAt: now,
        lastSuccessAt: now,
        testedEndpoint: result.endpoint ?? SearchMobClient.preferredEndpoint,
        message:
            'SearchMob active on port $port: live search is returning verified results.',
      );
      await ref
          .read(searchSettingsProvider.notifier)
          .setPort(port, resetConnection: false);
    } else if (result.status == SearchMobStatus.empty ||
        (result.status == SearchMobStatus.success && result.results.isEmpty)) {
      state = SearchConnectionState(
        status: SearchConnectionStatus.noResults,
        testedPort: port,
        testedAt: now,
        lastSuccessAt: now,
        testedEndpoint: result.endpoint ?? SearchMobClient.preferredEndpoint,
        message:
            'SearchMob responding on port $port, but test search returned 0 results. Upstream engines may be empty or offline.',
      );
      await ref
          .read(searchSettingsProvider.notifier)
          .setPort(port, resetConnection: false);
    } else if (result.status == SearchMobStatus.timeout) {
      final msg = result.errorMessage ?? 'Request timed out on port $port';
      state = SearchConnectionState(
        status: SearchConnectionStatus.timedOut,
        testedPort: port,
        testedAt: now,
        lastError: msg,
        message:
            'Connection timed out on port $port after 8s. SearchMob is slow or unresponsive.',
      );
    } else if (result.status == SearchMobStatus.invalidResponse) {
      final code = result.statusCode;
      String detailedMsg;
      if (code == 404) {
        detailedMsg =
            'Wrong endpoint on port $port (HTTP 404). Neither /api/search nor /search found.';
      } else if (code == 502 || code == 503) {
        detailedMsg =
            'SearchMob reachable, but upstream search engines are unavailable (HTTP $code). Check device internet.';
      } else {
        detailedMsg =
            result.errorMessage ?? 'Invalid response received from port $port.';
      }
      state = SearchConnectionState(
        status: SearchConnectionStatus.invalidResponse,
        testedPort: port,
        testedAt: now,
        lastError: detailedMsg,
        message: detailedMsg,
      );
    } else {
      // Unavailable
      final msg =
          result.errorMessage ??
          'SearchMob is not running on port $port (Connection refused).';
      state = SearchConnectionState(
        status: SearchConnectionStatus.serviceUnavailable,
        testedPort: port,
        testedAt: now,
        lastError: msg,
        message: msg,
      );
    }

    return result;
  }

  void reset() {
    _checkId++;
    state = const SearchConnectionState();
  }
}

/// Riverpod provider for SearchMob connectivity test state.
final searchConnectionProvider =
    NotifierProvider<SearchConnectionNotifier, SearchConnectionState>(() {
      return SearchConnectionNotifier();
    });

/// Riverpod provider for the SearchMob client instance.
final searchMobClientProvider = Provider<SearchMobClient>((ref) {
  return const SearchMobClient();
});

/// Riverpod provider for the safe SourcePageReader instance.
final sourcePageReaderProvider = Provider<SourcePageReader>((ref) {
  return const SourcePageReader();
});

/// Unified [AriaSearchProvider] selector honoring [SearchSettings.providerMode].
final ariaSearchProvider = Provider<AriaSearchProvider>((ref) {
  final settings = ref.watch(searchSettingsProvider);
  if (settings.providerMode == SearchProviderMode.embeddedSearchMobExperimental) {
    return EmbeddedSearchMobProvider();
  }
  if (settings.providerMode == SearchProviderMode.builtInExperimental) {
    final ua = settings.wikimediaUserAgent?.trim();
    final hasValidUa = ua != null && ua.isNotEmpty && ua.contains('/');
    return CompositeAriaSearchProvider(
      wikimediaProvider: WikimediaSearchProvider(
        userAgent: ua,
        allowLiveNetwork: hasValidUa,
      ),
      gdeltProvider: GdeltNewsSearchProvider(),
      officialNewsProvider: OfficialNewsFeedProvider(),
    );
  }
  final mobClient = ref.watch(searchMobClientProvider);
  return SearchMobAriaSearchProvider(client: mobClient, port: settings.port);
});
