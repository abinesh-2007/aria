import 'dart:io';

/// Immutable domain model representing a single validated, deduplicated search result
/// retrieved from the local SearchMob microservice.
class SearchResult {
  /// 1-based index for clean citations (e.g. [1], [2]).
  final int index;

  /// Result page title, trimmed to at most [maxTitleLength] characters.
  final String title;

  /// Public HTTPS web page URL.
  final String url;

  /// Extracted context snippet, trimmed to at most [maxSnippetLength] characters.
  final String snippet;

  /// Search engine origin (e.g. 'google', 'duckduckgo', 'bing', 'searchmob').
  final String? engine;

  /// Publication date string if provided by search metadata.
  final String? publishedDate;

  /// Timestamp when this result was fetched.
  final DateTime? retrievedAt;

  /// Relevance score (0.0 to 1.0).
  final double? relevanceScore;

  /// True when this result only carries headline/domain discovery metadata
  /// (e.g. GDELT news index) and full article text was not fetched.
  final bool isHeadlineOnly;

  /// True when [publishedDate] is a discovery/observation timestamp rather than
  /// a publisher-confirmed publication date.
  final bool isDiscoveredTimestamp;

  /// Optional human-readable attribution notice (e.g. Wikipedia CC BY-SA 4.0).
  final String? attributionText;

  /// Optional license or source policy URL.
  final String? licenseUrl;

  const SearchResult({
    required this.index,
    required this.title,
    required this.url,
    required this.snippet,
    this.engine,
    this.publishedDate,
    this.retrievedAt,
    this.relevanceScore,
    this.isHeadlineOnly = false,
    this.isDiscoveredTimestamp = false,
    this.attributionText,
    this.licenseUrl,
  });

  /// Stable source identifier for citation brackets (e.g. '[1]', '[2]').
  String get id => '[$index]';

  /// Extracts a clean host domain for display (e.g. 'thehindu.com', 'wikipedia.org').
  String get domain {
    final uri = Uri.tryParse(url.trim());
    if (uri == null || uri.host.isEmpty) return 'web';
    var host = uri.host.toLowerCase();
    if (host.startsWith('www.')) {
      host = host.substring(4);
    }
    return host;
  }

  /// Maximum allowed title characters.
  static const int maxTitleLength = 120;

  /// Maximum allowed snippet characters.
  static const int maxSnippetLength = 700;

  /// Maximum number of search results passed to the model.
  static const int defaultMaxResults = 5;

  /// Validates that a raw URL is safe and appropriate for public search citations.
  ///
  /// Criteria:
  /// 1. Must parse as a valid URI.
  /// 2. Scheme must be strictly HTTPS (case-insensitive).
  /// 3. Cannot contain credentials in userInfo (e.g. `user:pass@host`).
  /// 4. Host must be non-empty and cannot be `localhost` or local pseudo-domains.
  /// 5. Cannot be a loopback, private, link-local, multicast, or reserved IP address (IPv4 or IPv6).
  ///    IP ranges are validated via exact numerical octet/byte inspection, not simplistic string prefixes.
  static bool isValidSourceUrl(String rawUrl) {
    final trimmed = rawUrl.trim();
    if (trimmed.isEmpty) return false;

    final uri = Uri.tryParse(trimmed);
    if (uri == null || !uri.hasScheme || !uri.hasAuthority) return false;

    // Reject non-HTTPS schemes (http, ftp, file, javascript, data, intent)
    if (uri.scheme.toLowerCase() != 'https') return false;

    // Reject URLs with embedded credentials (user:pass@host)
    if (uri.userInfo.isNotEmpty) return false;

    final rawHost = uri.host.trim();
    if (rawHost.isEmpty) return false;

    final hostLower = rawHost.toLowerCase();

    // Reject localhost and local domain suffixes
    if (hostLower == 'localhost' ||
        hostLower.endsWith('.localhost') ||
        hostLower.endsWith('.local') ||
        hostLower.endsWith('.internal') ||
        hostLower.endsWith('.lan') ||
        hostLower.endsWith('.home') ||
        hostLower.endsWith('.corp')) {
      return false;
    }

    // Strip IPv6 square brackets if present
    final cleanHost = (hostLower.startsWith('[') && hostLower.endsWith(']'))
        ? hostLower.substring(1, hostLower.length - 1)
        : hostLower;

    // Check if the host is an IP address
    final ip = InternetAddress.tryParse(cleanHost);
    if (ip != null) {
      if (ip.type == InternetAddressType.IPv4) {
        if (!_isPublicIpv4(ip.rawAddress)) return false;
      } else if (ip.type == InternetAddressType.IPv6) {
        if (!_isPublicIpv6(ip.rawAddress, ip.isLoopback, ip.isLinkLocal)) {
          return false;
        }
      }
    } else {
      // Must look like a valid domain with at least one dot (e.g. example.com)
      if (!hostLower.contains('.')) return false;
      // Cannot contain whitespace or illegal domain characters
      if (hostLower.contains(' ') ||
          hostLower.startsWith('.') ||
          hostLower.endsWith('.')) {
        return false;
      }
    }

    return true;
  }

  /// Numerical verification of public IPv4 addresses according to RFC 1918, RFC 3927, RFC 5737, etc.
  static bool _isPublicIpv4(List<int> bytes) {
    if (bytes.length != 4) return false;
    final b0 = bytes[0];
    final b1 = bytes[1];

    // 0.0.0.0/8 (Current network / "this host")
    if (b0 == 0) return false;

    // 10.0.0.0/8 (Private-Use RFC 1918)
    if (b0 == 10) return false;

    // 100.64.0.0/10 (Shared Address Space / CGN RFC 6598: 100.64.0.0 - 100.127.255.255)
    if (b0 == 100 && (b1 >= 64 && b1 <= 127)) return false;

    // 127.0.0.0/8 (Loopback RFC 1122)
    if (b0 == 127) return false;

    // 169.254.0.0/16 (Link-Local RFC 3927)
    if (b0 == 169 && b1 == 254) return false;

    // 172.16.0.0/12 (Private-Use RFC 1918: 172.16.0.0 - 172.31.255.255)
    if (b0 == 172 && (b1 >= 16 && b1 <= 31)) return false;

    // 192.0.0.0/24 (IETF Protocol Assignments RFC 6890)
    if (b0 == 192 && b1 == 0 && bytes[2] == 0) return false;

    // 192.0.2.0/24 (TEST-NET-1 RFC 5737)
    if (b0 == 192 && b1 == 0 && bytes[2] == 2) return false;

    // 192.168.0.0/16 (Private-Use RFC 1918)
    if (b0 == 192 && b1 == 168) return false;

    // 198.18.0.0/15 (Benchmarking RFC 2544: 198.18.0.0 - 198.19.255.255)
    if (b0 == 198 && (b1 == 18 || b1 == 19)) return false;

    // 198.51.100.0/24 (TEST-NET-2 RFC 5737)
    if (b0 == 198 && b1 == 51 && bytes[2] == 100) return false;

    // 203.0.113.0/24 (TEST-NET-3 RFC 5737)
    if (b0 == 203 && b1 == 0 && bytes[2] == 113) return false;

    // 224.0.0.0/4 (Multicast RFC 5771: 224.0.0.0 - 239.255.255.255)
    // 240.0.0.0/4 (Reserved RFC 1112: 240.0.0.0 - 255.255.255.254)
    // 255.255.255.255 (Limited Broadcast)
    if (b0 >= 224) return false;

    return true;
  }

  /// Numerical verification of public IPv6 addresses according to RFC 4291, RFC 4193, RFC 6052, etc.
  static bool _isPublicIpv6(
    List<int> bytes,
    bool isLoopback,
    bool isLinkLocal,
  ) {
    if (bytes.length != 16) return false;

    // Loopback ::1
    if (isLoopback) return false;

    // Unspecified :: (all zeros)
    if (bytes.every((b) => b == 0)) return false;

    // Link-Local fe80::/10 (first byte 0xfe, second byte high bits 10 -> 0x80..0xbf)
    if (isLinkLocal || (bytes[0] == 0xfe && (bytes[1] & 0xc0) == 0x80)) {
      return false;
    }

    // Unique Local fc00::/7 (RFC 4193: first byte 0xfc or 0xfd)
    if ((bytes[0] & 0xfe) == 0xfc) return false;

    // Multicast ff00::/8 (first byte 0xff)
    if (bytes[0] == 0xff) return false;

    // IPv4-mapped IPv6: ::ffff:a.b.c.d (first 10 bytes 0, bytes 10 and 11 are 0xff)
    final isIpv4Mapped =
        bytes.take(10).every((b) => b == 0) &&
        bytes[10] == 0xff &&
        bytes[11] == 0xff;
    if (isIpv4Mapped) {
      final ipv4Bytes = bytes.sublist(12, 16);
      return _isPublicIpv4(ipv4Bytes);
    }

    // IPv4-compatible IPv6 (deprecated): ::a.b.c.d (first 12 bytes 0)
    final isIpv4Compat = bytes.take(12).every((b) => b == 0);
    if (isIpv4Compat) {
      final ipv4Bytes = bytes.sublist(12, 16);
      return _isPublicIpv4(ipv4Bytes);
    }

    // Discard prefix 100::/64 (RFC 6666)
    if (bytes[0] == 0x01 && bytes[1] == 0x00) return false;

    // Documentation 2001:db8::/32 (RFC 3849: bytes 0..3 are 0x20, 0x01, 0x0d, 0xb8)
    if (bytes[0] == 0x20 &&
        bytes[1] == 0x01 &&
        bytes[2] == 0x0d &&
        bytes[3] == 0xb8) {
      return false;
    }

    return true;
  }

  /// Normalizes a URL for deduplication.
  /// Converts scheme and host to lowercase, drops default ports (443),
  /// removes trailing slash, and strips fragments (#...).
  static String normalizeUrl(String rawUrl) {
    final uri = Uri.tryParse(rawUrl.trim());
    if (uri == null) return rawUrl.trim().toLowerCase();

    final scheme = uri.scheme.toLowerCase();
    final host = uri.host.toLowerCase();
    final portPart = (uri.hasPort && uri.port != 443 && uri.port != 80)
        ? ':${uri.port}'
        : '';
    var path = uri.path;
    if (path.endsWith('/') && path.length > 1) {
      path = path.substring(0, path.length - 1);
    } else if (path == '/') {
      path = '';
    }

    final queryPart = uri.hasQuery ? '?${uri.query}' : '';
    return '$scheme://$host$portPart$path$queryPart';
  }

  /// Trims text to [maxLength] characters cleanly.
  static String _trimLength(String text, int maxLength) {
    final clean = text.trim();
    if (clean.length <= maxLength) return clean;
    return clean.substring(0, maxLength).trimRight();
  }

  /// Parses and validates a collection of SearchMob JSON results.
  ///
  /// Features:
  /// - Supports `{results: [...]}` or top-level `[...]`.
  /// - Rejects malformed, non-HTTPS, or private/loopback URLs.
  /// - Trims titles to [maxTitleLength] (120 chars).
  /// - Trims snippets to [maxSnippetLength] (700 chars).
  /// - Deduplicates by normalized URL.
  /// - Caps output at [maxCount] (default 5, maximum 5).
  static List<SearchResult> parseList(
    dynamic rawJson, {
    int maxCount = defaultMaxResults,
  }) {
    if (rawJson == null) return const [];

    final cappedMax = maxCount.clamp(1, defaultMaxResults);
    List<dynamic> items;

    if (rawJson is List) {
      items = rawJson;
    } else if (rawJson is Map) {
      final potentialList =
          rawJson['results'] ?? rawJson['data'] ?? rawJson['items'];
      if (potentialList is List) {
        items = potentialList;
      } else {
        return const [];
      }
    } else {
      return const [];
    }

    final results = <SearchResult>[];
    final seenUrls = <String>{};

    for (final item in items) {
      if (results.length >= cappedMax) break;
      if (item is! Map) continue;

      final rawUrl = (item['url'] ?? item['link'] ?? '').toString();
      if (!isValidSourceUrl(rawUrl)) continue;

      final normalized = normalizeUrl(rawUrl);
      if (seenUrls.contains(normalized)) continue;
      seenUrls.add(normalized);

      final rawTitle = (item['title'] ?? item['name'] ?? '').toString();
      final rawSnippet =
          (item['snippet'] ??
                  item['content'] ??
                  item['description'] ??
                  item['body'] ??
                  '')
              .toString();
      final snippet = _trimLength(rawSnippet, maxSnippetLength);
      if (snippet.isEmpty) continue;

      final engine = item['engine']?.toString() ?? item['source']?.toString();
      final millis = item['publishedMillis'];
      final epochDate = millis is int && millis.abs() <= 8640000000000000
          ? DateTime.fromMillisecondsSinceEpoch(
              millis,
              isUtc: true,
            ).toIso8601String()
          : null;
      final publishedDate =
          epochDate ??
          item['published_date']?.toString() ??
          item['date']?.toString() ??
          item['published']?.toString();

      final title = _trimLength(
        rawTitle.trim().isEmpty ? normalized : rawTitle,
        maxTitleLength,
      );

      results.add(
        SearchResult(
          index: results.length + 1,
          title: title,
          url: rawUrl.trim(),
          snippet: snippet,
          engine: engine?.trim().isEmpty == true ? null : engine?.trim(),
          publishedDate: publishedDate?.trim().isEmpty == true
              ? null
              : publishedDate?.trim(),
          retrievedAt: DateTime.now(),
        ),
      );
    }

    return results;
  }

  SearchResult copyWith({
    int? index,
    String? title,
    String? url,
    String? snippet,
    String? engine,
    String? publishedDate,
    DateTime? retrievedAt,
    double? relevanceScore,
    bool? isHeadlineOnly,
    bool? isDiscoveredTimestamp,
    String? attributionText,
    String? licenseUrl,
  }) {
    return SearchResult(
      index: index ?? this.index,
      title: title ?? this.title,
      url: url ?? this.url,
      snippet: snippet ?? this.snippet,
      engine: engine ?? this.engine,
      publishedDate: publishedDate ?? this.publishedDate,
      retrievedAt: retrievedAt ?? this.retrievedAt,
      relevanceScore: relevanceScore ?? this.relevanceScore,
      isHeadlineOnly: isHeadlineOnly ?? this.isHeadlineOnly,
      isDiscoveredTimestamp:
          isDiscoveredTimestamp ?? this.isDiscoveredTimestamp,
      attributionText: attributionText ?? this.attributionText,
      licenseUrl: licenseUrl ?? this.licenseUrl,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'index': index,
      'title': title,
      'url': url,
      'snippet': snippet,
      if (engine != null) 'engine': engine,
      if (publishedDate != null) 'publishedDate': publishedDate,
      if (retrievedAt != null) 'retrievedAt': retrievedAt!.toIso8601String(),
      if (relevanceScore != null) 'relevanceScore': relevanceScore,
      if (isHeadlineOnly) 'isHeadlineOnly': true,
      if (isDiscoveredTimestamp) 'isDiscoveredTimestamp': true,
      if (attributionText != null) 'attributionText': attributionText,
      if (licenseUrl != null) 'licenseUrl': licenseUrl,
    };
  }

  factory SearchResult.fromJson(Map<String, dynamic> json) {
    return SearchResult(
      index: json['index'] as int? ?? 1,
      title: json['title'] as String? ?? '',
      url: json['url'] as String? ?? '',
      snippet: json['snippet'] as String? ?? '',
      engine: json['engine'] as String?,
      publishedDate: json['publishedDate'] as String?,
      retrievedAt: json['retrievedAt'] != null
          ? DateTime.tryParse(json['retrievedAt'] as String)
          : null,
      relevanceScore: (json['relevanceScore'] as num?)?.toDouble(),
      isHeadlineOnly: json['isHeadlineOnly'] as bool? ?? false,
      isDiscoveredTimestamp: json['isDiscoveredTimestamp'] as bool? ?? false,
      attributionText: json['attributionText'] as String?,
      licenseUrl: json['licenseUrl'] as String?,
    );
  }
}
