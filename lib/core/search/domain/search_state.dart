/// Real-time search execution status exposed to chat state and UI.
enum SearchExecutionState {
  /// Idle state: no search is taking place.
  idle('Idle'),
  searchCancelled('Search cancelled'),

  /// Search query is being executed against local SearchMob.
  searchingWeb('Searching the web...'),

  /// Search completed successfully with relevant evidence retrieved.
  searchCompleted('Search completed'),

  /// Search completed, but no relevant or useful results were found.
  noUsefulResults('No useful results found'),

  /// Search was attempted but local SearchMob was unreachable or timed out.
  searchUnavailable('Search service unavailable'),

  /// Web search is disabled by user settings.
  searchDisabled('Search disabled'),

  /// Web search was blocked because Strict On-Device Only Mode is active.
  blockedByStrictPrivacy('Blocked by Strict On-Device Mode');

  final String label;

  const SearchExecutionState(this.label);

  bool get isSearching => this == SearchExecutionState.searchingWeb;
  bool get hasCompleted => this == SearchExecutionState.searchCompleted;
}
